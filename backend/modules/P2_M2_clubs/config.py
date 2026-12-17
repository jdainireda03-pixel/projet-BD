"""Configuration de l'API P2 (lue dans les variables d'environnement)."""

import os
from dataclasses import dataclass
from pathlib import Path

# Racine du dépôt : backend/modules/P2_M2_clubs/config.py -> parents[3]
BASE_DIR = Path(__file__).resolve().parents[3]


def _int_env(name: str, default: int) -> int:
    value = os.getenv(name)
    if value is None or value.strip() == "":
        return default
    return int(value)


@dataclass(frozen=True)
class Settings:
    # Connexion PostgreSQL : compte applicatif app_rw (DML uniquement, cf. P1)
    db_host: str
    db_port: int
    db_name: str
    db_user: str
    db_password: str
    db_pool_max: int
    # Dossier des photos (photo_path stocké en relatif : uploads/etudiants/<fichier>)
    upload_dir: Path
    max_photo_bytes: int
    cors_origins: tuple[str, ...]


def load_settings() -> Settings:
    origins = os.getenv("CORS_ORIGINS", "http://localhost:5173")
    return Settings(
        db_host=os.getenv("POSTGRES_HOST", "localhost"),
        db_port=_int_env("POSTGRES_PORT", 5432),
        db_name=os.getenv("POSTGRES_DB", "parauniversitaire"),
        db_user=os.getenv("DB_RW_USER", os.getenv("POSTGRES_USER", "app_rw")),
        db_password=os.getenv("DB_RW_PASSWORD", os.getenv("POSTGRES_PASSWORD", "change_me_rw_password")),
        db_pool_max=_int_env("DB_POOL_MAX", 10),
        upload_dir=Path(os.getenv("UPLOAD_DIR", str(BASE_DIR / "uploads"))),
        max_photo_bytes=2 * 1024 * 1024,
        cors_origins=tuple(o.strip() for o in origins.split(",") if o.strip()),
    )


settings = load_settings()
