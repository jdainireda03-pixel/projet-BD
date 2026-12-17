"""Routeur /sponsors : CRUD des marraines et parrains."""

from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from psycopg import Connection
from psycopg import sql

from ..db import get_db
from ..schemas import Page, SponsorCreate, SponsorOut, SponsorUpdate

router = APIRouter()

SORTABLE = {
    "id_parrain": "id_parrain",
    "nom": "nom",
    "prenom": "prenom",
    "email": "email",
}


def _get_sponsor_or_404(db: Connection, sponsor_id: int) -> dict[str, Any]:
    row = db.execute(
        "SELECT * FROM parrain WHERE id_parrain = %s", (sponsor_id,)
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"Parrain introuvable : {sponsor_id}")
    return row


@router.get("", response_model=Page[SponsorOut])
def list_sponsors(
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
    payload: SponsorCreate, db: Connection = Depends(get_db)
) -> dict[str, Any]:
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


@router.get("/{sponsor_id}", response_model=SponsorOut)
def get_sponsor(sponsor_id: int, db: Connection = Depends(get_db)) -> dict[str, Any]:
    return _get_sponsor_or_404(db, sponsor_id)


@router.patch("/{sponsor_id}", response_model=SponsorOut)
@router.put("/{sponsor_id}", response_model=SponsorOut, include_in_schema=False)
def update_sponsor(
    sponsor_id: int, payload: SponsorUpdate, db: Connection = Depends(get_db)
) -> dict[str, Any]:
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
def delete_sponsor(sponsor_id: int, db: Connection = Depends(get_db)) -> Response:
    deleted = db.execute(
        "DELETE FROM parrain WHERE id_parrain = %s RETURNING id_parrain",
        (sponsor_id,),
    ).fetchone()
    if deleted is None:
        raise HTTPException(status_code=404, detail=f"Parrain introuvable : {sponsor_id}")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
