"""Tests d'acceptation API — Module M1 (Auth, RBAC, Verrouillage, RLS, Anti-SQLi)."""

from uuid import uuid4

from fastapi.testclient import TestClient

from core.database import get_pool
from core.rate_limit import login_rate_limiter
from core.security import hash_password
from main import app

client = TestClient(app)


def _create_user_directly(login: str, password: str, role_code: str, actif: bool = True) -> int:
    with get_pool().connection() as conn:
        out = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, %s, NULL, NULL, NULL)",
            (login, hash_password(password), f"{login}@test.enset.ma", role_code),
        ).fetchone()
        uid = out["p_id_utilisateur"]
        if not actif:
            conn.execute("UPDATE utilisateur SET actif = false WHERE id_utilisateur = %s", (uid,))
        conn.commit()
        return uid


def test_login_logout_refresh_and_no_hash_leaked():
    login_rate_limiter.reset()
    suffix = uuid4().hex[:8]
    username = f"m1_admin_{suffix}"
    password = "StrongPass@2026"
    _create_user_directly(username, password, "ADMIN")

    resp = client.post("/auth/login", json={"login": username, "password": password})
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert "access_token" in body and "refresh_token" in body
    assert "mot_de_passe_hash" not in body["user"]
    assert body["user"]["role_code"] == "ADMIN"

    # Refresh rotation
    ref = client.post("/auth/refresh", json={"refresh_token": body["refresh_token"]})
    assert ref.status_code == 200, ref.text
    new_refresh = ref.json()["refresh_token"]
    assert new_refresh != body["refresh_token"]

    # Reusing old refresh token fails
    reuse = client.post("/auth/refresh", json={"refresh_token": body["refresh_token"]})
    assert reuse.status_code == 401

    # Logout invalidates new refresh token
    out = client.post("/auth/logout", json={"refresh_token": new_refresh})
    assert out.status_code == 200
    after_out = client.post("/auth/refresh", json={"refresh_token": new_refresh})
    assert after_out.status_code == 401


def test_lockout_after_5_failed_attempts_and_inactive_blocked():
    login_rate_limiter.reset()
    suffix = uuid4().hex[:8]
    u_lock = f"m1_lock_{suffix}"
    u_inact = f"m1_inact_{suffix}"
    _create_user_directly(u_lock, "Secret@2026", "ETUDIANT", actif=True)
    _create_user_directly(u_inact, "Secret@2026", "ETUDIANT", actif=False)

    # Inactive user cannot log in
    r_inact = client.post("/auth/login", json={"login": u_inact, "password": "Secret@2026"})
    assert r_inact.status_code == 403

    # 5 bad passwords trigger 423 Locked on 6th attempt even with right password
    for _ in range(5):
        r = client.post("/auth/login", json={"login": u_lock, "password": "WrongPassword"})
        assert r.status_code == 401

    r_locked = client.post("/auth/login", json={"login": u_lock, "password": "Secret@2026"})
    assert r_locked.status_code == 423


def test_sql_injection_on_login_is_harmless():
    login_rate_limiter.reset()
    r = client.post("/auth/login", json={"login": "admin' OR '1'='1", "password": "' OR '1'='1"})
    assert r.status_code == 401


def test_president_rls_isolation_across_clubs():
    login_rate_limiter.reset()
    suffix = uuid4().hex[:8]

    with get_pool().connection() as conn:
        c1 = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Technique', 'ACTIF') RETURNING id_club",
            (f"Club RLS A {suffix}", f"RLSA{suffix[:4]}"),
        ).fetchone()["id_club"]
        c2 = conn.execute(
            "INSERT INTO club (nom, sigle, domaine, etat) VALUES (%s, %s, 'Culturel', 'ACTIF') RETURNING id_club",
            (f"Club RLS B {suffix}", f"RLSB{suffix[:4]}"),
        ).fetchone()["id_club"]
        etud = conn.execute(
            """
            INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
            VALUES (%s, 'Pres', 'Rls', 'GI', 2, %s) RETURNING id_etudiant
            """,
            (f"RLS{suffix[:8]}", f"pres.rls.{suffix}@enset.ma"),
        ).fetchone()["id_etudiant"]
        conn.execute(
            "INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut) VALUES (%s, %s, 'Président', CURRENT_DATE)",
            (etud, c1),
        )
        u_pres = conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, 'PRESIDENT', %s, NULL, NULL)",
            (f"pres_rls_{suffix}", hash_password("PresPass@2026"), f"pres_rls_{suffix}@enset.ma", etud),
        ).fetchone()["p_id_utilisateur"]
        conn.commit()
        assert u_pres > 0

    tok = client.post("/auth/login", json={"login": f"pres_rls_{suffix}", "password": "PresPass@2026"}).json()["access_token"]
    headers = {"Authorization": f"Bearer {tok}"}

    # Can read own club
    assert client.get(f"/clubs/{c1}", headers=headers).status_code == 200
    # Cannot read or modify other club due to PostgreSQL RLS
    assert client.get(f"/clubs/{c2}", headers=headers).status_code == 404
    assert client.patch(f"/clubs/{c2}", json={"description": "hacked"}, headers=headers).status_code == 404
    # Cannot access ADMIN /users route
    assert client.get("/users", headers=headers).status_code == 403
