"""Configuration de l'API P5 (lue depuis les variables d'environnement)."""

import os
from dataclasses import dataclass


def _int_env(name: str, default: int) -> int:
    value = os.getenv(name)
    if value is None or value.strip() == "":
        return default
    return int(value)


def _bool_env(name: str, default: bool) -> bool:
    value = os.getenv(name)
    if value is None or value.strip() == "":
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


@dataclass(frozen=True)
class Settings:
    # Connexion PostgreSQL : rôle applicatif app_rw (DML uniquement, cf. P1)
    db_host: str
    db_port: int
    db_name: str
    db_user: str
    db_password: str
    db_pool_max: int
    cors_origins: tuple[str, ...]
    # SMTP optionnel pour notifier les clubs lors d'une décision RVE
    smtp_enabled: bool
    smtp_host: str
    smtp_port: int
    smtp_user: str
    smtp_password: str
    smtp_from: str
    smtp_use_tls: bool


def load_settings() -> Settings:
    origins = os.getenv("CORS_ORIGINS", "http://localhost:5173,http://127.0.0.1:5173")
    return Settings(
        db_host=os.getenv("POSTGRES_HOST", "localhost"),
        db_port=_int_env("POSTGRES_PORT", 5432),
        db_name=os.getenv("POSTGRES_DB", "parauniversitaire"),
        db_user=os.getenv("DB_RW_USER", os.getenv("POSTGRES_USER", "app_rw")),
        db_password=os.getenv("DB_RW_PASSWORD", os.getenv("POSTGRES_PASSWORD", "change_me_rw_password")),
        db_pool_max=_int_env("DB_POOL_MAX", 15),
        cors_origins=tuple(o.strip() for o in origins.split(",") if o.strip()),
        smtp_enabled=_bool_env("SMTP_ENABLED", False),
        smtp_host=os.getenv("SMTP_HOST", "localhost"),
        smtp_port=_int_env("SMTP_PORT", 587),
        smtp_user=os.getenv("SMTP_USER", ""),
        smtp_password=os.getenv("SMTP_PASSWORD", ""),
        smtp_from=os.getenv("SMTP_FROM", "rve@enset.ma"),
        smtp_use_tls=_bool_env("SMTP_USE_TLS", True),
    )


settings = load_settings()
