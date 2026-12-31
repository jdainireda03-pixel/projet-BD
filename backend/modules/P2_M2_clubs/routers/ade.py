"""Routeur /ade : CRUD des bureaux ADE et lecture de leurs membres."""

from datetime import date
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from psycopg import Connection
from psycopg import sql

from core.deps import CurrentUser, require_permission

from ..db import get_db
from ..schemas import (
    AdeCreate,
    AdeMemberCreate,
    AdeMemberOut,
    AdeMemberUpdate,
    AdeOut,
    AdeUpdate,
    Page,
)

router = APIRouter()

SORTABLE = {
    "id_ade": "a.id_ade",
    "nom": "a.nom",
    "annee_univ": "a.annee_univ",
    "date_debut": "a.date_debut",
    "date_fin": "a.date_fin",
}

ADE_SELECT = """
SELECT a.*, COALESCE(m.nb_membres, 0) AS nb_membres
FROM ade a
LEFT JOIN (
    SELECT id_ade, COUNT(*) AS nb_membres FROM ade_membre GROUP BY id_ade
) m ON m.id_ade = a.id_ade
"""


def _ensure_ade_manager(user: CurrentUser) -> None:
    if user.role_code in ("PRESIDENT", "BUREAU"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="La gestion du bureau ADE est réservée à l'administration.",
        )


def _get_ade_or_404(db: Connection, ade_id: int) -> dict[str, Any]:
    row = db.execute(ADE_SELECT + " WHERE a.id_ade = %s", (ade_id,)).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"ADE introuvable : {ade_id}")
    return row


@router.get("", response_model=Page[AdeOut])
def list_ade(
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
    annee_univ: str | None = None,
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    sort: str = "date_debut",
    order: str = Query("desc", pattern="^(asc|desc)$"),
) -> dict[str, Any]:
    sort_col = SORTABLE.get(sort)
    if sort_col is None:
        raise HTTPException(status_code=422, detail=f"Tri non supporté : {sort}")

    where_sql = ""
    params: list[Any] = []
    if annee_univ:
        where_sql = " WHERE a.annee_univ = %s"
        params.append(annee_univ)

    total_row = db.execute(
        f"SELECT COUNT(*) AS total FROM ade a{where_sql}", params
    ).fetchone()
    rows = db.execute(
        ADE_SELECT
        + where_sql
        + f" ORDER BY {sort_col} {order.upper()}, a.id_ade ASC LIMIT %s OFFSET %s",
        params + [limit, (page - 1) * limit],
    ).fetchall()
    return {
        "items": rows,
        "total": total_row["total"] if total_row else 0,
        "page": page,
        "limit": limit,
    }


@router.post("", response_model=AdeOut, status_code=status.HTTP_201_CREATED)
def create_ade(
    payload: AdeCreate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_ade_manager(user)
    row = db.execute(
        """
        INSERT INTO ade (nom, annee_univ, date_debut, date_fin)
        VALUES (%s, %s, %s, %s)
        RETURNING *
        """,
        (payload.nom, payload.annee_univ, payload.date_debut, payload.date_fin),
    ).fetchone()
    return {**row, "nb_membres": 0}


@router.get("/{ade_id}", response_model=AdeOut)
def get_ade(
    ade_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    return _get_ade_or_404(db, ade_id)


@router.patch("/{ade_id}", response_model=AdeOut)
@router.put("/{ade_id}", response_model=AdeOut, include_in_schema=False)
def update_ade(
    ade_id: int,
    payload: AdeUpdate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_ade_manager(user)
    _get_ade_or_404(db, ade_id)
    data = payload.model_dump(exclude_unset=True)
    if data:
        query = sql.SQL("UPDATE ade SET {} WHERE id_ade = %s").format(
            sql.SQL(", ").join(
                sql.SQL("{} = %s").format(sql.Identifier(col)) for col in data
            )
        )
        db.execute(query, [*data.values(), ade_id])
    return _get_ade_or_404(db, ade_id)


@router.delete("/{ade_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_ade(
    ade_id: int,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> Response:
    _ensure_ade_manager(user)
    deleted = db.execute(
        "DELETE FROM ade WHERE id_ade = %s RETURNING id_ade", (ade_id,)
    ).fetchone()
    if deleted is None:
        raise HTTPException(status_code=404, detail=f"ADE introuvable : {ade_id}")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("/{ade_id}/members", response_model=list[AdeMemberOut])
def list_ade_members(
    ade_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _get_ade_or_404(db, ade_id)
    return db.execute(
        """
        SELECT am.id_ade, am.id_etudiant, e.cne_massar, e.nom, e.prenom,
               e.filiere, e.annee_etude, e.email, e.photo_path,
               am.fonction, am.date_debut, am.date_fin
        FROM ade_membre am
        JOIN etudiant e ON e.id_etudiant = am.id_etudiant
        WHERE am.id_ade = %s
        ORDER BY am.date_debut, e.nom, e.prenom
        """,
        (ade_id,),
    ).fetchall()


@router.post(
    "/{ade_id}/members",
    response_model=AdeMemberOut,
    status_code=status.HTTP_201_CREATED,
)
def add_ade_member(
    ade_id: int,
    payload: AdeMemberCreate,
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_ade_manager(user)
    _get_ade_or_404(db, ade_id)
    db.execute(
        """
        INSERT INTO ade_membre (id_ade, id_etudiant, fonction, date_debut, date_fin)
        VALUES (%s, %s, %s, %s, %s)
        """,
        (ade_id, payload.id_etudiant, payload.fonction, payload.date_debut, payload.date_fin),
    )
    return db.execute(
        """
        SELECT am.id_ade, am.id_etudiant, e.cne_massar, e.nom, e.prenom,
               e.filiere, e.annee_etude, e.email, e.photo_path,
               am.fonction, am.date_debut, am.date_fin
        FROM ade_membre am
        JOIN etudiant e ON e.id_etudiant = am.id_etudiant
        WHERE am.id_ade = %s AND am.id_etudiant = %s AND am.date_debut = %s
        """,
        (ade_id, payload.id_etudiant, payload.date_debut),
    ).fetchone()


@router.patch("/{ade_id}/members/{student_id}", response_model=AdeMemberOut)
def update_ade_member(
    ade_id: int,
    student_id: int,
    payload: AdeMemberUpdate,
    date_debut: date | None = Query(None),
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_ade_manager(user)
    _get_ade_or_404(db, ade_id)
    data = payload.model_dump(exclude_unset=True)
    if data:
        where_extra = " AND date_debut = %s" if date_debut is not None else ""
        extra_params = [date_debut] if date_debut is not None else []
        query = sql.SQL(
            f"UPDATE ade_membre SET {{}} WHERE id_ade = %s AND id_etudiant = %s{where_extra}"
        ).format(
            sql.SQL(", ").join(
                sql.SQL("{} = %s").format(sql.Identifier(col)) for col in data
            )
        )
        cur = db.execute(query, [*data.values(), ade_id, student_id, *extra_params])
        if cur.rowcount == 0:
            raise HTTPException(status_code=404, detail="Membre ADE introuvable")

    row = db.execute(
        """
        SELECT am.id_ade, am.id_etudiant, e.cne_massar, e.nom, e.prenom,
               e.filiere, e.annee_etude, e.email, e.photo_path,
               am.fonction, am.date_debut, am.date_fin
        FROM ade_membre am
        JOIN etudiant e ON e.id_etudiant = am.id_etudiant
        WHERE am.id_ade = %s AND am.id_etudiant = %s
        ORDER BY am.date_debut DESC
        LIMIT 1
        """,
        (ade_id, student_id),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Membre ADE introuvable")
    return row


@router.delete("/{ade_id}/members/{student_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_ade_member(
    ade_id: int,
    student_id: int,
    date_debut: date | None = Query(None),
    user: CurrentUser = Depends(require_permission("CLUB_GERER")),
    db: Connection = Depends(get_db),
) -> Response:
    _ensure_ade_manager(user)
    _get_ade_or_404(db, ade_id)
    if date_debut is not None:
        cur = db.execute(
            "DELETE FROM ade_membre WHERE id_ade = %s AND id_etudiant = %s AND date_debut = %s",
            (ade_id, student_id, date_debut),
        )
    else:
        cur = db.execute(
            "DELETE FROM ade_membre WHERE id_ade = %s AND id_etudiant = %s",
            (ade_id, student_id),
        )
    if cur.rowcount == 0:
        raise HTTPException(status_code=404, detail="Membre ADE introuvable")
    return Response(status_code=status.HTTP_204_NO_CONTENT)
