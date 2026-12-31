"""Routeurs FastAPI P4 : /activities (M4/M7) et /calendar (format FullCalendar)."""

from datetime import datetime
from pathlib import Path
from typing import Any
from uuid import uuid4

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    Query,
    Response,
    UploadFile,
    status,
)
from psycopg import Connection
from psycopg import sql

from core.config import get_settings
from core.database import get_db
from core.deps import CurrentUser, require_any_permission, require_permission
from modules.P4_M4_M7_activites.schemas import (
    ActivityCreate,
    ActivityUpdate,
    AttendanceBulk,
    ReportUpsert,
    SpeakerCreate,
)

activities_router = APIRouter(prefix="/activities", tags=["activities"])
calendar_router = APIRouter(prefix="/calendar", tags=["calendar"])

MAX_ACTIVITY_FILE_BYTES = 10 * 1024 * 1024
ALLOWED_FILE_TYPES = {"PHOTO", "FICHE", "AUTRE"}

EVENT_COLORS = {
    "SOUMISE": "#f59e0b",
    "EN_EXAMEN": "#3b82f6",
    "VALIDEE": "#10b981",
    "REALISEE": "#6366f1",
    "CLOTUREE": "#475569",
    "ANNULEE": "#ef4444",
}


def _to_naive_utc(dt: datetime | None) -> datetime | None:
    if dt is None:
        return None
    if dt.tzinfo is not None:
        return dt.astimezone().replace(tzinfo=None)
    return dt


def _get_activity_or_404(conn: Connection, activity_id: int) -> dict[str, Any]:
    row = conn.execute(
        """
        SELECT a.*, c.nom AS club_nom, c.sigle AS club_sigle,
               t.libelle AS type_activite, u.login AS cree_par_login
        FROM activite a
        JOIN club c ON c.id_club = a.id_club
        JOIN type_activite t ON t.id_type = a.id_type
        JOIN utilisateur u ON u.id_utilisateur = a.cree_par
        WHERE a.id_activite = %s
        """,
        (activity_id,),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Activité introuvable : {activity_id}")
    return row


@activities_router.get("/types")
def list_activity_types(
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    return conn.execute("SELECT id_type, libelle FROM type_activite ORDER BY id_type ASC").fetchall()


@activities_router.get("")
def list_activities(
    club: int | None = Query(None, gt=0),
    etat: str | None = Query(None),
    type: int | None = Query(None, gt=0),
    du: datetime | None = Query(None),
    au: datetime | None = Query(None),
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=200),
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    conditions: list[str] = []
    params: list[Any] = []
    if club is not None:
        conditions.append("a.id_club = %s")
        params.append(club)
    if etat:
        conditions.append("a.etat = %s")
        params.append(etat.strip().upper())
    if type is not None:
        conditions.append("a.id_type = %s")
        params.append(type)
    if du is not None:
        conditions.append("a.date_fin >= %s")
        params.append(_to_naive_utc(du))
    if au is not None:
        conditions.append("a.date_debut <= %s")
        params.append(_to_naive_utc(au))

    where_sql = ("WHERE " + " AND ".join(conditions)) if conditions else ""
    total = conn.execute(
        f"SELECT COUNT(*)::INT AS total FROM activite a {where_sql}",
        params,
    ).fetchone()["total"]

    offset = (page - 1) * limit
    items = conn.execute(
        f"""
        SELECT a.*, c.nom AS club_nom, c.sigle AS club_sigle,
               t.libelle AS type_activite
        FROM activite a
        JOIN club c ON c.id_club = a.id_club
        JOIN type_activite t ON t.id_type = a.id_type
        {where_sql}
        ORDER BY a.date_debut DESC, a.id_activite DESC
        LIMIT %s OFFSET %s
        """,
        [*params, limit, offset],
    ).fetchall()
    return {"items": items, "total": total, "page": page, "limit": limit}


@activities_router.post("", status_code=status.HTTP_201_CREATED)
def create_activity(
    payload: ActivityCreate,
    user: CurrentUser = Depends(require_permission("ACTIVITE_CREER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    row = conn.execute(
        """
        INSERT INTO activite (
            id_club, id_type, titre, description, objectifs,
            date_debut, date_fin, nb_participants_prevus, budget_prevu, cree_par
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING id_activite
        """,
        (
            payload.id_club,
            payload.id_type,
            payload.titre.strip(),
            payload.description,
            payload.objectifs,
            _to_naive_utc(payload.date_debut),
            _to_naive_utc(payload.date_fin),
            payload.nb_participants_prevus,
            payload.budget_prevu,
            user.id_utilisateur,
        ),
    ).fetchone()
    return _get_activity_or_404(conn, row["id_activite"])


@activities_router.get("/{activity_id}")
def get_activity(
    activity_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    act = _get_activity_or_404(conn, activity_id)
    speakers = conn.execute(
        """
        SELECT i.*
        FROM intervenant i
        JOIN activite_intervenant ai ON ai.id_intervenant = i.id_intervenant
        WHERE ai.id_activite = %s
        ORDER BY i.id_intervenant
        """,
        (activity_id,),
    ).fetchall()
    reservations = conn.execute(
        """
        SELECT r.*, s.nom AS salle_nom, b.nom AS batiment_nom
        FROM reservation r
        JOIN salle s ON s.id_salle = r.id_salle
        JOIN batiment b ON b.id_batiment = s.id_batiment
        WHERE r.id_activite = %s
        ORDER BY r.id_reservation DESC
        """,
        (activity_id,),
    ).fetchall()
    validations = conn.execute(
        """
        SELECT v.*, u.login AS validateur_login
        FROM validation v
        JOIN utilisateur u ON u.id_utilisateur = v.id_validateur
        WHERE v.id_activite = %s
        ORDER BY v.date_decision DESC
        """,
        (activity_id,),
    ).fetchall()
    bilan = conn.execute(
        "SELECT * FROM bilan WHERE id_activite = %s",
        (activity_id,),
    ).fetchone()
    return {
        **act,
        "intervenants": speakers,
        "reservations": reservations,
        "validations": validations,
        "bilan": bilan,
    }


@activities_router.patch("/{activity_id}")
def update_activity(
    activity_id: int,
    payload: ActivityUpdate,
    _user: CurrentUser = Depends(require_permission("ACTIVITE_CREER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    data = payload.model_dump(exclude_unset=True)
    if "date_debut" in data:
        data["date_debut"] = _to_naive_utc(data["date_debut"])
    if "date_fin" in data:
        data["date_fin"] = _to_naive_utc(data["date_fin"])
    if data:
        query = sql.SQL("UPDATE activite SET {} WHERE id_activite = %s").format(
            sql.SQL(", ").join(
                sql.SQL("{} = %s").format(sql.Identifier(col)) for col in data
            )
        )
        conn.execute(query, [*data.values(), activity_id])
    return _get_activity_or_404(conn, activity_id)


@activities_router.delete("/{activity_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_activity(
    activity_id: int,
    _user: CurrentUser = Depends(require_permission("ACTIVITE_CREER")),
    conn: Connection = Depends(get_db),
) -> Response:
    act = _get_activity_or_404(conn, activity_id)
    if act["etat"] not in ("BROUILLON", "REFUSEE"):
        raise HTTPException(
            status_code=422,
            detail="Seul un brouillon ou une activité refusée peut être supprimé ; utilisez /cancel sinon.",
        )
    conn.execute("DELETE FROM activite WHERE id_activite = %s", (activity_id,))
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@activities_router.post("/{activity_id}/submit")
def submit_activity(
    activity_id: int,
    user: CurrentUser = Depends(require_permission("ACTIVITE_SOUMETTRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    conn.execute("CALL sp_soumettre_activite(%s, %s)", (activity_id, user.id_utilisateur))
    return _get_activity_or_404(conn, activity_id)


@activities_router.post("/{activity_id}/cancel")
def cancel_activity(
    activity_id: int,
    user: CurrentUser = Depends(
        require_any_permission("ACTIVITE_CREER", "ACTIVITE_SOUMETTRE", "ACTIVITE_VALIDER")
    ),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    conn.execute("CALL sp_annuler_activite(%s, %s)", (activity_id, user.id_utilisateur))
    return _get_activity_or_404(conn, activity_id)


@activities_router.post("/{activity_id}/realize")
def realize_activity(
    activity_id: int,
    user: CurrentUser = Depends(
        require_any_permission("ACTIVITE_BILAN", "ACTIVITE_VALIDER", "ACTIVITE_CREER")
    ),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    conn.execute("CALL sp_marquer_realisee(%s, %s)", (activity_id, user.id_utilisateur))
    return _get_activity_or_404(conn, activity_id)


@activities_router.post("/{activity_id}/close")
def close_activity(
    activity_id: int,
    user: CurrentUser = Depends(require_permission("ACTIVITE_VALIDER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    conn.execute("CALL sp_cloturer_activite(%s, %s)", (activity_id, user.id_utilisateur))
    return _get_activity_or_404(conn, activity_id)


# ---------------------------------------------------------------------------
# Intervenants
# ---------------------------------------------------------------------------
@activities_router.get("/{activity_id}/speakers")
def list_speakers(
    activity_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _get_activity_or_404(conn, activity_id)
    return conn.execute(
        """
        SELECT i.*
        FROM intervenant i
        JOIN activite_intervenant ai ON ai.id_intervenant = i.id_intervenant
        WHERE ai.id_activite = %s
        ORDER BY i.id_intervenant
        """,
        (activity_id,),
    ).fetchall()


@activities_router.post("/{activity_id}/speakers", status_code=status.HTTP_201_CREATED)
def add_speaker(
    activity_id: int,
    payload: SpeakerCreate,
    _user: CurrentUser = Depends(require_permission("ACTIVITE_CREER")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    sp = conn.execute(
        """
        INSERT INTO intervenant (nom, qualite, organisme, contact)
        VALUES (%s, %s, %s, %s)
        RETURNING *
        """,
        (payload.nom.strip(), payload.qualite, payload.organisme, payload.contact),
    ).fetchone()
    conn.execute(
        "INSERT INTO activite_intervenant (id_activite, id_intervenant) VALUES (%s, %s) ON CONFLICT DO NOTHING",
        (activity_id, sp["id_intervenant"]),
    )
    return sp


@activities_router.delete("/{activity_id}/speakers/{speaker_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_speaker(
    activity_id: int,
    speaker_id: int,
    _user: CurrentUser = Depends(require_permission("ACTIVITE_CREER")),
    conn: Connection = Depends(get_db),
) -> Response:
    _get_activity_or_404(conn, activity_id)
    conn.execute(
        "DELETE FROM activite_intervenant WHERE id_activite = %s AND id_intervenant = %s",
        (activity_id, speaker_id),
    )
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------------------------------------------------------------------
# Bilans, Présences & Fichiers (M7)
# ---------------------------------------------------------------------------
@activities_router.get("/{activity_id}/report")
def get_report(
    activity_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    row = conn.execute("SELECT * FROM bilan WHERE id_activite = %s", (activity_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Aucun bilan saisi pour cette activité")
    return row


@activities_router.put("/{activity_id}/report")
def upsert_report(
    activity_id: int,
    payload: ReportUpsert,
    user: CurrentUser = Depends(require_permission("ACTIVITE_BILAN")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    return conn.execute(
        """
        INSERT INTO bilan (
            id_activite, nb_participants_reels, budget_reel,
            synthese, points_forts, difficultes, prix_obtenus,
            note_satisfaction, saisi_par
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
        ON CONFLICT (id_activite) DO UPDATE SET
            nb_participants_reels = EXCLUDED.nb_participants_reels,
            budget_reel = EXCLUDED.budget_reel,
            synthese = EXCLUDED.synthese,
            points_forts = EXCLUDED.points_forts,
            difficultes = EXCLUDED.difficultes,
            prix_obtenus = EXCLUDED.prix_obtenus,
            note_satisfaction = EXCLUDED.note_satisfaction,
            saisi_par = EXCLUDED.saisi_par,
            saisi_le = (now() AT TIME ZONE 'UTC')
        RETURNING *
        """,
        (
            activity_id,
            payload.nb_participants_reels,
            payload.budget_reel,
            payload.synthese,
            payload.points_forts,
            payload.difficultes,
            payload.prix_obtenus,
            payload.note_satisfaction,
            user.id_utilisateur,
        ),
    ).fetchone()


@activities_router.get("/{activity_id}/attendance")
def list_attendance(
    activity_id: int,
    user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _get_activity_or_404(conn, activity_id)
    if user.role_code == "ETUDIANT":
        if user.id_etudiant is None:
            return []
        return conn.execute(
            """
            SELECT p.id_activite, p.id_etudiant, p.present,
                   e.cne_massar, e.nom, e.prenom, e.filiere, e.annee_etude
            FROM presence p
            JOIN etudiant e ON e.id_etudiant = p.id_etudiant
            WHERE p.id_activite = %s AND p.id_etudiant = %s
            """,
            (activity_id, user.id_etudiant),
        ).fetchall()
    return conn.execute(
        """
        SELECT p.id_activite, p.id_etudiant, p.present,
               e.cne_massar, e.nom, e.prenom, e.filiere, e.annee_etude
        FROM presence p
        JOIN etudiant e ON e.id_etudiant = p.id_etudiant
        WHERE p.id_activite = %s
        ORDER BY e.nom, e.prenom
        """,
        (activity_id,),
    ).fetchall()


@activities_router.post("/{activity_id}/attendance", status_code=status.HTTP_201_CREATED)
def record_attendance(
    activity_id: int,
    payload: AttendanceBulk,
    _user: CurrentUser = Depends(require_permission("ACTIVITE_BILAN")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    for entry in payload.entries:
        conn.execute(
            """
            INSERT INTO presence (id_activite, id_etudiant, present)
            VALUES (%s, %s, %s)
            ON CONFLICT (id_activite, id_etudiant)
            DO UPDATE SET present = EXCLUDED.present
            """,
            (activity_id, entry.id_etudiant, entry.present),
        )
    return {"id_activite": activity_id, "enregistres": len(payload.entries)}


@activities_router.get("/{activity_id}/files")
def list_activity_files(
    activity_id: int,
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    _get_activity_or_404(conn, activity_id)
    return conn.execute(
        "SELECT * FROM activite_fichier WHERE id_activite = %s ORDER BY id_fichier DESC",
        (activity_id,),
    ).fetchall()


@activities_router.post("/{activity_id}/files", status_code=status.HTTP_201_CREATED)
async def upload_activity_file(
    activity_id: int,
    type_fichier: str = Form("AUTRE"),
    file: UploadFile = File(...),
    _user: CurrentUser = Depends(require_any_permission("ACTIVITE_CREER", "ACTIVITE_BILAN")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    _get_activity_or_404(conn, activity_id)
    ftype = type_fichier.strip().upper()
    if ftype not in ALLOWED_FILE_TYPES:
        raise HTTPException(status_code=422, detail="type_fichier doit être PHOTO, FICHE ou AUTRE")

    data = await file.read(MAX_ACTIVITY_FILE_BYTES + 1)
    if len(data) > MAX_ACTIVITY_FILE_BYTES:
        raise HTTPException(status_code=413, detail="Fichier trop volumineux (max 10 Mo)")
    if not data:
        raise HTTPException(status_code=422, detail="Fichier vide")

    ext = Path(file.filename or "file.bin").suffix.lower() or ".bin"
    if len(ext) > 10 or not ext.startswith("."):
        ext = ".bin"

    settings = get_settings()
    target_dir = settings.upload_path / "activites" / str(activity_id)
    target_dir.mkdir(parents=True, exist_ok=True)
    filename = f"{uuid4().hex}{ext}"
    target = target_dir / filename
    target.write_bytes(data)

    rel_path = f"uploads/activites/{activity_id}/{filename}"
    try:
        return conn.execute(
            """
            INSERT INTO activite_fichier (id_activite, type, chemin)
            VALUES (%s, %s, %s)
            RETURNING *
            """,
            (activity_id, ftype, rel_path),
        ).fetchone()
    except Exception:
        target.unlink(missing_ok=True)
        raise


@activities_router.delete("/{activity_id}/files/{file_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_activity_file(
    activity_id: int,
    file_id: int,
    _user: CurrentUser = Depends(require_any_permission("ACTIVITE_CREER", "ACTIVITE_BILAN")),
    conn: Connection = Depends(get_db),
) -> Response:
    _get_activity_or_404(conn, activity_id)
    row = conn.execute(
        "DELETE FROM activite_fichier WHERE id_fichier = %s AND id_activite = %s RETURNING chemin",
        (file_id, activity_id),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Fichier introuvable")
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------------------------------------------------------------------
# Calendrier (compatible FullCalendar)
# ---------------------------------------------------------------------------
@calendar_router.get("")
def get_calendar(
    from_dt: datetime | None = Query(None, alias="from"),
    to_dt: datetime | None = Query(None, alias="to"),
    club: int | None = Query(None, gt=0),
    etat: str | None = Query(None),
    _user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    conditions: list[str] = []
    params: list[Any] = []
    if from_dt is not None:
        conditions.append("date_fin >= %s")
        params.append(_to_naive_utc(from_dt))
    if to_dt is not None:
        conditions.append("date_debut <= %s")
        params.append(_to_naive_utc(to_dt))
    if club is not None:
        conditions.append("id_club = %s")
        params.append(club)
    if etat:
        conditions.append("etat = %s")
        params.append(etat.strip().upper())

    where_sql = ("WHERE " + " AND ".join(conditions)) if conditions else ""
    rows = conn.execute(
        f"SELECT * FROM v_calendrier {where_sql} ORDER BY date_debut ASC, id_activite ASC",
        params,
    ).fetchall()

    return [
        {
            "id": str(r["id_activite"]),
            "title": f"[{r['club_sigle'] or r['club_nom']}] {r['titre']}",
            "start": r["date_debut"].isoformat(),
            "end": r["date_fin"].isoformat(),
            "color": EVENT_COLORS.get(r["etat"], "#64748b"),
            "extendedProps": {
                "id_activite": r["id_activite"],
                "id_club": r["id_club"],
                "club_nom": r["club_nom"],
                "type_activite": r["type_activite"],
                "etat": r["etat"],
                "salle": r["salle_nom"],
                "batiment": r["batiment_nom"],
                "nb_participants_prevus": r["nb_participants_prevus"],
                "budget_prevu": float(r["budget_prevu"]),
            },
        }
        for r in rows
    ]
