"""Endpoints /rooms — Bâtiments, salles, KPI, RG4 maintenance guard, CSV, planning et occupation."""

import csv
import io
from datetime import date, datetime, timezone
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from fastapi.responses import StreamingResponse
from psycopg import Connection
from psycopg.types.json import Jsonb

from ..auth import assert_permission
from ..db import get_db
from ..schemas import BatimentCreate, RoomCreate, RoomUpdate, UnavailabilityCreate, to_utc_naive

router = APIRouter()


def _parse_month(mois: str | None) -> date:
    if not mois:
        now = datetime.now(timezone.utc)
        return date(now.year, now.month, 1)
    try:
        return datetime.strptime(mois.strip(), "%Y-%m").date().replace(day=1)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Le paramètre 'mois' doit être au format YYYY-MM.",
        ) from exc


@router.get("/summary")
def get_summary(
    mois: str | None = Query(None, description="Mois au format YYYY-MM"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    mois_date = _parse_month(mois)
    row = conn.execute(
        """
        SELECT
            (SELECT COUNT(*)::INT FROM salle) AS salles_total,
            (SELECT COUNT(*)::INT FROM salle WHERE etat = 'DISPONIBLE') AS salles_disponibles,
            (SELECT COUNT(*)::INT FROM salle WHERE etat = 'MAINTENANCE') AS salles_maintenance,
            (SELECT COUNT(*)::INT FROM reservation WHERE statut = 'EN_ATTENTE') AS reservations_en_attente,
            (
                SELECT COUNT(*)::INT
                FROM reservation r
                WHERE r.statut = 'EN_ATTENTE'
                  AND EXISTS (
                      SELECT 1
                      FROM reservation r2
                      WHERE r2.id_salle = r.id_salle
                        AND r2.id_reservation <> r.id_reservation
                        AND r2.statut = 'ACCEPTEE'
                        AND tsrange(r2.debut, r2.fin) && tsrange(r.debut, r.fin)
                  )
            ) AS conflits_potentiels,
            (SELECT COUNT(*)::INT FROM v_file_validation) AS activites_file_rve,
            COALESCE(
                (SELECT ROUND(AVG(taux_occupation_pct), 1) FROM fn_taux_occupation_mois(%s)),
                0
            ) AS occupation_moyenne_pct
        """,
        (mois_date,),
    ).fetchone()
    return {**(row or {}), "mois": mois_date.strftime("%Y-%m")}


@router.get("/buildings")
def list_buildings(conn: Connection = Depends(get_db)) -> list[dict[str, Any]]:
    return conn.execute(
        """
        SELECT b.id_batiment, b.nom, b.code, COUNT(s.id_salle)::INT AS nb_salles
        FROM batiment b
        LEFT JOIN salle s ON s.id_batiment = b.id_batiment
        GROUP BY b.id_batiment, b.nom, b.code
        ORDER BY b.nom ASC
        """
    ).fetchall()


@router.post("/buildings", status_code=status.HTTP_201_CREATED)
def create_building(
    payload: BatimentCreate,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    row = conn.execute(
        """
        INSERT INTO batiment (nom, code)
        VALUES (%s, %s)
        RETURNING id_batiment, nom, code
        """,
        (payload.nom, payload.code or None),
    ).fetchone()
    return row  # type: ignore[return-value]


@router.delete("/buildings/{building_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_building(
    building_id: int,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> None:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    cur = conn.execute("DELETE FROM batiment WHERE id_batiment = %s", (building_id,))
    if cur.rowcount == 0:
        raise HTTPException(status_code=404, detail="Bâtiment introuvable.")


@router.get("/available")
def list_available_rooms(
    from_dt: datetime = Query(..., alias="from"),
    to_dt: datetime = Query(..., alias="to"),
    capacity: int = Query(1, ge=1),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    start_utc = to_utc_naive(from_dt)
    end_utc = to_utc_naive(to_dt)
    if end_utc <= start_utc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Le paramètre 'to' doit être postérieur à 'from'.",
        )
    return conn.execute(
        "SELECT * FROM fn_salles_libres(%s, %s, %s)",
        (start_utc, end_utc, capacity),
    ).fetchall()


@router.get("/planning")
def get_planning(
    from_dt: datetime | None = Query(None, alias="from"),
    to_dt: datetime | None = Query(None, alias="to"),
    id_salle: int | None = Query(None, gt=0),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    conditions: list[str] = []
    params: list[Any] = []
    if from_dt is not None:
        conditions.append("fin > %s")
        params.append(to_utc_naive(from_dt))
    if to_dt is not None:
        conditions.append("debut < %s")
        params.append(to_utc_naive(to_dt))
    if id_salle is not None:
        conditions.append("id_salle = %s")
        params.append(id_salle)

    where_sql = f"WHERE {' AND '.join(conditions)}" if conditions else ""
    return conn.execute(
        f"""
        SELECT *
        FROM v_planning_salle
        {where_sql}
        ORDER BY debut ASC, salle_nom ASC
        """,
        params,
    ).fetchall()


@router.get("/planning/export.csv")
def export_planning_csv(
    from_dt: datetime | None = Query(None, alias="from"),
    to_dt: datetime | None = Query(None, alias="to"),
    id_salle: int | None = Query(None, gt=0),
    conn: Connection = Depends(get_db),
) -> StreamingResponse:
    rows = get_planning(from_dt=from_dt, to_dt=to_dt, id_salle=id_salle, conn=conn)
    buf = io.StringIO()
    writer = csv.writer(buf, delimiter=";")
    writer.writerow(["type_evenement", "salle", "batiment", "capacite", "activite_ou_motif", "club", "debut_utc", "fin_utc", "statut"])
    for r in rows:
        writer.writerow([
            r.get("type_evenement"),
            r.get("salle_nom"),
            r.get("batiment_nom"),
            r.get("capacite"),
            r.get("activite_titre") or r.get("motif"),
            r.get("club_nom") or "",
            r.get("debut"),
            r.get("fin"),
            r.get("statut"),
        ])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": 'attachment; filename="planning_salles.csv"'},
    )


@router.get("/occupancy")
def get_occupancy(
    mois: str | None = Query(None, description="Filtre YYYY-MM (retourne toutes les salles)"),
    id_salle: int | None = Query(None, gt=0),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    if mois:
        mois_date = _parse_month(mois)
        if id_salle is not None:
            return conn.execute(
                "SELECT * FROM fn_taux_occupation_mois(%s) WHERE id_salle = %s",
                (mois_date, id_salle),
            ).fetchall()
        return conn.execute("SELECT * FROM fn_taux_occupation_mois(%s)", (mois_date,)).fetchall()

    where_sql = "WHERE id_salle = %s" if id_salle is not None else ""
    params = [id_salle] if id_salle is not None else []
    return conn.execute(
        f"SELECT * FROM v_taux_occupation_salle {where_sql}",
        params,
    ).fetchall()


@router.get("/occupancy/export.csv")
def export_occupancy_csv(
    mois: str | None = Query(None, description="Mois YYYY-MM"),
    conn: Connection = Depends(get_db),
) -> StreamingResponse:
    mois_date = _parse_month(mois)
    rows = conn.execute("SELECT * FROM fn_taux_occupation_mois(%s)", (mois_date,)).fetchall()
    buf = io.StringIO()
    writer = csv.writer(buf, delimiter=";")
    writer.writerow(["mois", "salle", "batiment", "capacite", "etat", "nb_reservations", "heures_reservees", "heures_ouvrables", "taux_occupation_pct"])
    for r in rows:
        writer.writerow([
            mois_date.strftime("%Y-%m"),
            r.get("salle_nom"),
            r.get("batiment_nom"),
            r.get("capacite"),
            r.get("etat"),
            r.get("nb_reservations"),
            r.get("heures_reservees"),
            r.get("heures_ouvrables"),
            r.get("taux_occupation_pct"),
        ])
    buf.seek(0)
    filename = f"occupation_salles_{mois_date.strftime('%Y-%m')}.csv"
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@router.delete("/unavailabilities/{unavail_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_unavailability(
    unavail_id: int,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> None:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    cur = conn.execute(
        "DELETE FROM indisponibilite_salle WHERE id_indisponibilite = %s",
        (unavail_id,),
    )
    if cur.rowcount == 0:
        raise HTTPException(status_code=404, detail="Indisponibilité introuvable.")


@router.get("")
def list_rooms(
    id_batiment: int | None = Query(None, gt=0),
    etat: str | None = Query(None),
    capacite_min: int | None = Query(None, ge=1),
    q: str | None = Query(None),
    mois: str | None = Query(None, description="Mois YYYY-MM pour le taux d'occupation"),
    page: int = Query(1, ge=1),
    limit: int = Query(24, ge=1, le=200),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    mois_date = _parse_month(mois)
    conditions: list[str] = []
    params: list[Any] = []

    if id_batiment is not None:
        conditions.append("s.id_batiment = %s")
        params.append(id_batiment)
    if etat:
        conditions.append("s.etat = %s")
        params.append(etat.upper())
    if capacite_min is not None:
        conditions.append("s.capacite >= %s")
        params.append(capacite_min)
    if q:
        conditions.append("(s.nom ILIKE %s OR b.nom ILIKE %s)")
        like_q = f"%{q.strip()}%"
        params.extend([like_q, like_q])

    where_sql = f"WHERE {' AND '.join(conditions)}" if conditions else ""
    total_row = conn.execute(
        f"""
        SELECT COUNT(*)::INT AS total
        FROM salle s
        JOIN batiment b ON b.id_batiment = s.id_batiment
        {where_sql}
        """,
        params,
    ).fetchone()
    total = total_row["total"] if total_row else 0

    offset = (page - 1) * limit
    items = conn.execute(
        f"""
        SELECT
            s.id_salle,
            s.nom,
            s.id_batiment,
            b.nom AS batiment_nom,
            b.code AS batiment_code,
            s.capacite,
            s.equipements,
            s.etat,
            COALESCE(occ.heures_reservees, 0.00) AS heures_reservees,
            COALESCE(occ.taux_occupation_pct, 0.00) AS taux_occupation_pct,
            (
                SELECT COUNT(*)::INT
                FROM reservation r
                WHERE r.id_salle = s.id_salle AND r.statut = 'ACCEPTEE'
            ) AS nb_reservations_acceptees,
            (
                SELECT COUNT(*)::INT
                FROM indisponibilite_salle i
                WHERE i.id_salle = s.id_salle
            ) AS nb_indisponibilites
        FROM salle s
        JOIN batiment b ON b.id_batiment = s.id_batiment
        LEFT JOIN fn_taux_occupation_mois(%s) occ ON occ.id_salle = s.id_salle
        {where_sql}
        ORDER BY b.nom ASC, s.nom ASC
        LIMIT %s OFFSET %s
        """,
        [mois_date, *params, limit, offset],
    ).fetchall()

    return {
        "items": items,
        "total": total,
        "page": page,
        "limit": limit,
        "mois": mois_date.strftime("%Y-%m"),
    }


@router.get("/{room_id}")
def get_room(room_id: int, conn: Connection = Depends(get_db)) -> dict[str, Any]:
    row = conn.execute(
        """
        SELECT s.*, b.nom AS batiment_nom, b.code AS batiment_code
        FROM salle s
        JOIN batiment b ON b.id_batiment = s.id_batiment
        WHERE s.id_salle = %s
        """,
        (room_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Salle introuvable.")
    return row


@router.post("", status_code=status.HTTP_201_CREATED)
def create_room(
    payload: RoomCreate,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    row = conn.execute(
        """
        INSERT INTO salle (nom, id_batiment, capacite, equipements, etat)
        VALUES (%s, %s, %s, %s, %s)
        RETURNING id_salle, nom, id_batiment, capacite, equipements, etat
        """,
        (
            payload.nom,
            payload.id_batiment,
            payload.capacite,
            Jsonb(payload.equipements),
            payload.etat,
        ),
    ).fetchone()
    return row  # type: ignore[return-value]


@router.patch("/{room_id}")
@router.put("/{room_id}")
def update_room(
    room_id: int,
    payload: RoomUpdate,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    data = payload.model_dump(exclude_unset=True)
    if not data:
        raise HTTPException(status_code=422, detail="Aucun champ à mettre à jour.")

    # Les invariants RG4 (MAINTENANCE / réduction de capacité) sont garantis par
    # le déclencheur PostgreSQL trg_salle_update_guard (lève 23P01 -> HTTP 409).
    assignments: list[str] = []
    params: list[Any] = []
    for key, value in data.items():
        assignments.append(f"{key} = %s")
        params.append(Jsonb(value) if key == "equipements" else value)

    params.append(room_id)
    row = conn.execute(
        f"""
        UPDATE salle
        SET {', '.join(assignments)}
        WHERE id_salle = %s
        RETURNING id_salle, nom, id_batiment, capacite, equipements, etat
        """,
        params,
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="Salle introuvable.")
    return row


@router.delete("/{room_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_room(
    room_id: int,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> None:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    cur = conn.execute("DELETE FROM salle WHERE id_salle = %s", (room_id,))
    if cur.rowcount == 0:
        raise HTTPException(status_code=404, detail="Salle introuvable.")


@router.get("/{room_id}/unavailabilities")
def list_room_unavailabilities(
    room_id: int,
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    return conn.execute(
        """
        SELECT id_indisponibilite, id_salle, debut, fin, motif
        FROM indisponibilite_salle
        WHERE id_salle = %s
        ORDER BY debut ASC
        """,
        (room_id,),
    ).fetchall()


@router.post("/{room_id}/unavailabilities", status_code=status.HTTP_201_CREATED)
def create_room_unavailability(
    room_id: int,
    payload: UnavailabilityCreate,
    x_user_id: int | None = Header(default=None, alias="X-User-Id"),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    assert_permission(conn, x_user_id, "SALLE_GERER")
    # Le déclencheur PostgreSQL trg_indisponibilite_no_overlap rejette tout chevauchement (23P01 -> HTTP 409)
    row = conn.execute(
        """
        INSERT INTO indisponibilite_salle (id_salle, debut, fin, motif)
        VALUES (%s, %s, %s, %s)
        RETURNING id_indisponibilite, id_salle, debut, fin, motif
        """,
        (room_id, payload.debut, payload.fin, payload.motif),
    ).fetchone()
    return row  # type: ignore[return-value]
