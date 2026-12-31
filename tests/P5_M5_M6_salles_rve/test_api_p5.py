"""Tests unitaires API P5 (schemas Pydantic + mapping SQLSTATE -> HTTP + routes FastAPI).

Exécutables sans serveur PostgreSQL :
    python -m unittest tests/P5_M5_M6_salles_rve/test_api_p5.py -v
"""

from __future__ import annotations

import asyncio
import sys
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import ModuleType, SimpleNamespace

BACKEND_DIR = Path(__file__).resolve().parents[2] / "backend"
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

# Permet d'exécuter les tests unitaires même si psycopg n'est pas installé localement
try:
    import psycopg  # noqa: F401
except ModuleNotFoundError:
    fake_psycopg = ModuleType("psycopg")
    fake_psycopg.Connection = object
    fake_psycopg.Error = type("Error", (Exception,), {})
    fake_conninfo = ModuleType("psycopg.conninfo")
    fake_conninfo.make_conninfo = lambda **kwargs: ""
    fake_rows = ModuleType("psycopg.rows")
    fake_rows.dict_row = object()
    fake_types = ModuleType("psycopg.types")
    fake_types_json = ModuleType("psycopg.types.json")
    fake_types_json.Jsonb = lambda value: value
    fake_pool = ModuleType("psycopg_pool")
    fake_pool.ConnectionPool = object
    sys.modules.update({
        "psycopg": fake_psycopg,
        "psycopg.conninfo": fake_conninfo,
        "psycopg.rows": fake_rows,
        "psycopg.types": fake_types,
        "psycopg.types.json": fake_types_json,
        "psycopg_pool": fake_pool,
    })

from pydantic import ValidationError  # noqa: E402

from modules.P5_M5_M6_salles_rve.app import app  # noqa: E402
from modules.P5_M5_M6_salles_rve.errors import SQLSTATE_TO_STATUS, psycopg_exception_handler  # noqa: E402
from modules.P5_M5_M6_salles_rve.schemas import (  # noqa: E402
    ReservationCreate,
    RoomCreate,
    UnavailabilityCreate,
    ValidationDecisionCreate,
    to_utc_naive,
)


class TestP5Schemas(unittest.TestCase):
    def test_refusal_without_comment_is_rejected(self) -> None:
        with self.assertRaises(ValidationError):
            ValidationDecisionCreate(decision="REFUSEE", commentaire=None, id_validateur=1)

    def test_refusal_with_blank_comment_is_rejected(self) -> None:
        with self.assertRaises(ValidationError):
            ValidationDecisionCreate(decision="REFUSEE", commentaire="   ", id_validateur=1)

    def test_refusal_with_comment_is_valid(self) -> None:
        payload = ValidationDecisionCreate(
            decision="REFUSEE",
            commentaire="Budget incomplet.",
            id_validateur=2,
        )
        self.assertEqual(payload.decision, "REFUSEE")
        self.assertEqual(payload.commentaire, "Budget incomplet.")

    def test_validation_without_comment_is_valid(self) -> None:
        payload = ValidationDecisionCreate(decision="VALIDEE", id_validateur=2)
        self.assertEqual(payload.decision, "VALIDEE")

    def test_reservation_end_must_be_after_start(self) -> None:
        with self.assertRaises(ValidationError):
            ReservationCreate(
                id_activite=1,
                id_salle=1,
                debut=datetime(2026, 6, 1, 12, 0),
                fin=datetime(2026, 6, 1, 10, 0),
                demande_par=1,
            )

    def test_unavailability_end_must_be_after_start(self) -> None:
        with self.assertRaises(ValidationError):
            UnavailabilityCreate(
                debut=datetime(2026, 6, 1, 10, 0),
                fin=datetime(2026, 6, 1, 10, 0),
                motif="Travaux",
            )

    def test_room_capacity_must_be_positive(self) -> None:
        with self.assertRaises(ValidationError):
            RoomCreate(nom="Salle Test", id_batiment=1, capacite=0)

    def test_to_utc_naive_converts_aware_datetime(self) -> None:
        aware = datetime(2026, 12, 25, 11, 0, tzinfo=timezone(timedelta(hours=1)))
        normalized = to_utc_naive(aware)
        self.assertIsNone(normalized.tzinfo)
        self.assertEqual(normalized, datetime(2026, 12, 25, 10, 0))

    def test_reservation_create_normalizes_utc(self) -> None:
        payload = ReservationCreate(
            id_activite=1,
            id_salle=1,
            debut=datetime(2026, 12, 25, 10, 0, tzinfo=timezone(timedelta(hours=1))),
            fin=datetime(2026, 12, 25, 12, 0, tzinfo=timezone(timedelta(hours=1))),
        )
        self.assertIsNone(payload.debut.tzinfo)
        self.assertEqual(payload.debut.hour, 9)
        self.assertEqual(payload.fin.hour, 11)


class TestP5ErrorMapping(unittest.TestCase):
    def test_sqlstate_codes_mapped_correctly(self) -> None:
        self.assertEqual(SQLSTATE_TO_STATUS["23P01"], 409)
        self.assertEqual(SQLSTATE_TO_STATUS["40001"], 409)
        self.assertEqual(SQLSTATE_TO_STATUS["40P01"], 409)
        self.assertEqual(SQLSTATE_TO_STATUS["42501"], 403)
        self.assertEqual(SQLSTATE_TO_STATUS["23514"], 422)
        self.assertEqual(SQLSTATE_TO_STATUS["22023"], 422)
        self.assertEqual(SQLSTATE_TO_STATUS["P0002"], 404)

    def test_exception_handler_returns_409_on_exclusion_violation(self) -> None:
        fake_exc = SimpleNamespace(
            sqlstate="23P01",
            diag=SimpleNamespace(message_primary="Conflit de réservation sur le créneau."),
        )
        response = asyncio.run(psycopg_exception_handler(None, fake_exc))  # type: ignore[arg-type]
        self.assertEqual(response.status_code, 409)
        self.assertIn(b"Conflit de r", response.body)


class TestP5Routes(unittest.TestCase):
    def test_expected_routes_are_registered(self) -> None:
        routes = {(method, route.path) for route in app.routes for method in getattr(route, "methods", set())}
        expected = [
            ("GET", "/health"),
            ("GET", "/rooms/summary"),
            ("GET", "/rooms/buildings"),
            ("POST", "/rooms/buildings"),
            ("DELETE", "/rooms/buildings/{building_id}"),
            ("GET", "/rooms"),
            ("POST", "/rooms"),
            ("PATCH", "/rooms/{room_id}"),
            ("DELETE", "/rooms/{room_id}"),
            ("GET", "/rooms/available"),
            ("GET", "/rooms/planning"),
            ("GET", "/rooms/planning/export.csv"),
            ("GET", "/rooms/occupancy"),
            ("GET", "/rooms/occupancy/export.csv"),
            ("POST", "/rooms/{room_id}/unavailabilities"),
            ("DELETE", "/rooms/unavailabilities/{unavail_id}"),
            ("GET", "/reservations/activities"),
            ("GET", "/reservations"),
            ("POST", "/reservations"),
            ("PATCH", "/reservations/{reservation_id}/accept"),
            ("PATCH", "/reservations/{reservation_id}/reject"),
            ("PATCH", "/reservations/{reservation_id}/cancel"),
            ("GET", "/validation/actors"),
            ("GET", "/validation/queue"),
            ("GET", "/validation/history"),
            ("POST", "/validation/{activity_id}/examine"),
            ("POST", "/validation/{activity_id}/decision"),
            ("GET", "/notifications"),
            ("PATCH", "/notifications/{notification_id}/read"),
            ("PATCH", "/notifications/read-all"),
        ]
        for pair in expected:
            self.assertIn(pair, routes, f"Route manquante : {pair}")


if __name__ == "__main__":
    unittest.main()
