"""Routeur /students : CRUD, import CSV et photo des étudiants."""

from pathlib import Path
from typing import Any
from uuid import uuid4

from fastapi import APIRouter, Depends, File, HTTPException, Query, Response, UploadFile, status
from psycopg import Connection
from psycopg import sql

from core.deps import CurrentUser, require_permission

from ..config import settings
from ..db import get_db
from ..schemas import (
    ImportResult,
    Page,
    StudentCreate,
    StudentOut,
    StudentUpdate,
)

router = APIRouter()

SORTABLE = {
    "id_etudiant": "id_etudiant",
    "cne_massar": "cne_massar",
    "nom": "nom",
    "prenom": "prenom",
    "filiere": "filiere",
    "annee_etude": "annee_etude",
    "email": "email",
}

PHOTO_SUBDIR = "etudiants"
MAX_CSV_BYTES = 5 * 1024 * 1024

# Ordre des colonnes du CSV attendu (cf. scripts/seed/etudiants_exemple.csv)
CSV_COPY_SQL = """
COPY etudiant_import_staging
    (cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance)
FROM STDIN WITH (FORMAT csv, HEADER true)
"""


STUDENT_SELECT = """
SELECT
    e.*,
    (
        SELECT r.code
        FROM utilisateur u
        JOIN role r ON r.id_role = u.id_role
        WHERE u.id_etudiant = e.id_etudiant
        ORDER BY (lower(u.login) = lower(e.email)) DESC, u.id_utilisateur ASC
        LIMIT 1
    ) AS role_code,
    (
        SELECT u.actif
        FROM utilisateur u
        WHERE u.id_etudiant = e.id_etudiant
        ORDER BY (lower(u.login) = lower(e.email)) DESC, u.id_utilisateur ASC
        LIMIT 1
    ) AS compte_actif,
    COALESCE(
        (
            SELECT array_agg(DISTINCT COALESCE(c.sigle, c.nom) ORDER BY COALESCE(c.sigle, c.nom))
            FROM adhesion a
            JOIN club c ON c.id_club = a.id_club
            WHERE a.id_etudiant = e.id_etudiant
              AND a.date_fin IS NULL
        ),
        ARRAY[]::TEXT[]
    ) AS clubs_actifs
FROM etudiant e
"""


def _ensure_directory_staff(user: CurrentUser) -> None:
    """Empêche un président/membre de bureau de modifier ou désactiver l'annuaire global."""
    if user.role_code in ("PRESIDENT", "BUREAU"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="La gestion de l'annuaire étudiant est réservée à l'administration.",
        )


def _get_student_or_404(db: Connection, student_id: int) -> dict[str, Any]:
    row = db.execute(
        STUDENT_SELECT + " WHERE e.id_etudiant = %s", (student_id,)
    ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail=f"Étudiant introuvable : {student_id}")
    return row


def _detect_image_ext(data: bytes) -> str | None:
    if data.startswith(b"\xff\xd8\xff"):
        return ".jpg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    return None


@router.get("", response_model=Page[StudentOut])
def list_students(
    user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
    q: str | None = None,
    actif: bool | None = None,
    filiere: str | None = None,
    annee_etude: int | None = Query(None, ge=1, le=5),
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=100),
    sort: str = "nom",
    order: str = Query("asc", pattern="^(asc|desc)$"),
) -> dict[str, Any]:
    sort_col = SORTABLE.get(sort)
    if sort_col is None:
        raise HTTPException(status_code=422, detail=f"Tri non supporté : {sort}")

    # Un simple étudiant ne peut consulter que sa propre fiche (protection des CNE et coordonnées)
    if user.role_code == "ETUDIANT":
        if user.id_etudiant is None:
            return {"items": [], "total": 0, "page": page, "limit": limit}
        own = db.execute(
            STUDENT_SELECT + " WHERE e.id_etudiant = %s",
            (user.id_etudiant,),
        ).fetchone()
        items = [own] if own else []
        return {"items": items, "total": len(items), "page": 1, "limit": limit}

    where: list[str] = []
    params: list[Any] = []
    if q:
        where.append(
            "(e.nom ILIKE %s OR e.prenom ILIKE %s OR e.cne_massar ILIKE %s OR e.email ILIKE %s)"
        )
        params.extend([f"%{q}%"] * 4)
    if actif is not None:
        where.append("e.actif = %s")
        params.append(actif)
    if filiere:
        where.append("e.filiere = %s")
        params.append(filiere)
    if annee_etude is not None:
        where.append("e.annee_etude = %s")
        params.append(annee_etude)
    where_sql = (" WHERE " + " AND ".join(where)) if where else ""

    total_row = db.execute(
        f"SELECT COUNT(*) AS total FROM etudiant e{where_sql}", params
    ).fetchone()
    rows = db.execute(
        STUDENT_SELECT
        + where_sql
        + f" ORDER BY e.{sort_col} {order.upper()}, e.id_etudiant ASC LIMIT %s OFFSET %s",
        params + [limit, (page - 1) * limit],
    ).fetchall()
    return {
        "items": rows,
        "total": total_row["total"] if total_row else 0,
        "page": page,
        "limit": limit,
    }


@router.post("", response_model=StudentOut, status_code=status.HTTP_201_CREATED)
def create_student(
    payload: StudentCreate,
    user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_directory_staff(user)
    row = db.execute(
        """
        INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude,
                              email, telephone, date_naissance, photo_path)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING id_etudiant
        """,
        (
            payload.cne_massar,
            payload.nom,
            payload.prenom,
            payload.filiere,
            payload.annee_etude,
            payload.email,
            payload.telephone,
            payload.date_naissance,
            payload.photo_path,
        ),
    ).fetchone()
    return _get_student_or_404(db, row["id_etudiant"])


@router.post("/import", response_model=ImportResult)
async def import_students(
    file: UploadFile = File(...),
    user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_directory_staff(user)
    raw = await file.read(MAX_CSV_BYTES + 1)
    if len(raw) > MAX_CSV_BYTES:
        raise HTTPException(status_code=413, detail="Fichier CSV trop volumineux (max 5 Mo)")
    if not raw.strip():
        raise HTTPException(status_code=422, detail="Fichier CSV vide")
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        raise HTTPException(status_code=422, detail="Le fichier doit être encodé en UTF-8")

    # Un seul import à la fois : la table de staging est partagée.
    db.execute("SELECT pg_advisory_xact_lock(hashtext('sp_importer_etudiants'))")
    max_row = db.execute(
        "SELECT COALESCE(MAX(id_rapport), 0) AS max_id FROM etudiant_import_rapport"
    ).fetchone()
    max_id = max_row["max_id"]

    db.execute("DELETE FROM etudiant_import_staging")
    with db.cursor() as cur:
        with cur.copy(CSV_COPY_SQL) as copy:
            copy.write(text)

    counts = db.execute("CALL sp_importer_etudiants(NULL, NULL, NULL)").fetchone()
    lignes = db.execute(
        """
        SELECT id_ligne, cne_massar, email, statut, motif
        FROM etudiant_import_rapport
        WHERE id_rapport > %s
        ORDER BY id_rapport
        """,
        (max_id,),
    ).fetchall()
    return {
        "total": counts["p_total"],
        "inseres": counts["p_inseres"],
        "rejetes": counts["p_rejetes"],
        "lignes": lignes,
    }


@router.get("/{student_id}", response_model=StudentOut)
def get_student(
    student_id: int,
    user: CurrentUser = Depends(require_permission("CLUB_LIRE")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    if user.role_code == "ETUDIANT" and user.id_etudiant != student_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Un étudiant ne peut consulter que sa propre fiche.",
        )
    return _get_student_or_404(db, student_id)


@router.post("/{student_id}/photo", response_model=StudentOut)
async def upload_student_photo(
    student_id: int,
    file: UploadFile = File(...),
    user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_directory_staff(user)
    data = await file.read(settings.max_photo_bytes + 1)
    if len(data) > settings.max_photo_bytes:
        raise HTTPException(status_code=413, detail="Photo trop volumineuse (max 2 Mo)")
    if not data:
        raise HTTPException(status_code=422, detail="Fichier vide")
    ext = _detect_image_ext(data)
    if ext is None:
        raise HTTPException(status_code=415, detail="Format non supporté (JPG ou PNG uniquement)")

    current = _get_student_or_404(db, student_id)

    # Renommage sécurisé : nom aléatoire, jamais le nom fourni par le client.
    filename = f"{uuid4().hex}{ext}"
    target_dir = settings.upload_dir / PHOTO_SUBDIR
    target_dir.mkdir(parents=True, exist_ok=True)
    target = target_dir / filename
    target.write_bytes(data)

    rel_path = f"uploads/{PHOTO_SUBDIR}/{filename}"
    try:
        db.execute(
            "UPDATE etudiant SET photo_path = %s WHERE id_etudiant = %s",
            (rel_path, student_id),
        )
    except Exception:
        target.unlink(missing_ok=True)
        raise

    old_path = current.get("photo_path")
    if old_path and old_path.startswith(f"uploads/{PHOTO_SUBDIR}/"):
        old_name = Path(old_path).name
        if old_name and old_name != filename:
            (target_dir / old_name).unlink(missing_ok=True)
    return _get_student_or_404(db, student_id)


@router.patch("/{student_id}", response_model=StudentOut)
@router.put("/{student_id}", response_model=StudentOut, include_in_schema=False)
def update_student(
    student_id: int,
    payload: StudentUpdate,
    user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_directory_staff(user)
    _get_student_or_404(db, student_id)
    data = payload.model_dump(exclude_unset=True)
    target_actif = data.pop("actif", None)

    if data:
        query = sql.SQL("UPDATE etudiant SET {} WHERE id_etudiant = %s").format(
            sql.SQL(", ").join(
                sql.SQL("{} = %s").format(sql.Identifier(col)) for col in data
            )
        )
        db.execute(query, [*data.values(), student_id])

    if target_actif is False:
        db.execute("CALL sp_supprimer_etudiant(%s)", (student_id,))
    elif target_actif is True:
        db.execute("CALL sp_reactiver_etudiant(%s)", (student_id,))

    return _get_student_or_404(db, student_id)


@router.post("/{student_id}/reactivate", response_model=StudentOut)
def reactivate_student(
    student_id: int,
    user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> dict[str, Any]:
    _ensure_directory_staff(user)
    db.execute("CALL sp_reactiver_etudiant(%s)", (student_id,))
    return _get_student_or_404(db, student_id)


@router.delete("/{student_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_student(
    student_id: int,
    user: CurrentUser = Depends(require_permission("MEMBRE_GERER")),
    db: Connection = Depends(get_db),
) -> Response:
    _ensure_directory_staff(user)
    # Suppression logique (actif = false), désactivation du compte et clôture des adhésions.
    db.execute("CALL sp_supprimer_etudiant(%s)", (student_id,))
    return Response(status_code=status.HTTP_204_NO_CONTENT)
