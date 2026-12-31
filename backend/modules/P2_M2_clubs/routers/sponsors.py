"""Routeur /sponsors : CRUD des marraines/parrains et gestion des parrainages."""

from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from psycopg import Connection
from psycopg import sql

from core.deps import CurrentUser, require_permission

from ..db import get_db
from ..schemas import (
    Page,
    SponsorCreate,
    SponsorOut,
    SponsorUpdate,
    SponsorshipCreate,
    SponsorshipOut,
    SponsorshipUpdate,
)

router = APIRouter()

SORTABLE = {
    "id_parrain": "id_parrain",
    "nom": "nom",
    "prenom": "prenom",
    "email": "email",
}


def _ensure_sponsor_manager(user: CurrentUser) -> None:
    if user.role_code in ("PRESIDENT", "BUREAU"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="La gestion des parrains et parrainages est réservée à l'administration.",
        )


def _get_sponsor_or_404(db: Connection, sponsor_id: int) -> dict[str, Any]:
    row = db.execute(
        "SELECT * FROM parrain WHERE id_parrain = %s", (sponsor_id,)
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"Parrain introuvable : {sponsor_id}")
    return row


def _get_sponsorship_or_404(db: Connection, parrainage_id: int) -> dict[str, Any]:
    row = db.execute(
        """
        SELECT p.*, c.nom AS club_nom, a.nom AS ade_nom
        FROM parrainage p
        LEFT JOIN club c ON c.id_club = p.id_club
        LEFT JOIN ade a ON a.id_ade = p.id_ade
        WHERE p.id_parrainage = %s
        """,
        (parrainage_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"Parrainage introuvable : {parrainage_id}")
    return row


@router.get("/sponsorships", response_model=list[SponsorshipOut])
def list_sponsorships(
    id_parrain: int | None = Query(None, gt=0),
    id_club: int | None = Query(None, gt=0),
    id_ade: int | None = Query(None, gt=0),
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    where: list[str] = []
    params: list[Any] = []
    if id_parrain is not None:
        where.append("p.id_parrain = %s")
        params.append(id_parrain)
    if id_club is not None:
        where.append("p.id_club = %s")
        params.append(id_club)
    if id_ade is not None:
        where.append("p.id_ade = %s")
        params.append(id_ade)
    where_sql = (" WHERE " + " AND ".join(where)) if where else ""
    return db.execute(
        f"""
        SELECT p.*, c.nom AS club_nom, a.nom AS ade_nom
        FROM parrainage p
        LEFT JOIN club c ON c.id_club = p.id_club
        LEFT JOIN ade a ON a.id_ade = p.id_ade
        {where_sql}
        ORDER BY p.date_debut DESC, p.id_parrainage DESC
        """,
        params,
    ).fetchall()


@router.post("/sponsorships", response_model=SponsorshipOut, status_code=status.HTTP_201_CREATED)
def create_sponsorship(
    payload: SponsorshipCreate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_sponsor_manager(user)
    row = db.execute(
        """
        INSERT INTO parrainage (id_parrain, id_club, id_ade, date_debut, date_fin)
        VALUES (%s, %s, %s, %s, %s)
        RETURNING id_parrainage
        """,
        (
            payload.id_parrain,
            payload.id_club,
            payload.id_ade,
            payload.date_debut,
            payload.date_fin,
        ),
    ).fetchone()
    return _get_sponsorship_or_404(db, row["id_parrainage"])


@router.patch("/sponsorships/{parrainage_id}", response_model=SponsorshipOut)
def update_sponsorship(
    parrainage_id: int,
    payload: SponsorshipUpdate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_sponsor_manager(user)
    _get_sponsorship_or_404(db, parrainage_id)
    db.execute(
        "UPDATE parrainage SET date_fin = %s WHERE id_parrainage = %s",
        (payload.date_fin, parrainage_id),
    )
    return _get_sponsorship_or_404(db, parrainage_id)


@router.delete("/sponsorships/{parrainage_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_sponsorship(
    parrainage_id: int,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> Response:
    _ensure_sponsor_manager(user)
    deleted = db.execute(
        "DELETE FROM parrainage WHERE id_parrainage = %s RETURNING id_parrainage",
        (parrainage_id,),
    ).fetchone()
    if deleted is None:
        raise HTTPException(status_code=404, detail=f"Parrainage introuvable : {parrainage_id}")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("", response_model=Page[SponsorOut])
def list_sponsors(
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
    q: str | None = None,
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    sort: str = "nom",
    order: str = Query("asc", pattern="^(asc|desc)$"),
) -> dict[str, Any]:
    sort_col = SORTABLE.get(sort)
    if sort_col is None:
        raise HTTPException(status_code=422, detail=f"Tri non supporté : {sort}")

    where_sql = ""
    params: list[Any] = []
    if q:
        where_sql = (
            " WHERE nom ILIKE %s OR prenom ILIKE %s OR email ILIKE %s"
            " OR COALESCE(departement, '') ILIKE %s"
        )
        params.extend([f"%{q}%"] * 4)

    total_row = db.execute(
        f"SELECT COUNT(*) AS total FROM parrain{where_sql}", params
    ).fetchone()
    rows = db.execute(
        f"SELECT * FROM parrain{where_sql}"
        f" ORDER BY {sort_col} {order.upper()}, id_parrain ASC LIMIT %s OFFSET %s",
        params + [limit, (page - 1) * limit],
    ).fetchall()
    return {
        "items": rows,
        "total": total_row["total"] if total_row else 0,
        "page": page,
        "limit": limit,
    }


@router.post("", response_model=SponsorOut, status_code=status.HTTP_201_CREATED)
def create_sponsor(
    payload: SponsorCreate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_sponsor_manager(user)
    return db.execute(
        """
        INSERT INTO parrain (nom, prenom, civilite, fonction, departement,
                             email, telephone, photo_path)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING *
        """,
        (
            payload.nom,
            payload.prenom,
            payload.civilite,
            payload.fonction,
            payload.departement,
            payload.email,
            payload.telephone,
            payload.photo_path,
        ),
    ).fetchone()


@router.get("/{sponsor_id}/sponsorships", response_model=list[SponsorshipOut])
def get_sponsor_sponsorships(
    sponsor_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _get_sponsor_or_404(db, sponsor_id)
    return db.execute(
        """
        SELECT p.*, c.nom AS club_nom, a.nom AS ade_nom
        FROM parrainage p
        LEFT JOIN club c ON c.id_club = p.id_club
        LEFT JOIN ade a ON a.id_ade = p.id_ade
        WHERE p.id_parrain = %s
        ORDER BY p.date_debut DESC, p.id_parrainage DESC
        """,
        (sponsor_id,),
    ).fetchall()


@router.get("/{sponsor_id}", response_model=SponsorOut)
def get_sponsor(
    sponsor_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    return _get_sponsor_or_404(db, sponsor_id)


@router.patch("/{sponsor_id}", response_model=SponsorOut)
@router.put("/{sponsor_id}", response_model=SponsorOut, include_in_schema=False)
def update_sponsor(
    sponsor_id: int,
    payload: SponsorUpdate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_sponsor_manager(user)
    _get_sponsor_or_404(db, sponsor_id)
    data = payload.model_dump(exclude_unset=True)
    if data:
        query = sql.SQL("UPDATE parrain SET {} WHERE id_parrain = %s").format(
            sql.SQL(", ").join(
                sql.SQL("{} = %s").format(sql.Identifier(col)) for col in data
            )
        )
        db.execute(query, [*data.values(), sponsor_id])
    return _get_sponsor_or_404(db, sponsor_id)


@router.delete("/{sponsor_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_sponsor(
    sponsor_id: int,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> Response:
    _ensure_sponsor_manager(user)
    deleted = db.execute(
        "DELETE FROM parrain WHERE id_parrain = %s RETURNING id_parrain",
        (sponsor_id,),
    ).fetchone()
    if deleted is None:
        raise HTTPException(status_code=404, detail=f"Parrain introuvable : {sponsor_id}")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
