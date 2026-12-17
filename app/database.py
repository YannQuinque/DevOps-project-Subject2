import os

from sqlalchemy import create_engine
from sqlalchemy.engine import URL
from sqlalchemy.orm import declarative_base, sessionmaker


def build_database_url() -> URL | str:
    """Construit l'URL de connexion à partir des variables d'environnement."""
    # Permet de forcer une URL complète (utile pour les tests avec SQLite)
    override = os.getenv("DATABASE_URL")
    if override:
        return override

    return URL.create(
        drivername="postgresql+psycopg2",
        username=os.getenv("DB_USER", "app"),
        password=os.getenv("DB_PASSWORD"),
        host=os.getenv("DB_HOST", "localhost"),
        port=int(os.getenv("DB_PORT", "5432")),
        database=os.getenv("DB_NAME", "app"),
    )


engine = create_engine(build_database_url(), pool_pre_ping=True)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)
Base = declarative_base()


def get_db():
    """Fournit une session par requête, fermée automatiquement ensuite."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()