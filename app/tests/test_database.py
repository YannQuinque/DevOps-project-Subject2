from sqlalchemy import text

from app.database import SessionLocal, build_database_url


def test_url_construite_depuis_les_variables(monkeypatch):
    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.setenv("DB_HOST", "postgres")
    monkeypatch.setenv("DB_PORT", "5432")
    monkeypatch.setenv("DB_NAME", "app")
    monkeypatch.setenv("DB_USER", "app")
    monkeypatch.setenv("DB_PASSWORD", "secret")

    url = build_database_url()

    assert url.host == "postgres"
    assert url.port == 5432
    assert url.database == "app"
    assert url.username == "app"
    assert url.password == "secret"


def test_aucun_mot_de_passe_par_defaut(monkeypatch):
    monkeypatch.delenv("DATABASE_URL", raising=False)
    monkeypatch.delenv("DB_PASSWORD", raising=False)

    assert build_database_url().password is None


def test_database_url_est_prioritaire(monkeypatch):
    monkeypatch.setenv("DATABASE_URL", "sqlite://")
    assert build_database_url() == "sqlite://"


def test_une_session_repond():
    with SessionLocal() as db:
        assert db.execute(text("SELECT 1")).scalar() == 1