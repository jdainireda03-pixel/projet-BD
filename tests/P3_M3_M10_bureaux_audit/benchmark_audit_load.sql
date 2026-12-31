-- =============================================================================
-- P3 | Test de charge sur audit.journal_audit (10 000 entrées simulées)
-- =============================================================================

BEGIN;

INSERT INTO audit.journal_audit (table_nom, operation, cle_ligne, ancienne_valeur, nouvelle_valeur, id_utilisateur, date_op)
SELECT
    (ARRAY['club', 'adhesion', 'mandat', 'activite', 'reservation', 'validation', 'utilisateur'])[1 + (gs % 7)],
    (ARRAY['INSERT', 'UPDATE', 'DELETE'])[1 + (gs % 3)],
    gs::TEXT,
    jsonb_build_object('etat', 'BROUILLON', 'seq', gs),
    jsonb_build_object('etat', 'SOUMISE', 'seq', gs),
    1,
    (now() AT TIME ZONE 'UTC') - make_interval(mins => gs)
FROM generate_series(1, 10000) AS gs;

ANALYZE audit.journal_audit;

EXPLAIN ANALYZE
SELECT id_audit, table_nom, operation, cle_ligne, date_op
FROM audit.journal_audit
WHERE table_nom = 'activite'
  AND date_op >= (now() AT TIME ZONE 'UTC') - INTERVAL '3 days'
ORDER BY date_op DESC
LIMIT 50;

ROLLBACK;
