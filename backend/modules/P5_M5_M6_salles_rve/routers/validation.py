"""Endpoints /validation — Acteurs BD, file de validation RVE, examen et décision atomique."""

from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from psycopg import Connection

from ..auth import assert_permission, get_jwt_user_id
from ..db import get_db
from ..email_service import send_decision_email
from ..schemas import ValidationDecisionCreate, ValidationExamineRequest

router = APIRouter()


def _resolve_actor(body_actor: int | None, x_user_id: int | None) -> int | None:
    return body_actor if body_actor is not None else x_user_id


@router.get("/actors")
def list_actors(conn: Connection = Depends(get_db)) -> list[dict[str, Any]]:
    """Retourne les comptes actifs, leur rôle et leurs permissions depuis v_permissions_utilisateur (P1)."""
    jwt_uid = get_jwt_user_id()
    if jwt_uid is not None:
        assert_permission(conn, jwt_uid, "USER_GERER")
    return conn.execute(
        """
        SELECT
            v.id_utilisateur,
            v.login,
            v.email,
            v.role_code,
            v.role_libelle,
            v.permissions
        FROM v_permissions_utilisateur v
        WHERE v.actif = true
        ORDER BY
            CASE v.role_code
                WHEN 'RVE' THEN 1
                WHEN 'ADMINISTRATION' THEN 2
                WHEN 'ADMIN' THEN 3
                WHEN 'PRESIDENT' THEN 4
                ELSE 5
            END,
            v.login ASC
        """
    ).fetchall()


@router.get("/queue")
def get_validation_queue(
    id_club: int | None = Query(None, gt=0),
    etat: str | None = Query(None),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    """Retourne les activités SOUMISE / EN_EXAMEN depuis la vue v_file_validation."""
    jwt_uid = get_jwt_user_id()
    if jwt_uid is not None:
        assert_permission(conn, jwt_uid, "ACTIVITE_VALIDER")
    conditions: list[str] = []
    params: list[Any] = []
    if id_club is not None:
        conditions.append("id_club = %s")
        params.append(id_club)
    if etat:
        conditions.append("etat = %s")
        params.append(etat.upper())

    where_sql = f"WHERE {' AND '.join(conditions)}" if conditions else ""
    return conn.execute(
        f"SELECT * FROM v_file_validation {where_sql}",
        params,
    ).fetchall()


@router.get("/history")
def get_validation_history(
    id_activite: int | None = Query(None, gt=0),
    limit: int = Query(50, ge=1, le=200),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    jwt_uid = get_jwt_user_id()
    if jwt_uid is not None:
        assert_permission(conn, jwt_uid, "ACTIVITE_VALIDER")
    conditions: list[str] = []
    params: list[Any] = []
    if id_activite is not None:
        conditions.append("v.id_activite = %s")
        params.append(id_activite)

    where_sql = f"WHERE {' AND '.join(conditions)}" if conditions else ""
    params.append(limit)
    return conn.execute(
        f"""
        SELECT
            v.id_validation,
            v.id_activite,
            a.titre AS activite_titre,
            a.etat AS activite_etat,
            c.nom AS club_nom,
            v.id_validateur,
            u.login AS validateur_login,
            v.decision,
            v.commentaire,
            v.date_decision
        FROM validation v
        JOIN activite a ON a.id_activite = v.id_activite
        JOIN club c ON c.id_club = a.id_club
        JOIN utilisateur u ON u.id_utilisateur = v.id_validateur
        {where_sql}
        ORDER BY v.date_decision DESC, v.id_validation DESC
        LIMIT %s
        """,
        params,
    ).fetchall()


@router.post("/{activity_id}/examine")
def examine_activity(
    activity_id: int,
    payload: ValidationExamineRequest | None = None,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    """Passe une activité SOUMISE à l'état EN_EXAMEN via sp_passer_en_examen."""
    validateur = _resolve_actor(payload.id_validateur if payload else None, x_user_id)
    validateur = assert_permission(conn, validateur, "ACTIVITE_VALIDER")
    conn.execute("CALL sp_passer_en_examen(%s, %s)", (activity_id, validateur))
    return conn.execute(
        "SELECT * FROM v_file_validation WHERE id_activite = %s",
        (activity_id,),
    ).fetchone() or {"id_activite": activity_id, "etat": "EN_EXAMEN"}


@router.post("/{activity_id}/decision")
def decide_activity(
    activity_id: int,
    payload: ValidationDecisionCreate,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    """Exécute atomiquement sp_decider_activite puis envoie un e-mail SMTP optionnel."""
    validateur = _resolve_actor(payload.id_validateur, x_user_id)
    validateur = assert_permission(conn, validateur, "ACTIVITE_VALIDER")

    out = conn.execute(
        "CALL sp_decider_activite(%s, %s, %s, %s, NULL)",
        (
            activity_id,
            payload.decision,
            payload.commentaire,
            validateur,
        ),
    ).fetchone()
    id_validation = out["p_id_validation"] if out else None

    result = conn.execute(
        """
        SELECT
            v.id_validation,
            v.id_activite,
            v.decision,
            v.commentaire,
            v.date_decision,
            a.titre AS activite_titre,
            a.etat AS nouvel_etat,
            u.email AS cree_par_email
        FROM validation v
        JOIN activite a ON a.id_activite = v.id_activite
        JOIN utilisateur u ON u.id_utilisateur = a.cree_par
        WHERE v.id_validation = %s
        """,
        (id_validation,),
    ).fetchone()

    # Commit explicite avant tentative SMTP pour découpler l'atomicité BD du réseau mail
    conn.commit()

    email_sent = False
    if result:
        email_sent = send_decision_email(
            recipient=result.get("cree_par_email"),
            activity_title=result["activite_titre"],
            decision=result["decision"],
            commentaire=result.get("commentaire"),
        )
        result["email_envoye"] = email_sent

    return result or {"id_validation": id_validation, "email_envoye": email_sent}
