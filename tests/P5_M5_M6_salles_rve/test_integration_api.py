"""Tests d'intégration HTTP réels (FastAPI TestClient + PostgreSQL 15 — ZÉRO mock).

Prérequis :
    - PostgreSQL 15 actif sur localhost:5432 avec scripts P1 (01_, 02_) et P5 (40_-43_)
    - httpx installé (pip install httpx)

Exécution :
    python -m unittest tests/P5_M5_M6_salles_rve/test_integration_api.py -v
"""

from __future__ import annotations

import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[2] / "backend"
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

from fastapi.testclient import TestClient  # noqa: E402

from modules.P5_M5_M6_salles_rve.app import app  # noqa: E402


class TestP5IntegrationLive(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.client = TestClient(app)
        actors = cls.client.get("/validation/actors").json()
        cls.rve_id = next(a["id_utilisateur"] for a in actors if a["role_code"] == "RVE")
        cls.admin_id = next(a["id_utilisateur"] for a in actors if a["role_code"] == "ADMINISTRATION")
        cls.pres_id = next(a["id_utilisateur"] for a in actors if a["role_code"] == "PRESIDENT")

        # Trouver une salle avec au moins 1 réservation ACCEPTEE future
        rooms = cls.client.get("/rooms?limit=50").json()["items"]
        cls.booked_room = next(r for r in rooms if r["nb_reservations_acceptees"] > 0 and r["etat"] == "DISPONIBLE")

    def test_health_connected(self) -> None:
        res = self.client.get("/health")
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertEqual(body["status"], "ok")
        self.assertEqual(body["database"], "connected")

    def test_summary_kpis_from_postgres(self) -> None:
        res = self.client.get("/rooms/summary")
        self.assertEqual(res.status_code, 200)
        body = res.json()
        self.assertGreaterEqual(body["salles_total"], 12)
        self.assertIn("conflits_potentiels", body)

    def test_rbac_blocks_missing_header_401(self) -> None:
        res = self.client.post("/rooms", json={"nom": "NoAuth", "id_batiment": 1, "capacite": 10})
        self.assertEqual(res.status_code, 401)

    def test_rbac_blocks_president_creating_room_403(self) -> None:
        res = self.client.post(
            "/rooms",
            headers={"X-User-Id": str(self.pres_id)},
            json={"nom": "Forbidden", "id_batiment": 1, "capacite": 10},
        )
        self.assertEqual(res.status_code, 403)
        self.assertIn("SALLE_GERER", res.json()["detail"])

    def test_room_crud_lifecycle_and_cleanup(self) -> None:
        unique_name = f"Salle IntTest {int(datetime.now(timezone.utc).timestamp())}"
        created = self.client.post(
            "/rooms",
            headers={"X-User-Id": str(self.admin_id)},
            json={"nom": unique_name, "id_batiment": 1, "capacite": 42, "equipements": ["wifi"]},
        )
        self.assertEqual(created.status_code, 201)
        room_id = created.json()["id_salle"]
        try:
            patched = self.client.patch(
                f"/rooms/{room_id}",
                headers={"X-User-Id": str(self.admin_id)},
                json={"capacite": 55},
            )
            self.assertEqual(patched.status_code, 200)
            self.assertEqual(patched.json()["capacite"], 55)
        finally:
            deleted = self.client.delete(
                f"/rooms/{room_id}",
                headers={"X-User-Id": str(self.admin_id)},
            )
            self.assertEqual(deleted.status_code, 204)

    def test_db_trigger_blocks_maintenance_on_booked_room_409(self) -> None:
        res = self.client.patch(
            f"/rooms/{self.booked_room['id_salle']}",
            headers={"X-User-Id": str(self.admin_id)},
            json={"etat": "MAINTENANCE"},
        )
        self.assertEqual(res.status_code, 409)
        self.assertEqual(res.json()["sqlstate"], "23P01")

    def test_db_trigger_blocks_capacity_shrink_on_booked_room_409(self) -> None:
        res = self.client.patch(
            f"/rooms/{self.booked_room['id_salle']}",
            headers={"X-User-Id": str(self.admin_id)},
            json={"capacite": 1},
        )
        self.assertEqual(res.status_code, 409)
        self.assertEqual(res.json()["sqlstate"], "23P01")

    def test_db_trigger_blocks_overlapping_unavailability_409(self) -> None:
        # Trouver une réservation ACCEPTEE existante
        res_list = self.client.get("/reservations?statut=ACCEPTEE&limit=1").json()["items"]
        booked = res_list[0]
        res = self.client.post(
            f"/rooms/{booked['id_salle']}/unavailabilities",
            headers={"X-User-Id": str(self.admin_id)},
            json={"debut": booked["debut"], "fin": booked["fin"], "motif": "Test trigger conflit"},
        )
        self.assertEqual(res.status_code, 409)
        self.assertEqual(res.json()["sqlstate"], "23P01")

    def test_notifications_require_auth_401(self) -> None:
        res = self.client.get("/notifications")
        self.assertEqual(res.status_code, 401)

    def test_notifications_block_idor_403(self) -> None:
        res = self.client.get(
            f"/notifications?id_utilisateur={self.rve_id}",
            headers={"X-User-Id": str(self.pres_id)},
        )
        self.assertEqual(res.status_code, 403)

    def test_notifications_allow_owner_200(self) -> None:
        res = self.client.get(
            f"/notifications?id_utilisateur={self.rve_id}",
            headers={"X-User-Id": str(self.rve_id)},
        )
        self.assertEqual(res.status_code, 200)
        self.assertIn("unread_count", res.json())

    def test_rve_refusal_without_comment_422(self) -> None:
        queue = self.client.get("/validation/queue").json()
        self.assertGreater(len(queue), 0)
        res = self.client.post(
            f"/validation/{queue[0]['id_activite']}/decision",
            headers={"X-User-Id": str(self.rve_id)},
            json={"decision": "REFUSEE", "commentaire": "   "},
        )
        self.assertEqual(res.status_code, 422)

    def test_csv_exports_return_200(self) -> None:
        occ = self.client.get("/rooms/occupancy/export.csv")
        self.assertEqual(occ.status_code, 200)
        self.assertIn("taux_occupation_pct", occ.text)
        plan = self.client.get("/rooms/planning/export.csv")
        self.assertEqual(plan.status_code, 200)
        self.assertIn("type_evenement", plan.text)

    def test_available_rooms_endpoint_validates_dates(self) -> None:
        start = datetime.now(timezone.utc) + timedelta(days=60)
        end = start - timedelta(hours=1)
        res = self.client.get(
            "/rooms/available",
            params={"from": start.isoformat(), "to": end.isoformat(), "capacity": 10},
        )
        self.assertEqual(res.status_code, 422)


if __name__ == "__main__":
    unittest.main()
