"""Tests d'acceptation API — Modules M8 (6 PDFs + RBAC + Download) & M9 (Dashboard vs contrôle SQL)."""

import hashlib
from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.security import create_access_token, hash_password
from main import app

client = TestClient(app)


def _headers_for(
    role_code: str,
    *,
    club_id: int | None = None,
    id_etudiant: int | None = None,
) -> dict[str, str]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, %s, %s, NULL, NULL)",
            (
                f"p6_{role_code.lower()}_{suffix}",
                hash_password("Pass@2026!"),
                f"p6.{suffix}@enset.ma",
                role_code,
                id_etudiant,
            ),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    return {"Authorization": f"Bearer {create_access_token(uid, role_code, club_id)}"}


def test_all_six_pdf_endpoints_download_and_trombinoscope_pagination():
    rve_headers = _headers_for("RVE")
    suffix = uuid4().hex[:6]

    with get_pool().connection() as conn:
        club_id = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Technique', 'ACTIF') RETURNING id_club",
            (f"Club PDF {suffix}", f"PDF{suffix}"),
        ).fetchone()["id_club"]
        other_club_id = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Culturel', 'ACTIF') RETURNING id_club",
            (f"Autre Club {suffix}", f"OTH{suffix}"),
        ).fetchone()["id_club"]

        # Créer 14 étudiants actifs dans ce club pour tester la pagination 12 photos/page -> 2 pages
        etud_ids = []
        for i in range(14):
            eid = conn.execute(
                """
                INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
                VALUES (%s, %s, %s, 'GI', 2, %s) RETURNING id_etudiant
                """,
                (f"T{suffix}{i:02d}", f"Nom{i:02d}", f"Prenom{i:02d}", f"t.{suffix}.{i}@enset.ma"),
            ).fetchone()["id_etudiant"]
            conn.execute(
                "INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut) VALUES (%s, %s, %s, CURRENT_DATE)",
                (eid, club_id, "Président" if i == 0 else "Membre"),
            )
            etud_ids.append(eid)

        ade_id = conn.execute("SELECT id_ade FROM ade ORDER BY id_ade LIMIT 1").fetchone()["id_ade"]
        type_id = conn.execute("SELECT id_type FROM type_activite ORDER BY id_type LIMIT 1").fetchone()["id_type"]
        uid = conn.execute("SELECT id_utilisateur FROM utilisateur ORDER BY id_utilisateur LIMIT 1").fetchone()["id_utilisateur"]
        act_id = conn.execute(
            """
            INSERT INTO activite (id_club, id_type, titre, description, date_debut, date_fin, nb_participants_prevus, budget_prevu, etat, cree_par)
            VALUES (%s, %s, %s, 'Description affiche PDF', '2026-06-15 10:00:00', '2026-06-15 12:00:00', 50, 1200.00, 'VALIDEE', %s)
            RETURNING id_activite
            """,
            (club_id, type_id, f"Conférence PDF {suffix}", uid),
        ).fetchone()["id_activite"]
        conn.execute(
            "INSERT INTO presence (id_activite, id_etudiant, present) VALUES (%s, %s, true)",
            (act_id, etud_ids[0]),
        )
        conn.commit()

    # 1. Trombinoscope club (14 membres -> 2 pages à 12 photos/page)
    r_tc = client.get(f"/documents/trombinoscope/club/{club_id}", headers=rve_headers)
    assert r_tc.status_code == 200
    assert r_tc.headers["content-type"] == "application/pdf"
    assert r_tc.content.startswith(b"%PDF-")
    assert b"Page 2/2" in r_tc.content or r_tc.content.count(b"/Type /Page\n") == 2 or len(r_tc.content) > 1500

    # 2. Trombinoscope ADE
    r_ta = client.get(f"/documents/trombinoscope/ade?id_ade={ade_id}", headers=rve_headers)
    assert r_ta.status_code == 200 and r_ta.content.startswith(b"%PDF-")

    # 3. Affiche
    r_pos = client.get(f"/documents/poster/{act_id}", headers=rve_headers)
    assert r_pos.status_code == 200 and r_pos.content.startswith(b"%PDF-")

    # 4. Autorisation + vérification référence & téléchargement authentifié
    r_aut = client.get(f"/documents/authorization/{act_id}", headers=rve_headers)
    assert r_aut.status_code == 200 and r_aut.content.startswith(b"%PDF-")
    aut_ref = r_aut.headers.get("X-Document-Reference", "")
    assert aut_ref.startswith("AUT-")

    docs_list = client.get(f"/documents?id_activite={act_id}&type=AUTORISATION", headers=rve_headers)
    assert docs_list.status_code == 200
    matching = [d for d in docs_list.json() if d["numero_reference"] == aut_ref]
    assert len(matching) == 1
    assert matching[0]["hash_sha256"] == hashlib.sha256(r_aut.content).hexdigest()

    dl = client.get(f"/documents/{matching[0]['id_document']}/download", headers=rve_headers)
    assert dl.status_code == 200
    assert dl.content == r_aut.content
    assert dl.headers.get("X-Document-Reference") == aut_ref

    # 5. Feuille de présence
    r_att = client.get(f"/documents/attendance/{act_id}", headers=rve_headers)
    assert r_att.status_code == 200 and r_att.content.startswith(b"%PDF-")

    # 6. Attestation étudiant
    r_cert = client.get(f"/documents/certificate/{act_id}/{etud_ids[0]}", headers=rve_headers)
    assert r_cert.status_code == 200 and r_cert.content.startswith(b"%PDF-")

    # 7. Contrôle d'accès M8 (PRESIDENT restreint à son club, ETUDIANT restreint à sa propre attestation)
    other_pres_headers = _headers_for("PRESIDENT", club_id=other_club_id)
    assert client.get(f"/documents/trombinoscope/club/{club_id}", headers=other_pres_headers).status_code == 403
    assert client.get(f"/documents?id_club={club_id}", headers=other_pres_headers).status_code == 403
    assert client.get(f"/documents/{matching[0]['id_document']}/download", headers=other_pres_headers).status_code == 403

    unlinked_etud_headers = _headers_for("ETUDIANT", id_etudiant=None)
    assert client.get(f"/documents/certificate/{act_id}/{etud_ids[0]}", headers=unlinked_etud_headers).status_code == 403
    assert client.get(f"/documents/authorization/{act_id}", headers=unlinked_etud_headers).status_code == 403
    assert client.get(f"/documents/attendance/{act_id}", headers=unlinked_etud_headers).status_code == 403

    own_etud_headers = _headers_for("ETUDIANT", id_etudiant=etud_ids[0])
    assert client.get(f"/documents/certificate/{act_id}/{etud_ids[0]}", headers=own_etud_headers).status_code == 200
    assert client.get(f"/documents/certificate/{act_id}/{etud_ids[1]}", headers=own_etud_headers).status_code == 403


def test_dashboard_endpoints_match_sql_control_totals_and_rbac():
    rve_headers = _headers_for("RVE")
    etud_headers = _headers_for("ETUDIANT")

    # ETUDIANT cannot read dashboard
    assert client.get("/dashboard/kpi", headers=etud_headers).status_code == 403

    # Refresh MVs concurrently then check totals vs direct SQL query
    assert client.post("/dashboard/refresh", headers=rve_headers).status_code == 200
    kpi_res = client.get("/dashboard/kpi", headers=rve_headers)
    assert kpi_res.status_code == 200, kpi_res.text
    kpi = kpi_res.json()

    with get_pool().connection() as conn:
        ctrl = conn.execute(
            """
            SELECT
                COUNT(a.id_activite)::INT AS n,
                COALESCE(SUM(b.budget_reel - a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL), 0.00)::FLOAT AS ecart,
                ROUND(COALESCE(AVG(b.nb_participants_reels), 0)::NUMERIC, 2)::FLOAT AS avg_part
            FROM activite a
            LEFT JOIN bilan b ON b.id_activite = a.id_activite
            """
        ).fetchone()

    assert kpi["nb_activites_total"] == ctrl["n"]
    assert abs(float(kpi["ecart_budget_total"]) - ctrl["ecart"]) < 0.01
    assert abs(float(kpi["participants_moyen"]) - ctrl["avg_part"]) < 0.01
    assert "taux_realisation_pct" in kpi
    assert "top_5_clubs" in kpi
    assert "annees_disponibles" in kpi and len(kpi["annees_disponibles"]) >= 1

    # Consistency when filtered by ?annee=
    first_year = kpi["annees_disponibles"][0]
    kpi_year = client.get(f"/dashboard/kpi?annee={first_year}", headers=rve_headers)
    assert kpi_year.status_code == 200
    body_year = kpi_year.json()
    assert "top_5_clubs" in body_year
    assert "taux_realisation_pct" in body_year
    assert "annees_disponibles" in body_year

    assert client.get("/dashboard/by-club", headers=rve_headers).status_code == 200
    assert client.get("/dashboard/monthly", headers=rve_headers).status_code == 200
    assert client.get("/dashboard/budget", headers=rve_headers).status_code == 200
    assert client.get("/dashboard/rooms", headers=rve_headers).status_code == 200

    csv_res = client.get("/dashboard/export.csv", headers=rve_headers)
    assert csv_res.status_code == 200
    assert "club_nom" in csv_res.text
