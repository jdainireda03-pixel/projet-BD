"""Intégration RBAC P1 (fn_verifier_permission) et contexte d'audit P3 (app.user_id).

IMPORTANT — Pont d'authentification temporaire (dépendance P1) :
    En attendant la livraison du middleware JWT par P1 (Authorization: Bearer <token>),
    l'identité est lue depuis l'en-tête HTTP `X-User-Id`. Ce mécanisme ne doit PAS être
    exposé en production sans validation cryptographique d'un JWT signé.
    Point de branchement unique : remplacer la lecture de `X-User-Id` ci-dessous par
    le décodage JWT de P1 (`payload["sub"]`).
"""

from typing import Callable

from fastapi import Depends, Header, HTTPException, status
from psycopg import Connection

from .db import get_db


def get_current_user_id(
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
) -> int:
    """Point unique de résolution d'identité (à brancher sur le JWT de P1)."""
    if x_user_id is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentification requise (en-tête X-User-Id ou futur JWT P1).",
        )
    return x_user_id


def set_audit_user(conn: Connection, user_id: int | None) -> None:
    """Expose app.user_id dans la transaction courante pour trg_audit() de P3."""
    if user_id is not None:
        conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_id),))


def assert_permission(conn: Connection, user_id: int | None, permission_code: str) -> int:
    """Vérifie la permission via fn_verifier_permission() de P1 et positionne app.user_id."""
    if user_id is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Authentification requise (en-tête X-User-Id) pour la permission {permission_code}.",
        )

    row = conn.execute(
        "SELECT fn_verifier_permission(%s, %s) AS autorise",
        (user_id, permission_code),
    ).fetchone()
    if not row or not row["autorise"]:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Permission insuffisante : '{permission_code}' requise (utilisateur #{user_id}).",
        )

    set_audit_user(conn, user_id)
    return user_id


def require_permission(permission_code: str) -> Callable[..., int]:
    """Dépendance FastAPI réutilisable branchée sur fn_verifier_permission() (P1)."""

    def _dependency(
        user_id: int = Depends(get_current_user_id),
        conn: Connection = Depends(get_db),
    ) -> int:
        return assert_permission(conn, user_id, permission_code)

    return _dependency
