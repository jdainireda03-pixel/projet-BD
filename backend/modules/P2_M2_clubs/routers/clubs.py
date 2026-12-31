"""Routeur /clubs : CRUD des clubs et gestion des adhésions."""

from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from psycopg import Connection
from psycopg import sql

from core.deps import CurrentUser, require_permission

from ..db import get_db
from ..schemas import (
    AdhesionOut,
    ClubCreate,
    ClubOut,
    ClubUpdate,
    MemberAdd,
    MemberLeave,
    MemberOut,
    Page,
)

router = APIRouter()

SORTABLE = {
    "id_club": "c.id_club",
    "nom": "c.nom",
    "sigle": "c.sigle",
    "domaine": "c.domaine",
    "etat": "c.etat",
    "date_creation": "c.date_creation",
}

CLUB_SELECT = """
SELECT c.*, COALESCE(v.effectif, 0) AS effectif
FROM club c
LEFT JOIN v_effectif_club v ON v.id_club = c.id_club
"""


def _get_club_or_404(db: Connection, club_id: int) -> dict[str, Any]:
    row = db.execute(CLUB_SELECT + " WHERE c.id_club = %s", (club_id,)).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"Club introuvable : {club_id}")
    return row


@router.get("", response_model=Page[ClubOut])
def list_clubs(
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
    domaine: str | None = None,
    etat: str | None = Query(None, pattern="^(ACTIF|SUSPENDU|DISSOUS)$"),
    q: str | None = None,
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    sort: str = "nom",
    order: str = Query("asc", pattern="^(asc|desc)$"),
) -> dict[str, Any]:
    sort_col = SORTABLE.get(sort)
    if sort_col is None:
        raise HTTPException(status_code=422, detail=f"Tri non supporté : {sort}")

    where: list[str] = []
    params: list[Any] = []
    if domaine:
        where.append("c.domaine = %s")
        params.append(domaine)
    if etat:
        where.append("c.etat = %s")
        params.append(etat)
    if q:
        where.append(
            "(c.nom ILIKE %s OR c.sigle ILIKE %s OR c.domaine ILIKE %s"
            " OR COALESCE(c.description, '') ILIKE %s)"
        )
        params.extend([f"%{q}%"] * 4)
    where_sql = (" WHERE " + " AND ".join(where)) if where else ""

    total_row = db.execute(
        f"SELECT COUNT(*) AS total FROM club c{where_sql}", params
    ).fetchone()
    rows = db.execute(
        CLUB_SELECT
        + where_sql
        + f" ORDER BY {sort_col} {order.upper()}, c.id_club ASC LIMIT %s OFFSET %s",
        params + [limit, (page - 1) * limit],
    ).fetchall()
    return {
        "items": rows,
        "total": total_row["total"] if total_row else 0,
        "page": page,
        "limit": limit,
    }


@router.post("", response_model=ClubOut, status_code=status.HTTP_201_CREATED)
def create_club(
    payload: ClubCreate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    if user.role_code == "PRESIDENT":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Un président ne peut pas créer un nouveau club.",
        )
    row = db.execute(
        """
        INSERT INTO club (nom, sigle, logo_path, domaine, description,
                          date_creation, etat, email_contact)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING *
        """,
        (
            payload.nom,
            payload.sigle,
            payload.logo_path,
            payload.domaine,
            payload.description,
            payload.date_creation,
            payload.etat,
            payload.email_contact,
        ),
    ).fetchone()
    return {**row, "effectif": 0}


@router.get("/{club_id}", response_model=ClubOut)
def get_club(
    club_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    return _get_club_or_404(db, club_id)


@router.patch("/{club_id}", response_model=ClubOut)
@router.put("/{club_id}", response_model=ClubOut, include_in_schema=False)
def update_club(
    club_id: int,
    payload: ClubUpdate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    current = _get_club_or_404(db, club_id)
    data = payload.model_dump(exclude_unset=True)
    if (
        user.role_code in ("PRESIDENT", "BUREAU")
        and "etat" in data
        and data["etat"] != current["etat"]
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Seule l'administration peut modifier le statut d'un club.",
        )
    if data:
        query = sql.SQL("UPDATE club SET {} WHERE id_club = %s").format(
            sql.SQL(", ").join(
                sql.SQL("{} = %s").format(sql.Identifier(col)) for col in data
            )
        )
        db.execute(query, [*data.values(), club_id])
    return _get_club_or_404(db, club_id)


@router.delete("/{club_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_club(
    club_id: int,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> Response:
    if user.role_code in ("PRESIDENT", "BUREAU"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Un président ou membre de bureau ne peut pas supprimer un club.",
        )
    deleted = db.execute(
        "DELETE FROM club WHERE id_club = %s RETURNING id_club", (club_id,)
    ).fetchone()
    if deleted is None:
        raise HTTPException(status_code=404, detail=f"Club introuvable : {club_id}")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------------------------------------------------------------------
# Membres du club
# ---------------------------------------------------------------------------
@router.get("/{club_id}/members", response_model=list[MemberOut])
def list_members(
    club_id: int,
    actifs: bool = True,
    user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _get_club_or_404(db, club_id)
    if actifs:
        rows = db.execute(
            """
            SELECT id_adhesion, id_etudiant, cne_massar, nom, prenom, filiere,
                   annee_etude, email, photo_path, fonction, date_debut
            FROM v_membres_actifs_club
            WHERE id_club = %s
            ORDER BY nom, prenom, id_etudiant
            """,
            (club_id,),
        ).fetchall()
    else:
        rows = db.execute(
            """
            SELECT a.id_adhesion, a.id_etudiant, e.cne_massar, e.nom, e.prenom,
                   e.filiere, e.annee_etude, e.email, e.photo_path, a.fonction,
                   a.date_debut, a.date_fin, e.actif
            FROM adhesion a
            JOIN etudiant e ON e.id_etudiant = a.id_etudiant
            WHERE a.id_club = %s
            ORDER BY (a.date_fin IS NULL) DESC, a.date_debut DESC, e.nom, e.prenom
            """,
            (club_id,),
        ).fetchall()

    if user.role_code == "ETUDIANT":
        for row in rows:
            if row["id_etudiant"] != user.id_etudiant:
                row["cne_massar"] = "—"
    return rows


@router.post(
    "/{club_id}/members",
    response_model=AdhesionOut,
    status_code=status.HTTP_201_CREATED,
)
def add_member(
    club_id: int,
    payload: MemberAdd,
    _user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_club_or_404(db, club_id)
    # Procédure P2 : vérifie club ACTIF, étudiant actif, doublons et insère.
    result = db.execute(
        "CALL sp_ajouter_membre(%s, %s, %s, %s, NULL)",
        (club_id, payload.id_etudiant, payload.fonction, payload.date_debut),
    ).fetchone()
    id_adhesion = result["p_id_adhesion"] if result else None
    if id_adhesion is None:
        raise HTTPException(status_code=500, detail="Adhésion non créée")
    return db.execute(
        "SELECT * FROM adhesion WHERE id_adhesion = %s", (id_adhesion,)
    ).fetchone()


@router.patch("/{club_id}/members/{member_id}/leave", response_model=AdhesionOut)
def leave_member(
    club_id: int,
    member_id: int,
    payload: MemberLeave | None = None,
    _user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_club_or_404(db, club_id)
    adhesion = db.execute(
        "SELECT id_adhesion FROM adhesion WHERE id_adhesion = %s AND id_club = %s",
        (member_id, club_id),
    ).fetchone()
    if adhesion is None:
        raise HTTPException(
            status_code=404,
            detail=f"Adhésion {member_id} introuvable pour le club {club_id}",
        )
    date_fin = payload.date_fin if payload else None
    db.execute("CALL sp_sortir_membre(%s, %s)", (member_id, date_fin))
    return db.execute(
        "SELECT * FROM adhesion WHERE id_adhesion = %s", (member_id,)
    ).fetchone()
