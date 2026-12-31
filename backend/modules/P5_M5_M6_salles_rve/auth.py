"""Intégration RBAC P1 (fn_verifier_permission), JWT unifié et contexte d'audit P3 (app.user_id).

En mode application unifiée (`backend/main.py`), l'identité provient exclusivement
du JWT Bearer validé par P1 (`core.deps.get_current_user` -> `_jwt_user_id`).
En mode autonome P5 (`modules.P5_M5_M6_salles_rve.app`), l'en-tête `X-User-Id`
reste supporté pour la suite de tests P5 dédiée.
"""

from contextvars import ContextVar
import os
from typing import Callable

from fastapi import Depends, Header, HTTPException, status
from psycopg import Connection

from .db import get_db

ALLOW_LEGACY_X_USER_ID: bool = os.getenv("P5_ALLOW_X_USER_ID", "1") == "1"
_jwt_user_id: ContextVar[int | None] = ContextVar("p5_jwt_user_id", default=None)
_jwt_session_context: ContextVar[tuple[int, str, str, str | None] | None] = ContextVar(
    "p5_jwt_session_context", default=None
)


def set_jwt_user_context(user_id: int | None):
    """Lie l'identifiant utilisateur issu du JWT P1 au contexte de la requête."""
    return _jwt_user_id.set(user_id)


def reset_jwt_user_context(token) -> None:
    _jwt_user_id.reset(token)


def set_jwt_session_context(
    user_id: int,
    role_code: str,
    club_id_setting: str,
    client_ip: str | None = None,
):
    """Propagate full P1 PostgreSQL RLS/audit session context into P5's DB connections."""
    return _jwt_session_context.set((user_id, role_code, club_id_setting, client_ip))


def reset_jwt_session_context(token) -> None:
    _jwt_session_context.reset(token)


def get_jwt_session_context() -> tuple[int, str, str, str | None] | None:
    return _jwt_session_context.get()


def get_jwt_user_id() -> int | None:
    return _jwt_user_id.get()


def get_current_user_id(
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
) -> int:
    """Résout l'identité depuis le JWT P1 ou, en mode autonome P5, depuis X-User-Id."""
    jwt_uid = _jwt_user_id.get()
    if jwt_uid is not None:
        return jwt_uid
    if ALLOW_LEGACY_X_USER_ID and x_user_id is not None:
        return x_user_id
    raise HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Authentification requise (Bearer JWT P1).",
    )


def set_audit_user(conn: Connection, user_id: int | None) -> None:
    """Expose app.user_id dans la transaction courante pour trg_audit() de P3."""
    if user_id is not None:
        conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_id),))


def assert_permission(conn: Connection, user_id: int | None, permission_code: str) -> int:
    """Vérifie la permission via fn_verifier_permission() de P1 et positionne app.user_id."""
    effective_uid = _jwt_user_id.get()
    if effective_uid is None and ALLOW_LEGACY_X_USER_ID:
        effective_uid = user_id

    if effective_uid is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Authentification requise pour la permission {permission_code}.",
        )

    row = conn.execute(
        "SELECT fn_verifier_permission(%s, %s) AS autorise",
        (effective_uid, permission_code),
    ).fetchone()
    if not row or not row["autorise"]:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Permission insuffisante : '{permission_code}' requise (utilisateur #{effective_uid}).",
        )

    set_audit_user(conn, effective_uid)
    return effective_uid


def require_permission(permission_code: str) -> Callable[..., int]:
    """Dépendance FastAPI réutilisable branchée sur fn_verifier_permission() (P1)."""

    def _dependency(
        user_id: int = Depends(get_current_user_id),
        conn: Connection = Depends(get_db),
    ) -> int:
        return assert_permission(conn, user_id, permission_code)

    return _dependency
