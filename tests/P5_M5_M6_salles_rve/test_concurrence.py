"""Test automatisé de concurrence P5 (M5) — 2 transactions simultanées en SERIALIZABLE.

Vérifie qu'entre deux sessions PostgreSQL qui acceptent en même temps deux réservations
chevauchantes sur la même salle :
  - EXACTEMENT UNE transaction réussit (statut ACCEPTEE)
  - L'AUTRE échoue proprement avec SQLSTATE 23P01 (exclusion_violation) ou 40001 (serialization_failure)

Exécution (nécessite PostgreSQL 15 lancé avec les scripts P1 + P4 + P5) :
    python tests/P5_M5_M6_salles_rve/test_concurrence.py
"""

from __future__ import annotations

import os
import sys
import threading
from concurrent.futures import ThreadPoolExecutor

import psycopg
from psycopg.conninfo import make_conninfo

CONNINFO = make_conninfo(
    host=os.getenv("POSTGRES_HOST", "localhost"),
    port=int(os.getenv("POSTGRES_PORT", "5432")),
    dbname=os.getenv("POSTGRES_DB", "parauniversitaire"),
    user=os.getenv("DB_RW_USER", os.getenv("POSTGRES_USER", "app_rw")),
    password=os.getenv("DB_RW_PASSWORD", os.getenv("POSTGRES_PASSWORD", "change_me_rw_password")),
)


def setup_test_data() -> tuple[int, int, int, int]:
    """Crée deux réservations EN_ATTENTE qui se chevauchent sur la même salle."""
    with psycopg.connect(CONNINFO, autocommit=True) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT id_salle FROM salle WHERE etat = 'DISPONIBLE' ORDER BY capacite DESC LIMIT 1")
            salle_id = cur.fetchone()[0]
            cur.execute("SELECT id_utilisateur FROM utilisateur ORDER BY id_utilisateur LIMIT 1")
            user_id = cur.fetchone()[0]
            cur.execute("SELECT id_activite FROM activite ORDER BY id_activite LIMIT 2")
            acts = [row[0] for row in cur.fetchall()]
            if len(acts) < 2:
                raise RuntimeError("Au moins 2 activités sont requises pour le test de concurrence.")

            slot_start = "2027-01-15 10:00:00"
            slot_end = "2027-01-15 12:00:00"

            # Nettoyage éventuel d'une exécution précédente
            cur.execute(
                "DELETE FROM reservation WHERE id_salle = %s AND debut = %s AND fin = %s",
                (salle_id, slot_start, slot_end),
            )

            cur.execute(
                """
                INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
                VALUES (%s, %s, %s, %s, 'EN_ATTENTE', %s)
                RETURNING id_reservation
                """,
                (salle_id, acts[0], slot_start, slot_end, user_id),
            )
            res_a = cur.fetchone()[0]

            cur.execute(
                """
                INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
                VALUES (%s, %s, %s, %s, 'EN_ATTENTE', %s)
                RETURNING id_reservation
                """,
                (salle_id, acts[1], slot_start, slot_end, user_id),
            )
            res_b = cur.fetchone()[0]

    return salle_id, res_a, res_b, user_id


def worker_accept(
    label: str,
    reservation_id: int,
    actor_id: int,
    barrier: threading.Barrier,
) -> tuple[str, str, str | None]:
    """Ouvre une connexion dédiée en SERIALIZABLE et tente d'accepter au signal commun."""
    with psycopg.connect(CONNINFO, autocommit=False) as conn:
        with conn.cursor() as cur:
            cur.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
            barrier.wait(timeout=10)
            try:
                cur.execute(
                    "CALL sp_traiter_reservation(%s, true, %s, NULL)",
                    (reservation_id, actor_id),
                )
                conn.commit()
                return (label, "OK", None)
            except psycopg.Error as exc:
                conn.rollback()
                return (label, "CONFLICT", f"{exc.sqlstate}: {exc.diag.message_primary}")


def cleanup(res_a: int, res_b: int) -> None:
    with psycopg.connect(CONNINFO, autocommit=True) as conn:
        conn.execute(
            "DELETE FROM notification WHERE message LIKE %s OR message LIKE %s",
            (f"%#{res_a} %", f"%#{res_b} %"),
        )
        conn.execute("DELETE FROM reservation WHERE id_reservation IN (%s, %s)", (res_a, res_b))


def main() -> int:
    salle_id, res_a, res_b, user_id = setup_test_data()
    print(f"[INFO] Salle={salle_id}, réservations concurrentes=#{res_a} et #{res_b}")

    barrier = threading.Barrier(2)
    try:
        with ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(worker_accept, "Session-A", res_a, user_id, barrier)
            f2 = pool.submit(worker_accept, "Session-B", res_b, user_id, barrier)
            results = [f1.result(), f2.result()]

        for label, status, detail in results:
            print(f"  - {label}: {status}" + (f" ({detail})" if detail else ""))

        ok_count = sum(1 for _, status, _ in results if status == "OK")
        conflict_count = sum(1 for _, status, _ in results if status == "CONFLICT")
        valid_sqlstates = all(
            detail.startswith(("23P01", "40001", "40P01"))
            for _, status, detail in results
            if status == "CONFLICT" and detail
        )

        if ok_count == 1 and conflict_count == 1 and valid_sqlstates:
            print("[SUCCES] Exactement 1 session a réussi et 1 a reçu une erreur de conflit claire.")
            return 0

        print("[ECHEC] Résultat inattendu lors du test de concurrence.")
        return 1
    finally:
        cleanup(res_a, res_b)


if __name__ == "__main__":
    sys.exit(main())
