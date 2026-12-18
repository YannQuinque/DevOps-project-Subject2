# Déploiement d'une application web End to End via Kubernetes

Projet DevOps — EFREI Paris. Déploiement automatisé d'une API FastAPI connectée à une base PostgreSQL sur un cluster Kubernetes managé (Azure Kubernetes Service), en une seule commande.

## Architecture

| Composant | Technologie | Rôle |
|---|---|---|
| Cluster Kubernetes managé | AKS (Azure), créé avec Terraform | exécute l'ensemble des conteneurs |
| Application | FastAPI + SQLAlchemy, 2 replicas (Deployment) | API REST de gestion d'items (création, lecture, modification, suppression) |
| Répartition de charge | Service Kubernetes `LoadBalancer` | crée un load balancer Azure avec une IP publique et répartit le trafic entre les 2 replicas |
| Base de données | PostgreSQL 16, 1 replica (Deployment) | stockage des données |
| Persistance | PersistentVolumeClaim (disque managé Azure) | conserve les données si le Pod de la base est recréé |
| Configuration | ConfigMap + Secret | paramètres de connexion à la base, mot de passe hors du code |
| Packaging | chart Helm | décrit et déploie toutes les ressources Kubernetes |
| Image de l'application | Docker Hub, publiée par GitHub Actions | image utilisée par le Deployment de l'API |

### Chemin d'une requête

| Étape | Composant |
|---|---|
| 1 | le client appelle l'IP publique du load balancer Azure (port 80) |
| 2 | le Service `app-api` transmet la requête à l'un des 2 Pods de l'API (port 8000) |
| 3 | l'API interroge la base via le Service `app-postgres` (port 5432, interne au cluster) |
| 4 | PostgreSQL lit et écrit ses données sur le disque persistant |

La base n'est jamais exposée hors du cluster : son Service est de type `ClusterIP`.

## Structure du dépôt

```
.
├── app/                 # API FastAPI et tests pytest (voir app/README.md)
├── chart/               # Chart Helm (API + base de données)
│   ├── Chart.yaml
│   ├── values.yaml
│   └── templates/
├── infra/               # Terraform : resource group + cluster AKS
├── scripts/e2e.ps1      # Test de bout en bout sur un cluster Kubernetes
├── .github/workflows/   # Pipeline CI : tests, build et push de l'image
├── Dockerfile           # Image de l'API
├── docker-compose.yml   # API + PostgreSQL en local, pour le développement
├── deploy.ps1           # Déploiement complet en une commande
└── destroy.ps1          # Suppression complète de l'infrastructure
```

## Prérequis

| Outil | Rôle |
|---|---|
| Terraform | création du cluster AKS |
| Azure CLI (`az`) | authentification Azure et récupération des accès au cluster |
| kubectl | interaction avec le cluster |
| Helm | déploiement de l'application |

Il faut aussi être connecté à Azure (`az login`) avec des droits suffisants sur l'abonnement.

## Configuration

### Variables de l'application

L'API lit sa configuration dans des variables d'environnement, fournies par Kubernetes :

| Variable | Source | Valeur |
|---|---|---|
| `DB_HOST` | ConfigMap | nom du Service de la base (`app-postgres`) |
| `DB_PORT` | ConfigMap | `5432` |
| `DB_NAME` | ConfigMap | `app` |
| `DB_USER` | ConfigMap | `app` |
| `DB_PASSWORD` | Secret | fourni au déploiement, jamais versionné |

La base PostgreSQL lit les **mêmes clés** (sous les noms `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`) : l'API et la base partagent ainsi une source unique d'identifiants.

### Paramètres du déploiement

Toute la configuration se modifie dans `chart/values.yaml` (nombre de replicas, image, taille du disque…) et dans `infra/variables.tf` (région, taille et nombre de nœuds).

### Secrets

Le mot de passe de la base est défini dans `chart/secrets-prod.yaml`, exclu de Git :

```yaml
secrets:
  dbPassword: <mot de passe>
```

Le chart refuse de se déployer si ce mot de passe est absent (`required`).

## Déploiement

```powershell
$env:ARM_SUBSCRIPTION_ID = "<id de l'abonnement Azure>"
.\deploy.ps1
```

Le script enchaîne automatiquement :

1. création du cluster AKS avec Terraform (5 à 10 minutes) ;
2. récupération des accès au cluster (`az aks get-credentials`) ;
3. déploiement du chart Helm, en attendant que les Pods soient prêts et que le load balancer ait obtenu son IP publique ;
4. affichage des ressources déployées et de l'adresse de la documentation de l'API (`http://<IP>/docs`).

Au démarrage, les Pods de l'API restent en `Init:0/1` le temps que PostgreSQL soit prêt : un initContainer bloque leur lancement jusque-là.

Le script peut être relancé : Terraform ne recrée pas ce qui existe déjà, et `helm upgrade --install` met à jour l'application.

Si l'exécution de scripts est désactivée : `powershell -ExecutionPolicy Bypass -File .\deploy.ps1`.

## Vérification

```powershell
kubectl get pods,svc,pvc
```

L'IP publique de l'application apparaît dans la colonne `EXTERNAL-IP` du Service `app-api`.

| Méthode | Route | Résultat attendu |
|---|---|---|
| GET | `/health` | `{"status": "ok", "instance": "<nom du Pod>"}` si l'API **et** la base répondent, sinon code 503 |
| GET | `/items` | liste des items en base |
| POST | `/items` | crée un item (`{"name": "...", "description": "..."}`), code 201 |
| GET | `/items/{id}` | lit un item, code 404 s'il n'existe pas |
| PUT | `/items/{id}` | modifie un item |
| DELETE | `/items/{id}` | supprime un item, code 204 |
| GET | `/docs` | documentation interactive de l'API générée par FastAPI |

### Vérifier la répartition de charge

Le champ `instance` de `/health` renvoie le nom du Pod qui a répondu. Le load balancer répartit les **connexions**, pas les requêtes : avec le keep-alive, toutes les requêtes d'une même connexion arrivent au même Pod. Le test ouvre donc une nouvelle connexion par requête, puis compte les réponses par Pod :

```powershell
$ip = kubectl get service app-api -o jsonpath="{.status.loadBalancer.ingress[0].ip}"
1..10 | ForEach-Object { (Invoke-RestMethod "http://$ip/health" -DisableKeepAlive).instance } |
    Group-Object | Select-Object Name, Count
```

Les deux Pods de l'API apparaissent dans le résultat, chacun avec une partie des requêtes.

## Suppression

```powershell
.\destroy.ps1
```

Supprime le cluster et toutes les ressources qu'il contient (load balancer, disque de la base). À lancer après chaque session : les nœuds du cluster sont facturés tant qu'ils existent.

## Choix techniques

| Choix | Justification |
|---|---|
| AKS plutôt qu'un cluster installé sur des VMs | le plan de contrôle est géré par Azure (gratuit en niveau `Free`) : seuls les nœuds sont à gérer et à payer |
| 1 nœud `Standard_B2s` | suffisant pour 2 replicas de l'API et la base. Un 2e nœud améliorerait la tolérance aux pannes, au prix d'un coût doublé. |
| Service `LoadBalancer` pour l'API | AKS provisionne automatiquement un load balancer Azure : répartition de charge et IP publique sans configuration supplémentaire |
| Service `ClusterIP` pour la base | la base n'est accessible qu'à l'intérieur du cluster |
| PersistentVolumeClaim sans `storageClassName` | utilise la classe de stockage par défaut du cluster : le même chart fonctionne sur Minikube (tests locaux) et sur AKS |
| Stratégie `Recreate` pour la base | un disque `ReadWriteOnce` ne peut être monté que par un seul Pod : l'ancien Pod doit être arrêté avant le démarrage du nouveau |
| `PGDATA` dans un sous-dossier | un disque Azure neuf contient un dossier `lost+found`, et PostgreSQL refuse de s'initialiser dans un dossier non vide |
| initContainer `pg_isready` devant l'API | l'API ne démarre qu'une fois PostgreSQL prêt : aucun redémarrage au déploiement |
| `readinessProbe` sur `/health` | `/health` vérifie aussi la base : le load balancer n'envoie du trafic qu'aux Pods de l'API prêts et connectés à la base |
| Annotations `checksum/config` et `checksum/secret` | les Pods de l'API sont recréés automatiquement quand la configuration ou le secret change |
| Abonnement Azure lu dans `ARM_SUBSCRIPTION_ID` | aucun identifiant d'abonnement dans le dépôt public |

## Organisation du travail

| Membre | Périmètre |
|---|---|
| Aurélien | application FastAPI, tests, Dockerfile, Docker Compose, pipeline CI, test de bout en bout |
| Yann | Terraform, chart Helm (base de données, Services, initContainer), scripts de déploiement |

Workflow Git : une branche par tâche (`feat/`, `infra/`, `fix/`, `docs/`), fusion dans `main` par pull request. La branche `main` est protégée : une approbation de l'autre membre et une CI au vert sont obligatoires avant toute fusion.

Documentation de l'application (API, tests, Docker, CI/CD) : [app/README.md](app/README.md)