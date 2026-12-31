"""PostgreSQL connection pool and RLS/transaction-aware request session helpers."""

from contextlib import contextmanager
from typing import Iterator

from psycopg import Connection
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from core.config import get_settings

_pool: ConnectionPool | None = None


def get_pool() -> ConnectionPool:
    global _pool
    if _pool is None:
        settings = get_settings()
        _pool = ConnectionPool(
            conninfo=settings.effective_database_url,
            min_size=1,
            max_size=15,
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


def get_db() -> Iterator[Connection]:
    """Yield a transactional psycopg connection from the pool (commit or rollback)."""
    with get_pool().connection() as conn:
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise


def get_serializable_db() -> Iterator[Connection]:
    """Yield a SERIALIZABLE psycopg connection for concurrent critical sections."""
    with get_pool().connection() as conn:
        try:
            conn.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise


@contextmanager
def rls_context(conn: Connection, club_id: int | None):
    """Apply PostgreSQL app.club_id setting for Row Level Security inside transaction."""
    if club_id is not None:
        conn.execute("SELECT set_config('app.club_id', %s, true)", (str(club_id),))
    else:
        conn.execute("SELECT set_config('app.club_id', '', true)")
    yield conn
