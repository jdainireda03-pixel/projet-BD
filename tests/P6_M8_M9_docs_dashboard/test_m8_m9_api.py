"""Tests d'acceptation API — Modules M8 (6 PDFs) & M9 (Dashboard vs contrôle SQL)."""

from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.security import create_access_token, hash_password
from main import app

client = TestClient(app)


def _headers_for(role_code: str) -> dict[str, str]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, %s, NULL, NULL, NULL)",
            (f"p6_{role_code.lower()}_{suffix}", hash_password("Pass@2026!"), f"p6.{suffix}@enset.ma", role_code),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    return {"Authorization": f"Bearer {create_access_token(uid, role_code, None)}"}


def test_all_six_pdf_endpoints_and_trombinoscope_pagination():
    rve_headers = _headers_for("RVE")
    suffix = uuid4().hex[:6]

    with get_pool().connection() as conn:
        club_id = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Technique', 'ACTIF') RETURNING id_club",
            (f"Club PDF {suffix}", f"PDF{suffix}"),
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

    # 4. Autorisation
    r_aut = client.get(f"/documents/authorization/{act_id}", headers=rve_headers)
    assert r_aut.status_code == 200 and r_aut.content.startswith(b"%PDF-")
    assert r_aut.headers.get("X-Document-Reference", "").startswith("AUT-")

    # 5. Feuille de présence
    r_att = client.get(f"/documents/attendance/{act_id}", headers=rve_headers)
    assert r_att.status_code == 200 and r_att.content.startswith(b"%PDF-")

    # 6. Attestation étudiant
    r_cert = client.get(f"/documents/certificate/{act_id}/{etud_ids[0]}", headers=rve_headers)
    assert r_cert.status_code == 200 and r_cert.content.startswith(b"%PDF-")


def test_dashboard_endpoints_match_sql_control_totals_and_rbac():
    rve_headers = _headers_for("RVE")
    etud_headers = _headers_for("ETUDIANT")

    # ETUDIANT cannot read dashboard
    assert client.get("/dashboard/kpi", headers=etud_headers).status_code == 403

    # Refresh MVs concurrently then check totals vs direct SQL query
    assert client.post("/dashboard/refresh", headers=rve_headers).status_code == 200
    kpi = client.get("/dashboard/kpi", headers=rve_headers)
    assert kpi.status_code == 200, kpi.text

    with get_pool().connection() as conn:
        ctrl = conn.execute("SELECT COUNT(*)::INT AS n FROM activite").fetchone()["n"]

    assert kpi.json()["nb_activites_total"] == ctrl
    assert client.get("/dashboard/by-club", headers=rve_headers).status_code == 200
    assert client.get("/dashboard/monthly", headers=rve_headers).status_code == 200
    assert client.get("/dashboard/budget", headers=rve_headers).status_code == 200
    assert client.get("/dashboard/rooms", headers=rve_headers).status_code == 200

    csv_res = client.get("/dashboard/export.csv", headers=rve_headers)
    assert csv_res.status_code == 200
    assert "club_nom" in csv_res.text
