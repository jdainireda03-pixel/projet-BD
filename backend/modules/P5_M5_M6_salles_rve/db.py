"""Accès PostgreSQL (psycopg 3) : pool de connexions, rollback sûr et isolation SERIALIZABLE."""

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
            application_name="p5-m5-m6-api",
            connect_timeout=5,
        )
        _pool = ConnectionPool(
            conninfo=conninfo,
            min_size=1,
            max_size=settings.db_pool_max,
            timeout=5,
            kwargs={"row_factory": dict_row},
            open=True,
        )
    return _pool


def close_pool() -> None:
    global _pool
    if _pool is not None:
        _pool.close()
        _pool = None


def _apply_p5_session_context(conn: Connection) -> None:
    """Apply transaction-local PostgreSQL RLS and audit settings propagated from P1 JWT auth."""
    from .auth import get_jwt_session_context

    ctx = get_jwt_session_context()
    if ctx is None:
        return
    user_id, role_code, club_id_setting, client_ip = ctx
    conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_id),))
    conn.execute("SELECT set_config('app.role', %s, true)", (role_code,))
    conn.execute("SELECT set_config('app.club_id', %s, true)", (club_id_setting,))
    if client_ip:
        conn.execute("SELECT set_config('app.client_ip', %s, true)", (client_ip,))


def get_db() -> Iterator[Connection]:
    """Connexion par requête : commit si succès, rollback explicite en cas d'erreur."""
    with get_pool().connection() as conn:
        try:
            _apply_p5_session_context(conn)
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise


def get_serializable_db() -> Iterator[Connection]:
    """Connexion en isolation SERIALIZABLE pour les opérations critiques concurrentes."""
    with get_pool().connection() as conn:
        try:
            conn.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
            _apply_p5_session_context(conn)
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
