"""Tests d'acceptation bout-en-bout : comptes auto, rôles dynamiques, réactivation, RLS P5/BUREAU et garde-fous."""

from datetime import date, timedelta
from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.rate_limit import login_rate_limiter
from core.security import create_access_token, hash_password
from main import app

client = TestClient(app)


def _admin_headers() -> tuple[int, dict[str, str]]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, 'ADMIN', NULL, NULL, NULL)",
            (f"e2e_adm_{suffix}", hash_password("Admin@2026!"), f"e2e_adm_{suffix}@enset.ma"),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    return uid, {"Authorization": f"Bearer {create_access_token(uid, 'ADMIN', None)}"}


def _rve_headers() -> tuple[int, dict[str, str]]:
    suffix = uuid4().hex[:8]
    with get_pool().connection() as conn:
        uid = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, 'RVE', NULL, NULL, NULL)",
            (f"e2e_rve_{suffix}", hash_password("Rve@2026!"), f"e2e_rve_{suffix}@enset.ma"),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
    return uid, {"Authorization": f"Bearer {create_access_token(uid, 'RVE', None)}"}


def test_student_auto_account_dynamic_roles_live_rls_and_reactivation():
    login_rate_limiter.reset()
    admin_id, admin_h = _admin_headers()
    suffix = uuid4().hex[:6]

    # 1. Créer 2 clubs actifs et ouvrir un mandat EN_COURS dans chacun
    c1 = client.post(
        "/clubs",
        json={"nom": f"Club Alpha {suffix}", "sigle": f"A{suffix[:4]}", "domaine": "Technique", "etat": "ACTIF"},
        headers=admin_h,
    ).json()["id_club"]
    c2 = client.post(
        "/clubs",
        json={"nom": f"Club Beta {suffix}", "sigle": f"B{suffix[:4]}", "domaine": "Culturel", "etat": "ACTIF"},
        headers=admin_h,
    ).json()["id_club"]

    d1 = (date.today() - timedelta(days=10)).isoformat()
    d2 = (date.today() + timedelta(days=200)).isoformat()
    m1 = client.post(f"/clubs/{c1}/mandates", json={"date_debut": d1, "date_fin": d2}, headers=admin_h).json()["id_mandat"]
    m2 = client.post(f"/clubs/{c2}/mandates", json={"date_debut": d1, "date_fin": d2}, headers=admin_h).json()["id_mandat"]

    with get_pool().connection() as conn:
        poste_pres = conn.execute("SELECT id_poste FROM poste WHERE libelle = 'Président'").fetchone()["id_poste"]
        poste_tres = conn.execute("SELECT id_poste FROM poste WHERE libelle = 'Trésorier'").fetchone()["id_poste"]
        type_id = conn.execute("SELECT id_type FROM type_activite ORDER BY id_type LIMIT 1").fetchone()["id_type"]

    # 2. Ajouter un étudiant avec un e-mail long (> 60 caractères) -> compte créé automatiquement
    cne = f"R{suffix.upper()}99"
    email = f"prenom.tres.long.etudiant.enset.mohammedia.{suffix}@etu.enset-media.ac.ma"
    assert len(email) > 60

    r_stud = client.post(
        "/students",
        json={
            "cne_massar": cne,
            "nom": "Alaoui",
            "prenom": "Yassine",
            "filiere": "Génie Informatique",
            "annee_etude": 3,
            "email": email,
        },
        headers=admin_h,
    )
    assert r_stud.status_code == 201, r_stud.text
    stud_id = r_stud.json()["id_etudiant"]
    assert r_stud.json()["role_code"] == "ETUDIANT"

    # 3. Connexion avec e-mail (insensible à la casse) + ENSET@<cne> -> doit_changer_mdp = True
    r_login = client.post("/auth/login", json={"login": email.upper(), "password": f"ENSET@{cne}"})
    assert r_login.status_code == 200, r_login.text
    login_body = r_login.json()
    assert login_body["user"]["role_code"] == "ETUDIANT"
    assert login_body["user"]["doit_changer_mdp"] is True
    assert login_body["user"]["id_etudiant"] == stud_id
    stud_token = login_body["access_token"]
    stud_h = {"Authorization": f"Bearer {stud_token}"}

    # Un étudiant ne voit que sa propre fiche dans /students
    st_list = client.get("/students", headers=stud_h)
    assert st_list.status_code == 200
    assert [s["id_etudiant"] for s in st_list.json()["items"]] == [stud_id]

    # Changer le mot de passe : même mot de passe refusé (422), nouveau accepté et clear doit_changer_mdp
    assert client.post(
        "/auth/change-password",
        json={"current_password": f"ENSET@{cne}", "new_password": f"ENSET@{cne}"},
        headers=stud_h,
    ).status_code == 422
    assert client.post(
        "/auth/change-password",
        json={"current_password": f"ENSET@{cne}", "new_password": "NewSecurePassword@2026"},
        headers=stud_h,
    ).status_code == 200
    assert client.get("/auth/me", headers=stud_h).json()["doit_changer_mdp"] is False

    # 4. Inscrire l'étudiant aux 2 clubs puis l'affecter Trésorier du club 1 -> promotion automatique BUREAU + RLS club 1 !
    adh1 = client.post(
        f"/clubs/{c1}/members",
        json={"id_etudiant": stud_id, "date_debut": d1},
        headers=admin_h,
    ).json()["id_adhesion"]
    client.post(f"/clubs/{c2}/members", json={"id_etudiant": stud_id, "date_debut": d1}, headers=admin_h)

    r_bur = client.post(
        f"/mandates/{m1}/members",
        json={"id_poste": poste_tres, "id_etudiant": stud_id},
        headers=admin_h,
    )
    assert r_bur.status_code == 201, r_bur.text

    # SANS SE RECONNECTER (même JWT !), le rôle passe à BUREAU et est isolé au club 1
    me_bur = client.get("/auth/me", headers=stud_h).json()
    assert me_bur["role_code"] == "BUREAU"
    assert me_bur["club_ids"] == [c1]
    assert client.get(f"/clubs/{c1}", headers=stud_h).status_code == 200
    assert client.get(f"/clubs/{c2}", headers=stud_h).status_code == 404
    assert client.get(f"/documents/trombinoscope/club/{c2}", headers=stud_h).status_code == 403

    # Créer une activité dans club 2 en tant qu'admin, puis vérifier que BUREAU club 1 ne la voit pas dans P5 /reservations/activities !
    act_c2 = client.post(
        "/activities",
        json={
            "id_club": c2,
            "id_type": type_id,
            "titre": f"Act Club 2 {suffix}",
            "date_debut": "2027-05-10T10:00:00",
            "date_fin": "2027-05-10T12:00:00",
            "nb_participants_prevus": 20,
            "budget_prevu": "500.00",
        },
        headers=admin_h,
    ).json()["id_activite"]
    p5_acts = client.get("/reservations/activities", headers=stud_h)
    assert p5_acts.status_code == 200
    assert all(a["id_club"] == c1 for a in p5_acts.json())
    assert act_c2 not in [a["id_activite"] for a in p5_acts.json()]

    # 5. Promouvoir l'étudiant Président du club 1 -> rôle PRESIDENT en direct
    r_pres = client.post(
        f"/mandates/{m1}/members",
        json={"id_poste": poste_pres, "id_etudiant": stud_id},
        headers=admin_h,
    )
    assert r_pres.status_code == 201, r_pres.text
    me_pres = client.get("/auth/me", headers=stud_h).json()
    assert me_pres["role_code"] == "PRESIDENT"
    assert me_pres["club_id"] == c1

    # Un étudiant ne peut pas être simultanément président d'un 2e club
    r_double_pres = client.post(
        f"/mandates/{m2}/members",
        json={"id_poste": poste_pres, "id_etudiant": stud_id},
        headers=admin_h,
    )
    assert r_double_pres.status_code == 422

    # Garde-fous PRESIDENT : interdit de gérer /students, /ade, /sponsors, supprimer un club ou changer son statut
    assert client.post(
        "/students",
        json={"cne_massar": f"NO{suffix}", "nom": "X", "prenom": "Y", "filiere": "GI", "annee_etude": 1, "email": f"no.{suffix}@enset.ma"},
        headers=stud_h,
    ).status_code == 403
    assert client.delete(f"/clubs/{c1}", headers=stud_h).status_code == 403
    assert client.patch(f"/clubs/{c1}", json={"etat": "SUSPENDU"}, headers=stud_h).status_code == 403
    assert client.post(
        "/sponsors",
        json={"nom": "No", "prenom": "Pres", "email": f"nopres.{suffix}@enset.ma"},
        headers=stud_h,
    ).status_code == 403

    # 6. Réaffectation dynamique vers le club 2 : sortir du club 1 puis nommer Président du club 2
    r_leave = client.patch(f"/clubs/{c1}/members/{adh1}/leave", json={}, headers=admin_h)
    assert r_leave.status_code == 200, r_leave.text
    # Immédiatement rétrogradé ETUDIANT !
    assert client.get("/auth/me", headers=stud_h).json()["role_code"] == "ETUDIANT"

    # Nommé Président du club 2 -> même JWT passe LIVE sur le club 2 (et perd l'accès au club 1 !)
    r_pres2 = client.post(
        f"/mandates/{m2}/members",
        json={"id_poste": poste_pres, "id_etudiant": stud_id},
        headers=admin_h,
    )
    assert r_pres2.status_code == 201, r_pres2.text
    me_pres2 = client.get("/auth/me", headers=stud_h).json()
    assert me_pres2["role_code"] == "PRESIDENT"
    assert me_pres2["club_id"] == c2
    assert client.get(f"/clubs/{c2}", headers=stud_h).status_code == 200
    assert client.get(f"/clubs/{c1}", headers=stud_h).status_code == 404

    # 7. Clôture du mandat 2 -> rétrogradé ETUDIANT + adhesion.fonction remise à 'Membre'
    assert client.post(f"/mandates/{m2}/close", headers=admin_h).status_code == 200
    assert client.get("/auth/me", headers=stud_h).json()["role_code"] == "ETUDIANT"

    # 8. Synchronisation de l'e-mail sur modification de la fiche étudiant
    new_email = f"yassine.alaoui.updated.{suffix}@etu.enset-media.ac.ma"
    r_upd = client.patch(f"/students/{stud_id}", json={"email": new_email}, headers=admin_h)
    assert r_upd.status_code == 200
    r_login_new = client.post("/auth/login", json={"login": new_email, "password": "NewSecurePassword@2026"})
    assert r_login_new.status_code == 200

    # 9. Désactivation -> compte bloqué + réactivation -> compte rétabli
    assert client.delete(f"/students/{stud_id}", headers=admin_h).status_code == 204
    assert client.post("/auth/login", json={"login": new_email, "password": "NewSecurePassword@2026"}).status_code == 403
    # Visible via ?actif=false
    inactives = client.get(f"/students?actif=false&q={cne}", headers=admin_h).json()["items"]
    assert any(s["id_etudiant"] == stud_id for s in inactives)

    # Réactivation via POST /students/{id}/reactivate
    r_react = client.post(f"/students/{stud_id}/reactivate", headers=admin_h)
    assert r_react.status_code == 200
    assert r_react.json()["actif"] is True
    assert client.post("/auth/login", json={"login": new_email, "password": "NewSecurePassword@2026"}).status_code == 200

    # 10. Garde-fou admin : impossible de se désactiver soi-même, et réinitialisation du mot de passe étudiant fonctionne
    assert client.patch(f"/users/{admin_id}", json={"actif": False}, headers=admin_h).status_code == 422
    stud_uid = r_login_new.json()["user"]["id_utilisateur"]
    assert client.post(f"/users/{stud_uid}/reset-initial-password", headers=admin_h).status_code == 200
    r_relog = client.post("/auth/login", json={"login": new_email, "password": f"ENSET@{cne}"})
    assert r_relog.status_code == 200
    assert r_relog.json()["user"]["doit_changer_mdp"] is True


def test_rve_refusal_releases_room_and_sponsor_auto_account():
    login_rate_limiter.reset()
    _, admin_h = _admin_headers()
    _, rve_h = _rve_headers()
    suffix = uuid4().hex[:6]

    # Auto-account sur création d'un parrain + suppression propre si jamais utilisé
    sp_email = f"parrain.auto.{suffix}@enset-media.ac.ma"
    sp = client.post(
        "/sponsors",
        json={"nom": "Berrada", "prenom": "Karim", "civilite": "M.", "email": sp_email},
        headers=admin_h,
    )
    assert sp.status_code == 201, sp.text
    sp_id = sp.json()["id_parrain"]

    # Peut être supprimé physiquement tant que le compte auto-créé n'a jamais servi
    assert client.delete(f"/sponsors/{sp_id}", headers=admin_h).status_code == 204

    # Créer un second parrain et vérifier la connexion
    sp2_email = f"parrain.login.{suffix}@enset-media.ac.ma"
    assert client.post(
        "/sponsors",
        json={"nom": "Fassi", "prenom": "Nadia", "civilite": "Mme", "email": sp2_email},
        headers=admin_h,
    ).status_code == 201
    r_sp_login = client.post("/auth/login", json={"login": sp2_email, "password": "ENSET@Parrain"})
    assert r_sp_login.status_code == 200, r_sp_login.text
    assert r_sp_login.json()["user"]["role_code"] == "PARRAIN"
    assert r_sp_login.json()["user"]["doit_changer_mdp"] is True

    # Refus RVE libère la réservation de salle
    with get_pool().connection() as conn:
        club_id = conn.execute("SELECT id_club FROM club WHERE etat = 'ACTIF' ORDER BY id_club LIMIT 1").fetchone()["id_club"]
        type_id = conn.execute("SELECT id_type FROM type_activite ORDER BY id_type LIMIT 1").fetchone()["id_type"]
        salle_id = conn.execute("SELECT id_salle FROM salle WHERE etat = 'DISPONIBLE' AND capacite >= 30 ORDER BY id_salle LIMIT 1").fetchone()["id_salle"]

    act = client.post(
        "/activities",
        json={
            "id_club": club_id,
            "id_type": type_id,
            "titre": f"Act Refus Salle {suffix}",
            "date_debut": "2028-04-12T10:00:00",
            "date_fin": "2028-04-12T12:00:00",
            "nb_participants_prevus": 20,
            "budget_prevu": "800.00",
        },
        headers=admin_h,
    ).json()["id_activite"]

    res = client.post(
        "/reservations",
        json={
            "id_activite": act,
            "id_salle": salle_id,
            "debut": "2028-04-12T10:00:00",
            "fin": "2028-04-12T12:00:00",
        },
        headers=admin_h,
    )
    assert res.status_code == 201, res.text
    res_id = res.json()["id_reservation"]

    assert client.patch(f"/reservations/{res_id}/accept", json={}, headers=admin_h).status_code == 200
    assert client.post(f"/activities/{act}/submit", headers=admin_h).status_code == 200

    # Refus RVE -> libère la réservation (statut = ANNULEE)
    dec = client.post(
        f"/validation/{act}/decision",
        json={"decision": "REFUSEE", "commentaire": "Budget non justifié"},
        headers=rve_h,
    )
    assert dec.status_code == 200, dec.text

    res_after = client.get(f"/reservations/{res_id}", headers=admin_h).json()
    assert res_after["statut"] == "ANNULEE"
