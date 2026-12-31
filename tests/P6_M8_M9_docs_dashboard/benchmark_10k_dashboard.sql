-- =============================================================================
-- P6 | Benchmark de volumétrie : 10 000 activités simulées (< 1 seconde attendu)
-- Fichier : tests/P6_M8_M9_docs_dashboard/benchmark_10k_dashboard.sql
-- Note : Exécuté dans BEGIN ... ROLLBACK sans polluer la base.
--        Inclut REFRESH MATERIALIZED VIEW avant les EXPLAIN ANALYZE afin que
--        v_stats_club et v_evolution_mensuelle scannent bien les 10 000 activités.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_club_ids INT[];
    v_type_ids INT[];
    v_user_id  INT;
BEGIN
    SELECT array_agg(id_club ORDER BY id_club) INTO v_club_ids FROM club WHERE etat = 'ACTIF';
    SELECT array_agg(id_type ORDER BY id_type) INTO v_type_ids FROM type_activite;
    SELECT id_utilisateur INTO v_user_id FROM utilisateur ORDER BY id_utilisateur LIMIT 1;

    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    )
    SELECT
        v_club_ids[1 + (gs % array_length(v_club_ids, 1))],
        v_type_ids[1 + (gs % array_length(v_type_ids, 1))],
        'Bench 10k #' || gs,
        TIMESTAMP '2025-09-01 09:00:00' + ((gs % 360) * INTERVAL '1 day'),
        TIMESTAMP '2025-09-01 11:00:00' + ((gs % 360) * INTERVAL '1 day'),
        20 + (gs % 100),
        (200 + (gs % 2000))::NUMERIC(10, 2),
        (ARRAY['VALIDEE', 'REALISEE', 'CLOTUREE', 'ANNULEE'])[1 + (gs % 4)],
        v_user_id
    FROM generate_series(1, 10000) AS gs;
END
$$;

ANALYZE activite;

\timing on
REFRESH MATERIALIZED VIEW mv_stats_club_annee;
REFRESH MATERIALIZED VIEW mv_stats_mensuelles;
ANALYZE mv_stats_club_annee;
ANALYZE mv_stats_mensuelles;

EXPLAIN ANALYZE SELECT * FROM v_kpi_global;
EXPLAIN ANALYZE SELECT * FROM v_budget_comparatif;
EXPLAIN ANALYZE SELECT * FROM v_stats_club;
EXPLAIN ANALYZE SELECT * FROM v_evolution_mensuelle;
\timing off

ROLLBACK;
