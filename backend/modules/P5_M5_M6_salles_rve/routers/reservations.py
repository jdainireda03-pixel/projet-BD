"""Endpoints /reservations — Activités éligibles, demande, conflit SQL, acceptation SERIALIZABLE."""

from datetime import datetime
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from psycopg import Connection

from ..auth import assert_permission, get_jwt_user_id, set_audit_user
from ..db import get_db, get_serializable_db
from ..schemas import ReservationAction, ReservationCreate, to_utc_naive

router = APIRouter()


def _resolve_actor(body_actor: int | None, x_user_id: int | None) -> int | None:
    return body_actor if body_actor is not None else x_user_id


@router.get("/activities")
def list_eligible_activities(
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    """Retourne toutes les activités éligibles à une réservation de salle depuis PostgreSQL."""
    return conn.execute(
        """
        SELECT
            a.id_activite,
            a.titre,
            a.etat,
            a.date_debut,
            a.date_fin,
            a.nb_participants_prevus,
            a.budget_prevu,
            c.id_club,
            c.nom AS club_nom,
            t.libelle AS type_activite
        FROM activite a
        JOIN club c ON c.id_club = a.id_club
        JOIN type_activite t ON t.id_type = a.id_type
        WHERE a.etat NOT IN ('ANNULEE', 'REFUSEE', 'CLOTUREE', 'ARCHIVEE')
        ORDER BY a.date_debut ASC, a.id_activite ASC
        """
    ).fetchall()


@router.get("")
def list_reservations(
    id_salle: int | None = Query(None, gt=0),
    id_activite: int | None = Query(None, gt=0),
    statut: str | None = Query(None),
    from_dt: datetime | None = Query(None, alias="from"),
    to_dt: datetime | None = Query(None, alias="to"),
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=200),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    conditions: list[str] = []
    params: list[Any] = []

    if id_salle is not None:
        conditions.append("r.id_salle = %s")
        params.append(id_salle)
    if id_activite is not None:
        conditions.append("r.id_activite = %s")
        params.append(id_activite)
    if statut:
        conditions.append("r.statut = %s")
        params.append(statut.upper())
    if from_dt is not None:
        conditions.append("r.fin > %s")
        params.append(to_utc_naive(from_dt))
    if to_dt is not None:
        conditions.append("r.debut < %s")
        params.append(to_utc_naive(to_dt))

    where_sql = f"WHERE {' AND '.join(conditions)}" if conditions else ""
    total_row = conn.execute(
        f"SELECT COUNT(*)::INT AS total FROM reservation r {where_sql}",
        params,
    ).fetchone()
    total = total_row["total"] if total_row else 0

    offset = (page - 1) * limit
    items = conn.execute(
        f"""
        SELECT
            r.id_reservation,
            r.id_salle,
            s.nom AS salle_nom,
            b.nom AS batiment_nom,
            s.capacite AS salle_capacite,
            s.etat AS salle_etat,
            r.id_activite,
            a.titre AS activite_titre,
            a.nb_participants_prevus,
            c.nom AS club_nom,
            r.debut,
            r.fin,
            r.statut,
            r.motif_refus,
            r.demande_par,
            u.login AS demande_par_login,
            r.traite_par,
            ut.login AS traite_par_login,
            r.traite_le,
            (s.capacite < a.nb_participants_prevus) AS capacite_insuffisante,
            (
                r.statut = 'EN_ATTENTE' AND EXISTS (
                    SELECT 1
                    FROM reservation r2
                    WHERE r2.id_salle = r.id_salle
                      AND r2.id_reservation <> r.id_reservation
                      AND r2.statut = 'ACCEPTEE'
                      AND tsrange(r2.debut, r2.fin) && tsrange(r.debut, r.fin)
                )
            ) AS en_conflit,
            (
                r.statut = 'EN_ATTENTE' AND EXISTS (
                    SELECT 1
                    FROM indisponibilite_salle i
                    WHERE i.id_salle = r.id_salle
                      AND tsrange(i.debut, i.fin) && tsrange(r.debut, r.fin)
                )
            ) AS has_indisponibilite
        FROM reservation r
        JOIN salle s ON s.id_salle = r.id_salle
        JOIN batiment b ON b.id_batiment = s.id_batiment
        JOIN activite a ON a.id_activite = r.id_activite
        JOIN club c ON c.id_club = a.id_club
        JOIN utilisateur u ON u.id_utilisateur = r.demande_par
        LEFT JOIN utilisateur ut ON ut.id_utilisateur = r.traite_par
        {where_sql}
        ORDER BY
            CASE r.statut WHEN 'EN_ATTENTE' THEN 1 WHEN 'ACCEPTEE' THEN 2 ELSE 3 END,
            r.debut ASC,
            r.id_reservation DESC
        LIMIT %s OFFSET %s
        """,
        [*params, limit, offset],
    ).fetchall()

    return {"items": items, "total": total, "page": page, "limit": limit}


@router.get("/{reservation_id}")
def get_reservation(
    reservation_id: int,
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    row = conn.execute(
        """
        SELECT
            r.*,
            s.nom AS salle_nom,
            b.nom AS batiment_nom,
            s.capacite AS salle_capacite,
            a.titre AS activite_titre,
            a.nb_participants_prevus,
            c.nom AS club_nom,
            (s.capacite < a.nb_participants_prevus) AS capacite_insuffisante,
            (
                r.statut = 'EN_ATTENTE' AND EXISTS (
                    SELECT 1
                    FROM reservation r2
                    WHERE r2.id_salle = r.id_salle
                      AND r2.id_reservation <> r.id_reservation
                      AND r2.statut = 'ACCEPTEE'
                      AND tsrange(r2.debut, r2.fin) && tsrange(r.debut, r.fin)
                )
            ) AS en_conflit
        FROM reservation r
        JOIN salle s ON s.id_salle = r.id_salle
        JOIN batiment b ON b.id_batiment = s.id_batiment
        JOIN activite a ON a.id_activite = r.id_activite
        JOIN club c ON c.id_club = a.id_club
        WHERE r.id_reservation = %s
        """,
        (reservation_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Réservation introuvable.")
    return row


@router.post("", status_code=status.HTTP_201_CREATED)
def create_reservation(
    payload: ReservationCreate,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    """Crée une demande de réservation EN_ATTENTE via sp_demander_reservation."""
    demande_par = _resolve_actor(payload.demande_par, x_user_id)
    demande_par = assert_permission(conn, demande_par, "RESERVATION_DEMANDER")

    out = conn.execute(
        "CALL sp_demander_reservation(%s, %s, %s, %s, %s, NULL)",
        (
            payload.id_activite,
            payload.id_salle,
            payload.debut,
            payload.fin,
            demande_par,
        ),
    ).fetchone()
    reservation_id = out["p_id_reservation"] if out else None
    if reservation_id is None:
        raise HTTPException(status_code=500, detail="Identifiant de réservation non retourné.")
    return get_reservation(reservation_id, conn)


@router.patch("/{reservation_id}/accept")
def accept_reservation(
    reservation_id: int,
    payload: ReservationAction | None = None,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_serializable_db),
) -> dict[str, Any]:
    """Accepte une réservation en isolation SERIALIZABLE (HTTP 409 en cas de conflit)."""
    traite_par = _resolve_actor(payload.traite_par if payload else None, x_user_id)
    traite_par = assert_permission(conn, traite_par, "RESERVATION_TRAITER")
    conn.execute(
        "CALL sp_traiter_reservation(%s, true, %s, NULL)",
        (reservation_id, traite_par),
    )
    return get_reservation(reservation_id, conn)


@router.patch("/{reservation_id}/reject")
def reject_reservation(
    reservation_id: int,
    payload: ReservationAction | None = None,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    """Refuse une réservation EN_ATTENTE via sp_traiter_reservation."""
    traite_par = _resolve_actor(payload.traite_par if payload else None, x_user_id)
    traite_par = assert_permission(conn, traite_par, "RESERVATION_TRAITER")
    motif = payload.motif if payload else None
    conn.execute(
        "CALL sp_traiter_reservation(%s, false, %s, %s)",
        (reservation_id, traite_par, motif),
    )
    return get_reservation(reservation_id, conn)


@router.patch("/{reservation_id}/cancel")
def cancel_reservation(
    reservation_id: int,
    payload: ReservationAction | None = None,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    """Annule une réservation EN_ATTENTE ou ACCEPTEE et libère la salle."""
    jwt_uid = get_jwt_user_id()
    acteur = jwt_uid if jwt_uid is not None else _resolve_actor(payload.traite_par if payload else None, x_user_id)
    # Le demandeur (RESERVATION_DEMANDER) ou l'administration (RESERVATION_TRAITER) peut annuler
    if acteur is None:
        acteur = assert_permission(conn, None, "RESERVATION_TRAITER")
    ok_row = conn.execute(
        """
        SELECT (
            fn_verifier_permission(%s, 'RESERVATION_TRAITER')
            OR fn_verifier_permission(%s, 'RESERVATION_DEMANDER')
        ) AS autorise
        """,
        (acteur, acteur),
    ).fetchone()
    if not ok_row or not ok_row["autorise"]:
        assert_permission(conn, acteur, "RESERVATION_TRAITER")
    set_audit_user(conn, acteur)
    # Vérifier que la réservation (et son activité sous RLS) est visible par cet acteur
    visible = conn.execute(
        """
        SELECT r.id_reservation
        FROM reservation r
        JOIN activite a ON a.id_activite = r.id_activite
        WHERE r.id_reservation = %s
        """,
        (reservation_id,),
    ).fetchone()
    if visible is None:
        raise HTTPException(status_code=404, detail="Réservation introuvable.")
    motif = payload.motif if payload else None
    conn.execute(
        "CALL sp_annuler_reservation(%s, %s, %s)",
        (reservation_id, acteur, motif),
    )
    return get_reservation(reservation_id, conn)
