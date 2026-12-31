"""Routeurs FastAPI P6 : /documents/* (PDF M8) et /dashboard/* (Analytique M9)."""

import csv
import io
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from fastapi.responses import StreamingResponse
import psycopg
from psycopg import Connection

from core.config import get_settings
from core.database import get_db
from core.deps import CurrentUser, require_permission
from modules.P6_M8_M9_docs_dashboard.pdf_service import (
    build_attendance_pdf,
    build_authorization_pdf,
    build_certificate_pdf,
    build_poster_pdf,
    build_trombinoscope_pdf,
    persist_and_register_document,
)

documents_router = APIRouter(prefix="/documents", tags=["documents"])
dashboard_router = APIRouter(prefix="/dashboard", tags=["dashboard"])


def _pdf_response(pdf_bytes: bytes, filename: str, ref: str) -> Response:
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={
            "Content-Disposition": f'inline; filename="{filename}"',
            "X-Document-Reference": ref,
        },
    )


def _fetch_activity_info(conn: Connection, activity_id: int) -> dict[str, Any]:
    row = conn.execute(
        "SELECT * FROM fn_donnees_affiche(%s)",
        (activity_id,),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Activité introuvable : {activity_id}")
    return row


# ---------------------------------------------------------------------------
# Module M8 — Génération et suivi des documents PDF
# ---------------------------------------------------------------------------

@documents_router.get("")
def list_generated_documents(
    type: str | None = Query(None),
    id_activite: int | None = Query(None, gt=0),
    id_club: int | None = Query(None, gt=0),
    limit: int = Query(50, ge=1, le=200),
    _user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    conditions: list[str] = []
    params: list[Any] = []
    if type:
        conditions.append("d.type = %s")
        params.append(type.strip().upper())
    if id_activite is not None:
        conditions.append("d.id_activite = %s")
        params.append(id_activite)
    if id_club is not None:
        conditions.append("d.id_club = %s")
        params.append(id_club)
    where_sql = ("WHERE " + " AND ".join(conditions)) if conditions else ""
    params.append(limit)
    return conn.execute(
        f"""
        SELECT d.*, u.login AS genere_par_login, c.nom AS club_nom, a.titre AS activite_titre
        FROM document_genere d
        JOIN utilisateur u ON u.id_utilisateur = d.genere_par
        LEFT JOIN club c ON c.id_club = d.id_club
        LEFT JOIN activite a ON a.id_activite = d.id_activite
        {where_sql}
        ORDER BY d.genere_le DESC, d.id_document DESC
        LIMIT %s
        """,
        params,
    ).fetchall()


@documents_router.get("/trombinoscope/club/{club_id}")
def generate_club_trombinoscope(
    club_id: int,
    user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    club = conn.execute(
        "SELECT id_club, nom, sigle FROM club WHERE id_club = %s",
        (club_id,),
    ).fetchone()
    if not club:
        raise HTTPException(status_code=404, detail=f"Club introuvable : {club_id}")

    members = conn.execute(
        "SELECT * FROM fn_donnees_trombinoscope(%s)",
        (club_id,),
    ).fetchall()
    pdf_bytes = build_trombinoscope_pdf(
        title=f"Trombinoscope — {club['nom']}",
        subtitle=f"Sigle : {club.get('sigle') or '-'} | Effectif actif : {len(members)} membre(s)",
        members=members,
    )
    _, ref = persist_and_register_document(
        conn, "TROMBINOSCOPE", pdf_bytes, user.id_utilisateur, id_club=club_id
    )
    return _pdf_response(pdf_bytes, f"trombinoscope_club_{club_id}.pdf", ref)


@documents_router.get("/trombinoscope/ade")
def generate_ade_trombinoscope(
    id_ade: int | None = Query(None, gt=0),
    user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    if id_ade is not None:
        ade = conn.execute("SELECT * FROM ade WHERE id_ade = %s", (id_ade,)).fetchone()
    else:
        ade = conn.execute("SELECT * FROM ade ORDER BY date_debut DESC LIMIT 1").fetchone()
    if not ade:
        raise HTTPException(status_code=404, detail="Bureau ADE introuvable")

    members = conn.execute(
        """
        SELECT e.id_etudiant, e.cne_massar, e.nom, e.prenom, e.filiere, e.annee_etude,
               am.fonction, e.photo_path
        FROM ade_membre am
        JOIN etudiant e ON e.id_etudiant = am.id_etudiant
        WHERE am.id_ade = %s
        ORDER BY am.date_debut ASC, e.nom ASC, e.prenom ASC
        """,
        (ade["id_ade"],),
    ).fetchall()
    pdf_bytes = build_trombinoscope_pdf(
        title=f"Trombinoscope — {ade['nom']}",
        subtitle=f"Année universitaire : {ade['annee_univ']} | Membres : {len(members)}",
        members=members,
    )
    _, ref = persist_and_register_document(
        conn, "TROMBINOSCOPE", pdf_bytes, user.id_utilisateur
    )
    return _pdf_response(pdf_bytes, f"trombinoscope_ade_{ade['id_ade']}.pdf", ref)


@documents_router.get("/poster/{activity_id}")
def generate_activity_poster(
    activity_id: int,
    user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    data = _fetch_activity_info(conn, activity_id)
    pdf_bytes = build_poster_pdf(data)
    _, ref = persist_and_register_document(
        conn,
        "AFFICHE",
        pdf_bytes,
        user.id_utilisateur,
        id_activite=activity_id,
        id_club=data["id_club"],
    )
    return _pdf_response(pdf_bytes, f"affiche_activite_{activity_id}.pdf", ref)


@documents_router.get("/authorization/{activity_id}")
def generate_activity_authorization(
    activity_id: int,
    user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    data = _fetch_activity_info(conn, activity_id)
    if data["etat"] not in ("VALIDEE", "REALISEE", "CLOTUREE", "ARCHIVEE"):
        raise HTTPException(
            status_code=422,
            detail=f"Autorisation impossible : l'activité est à l'état {data['etat']} (doit être VALIDEE).",
        )
    validation_row = conn.execute(
        """
        SELECT v.decision, v.commentaire, v.date_decision, u.login AS validateur_login
        FROM validation v
        JOIN utilisateur u ON u.id_utilisateur = v.id_validateur
        WHERE v.id_activite = %s
        ORDER BY v.date_decision DESC, v.id_validation DESC
        LIMIT 1
        """,
        (activity_id,),
    ).fetchone()
    pdf_bytes = build_authorization_pdf(data, validation_row)
    _, ref = persist_and_register_document(
        conn,
        "AUTORISATION",
        pdf_bytes,
        user.id_utilisateur,
        id_activite=activity_id,
        id_club=data["id_club"],
    )
    return _pdf_response(pdf_bytes, f"autorisation_activite_{activity_id}.pdf", ref)


@documents_router.get("/attendance/{activity_id}")
def generate_attendance_sheet(
    activity_id: int,
    user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    data = _fetch_activity_info(conn, activity_id)
    rows = conn.execute(
        """
        SELECT e.cne_massar, e.nom, e.prenom, e.filiere, p.present
        FROM presence p
        JOIN etudiant e ON e.id_etudiant = p.id_etudiant
        WHERE p.id_activite = %s
        ORDER BY e.nom ASC, e.prenom ASC
        """,
        (activity_id,),
    ).fetchall()
    if not rows:
        rows = conn.execute(
            """
            SELECT cne_massar, nom, prenom, filiere, NULL::BOOLEAN AS present
            FROM v_membres_actifs_club
            WHERE id_club = %s
            ORDER BY nom ASC, prenom ASC
            """,
            (data["id_club"],),
        ).fetchall()

    pdf_bytes = build_attendance_pdf(data, rows)
    _, ref = persist_and_register_document(
        conn,
        "FICHE_ACTIVITE",
        pdf_bytes,
        user.id_utilisateur,
        id_activite=activity_id,
        id_club=data["id_club"],
    )
    return _pdf_response(pdf_bytes, f"presence_activite_{activity_id}.pdf", ref)


@documents_router.get("/certificate/{activity_id}/{student_id}")
def generate_certificate(
    activity_id: int,
    student_id: int,
    user: CurrentUser = Depends(require_permission("DOCUMENT_GENERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    if user.role_code == "ETUDIANT" and user.id_etudiant is not None and user.id_etudiant != student_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Un étudiant ne peut télécharger que sa propre attestation.",
        )

    data = _fetch_activity_info(conn, activity_id)
    if data["etat"] not in ("VALIDEE", "REALISEE", "CLOTUREE", "ARCHIVEE"):
        raise HTTPException(
            status_code=422,
            detail="Attestation disponible uniquement pour une activité validée ou réalisée.",
        )
    student = conn.execute(
        "SELECT * FROM etudiant WHERE id_etudiant = %s",
        (student_id,),
    ).fetchone()
    if not student:
        raise HTTPException(status_code=404, detail=f"Étudiant introuvable : {student_id}")

    presence = conn.execute(
        "SELECT present FROM presence WHERE id_activite = %s AND id_etudiant = %s",
        (activity_id, student_id),
    ).fetchone()
    if presence is not None and not presence["present"]:
        raise HTTPException(
            status_code=422,
            detail="L'étudiant est marqué absent pour cette activité.",
        )

    pdf_bytes = build_certificate_pdf(data, student)
    _, ref = persist_and_register_document(
        conn,
        "ATTESTATION",
        pdf_bytes,
        user.id_utilisateur,
        id_activite=activity_id,
        id_club=data["id_club"],
    )
    return _pdf_response(pdf_bytes, f"attestation_{activity_id}_{student_id}.pdf", ref)


# ---------------------------------------------------------------------------
# Module M9 — Tableau de bord analytique & export CSV
# ---------------------------------------------------------------------------

@dashboard_router.get("/kpi")
def get_dashboard_kpi(
    annee: str | None = Query(None, pattern=r"^\d{4}-\d{4}$"),
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
    conn: Connection = Depends(get_db),
) -> dict[str, Any]:
    if annee:
        row = conn.execute(
            "SELECT * FROM v_kpi_global WHERE annee_univ = %s",
            (annee,),
        ).fetchone()
        if row:
            return row
        return {
            "annee_univ": annee,
            "nb_clubs_actifs": conn.execute("SELECT COUNT(*)::INT AS n FROM club WHERE etat = 'ACTIF'").fetchone()["n"],
            "nb_etudiants_actifs": conn.execute("SELECT COUNT(*)::INT AS n FROM etudiant WHERE actif = true").fetchone()["n"],
            "nb_activites_total": 0,
            "nb_brouillon": 0,
            "nb_soumises": 0,
            "nb_en_examen": 0,
            "nb_validees": 0,
            "nb_refusees": 0,
            "nb_realisees": 0,
            "nb_cloturees": 0,
            "nb_annulees": 0,
            "nb_archivees": 0,
            "participants_reels_total": 0,
            "participants_moyen": 0,
            "budget_prevu_total": 0,
            "budget_reel_total": 0,
            "ecart_budget_total": 0,
            "nb_prix_obtenus": 0,
            "taux_realisation_pct": None,
        }

    agg = conn.execute(
        """
        SELECT
            'TOUTES'::TEXT AS annee_univ,
            (SELECT COUNT(*)::INT FROM club WHERE etat = 'ACTIF') AS nb_clubs_actifs,
            (SELECT COUNT(*)::INT FROM etudiant WHERE actif = true) AS nb_etudiants_actifs,
            COALESCE(SUM(nb_activites_total), 0)::INT AS nb_activites_total,
            COALESCE(SUM(nb_brouillon), 0)::INT AS nb_brouillon,
            COALESCE(SUM(nb_soumises), 0)::INT AS nb_soumises,
            COALESCE(SUM(nb_en_examen), 0)::INT AS nb_en_examen,
            COALESCE(SUM(nb_validees), 0)::INT AS nb_validees,
            COALESCE(SUM(nb_refusees), 0)::INT AS nb_refusees,
            COALESCE(SUM(nb_realisees), 0)::INT AS nb_realisees,
            COALESCE(SUM(nb_cloturees), 0)::INT AS nb_cloturees,
            COALESCE(SUM(nb_annulees), 0)::INT AS nb_annulees,
            COALESCE(SUM(nb_archivees), 0)::INT AS nb_archivees,
            COALESCE(SUM(participants_reels_total), 0)::INT AS participants_reels_total,
            ROUND(COALESCE(AVG(participants_moyen), 0)::NUMERIC, 2) AS participants_moyen,
            COALESCE(SUM(budget_prevu_total), 0.00)::NUMERIC(12, 2) AS budget_prevu_total,
            COALESCE(SUM(budget_reel_total), 0.00)::NUMERIC(12, 2) AS budget_reel_total,
            COALESCE(SUM(ecart_budget_total), 0.00)::NUMERIC(12, 2) AS ecart_budget_total,
            COALESCE(SUM(nb_prix_obtenus), 0)::INT AS nb_prix_obtenus
        FROM v_kpi_global
        """
    ).fetchone()
    top5 = conn.execute(
        """
        SELECT id_club, club_nom, club_sigle, SUM(nb_activites)::INT AS nb_activites
        FROM mv_stats_club_annee
        GROUP BY id_club, club_nom, club_sigle
        ORDER BY nb_activites DESC, club_nom ASC
        LIMIT 5
        """
    ).fetchall()
    return {**(agg or {}), "top_5_clubs": top5}


@dashboard_router.get("/by-club")
def get_dashboard_by_club(
    annee: str | None = Query(None, pattern=r"^\d{4}-\d{4}$"),
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    if annee:
        return conn.execute(
            "SELECT * FROM v_stats_club WHERE annee_univ = %s ORDER BY classement ASC, club_nom ASC",
            (annee,),
        ).fetchall()
    return conn.execute(
        "SELECT * FROM v_stats_club ORDER BY annee_univ DESC, classement ASC, club_nom ASC"
    ).fetchall()


@dashboard_router.get("/monthly")
def get_dashboard_monthly(
    annee: str | None = Query(None, pattern=r"^\d{4}-\d{4}$"),
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    if annee:
        return conn.execute(
            "SELECT * FROM v_evolution_mensuelle WHERE annee_univ = %s ORDER BY mois ASC, type_activite ASC",
            (annee,),
        ).fetchall()
    return conn.execute(
        "SELECT * FROM v_evolution_mensuelle ORDER BY mois ASC, type_activite ASC"
    ).fetchall()


@dashboard_router.get("/budget")
def get_dashboard_budget(
    annee: str | None = Query(None, pattern=r"^\d{4}-\d{4}$"),
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    if annee:
        return conn.execute(
            "SELECT * FROM v_budget_comparatif WHERE annee_univ = %s ORDER BY is_sous_total ASC, club_nom ASC",
            (annee,),
        ).fetchall()
    return conn.execute(
        "SELECT * FROM v_budget_comparatif ORDER BY annee_univ NULLS LAST, is_sous_total ASC, club_nom ASC"
    ).fetchall()


@dashboard_router.get("/rooms")
def get_dashboard_rooms(
    mois: str | None = Query(None, pattern=r"^\d{4}-\d{2}$"),
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
    conn: Connection = Depends(get_db),
) -> list[dict[str, Any]]:
    if mois:
        return conn.execute(
            "SELECT * FROM fn_taux_occupation_mois((%s || '-01')::DATE)",
            (mois,),
        ).fetchall()
    return conn.execute("SELECT * FROM v_taux_occupation_salle").fetchall()


@dashboard_router.get("/export.csv")
def export_dashboard_csv(
    annee: str | None = Query(None, pattern=r"^\d{4}-\d{4}$"),
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
    conn: Connection = Depends(get_db),
) -> StreamingResponse:
    rows = get_dashboard_by_club(annee=annee, _user=_user, conn=conn)
    out = io.StringIO()
    fieldnames = [
        "annee_univ",
        "classement",
        "club_nom",
        "club_sigle",
        "domaine",
        "nb_activites",
        "nb_realisees",
        "nb_cloturees",
        "participants_reels_total",
        "budget_prevu_total",
        "budget_reel_total",
        "ecart_budget",
        "nb_prix_obtenus",
    ]
    writer = csv.DictWriter(out, fieldnames=fieldnames)
    writer.writeheader()
    for r in rows:
        writer.writerow({k: r.get(k) for k in fieldnames})
    out.seek(0)
    return StreamingResponse(
        iter([out.getvalue()]),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": 'attachment; filename="dashboard_clubs.csv"'},
    )


@dashboard_router.post("/refresh")
def refresh_dashboard_materialized_views(
    _user: CurrentUser = Depends(require_permission("DASHBOARD_LIRE")),
) -> dict[str, str]:
    """Exécute REFRESH MATERIALIZED VIEW CONCURRENTLY hors bloc transactionnel."""
    settings = get_settings()
    with psycopg.connect(settings.effective_database_url, autocommit=True) as auto_conn:
        auto_conn.execute("REFRESH MATERIALIZED VIEW CONCURRENTLY mv_stats_club_annee")
        auto_conn.execute("REFRESH MATERIALIZED VIEW CONCURRENTLY mv_stats_mensuelles")
    return {"status": "refreshed"}
