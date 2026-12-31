"""Routeurs FastAPI P3 : mandats/bureaux (M3), historique, audit et archivage (M10)."""

from datetime import datetime
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, status
from psycopg import Connection

from core.database import get_db
from core.deps import CurrentUser, require_permission
from modules.P3_M3_M10_bureaux_audit.schemas import (
    ArchiveRunResult,
    MandateCreate,
    MandateMemberAssign,
    MandateOut,
    MandateUpdate,
)

club_mandates_router = APIRouter(prefix="/clubs", tags=["mandates"])
mandates_router = APIRouter(prefix="/mandates", tags=["mandates"])
history_router = APIRouter(prefix="/history", tags=["history"])
audit_router = APIRouter(prefix="/audit", tags=["audit"])
archive_router = APIRouter(prefix="/archive", tags=["archive"])


def _ensure_club_visible(conn: Connection, club_id: int) -> None:
    row = conn.execute("SELECT id_club FROM club WHERE id_club = %s", (club_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Club introuvable : {club_id}")


def _get_mandate_visible(conn: Connection, mandate_id: int) -> dict[str, Any]:
    row = conn.execute(
        """
        SELECT m.*
        FROM mandat m
        JOIN club c ON c.id_club = m.id_club
        WHERE m.id_mandat = %s
        """,
        (mandate_id,),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Mandat introuvable : {mandate_id}")
    return row


@club_mandates_router.get("/{club_id}/mandates", response_model=list[MandateOut])
def list_club_mandates(
    club_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _ensure_club_visible(conn, club_id)
    return conn.execute(
        """
        SELECT id_mandat, id_club, annee_univ, date_debut, date_fin, etat
        FROM mandat
        WHERE id_club = %s
        ORDER BY date_debut DESC, id_mandat DESC
        """,
        (club_id,),
    ).fetchall()


@club_mandates_router.post(
    "/{club_id}/mandates",
    response_model=dict[str, Any],
    status_code=status.HTTP_201_CREATED,
)
def open_club_mandate(
    club_id: int,
    payload: MandateCreate,
    _user: CurrentUser = Depends(require_permission("MANDAT_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_club_visible(conn, club_id)
    out = conn.execute(
        "CALL sp_ouvrir_mandat(%s, %s, %s, NULL)",
        (club_id, payload.date_debut, payload.date_fin),
    ).fetchone()
    mandate_id = out["p_id_mandat"]
    return conn.execute(
        "SELECT id_mandat, id_club, annee_univ, date_debut, date_fin, etat FROM mandat WHERE id_mandat = %s",
        (mandate_id,),
    ).fetchone()


@mandates_router.get("/{mandate_id}")
def get_mandate_detail(
    mandate_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    mandate = _get_mandate_visible(conn, mandate_id)
    membres = conn.execute(
        "SELECT * FROM v_historique_bureaux WHERE id_mandat = %s ORDER BY ordre",
        (mandate_id,),
    ).fetchall()
    postes = conn.execute("SELECT * FROM poste ORDER BY ordre, id_poste").fetchall()
    return {**mandate, "membres": membres, "postes": postes}


@mandates_router.patch("/{mandate_id}", response_model=MandateOut)
def update_mandate(
    mandate_id: int,
    payload: MandateUpdate,
    _user: CurrentUser = Depends(require_permission("MANDAT_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_mandate_visible(conn, mandate_id)
    row = conn.execute(
        """
        UPDATE mandat
        SET date_debut = %s,
            date_fin = %s,
            annee_univ = to_char(%s::date, 'YYYY') || '-' || (extract(year FROM %s::date)::integer + 1)::text
        WHERE id_mandat = %s AND etat = 'EN_COURS'
        RETURNING id_mandat, id_club, annee_univ, date_debut, date_fin, etat
        """,
        (payload.date_debut, payload.date_fin, payload.date_debut, payload.date_debut, mandate_id),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Mandat en cours introuvable")
    return row


@mandates_router.post("/{mandate_id}/close", response_model=MandateOut)
def close_mandate(
    mandate_id: int,
    _user: CurrentUser = Depends(require_permission("MANDAT_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_mandate_visible(conn, mandate_id)
    conn.execute("CALL sp_clore_mandat(%s)", (mandate_id,))
    return _get_mandate_visible(conn, mandate_id)


@mandates_router.delete("/{mandate_id}", response_model=MandateOut)
def cancel_mandate(
    mandate_id: int,
    _user: CurrentUser = Depends(require_permission("MANDAT_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_mandate_visible(conn, mandate_id)
    row = conn.execute(
        """
        UPDATE mandat
        SET etat = 'ANNULE'
        WHERE id_mandat = %s AND etat = 'EN_COURS'
        RETURNING id_mandat, id_club, annee_univ, date_debut, date_fin, etat
        """,
        (mandate_id,),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Mandat en cours introuvable")
    return row


@mandates_router.post("/{mandate_id}/members", status_code=status.HTTP_201_CREATED)
def assign_mandate_member(
    mandate_id: int,
    payload: MandateMemberAssign,
    _user: CurrentUser = Depends(require_permission("MANDAT_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    mandate = _get_mandate_visible(conn, mandate_id)
    if mandate["etat"] != "EN_COURS":
        raise HTTPException(status_code=404, detail="Mandat en cours introuvable")

    # Si l'étudiant occupe déjà un autre poste sur ce mandat, le déplacer proprement vers le nouveau poste
    conn.execute(
        """
        DELETE FROM bureau_membre
        WHERE id_mandat = %s
          AND id_etudiant = %s
          AND id_poste <> %s
        """,
        (mandate_id, payload.id_etudiant, payload.id_poste),
    )

    row = conn.execute(
        """
        INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
        SELECT id_mandat, %s, %s
        FROM mandat
        WHERE id_mandat = %s AND etat = 'EN_COURS'
        ON CONFLICT (id_mandat, id_poste)
        DO UPDATE SET id_etudiant = EXCLUDED.id_etudiant
        RETURNING *
        """,
        (payload.id_poste, payload.id_etudiant, mandate_id),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Mandat en cours introuvable")
    return row


@mandates_router.delete("/{mandate_id}/members/{poste_id}")
def remove_mandate_member(
    mandate_id: int,
    poste_id: int,
    _user: CurrentUser = Depends(require_permission("MANDAT_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_mandate_visible(conn, mandate_id)
    row = conn.execute(
        """
        DELETE FROM bureau_membre bm
        USING mandat m
        WHERE bm.id_mandat = m.id_mandat
          AND m.etat = 'EN_COURS'
          AND bm.id_mandat = %s
          AND bm.id_poste = %s
        RETURNING bm.*
        """,
        (mandate_id, poste_id),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Titulaire introuvable pour ce mandat")
    return row


@history_router.get("/bureaux")
def get_history_bureaux(
    club: int | None = Query(None, gt=0),
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    return conn.execute(
        """
        SELECT *
        FROM v_historique_bureaux
        WHERE (%s::integer IS NULL OR id_club = %s)
        ORDER BY date_debut DESC, ordre
        """,
        (club, club),
    ).fetchall()


@history_router.get("/activities")
def get_history_activities(
    club: int | None = Query(None, gt=0),
    annee: int | None = Query(None, ge=1900, le=2200),
    type: str | None = Query(None),
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    return conn.execute(
        """
        SELECT *
        FROM v_historique_activites
        WHERE (%s::integer IS NULL OR id_club = %s)
          AND (%s::integer IS NULL OR annee = %s)
          AND (%s::text IS NULL OR type = %s)
        ORDER BY date_debut DESC, id_activite DESC
        """,
        (club, club, annee, annee, type, type),
    ).fetchall()


@audit_router.get("")
def list_audit_logs(
    table: str | None = Query(None),
    user: int | None = Query(None, gt=0),
    du: datetime | None = Query(None),
    au: datetime | None = Query(None),
    page: int = Query(1, ge=1),
    limit: int = Query(50, ge=1, le=200),
    _auth: CurrentUser = Depends(require_permission("AUDIT_LIRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    conditions: list[str] = []
    params: list[Any] = []
    if table:
        conditions.append("j.table_nom = %s")
        params.append(table.strip().lower())
    if user is not None:
        conditions.append("j.id_utilisateur = %s")
        params.append(user)
    if du is not None:
        conditions.append("j.date_op >= %s")
        params.append(du.replace(tzinfo=None) if du.tzinfo else du)
    if au is not None:
        conditions.append("j.date_op <= %s")
        params.append(au.replace(tzinfo=None) if au.tzinfo else au)

    where_sql = ("WHERE " + " AND ".join(conditions)) if conditions else ""
    total_row = conn.execute(
        f"SELECT COUNT(*)::INT AS total FROM audit.journal_audit j {where_sql}",
        params,
    ).fetchone()
    offset = (page - 1) * limit
    items = conn.execute(
        f"""
        SELECT
            j.id_audit,
            j.table_nom,
            j.operation,
            j.cle_ligne,
            j.ancienne_valeur,
            j.nouvelle_valeur,
            j.id_utilisateur,
            u.login AS utilisateur_login,
            j.date_op,
            HOST(j.adresse_ip) AS adresse_ip
        FROM audit.journal_audit j
        LEFT JOIN utilisateur u ON u.id_utilisateur = j.id_utilisateur
        {where_sql}
        ORDER BY j.date_op DESC, j.id_audit DESC
        LIMIT %s OFFSET %s
        """,
        [*params, limit, offset],
    ).fetchall()
    return {
        "items": items,
        "total": total_row["total"] if total_row else 0,
        "page": page,
        "limit": limit,
    }


@archive_router.post("/run", response_model=ArchiveRunResult)
def run_archive(
    annee: int = Query(..., ge=2000, le=2100),
    _auth: CurrentUser = Depends(require_permission("ARCHIVE_EXECUTER")),
    conn: Connection = Depends(get_db),
) -> ArchiveRunResult:
    before = conn.execute(
        "SELECT COUNT(*)::INT AS n FROM audit.archive_activite"
    ).fetchone()["n"]
    conn.execute("CALL sp_archiver_activites(%s)", (annee,))
    after = conn.execute(
        "SELECT COUNT(*)::INT AS n FROM audit.archive_activite"
    ).fetchone()["n"]
    return ArchiveRunResult(
        annee=annee,
        archives_avant=before,
        archives_apres=after,
        nouvelles_archives=after - before,
    )
