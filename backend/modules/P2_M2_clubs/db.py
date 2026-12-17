"""Accès PostgreSQL (psycopg 3) : pool de connexions et dépendance FastAPI."""

from typing import Iterator

from psycopg import Connection
from psycopg.conninfo import make_conninfo
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from .config import settings

_pool: ConnectionPool | None = None


def get_pool() -> ConnectionPool:
    global _pool
    if _pool is None:
        conninfo = make_conninfo(
            host=settings.db_host,
            port=settings.db_port,
            dbname=settings.db_name,
            user=settings.db_user,
            password=settings.db_password,
            application_name="p2-m2-api",
        )
        _pool = ConnectionPool(
            conninfo=conninfo,
            min_size=1,
            max_size=settings.db_pool_max,
            kwargs={"row_factory": dict_row},
            open=True,
        )
    return _pool


def close_pool() -> None:
    global _pool
    if _pool is not None:
        _pool.close()
        _pool = None


def get_db() -> Iterator[Connection]:
    """Une connexion par requête ; commit à la sortie, rollback si erreur."""
    with get_pool().connection() as conn:
        yield conn
