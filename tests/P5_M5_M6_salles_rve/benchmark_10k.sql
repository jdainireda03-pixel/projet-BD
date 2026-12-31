-- =============================================================================
-- P5 | Benchmark volumétrie 10 000 réservations — EXPLAIN ANALYZE (avant/après)
-- Fichier : tests/P5_M5_M6_salles_rve/benchmark_10k.sql
-- Note : Tout s'exécute dans BEGIN ... ROLLBACK pour laisser la base intacte.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_salles INT[];
    v_acts   INT[];
    v_user   INT;
    v_i      INT;
    v_s      INT;
    v_a      INT;
    v_debut  TIMESTAMP;
    v_statut VARCHAR(20);
BEGIN
    SELECT array_agg(id_salle ORDER BY id_salle) INTO v_salles FROM salle WHERE etat = 'DISPONIBLE';
    SELECT array_agg(id_activite ORDER BY id_activite) INTO v_acts FROM activite;
    SELECT id_utilisateur INTO v_user FROM utilisateur ORDER BY id_utilisateur LIMIT 1;

    -- Générer 10 000 réservations réparties sur ~3 ans (95% ACCEPTEE/REFUSEE/ANNULEE, 5% EN_ATTENTE)
    INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
    SELECT
        v_salles[1 + ((g - 1) % array_length(v_salles, 1))],
        v_acts[1 + ((g - 1) % array_length(v_acts, 1))],
        TIMESTAMP '2027-06-01 08:00:00' + make_interval(hours => (g / array_length(v_salles, 1)) * 3),
        TIMESTAMP '2027-06-01 10:00:00' + make_interval(hours => (g / array_length(v_salles, 1)) * 3),
        CASE
            WHEN (g % 20 = 0) THEN 'EN_ATTENTE'
            WHEN (g % 10 = 1) THEN 'ANNULEE'
            ELSE 'ACCEPTEE'
        END,
        v_user
    FROM generate_series(1, 10000) AS g;
END
$$;

ANALYZE reservation;

\echo '=== TOTAL LIGNES PENDANT LE BENCHMARK ==='
SELECT COUNT(*) AS total_reservations,
       COUNT(*) FILTER (WHERE statut = 'EN_ATTENTE') AS en_attente
FROM reservation;

\echo '=== [A1] CHEVAUCHEMENT GiST — SANS INDEX (Seq Scan forcé) ==='
SET enable_indexscan = off;
SET enable_bitmapscan = off;
EXPLAIN ANALYZE
SELECT id_reservation, debut, fin
FROM reservation
WHERE id_salle = 5
  AND statut = 'ACCEPTEE'
  AND tsrange(debut, fin) && tsrange('2028-02-15 08:00:00'::timestamp, '2028-02-15 12:00:00'::timestamp);

\echo '=== [A2] CHEVAUCHEMENT GiST — AVEC INDEX ex_no_overlap ==='
SET enable_indexscan = on;
SET enable_bitmapscan = on;
EXPLAIN ANALYZE
SELECT id_reservation, debut, fin
FROM reservation
WHERE id_salle = 5
  AND statut = 'ACCEPTEE'
  AND tsrange(debut, fin) && tsrange('2028-02-15 08:00:00'::timestamp, '2028-02-15 12:00:00'::timestamp);

\echo '=== [B1] FILE EN_ATTENTE — SANS INDEX (Seq Scan forcé) ==='
SET enable_indexscan = off;
SET enable_bitmapscan = off;
EXPLAIN ANALYZE
SELECT id_reservation, id_salle, debut
FROM reservation
WHERE statut = 'EN_ATTENTE'
ORDER BY debut;

\echo '=== [B2] FILE EN_ATTENTE — AVEC INDEX PARTIEL idx_reservation_en_attente ==='
SET enable_indexscan = on;
SET enable_bitmapscan = on;
EXPLAIN ANALYZE
SELECT id_reservation, id_salle, debut
FROM reservation
WHERE statut = 'EN_ATTENTE'
ORDER BY debut;

ROLLBACK;
