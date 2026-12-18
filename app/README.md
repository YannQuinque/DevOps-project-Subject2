# Application : API Items (FastAPI + PostgreSQL)

Cette partie décrit l'application, ses tests, sa conteneurisation et sa pipeline CI/CD.
L'architecture globale et le déploiement sur Azure sont décrits dans le [README principal](../README.md).

## 1. L'application

Une API REST de gestion d'« items » (nom + description), écrite avec **FastAPI** et connectée à **PostgreSQL** via **SQLAlchemy**.

| Fichier | Rôle |
|---|---|
| `app/main.py` | Les endpoints de l'API |
| `app/database.py` | La connexion à la base, construite à partir des variables d'environnement |
| `app/models.py` | Le modèle de la table `items` |
| `app/requirements.txt` | Les dépendances, versions figées |
| `app/tests/` | Les tests pytest |

### Configuration

L'API n'a **aucun identifiant en dur**. Elle lit :

| Variable | Valeur | Source sous Kubernetes |
|---|---|---|
| `DB_HOST` | nom du Service PostgreSQL | ConfigMap |
| `DB_PORT` | `5432` | ConfigMap |
| `DB_NAME` | `app` | ConfigMap |
| `DB_USER` | `app` | ConfigMap |
| `DB_PASSWORD` | mot de passe | Secret |

`DB_PASSWORD` n'a pas de valeur par défaut : s'il manque, l'API ne se connecte pas.
`DATABASE_URL` est une variable facultative, utilisée uniquement par les tests pour viser une base SQLite en mémoire.

## 2. Les endpoints

| Méthode | Route | Description | Codes |
|---|---|---|---|
| GET | `/health` | Vérifie l'API **et** la base, renvoie aussi le nom du Pod (`instance`) | 200, 503 |
| POST | `/items` | Crée un item | 201, 422 |
| GET | `/items` | Liste les items | 200 |
| GET | `/items/{id}` | Lit un item | 200, 404 |
| PUT | `/items/{id}` | Modifie un item | 200, 404, 422 |
| DELETE | `/items/{id}` | Supprime un item | 204, 404 |

Une documentation interactive (Swagger) est disponible sur `/docs`.
`/health` sert de *readiness probe* à Kubernetes : un pod n'est considéré prêt que si la base répond.

## 3. Les tests

12 tests automatisés avec **pytest** :

- `test_api.py` (8 tests) : les 6 endpoints, ainsi que les cas d'erreur (404, validation 422).
- `test_database.py` (4 tests) : l'URL est construite depuis les variables d'environnement, aucun mot de passe par défaut, `DATABASE_URL` prioritaire, une session répond.

Les tests utilisent une base **SQLite en mémoire** : ils n'ont besoin ni de PostgreSQL ni de Docker, et tournent en moins de deux secondes.

```bash
pip install -r app/requirements.txt
pytest app/tests -v
```

### Test de bout en bout (E2E)

Réalisé sur **Minikube** : déploiement du chart Helm, 3 pods `Running` (2 API + 1 PostgreSQL), puis `GET /health` → `{"status":"ok","instance":"<nom du pod>"}` et création d'un item via `POST /items` à travers un `kubectl port-forward`.
Cela prouve que la chaîne complète fonctionne : client → Service → API → Service PostgreSQL → base.

*(Ajouter ici une capture d'écran du résultat. Test sur AKS : à compléter.)*

## 4. Docker

### Le Dockerfile

- Image de base `python:3.11-slim`.
- Les dépendances sont installées **avant** la copie du code, pour profiter du cache Docker.
- L'API s'exécute avec un utilisateur non administrateur.
- Uvicorn écoute sur `0.0.0.0:8000` (nécessaire pour être joignable depuis l'extérieur du conteneur).

### Lancer en local avec docker-compose

1. Copier `.env.example` en `.env` et choisir un mot de passe (le fichier `.env` n'est jamais publié).
2. Lancer :

```bash
docker compose up --build
```

3. Ouvrir http://localhost:8000/docs

Compose démarre PostgreSQL, attend qu'il soit prêt (*healthcheck*), puis lance l'API. Les données sont conservées dans un volume.
Pour tout arrêter : `docker compose down` (ajouter `-v` pour supprimer aussi les données).

## 5. Pipeline CI/CD (GitHub Actions)

Fichier : `.github/workflows/ci.yml`. Elle se déclenche à chaque `push`.

1. **Job `test`** : installe les dépendances et lance pytest.
2. **Job `docker`** : ne démarre que si `test` a réussi (`needs: test`). Il construit l'image.
3. Sur la branche **`main` uniquement**, l'image est publiée sur Docker Hub.

Sur les autres branches, l'image est construite pour valider le Dockerfile, mais **jamais publiée**.
Si un test échoue, aucune image n'est donc publiée.

L'image est publiée avec deux tags : `latest` et le hash du commit (traçabilité).
Image : `aurelienjourdan/api-items`.

Les identifiants Docker Hub sont stockés dans les **secrets GitHub** (`DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`), jamais dans le dépôt.

## 6. Déploiement Kubernetes

Le chart Helm du dossier `chart/` déploie l'API (Deployment à 2 réplicas, Service, ConfigMap, Secret) et PostgreSQL.
Le mot de passe est fourni à l'installation par un fichier ignoré par Git :

```bash
helm install demo ./chart -f secrets.local.yaml
```

où `secrets.local.yaml` contient :

```yaml
secrets:
  dbPassword: "votre-mot-de-passe"
```

## 7. Choix techniques et limites

| Choix | Justification |
|---|---|
| Versions de dépendances figées | Builds reproductibles, identiques en local, en CI et dans Docker |
| Configuration par variables d'environnement | Même image partout, aucun secret dans le code ni dans l'image |
| `/health` interroge la base | Kubernetes ne route le trafic que vers les pods réellement fonctionnels |
| Tests sur SQLite en mémoire | Rapides, sans dépendance, exécutables sur n'importe quel runner |
| Publication limitée à `main` | Seul du code relu et testé produit une image |
| Utilisateur non administrateur dans l'image | Réduit les risques de sécurité |

Limites assumées :

- Les tables sont créées au démarrage (`create_all`). En production, on utiliserait des migrations (Alembic).
- Avec 2 réplicas, l'API peut redémarrer une fois si elle démarre avant PostgreSQL : Kubernetes la relance et elle se stabilise (observé sur Minikube).
- Le tag `latest` est pratique mais peu précis : pour un déploiement strictement reproductible, on référencerait le tag au hash du commit.