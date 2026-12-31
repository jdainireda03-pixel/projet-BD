-- =============================================================================
-- P6 | Tests d'acceptation SQL — Modules M8 & M9
-- Fichier : tests/P6_M8_M9_docs_dashboard/test_m8_m9_sql.sql
-- Vérifie :
--   1. Cohérence exacte des totaux (activités, budget prévu, budget réel,
--      écart budget sur activités avec bilan, participants) entre v_kpi_global,
--      mv_stats_club_annee, mv_stats_mensuelles et des requêtes de contrôle indépendantes
--   2. fn_donnees_trombinoscope et fn_donnees_affiche
--   3. sp_enregistrer_document + séquencement seq_ref_document
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_kpi_total     INT;
    v_ctrl_total    INT;
    v_kpi_budget    NUMERIC(12, 2);
    v_ctrl_budget   NUMERIC(12, 2);
    v_kpi_ecart     NUMERIC(12, 2);
    v_ctrl_ecart    NUMERIC(12, 2);
    v_kpi_part      INT;
    v_ctrl_part     INT;
    v_mv_total      INT;
    v_mv_ecart      NUMERIC(12, 2);
    v_mv_mens_total INT;
    v_doc_id        INT;
    v_doc_ref       VARCHAR(40);
    v_user_id       INT;
    v_club_id       INT;
    v_act_id        INT;
    v_trombi_cnt    INT;
    v_aff_cnt       INT;
BEGIN
    -- 1. Comparaison v_kpi_global vs requête brute indépendante
    SELECT
        COALESCE(SUM(nb_activites_total), 0),
        COALESCE(SUM(budget_prevu_total), 0.00),
        COALESCE(SUM(ecart_budget_total), 0.00),
        COALESCE(SUM(participants_reels_total), 0)
    INTO v_kpi_total, v_kpi_budget, v_kpi_ecart, v_kpi_part
    FROM v_kpi_global;

    SELECT
        COUNT(a.id_activite)::INT,
        COALESCE(SUM(a.budget_prevu), 0.00)::NUMERIC(12, 2),
        COALESCE(SUM(b.budget_reel - a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL), 0.00)::NUMERIC(12, 2),
        COALESCE(SUM(b.nb_participants_reels), 0)::INT
    INTO v_ctrl_total, v_ctrl_budget, v_ctrl_ecart, v_ctrl_part
    FROM activite a
    LEFT JOIN bilan b ON b.id_activite = a.id_activite;

    IF v_kpi_total <> v_ctrl_total
       OR v_kpi_budget <> v_ctrl_budget
       OR v_kpi_ecart <> v_ctrl_ecart
       OR v_kpi_part <> v_ctrl_part THEN
        RAISE EXCEPTION 'ÉCHEC TEST 1 : écart v_kpi_global vs contrôle (kpi=%,%,%,% vs ctrl=%,%,%,%)',
            v_kpi_total, v_kpi_budget, v_kpi_ecart, v_kpi_part,
            v_ctrl_total, v_ctrl_budget, v_ctrl_ecart, v_ctrl_part;
    END IF;

    -- 2. Comparaison mv_stats_club_annee & mv_stats_mensuelles vs total brut
    SELECT COALESCE(SUM(nb_activites), 0), COALESCE(SUM(ecart_budget), 0.00)
    INTO v_mv_total, v_mv_ecart
    FROM mv_stats_club_annee;

    IF v_mv_total <> v_ctrl_total OR v_mv_ecart <> v_ctrl_ecart THEN
        RAISE EXCEPTION 'ÉCHEC TEST 2 : mv_stats_club_annee (%, %) <> contrôle (%, %)',
            v_mv_total, v_mv_ecart, v_ctrl_total, v_ctrl_ecart;
    END IF;

    SELECT COALESCE(SUM(nb_activites), 0) INTO v_mv_mens_total FROM mv_stats_mensuelles;
    IF v_mv_mens_total <> v_ctrl_total THEN
        RAISE EXCEPTION 'ÉCHEC TEST 2b : mv_stats_mensuelles total (%) <> contrôle (%)',
            v_mv_mens_total, v_ctrl_total;
    END IF;

    -- 3. Fonctions PDF fn_donnees_trombinoscope & fn_donnees_affiche
    SELECT id_club INTO v_club_id FROM club WHERE etat = 'ACTIF' ORDER BY id_club LIMIT 1;
    SELECT id_activite INTO v_act_id FROM activite ORDER BY id_activite LIMIT 1;
    SELECT id_utilisateur INTO v_user_id FROM utilisateur ORDER BY id_utilisateur LIMIT 1;

    IF v_club_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_trombi_cnt FROM fn_donnees_trombinoscope(v_club_id);
        IF v_trombi_cnt < 0 THEN
            RAISE EXCEPTION 'ÉCHEC TEST 3 : fn_donnees_trombinoscope invalide';
        END IF;
    END IF;

    IF v_act_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_aff_cnt FROM fn_donnees_affiche(v_act_id);
        IF v_aff_cnt <> 1 THEN
            RAISE EXCEPTION 'ÉCHEC TEST 4 : fn_donnees_affiche doit retourner 1 ligne pour activité %', v_act_id;
        END IF;
    END IF;

    -- 4. Procédure sp_enregistrer_document
    IF v_user_id IS NOT NULL THEN
        CALL sp_enregistrer_document(
            'AUTORISATION',
            v_act_id,
            v_club_id,
            'uploads/documents/test_aut.pdf',
            repeat('a', 64),
            v_user_id,
            v_doc_id,
            v_doc_ref
        );
        IF v_doc_id IS NULL OR v_doc_ref NOT LIKE 'AUT-%' THEN
            RAISE EXCEPTION 'ÉCHEC TEST 5 : sp_enregistrer_document référence invalide (%)', v_doc_ref;
        END IF;
    END IF;

    RAISE NOTICE 'TOUS LES TESTS M8/M9 SQL ONT REUSSI (total activités : %, écart bilan : %).',
        v_ctrl_total, v_ctrl_ecart;
END
$$;

ROLLBACK;
