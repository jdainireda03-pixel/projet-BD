"""Accès PostgreSQL unifié (délègue au pool centralisé core.database)."""

from core.database import close_pool, get_db, get_pool

__all__ = ["get_pool", "close_pool", "get_db"]
