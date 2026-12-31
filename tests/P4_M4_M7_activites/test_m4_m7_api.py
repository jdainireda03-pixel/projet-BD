"""Tests d'acceptation API — Modules M4 & M7 (Activités, Calendrier, Bilans, Présences)."""

from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.security import create_access_token, hash_password
from main import app

client = TestClient(app)


def _user_headers(role_code: str, club_id: int | None = None) -> tuple[int, dict[str, str]]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, %s, NULL, NULL, NULL)",
            (f"p4_{role_code.lower()}_{suffix}", hash_password("Pass@2026!"), f"p4.{suffix}@enset.ma", role_code),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    return uid, {"Authorization": f"Bearer {create_access_token(uid, role_code, club_id)}"}


def test_activity_lifecycle_calendar_report_and_attendance():
    suffix = uuid4().hex[:6]
    with get_pool().connection() as conn:
        club_id = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Technique', 'ACTIF') RETURNING id_club",
            (f"Club P4 API {suffix}", f"P4A{suffix}"),
        ).fetchone()["id_club"]
        type_id = conn.execute("SELECT id_type FROM type_activite ORDER BY id_type LIMIT 1").fetchone()["id_type"]
        bat_id = conn.execute(
            "INSERT INTO batiment (nom, code) VALUES (%s, %s) RETURNING id_batiment",
            (f"Bat P4 {suffix}", f"B4{suffix[:4]}"),
        ).fetchone()["id_batiment"]
        salle_id = conn.execute(
            "INSERT INTO salle (nom, id_batiment, capacite, etat) VALUES (%s, %s, 100, 'DISPONIBLE') RETURNING id_salle",
            (f"Salle P4 {suffix}", bat_id),
        ).fetchone()["id_salle"]
        etud_id = conn.execute(
            """
            INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
            VALUES (%s, 'Att', 'Student', 'GI', 2, %s) RETURNING id_etudiant
            """,
            (f"P4E{suffix}", f"p4e.{suffix}@enset.ma"),
        ).fetchone()["id_etudiant"]
        conn.commit()

    pres_id, pres_headers = _user_headers("PRESIDENT", club_id)
    _, rve_headers = _user_headers("RVE")

    # 1. Create BROUILLON activity
    r_create = client.post(
        "/activities",
        json={
            "id_club": club_id,
            "id_type": type_id,
            "titre": f"Atelier P4 API {suffix}",
            "date_debut": "2027-02-10T09:00:00",
            "date_fin": "2027-02-10T12:00:00",
            "nb_participants_prevus": 40,
            "budget_prevu": "1500.00",
        },
        headers=pres_headers,
    )
    assert r_create.status_code == 201, r_create.text
    act_id = r_create.json()["id_activite"]

    # 2. Submit without room fails (422)
    r_sub_fail = client.post(f"/activities/{act_id}/submit", headers=pres_headers)
    assert r_sub_fail.status_code == 422

    # 3. Create reservation & submit -> SOUMISE
    with get_pool().connection() as conn:
        conn.execute(
            """
            INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
            VALUES (%s, %s, '2027-02-10 09:00:00', '2027-02-10 12:00:00', 'ACCEPTEE', %s)
            """,
            (salle_id, act_id, pres_id),
        )
        conn.commit()

    r_sub = client.post(f"/activities/{act_id}/submit", headers=pres_headers)
    assert r_sub.status_code == 200, r_sub.text
    assert r_sub.json()["etat"] == "SOUMISE"

    # 4. Calendar includes event with room
    cal = client.get(f"/calendar?club={club_id}", headers=pres_headers)
    assert cal.status_code == 200
    events = [e for e in cal.json() if e["id"] == str(act_id)]
    assert len(events) == 1
    assert events[0]["extendedProps"]["salle"] == f"Salle P4 {suffix}"

    # 5. Report before REALISEE fails (422 RG8)
    r_rep_fail = client.put(
        f"/activities/{act_id}/report",
        json={"nb_participants_reels": 35, "budget_reel": "1400.00", "synthese": "Too early"},
        headers=pres_headers,
    )
    assert r_rep_fail.status_code == 422

    # 6. Validate (RVE via P5 procedure), realize, save report + attendance, close
    r_dec = client.post(
        f"/validation/{act_id}/decision",
        json={"decision": "VALIDEE", "commentaire": "OK P4"},
        headers=rve_headers,
    )
    assert r_dec.status_code == 200, r_dec.text

    r_real = client.post(f"/activities/{act_id}/realize", headers=pres_headers)
    assert r_real.status_code == 200
    assert r_real.json()["etat"] == "REALISEE"

    r_rep = client.put(
        f"/activities/{act_id}/report",
        json={"nb_participants_reels": 38, "budget_reel": "1350.00", "synthese": "Très bien", "note_satisfaction": "9.0"},
        headers=pres_headers,
    )
    assert r_rep.status_code == 200, r_rep.text

    r_att = client.post(
        f"/activities/{act_id}/attendance",
        json={"entries": [{"id_etudiant": etud_id, "present": True}]},
        headers=pres_headers,
    )
    assert r_att.status_code == 201

    r_close = client.post(f"/activities/{act_id}/close", headers=rve_headers)
    assert r_close.status_code == 200
    assert r_close.json()["etat"] == "CLOTUREE"

    # 7. Editing report after CLOTUREE blocked (422 RG9)
    r_rep_locked = client.put(
        f"/activities/{act_id}/report",
        json={"synthese": "Modif interdite"},
        headers=pres_headers,
    )
    assert r_rep_locked.status_code == 422
