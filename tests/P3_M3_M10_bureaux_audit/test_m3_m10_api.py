"""Tests d'acceptation API — Module P3 (Mandats, Bureaux, Historique, Audit, Archivage)."""

from datetime import date, timedelta
from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.security import create_access_token, hash_password
from main import app

client = TestClient(app)


def _headers_for_role(role_code: str) -> dict[str, str]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, %s, NULL, NULL, NULL)",
            (f"p3_{role_code.lower()}_{suffix}", hash_password("Pass@2026!"), f"p3.{suffix}@enset.ma", role_code),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    return {"Authorization": f"Bearer {create_access_token(uid, role_code, None)}"}


def test_mandates_history_audit_and_archive_api():
    admin_headers = _headers_for_role("ADMIN")
    rve_headers = _headers_for_role("RVE")
    etud_headers = _headers_for_role("ETUDIANT")
    suffix = uuid4().hex[:6]

    with get_pool().connection() as conn:
        c_id = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Technique', 'ACTIF') RETURNING id_club",
            (f"Club P3 API {suffix}", f"P3M{suffix}"),
        ).fetchone()["id_club"]
        e_id = conn.execute(
            """
            INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
            VALUES (%s, 'Bur', 'Test', 'GI', 2, %s) RETURNING id_etudiant
            """,
            (f"P3B{suffix}", f"bur.{suffix}@enset.ma"),
        ).fetchone()["id_etudiant"]
        conn.execute(
            "INSERT INTO adhesion (id_etudiant, id_club, date_debut) VALUES (%s, %s, %s)",
            (e_id, c_id, date.today() - timedelta(days=30)),
        )
        poste_pres = conn.execute("SELECT id_poste FROM poste WHERE libelle = 'Président'").fetchone()["id_poste"]
        type_id = conn.execute(
            "INSERT INTO type_activite (libelle) VALUES (%s) ON CONFLICT (libelle) DO UPDATE SET libelle = EXCLUDED.libelle RETURNING id_type",
            (f"Conf P3 {suffix}",),
        ).fetchone()["id_type"]
        u_id = conn.execute("SELECT id_utilisateur FROM utilisateur ORDER BY id_utilisateur LIMIT 1").fetchone()["id_utilisateur"]
        act_id = conn.execute(
            """
            INSERT INTO activite (id_club, id_type, titre, date_debut, date_fin, nb_participants_prevus, budget_prevu, etat, cree_par)
            VALUES (%s, %s, %s, '2023-05-01 10:00:00', '2023-05-01 12:00:00', 20, 100.00, 'CLOTUREE', %s)
            RETURNING id_activite
            """,
            (c_id, type_id, f"Act Archive {suffix}", u_id),
        ).fetchone()["id_activite"]
        conn.commit()

    # Open mandate
    d1 = (date.today() - timedelta(days=5)).isoformat()
    d2 = (date.today() + timedelta(days=300)).isoformat()
    m_res = client.post(
        f"/clubs/{c_id}/mandates",
        json={"date_debut": d1, "date_fin": d2},
        headers=admin_headers,
    )
    assert m_res.status_code == 201, m_res.text
    mandat_id = m_res.json()["id_mandat"]

    # Assign president
    ass = client.post(
        f"/mandates/{mandat_id}/members",
        json={"id_poste": poste_pres, "id_etudiant": e_id},
        headers=admin_headers,
    )
    assert ass.status_code == 201, ass.text

    # History endpoints
    assert client.get(f"/history/bureaux?club={c_id}", headers=etud_headers).status_code == 200

    # Audit endpoint restricted to ADMIN/RVE (ETUDIANT forbidden)
    assert client.get("/audit", headers=etud_headers).status_code == 403
    aud = client.get("/audit?table=club", headers=rve_headers)
    assert aud.status_code == 200, aud.text
    assert aud.json()["total"] >= 1

    # Archive endpoint idempotent (ETUDIANT forbidden, RVE allowed)
    assert client.post("/archive/run?annee=2023", headers=etud_headers).status_code == 403
    arch1 = client.post("/archive/run?annee=2023", headers=rve_headers)
    assert arch1.status_code == 200, arch1.text
    assert arch1.json()["nouvelles_archives"] >= 1
    arch2 = client.post("/archive/run?annee=2023", headers=rve_headers)
    assert arch2.status_code == 200
    assert arch2.json()["nouvelles_archives"] == 0
    assert act_id > 0
