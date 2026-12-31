"""Tests d'acceptation API — Module M2 (Clubs, Membres, CSV, Photo, ADE, Parrainages)."""

from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.security import create_access_token, hash_password
from main import app

client = TestClient(app)


def _admin_headers() -> dict[str, str]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, 'ADMIN', NULL, NULL, NULL)",
            (f"p2_adm_{suffix}", hash_password("Admin@2026!"), f"p2_adm_{suffix}@enset.ma"),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    token = create_access_token(uid, "ADMIN", None)
    return {"Authorization": f"Bearer {token}"}


def test_clubs_members_suspendu_and_duplicate():
    headers = _admin_headers()
    suffix = uuid4().hex[:6]

    r_actif = client.post(
        "/clubs",
        json={"nom": f"Club P2 API {suffix}", "sigle": f"P2A{suffix}", "domaine": "Technique", "etat": "ACTIF"},
        headers=headers,
    )
    assert r_actif.status_code == 201, r_actif.text
    club_id = r_actif.json()["id_club"]

    r_susp = client.post(
        "/clubs",
        json={"nom": f"Club P2 Susp {suffix}", "sigle": f"P2S{suffix}", "domaine": "Technique", "etat": "SUSPENDU"},
        headers=headers,
    )
    assert r_susp.status_code == 201
    susp_id = r_susp.json()["id_club"]

    r_stud = client.post(
        "/students",
        json={
            "cne_massar": f"M2T{suffix}",
            "nom": "Test",
            "prenom": "API",
            "filiere": "GI",
            "annee_etude": 2,
            "email": f"m2api.{suffix}@enset.ma",
        },
        headers=headers,
    )
    assert r_stud.status_code == 201, r_stud.text
    stud_id = r_stud.json()["id_etudiant"]

    # Add member to ACTIF club succeeds
    r_add = client.post(
        f"/clubs/{club_id}/members",
        json={"id_etudiant": stud_id, "fonction": "Membre", "date_debut": "2025-10-01"},
        headers=headers,
    )
    assert r_add.status_code == 201, r_add.text
    adh_id = r_add.json()["id_adhesion"]

    # Duplicate same date fails (409)
    r_dup = client.post(
        f"/clubs/{club_id}/members",
        json={"id_etudiant": stud_id, "fonction": "Membre", "date_debut": "2025-10-01"},
        headers=headers,
    )
    assert r_dup.status_code == 409

    # Add member to SUSPENDU club fails (422)
    r_bad = client.post(
        f"/clubs/{susp_id}/members",
        json={"id_etudiant": stud_id, "fonction": "Membre", "date_debut": "2025-10-01"},
        headers=headers,
    )
    assert r_bad.status_code == 422

    # Leave club
    r_leave = client.patch(
        f"/clubs/{club_id}/members/{adh_id}/leave",
        json={"date_fin": "2025-12-01"},
        headers=headers,
    )
    assert r_leave.status_code == 200
    assert r_leave.json()["date_fin"] == "2025-12-01"


def test_csv_import_and_photo_upload():
    headers = _admin_headers()
    suffix = uuid4().hex[:6]

    csv_body = (
        "cne_massar,nom,prenom,filiere,annee_etude,email,telephone,date_naissance\n"
        f"CSV1{suffix},NomA,PrenomA,GI,2,csv1.{suffix}@enset.ma,0600000001,2004-01-01\n"
        f"CSV1{suffix},NomA,PrenomA,GI,2,csv1.{suffix}@enset.ma,0600000001,2004-01-01\n"
    ).encode("utf-8")

    r_imp = client.post(
        "/students/import",
        files={"file": ("etudiants.csv", csv_body, "text/csv")},
        headers=headers,
    )
    assert r_imp.status_code == 200, r_imp.text
    res = r_imp.json()
    assert res["total"] == 2
    assert res["inseres"] == 1
    assert res["rejetes"] == 1

    # Find inserted student
    list_res = client.get(f"/students?q=CSV1{suffix}", headers=headers).json()
    stud_id = list_res["items"][0]["id_etudiant"]

    # Invalid file rejected with 415
    bad_up = client.post(
        f"/students/{stud_id}/photo",
        files={"file": ("evil.txt", b"not an image", "text/plain")},
        headers=headers,
    )
    assert bad_up.status_code == 415

    # Valid PNG header accepted
    png_bytes = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
    ok_up = client.post(
        f"/students/{stud_id}/photo",
        files={"file": ("avatar.png", png_bytes, "image/png")},
        headers=headers,
    )
    assert ok_up.status_code == 200, ok_up.text
    assert ok_up.json()["photo_path"].endswith(".png")


def test_ade_members_and_sponsorships():
    headers = _admin_headers()
    suffix = uuid4().hex[:6]

    ade = client.post(
        "/ade",
        json={
            "nom": f"ADE {suffix}",
            "annee_univ": "2025-2026",
            "date_debut": "2025-09-01",
            "date_fin": "2026-08-31",
        },
        headers=headers,
    ).json()

    stud = client.post(
        "/students",
        json={
            "cne_massar": f"ADE{suffix}",
            "nom": "Ade",
            "prenom": "Mem",
            "filiere": "GI",
            "annee_etude": 3,
            "email": f"ade.{suffix}@enset.ma",
        },
        headers=headers,
    ).json()

    m = client.post(
        f"/ade/{ade['id_ade']}/members",
        json={"id_etudiant": stud["id_etudiant"], "fonction": "Président", "date_debut": "2025-09-01"},
        headers=headers,
    )
    assert m.status_code == 201, m.text

    sp = client.post(
        "/sponsors",
        json={"nom": "Parrain", "prenom": f"Test{suffix}", "civilite": "M.", "email": f"par.{suffix}@enset.ma"},
        headers=headers,
    ).json()

    link = client.post(
        "/sponsors/sponsorships",
        json={"id_parrain": sp["id_parrain"], "id_ade": ade["id_ade"], "date_debut": "2025-09-01"},
        headers=headers,
    )
    assert link.status_code == 201, link.text
    assert link.json()["id_ade"] == ade["id_ade"]
