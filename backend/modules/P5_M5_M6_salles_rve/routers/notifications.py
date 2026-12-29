"""Endpoints /notifications — Consultation et marquage protégés contre l'IDOR."""

from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, status
from psycopg import Connection

from ..auth import get_current_user_id
from ..db import get_db
from ..schemas import NotificationReadAll

router = APIRouter()


def _enforce_owner(caller_id: int, target_id: int | None) -> int:
    """Empêche un utilisateur de lire ou modifier les notifications d'un autre compte (IDOR)."""
    if target_id is not None and target_id != caller_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Accès interdit : vous ne pouvez consulter ou modifier que vos propres notifications.",
        )
    return caller_id


@router.get("")
def list_notifications(
    id_utilisateur: int | None = Query(None, gt=0),
    non_lues: bool = Query(False),
    page: int = Query(1, ge=1),
    limit: int = Query(30, ge=1, le=200),
    caller_id: int = Depends(get_current_user_id),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    owner_id = _enforce_owner(caller_id, id_utilisateur)

    conditions = ["id_utilisateur = %s"]
    params: list[Any] = [owner_id]
    if non_lues:
        conditions.append("lu = false")

    where_sql = f"WHERE {' AND '.join(conditions)}"
    total_row = conn.execute(
        f"SELECT COUNT(*)::INT AS total FROM notification {where_sql}",
        params,
    ).fetchone()
    total = total_row["total"] if total_row else 0

    unread_row = conn.execute(
        "SELECT fn_nb_notifications_non_lues(%s) AS unread_count",
        (owner_id,),
    ).fetchone()
    unread_count = unread_row["unread_count"] if unread_row else 0

    offset = (page - 1) * limit
    items = conn.execute(
        f"""
        SELECT id_notification, id_utilisateur, titre, message, lien, lu, cree_le
        FROM notification
        {where_sql}
        ORDER BY cree_le DESC, id_notification DESC
        LIMIT %s OFFSET %s
        """,
        [*params, limit, offset],
    ).fetchall()

    return {
        "items": items,
        "total": total,
        "unread_count": unread_count,
        "page": page,
        "limit": limit,
    }


@router.patch("/read-all")
def mark_all_read(
    payload: NotificationReadAll | None = None,
    caller_id: int = Depends(get_current_user_id),
    conn: Connection = Depends(get_db),
) -> dict[str, int]:
    owner_id = _enforce_owner(caller_id, payload.id_utilisateur if payload else None)
    out = conn.execute(
        "CALL sp_marquer_toutes_notifications_lues(%s, NULL)",
        (owner_id,),
    ).fetchone()
    return {"updated": out["p_nb_mises_a_jour"] if out else 0}


@router.patch("/{notification_id}/read")
def mark_notification_read(
    notification_id: int,
    id_utilisateur: int | None = Query(None, gt=0),
    caller_id: int = Depends(get_current_user_id),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    owner_id = _enforce_owner(caller_id, id_utilisateur)
    conn.execute(
        "CALL sp_marquer_notification_lue(%s, %s)",
        (notification_id, owner_id),
    )
    row = conn.execute(
        """
        SELECT id_notification, id_utilisateur, titre, message, lien, lu, cree_le
        FROM notification
        WHERE id_notification = %s AND id_utilisateur = %s
        """,
        (notification_id, owner_id),
    ).fetchone()
    return row or {"id_notification": notification_id, "lu": True}
