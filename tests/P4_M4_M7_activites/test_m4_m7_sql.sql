-- =============================================================================
-- P4 | Tests d'acceptation SQL — Modules M4 & M7
-- Fichier : tests/P4_M4_M7_activites/test_m4_m7_sql.sql
-- Note : Exécuté dans BEGIN ... ROLLBACK.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_suffix    TEXT := md5(clock_timestamp()::TEXT || random()::TEXT);
    v_club_id   INT;
    v_type_id   INT;
    v_pres_id   INT;
    v_rve_id    INT;
    v_bat_id    INT;
    v_salle_id  INT;
    v_act_id    INT;
    v_res_id    INT;
    v_err       BOOLEAN;
    v_cal_etat  VARCHAR(20);
    v_cal_salle VARCHAR(80);
BEGIN
    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club P4 Test ' || substr(v_suffix, 1, 8), 'P4T' || substr(v_suffix, 1, 5), 'Technique', 'ACTIF')
    RETURNING id_club INTO v_club_id;

    INSERT INTO type_activite (libelle)
    VALUES ('Type P4 ' || substr(v_suffix, 1, 8))
    RETURNING id_type INTO v_type_id;

    CALL sp_creer_utilisateur(
        'p4_pres_' || substr(v_suffix, 1, 6),
        '$2b$12$testHashP4Only0000000000000000000000000000000000',
        'p4.pres.' || substr(v_suffix, 1, 6) || '@enset.ma',
        'PRESIDENT', NULL, NULL, v_pres_id
    );
    CALL sp_creer_utilisateur(
        'p4_rve_' || substr(v_suffix, 1, 6),
        '$2b$12$testHashP4Only0000000000000000000000000000000000',
        'p4.rve.' || substr(v_suffix, 1, 6) || '@enset.ma',
        'RVE', NULL, NULL, v_rve_id
    );

    INSERT INTO batiment (nom, code)
    VALUES ('Bat P4 ' || substr(v_suffix, 1, 6), 'BP4' || substr(v_suffix, 1, 4))
    RETURNING id_batiment INTO v_bat_id;

    INSERT INTO salle (nom, id_batiment, capacite, etat)
    VALUES ('Salle P4 ' || substr(v_suffix, 1, 6), v_bat_id, 100, 'DISPONIBLE')
    RETURNING id_salle INTO v_salle_id;

    -- TEST 1 : Transition interdite BROUILLON -> CLOTUREE bloquée par trg_activite_etat
    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    ) VALUES (
        v_club_id, v_type_id, 'Act Transition ' || substr(v_suffix, 1, 5),
        TIMESTAMP '2026-11-10 10:00:00', TIMESTAMP '2026-11-10 12:00:00',
        40, 0.00, 'BROUILLON', v_pres_id
    ) RETURNING id_activite INTO v_act_id;

    v_err := false;
    BEGIN
        PERFORM set_config('app.role', 'PRESIDENT', true);
        UPDATE activite SET etat = 'CLOTUREE' WHERE id_activite = v_act_id;
    EXCEPTION WHEN check_violation THEN
        v_err := true;
    END;
    IF NOT v_err THEN
        RAISE EXCEPTION 'ÉCHEC TEST 1 : BROUILLON -> CLOTUREE doit être interdit';
    END IF;

    -- TEST 2 : Soumission sans budget (> 0) refusée
    v_err := false;
    BEGIN
        CALL sp_soumettre_activite(v_act_id, v_pres_id);
    EXCEPTION WHEN check_violation THEN
        v_err := true;
    END;
    IF NOT v_err THEN
        RAISE EXCEPTION 'ÉCHEC TEST 2 : soumission sans budget > 0 doit être refusée';
    END IF;

    -- TEST 3 : Soumission avec budget mais sans lieu/réservation refusée
    UPDATE activite SET budget_prevu = 1000.00 WHERE id_activite = v_act_id;
    v_err := false;
    BEGIN
        CALL sp_soumettre_activite(v_act_id, v_pres_id);
    EXCEPTION WHEN check_violation THEN
        v_err := true;
    END;
    IF NOT v_err THEN
        RAISE EXCEPTION 'ÉCHEC TEST 3 : soumission sans lieu/réservation doit être refusée';
    END IF;

    -- TEST 4 : Ajouter réservation puis soumettre -> SOUMISE + soumise_le renseigné
    INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
    VALUES (v_salle_id, v_act_id, TIMESTAMP '2026-11-10 10:00:00', TIMESTAMP '2026-11-10 12:00:00', 'ACCEPTEE', v_pres_id)
    RETURNING id_reservation INTO v_res_id;

    CALL sp_soumettre_activite(v_act_id, v_pres_id);
    IF NOT EXISTS (SELECT 1 FROM activite WHERE id_activite = v_act_id AND etat = 'SOUMISE' AND soumise_le IS NOT NULL) THEN
        RAISE EXCEPTION 'ÉCHEC TEST 4 : soumission valide aurait dû passer à SOUMISE avec soumise_le';
    END IF;

    -- TEST 5 : Bilan sur activité non REALISEE refusé (RG8)
    v_err := false;
    BEGIN
        INSERT INTO bilan (id_activite, nb_participants_reels, budget_reel, synthese, saisi_par)
        VALUES (v_act_id, 30, 900.00, 'Trop tôt', v_pres_id);
    EXCEPTION WHEN check_violation THEN
        v_err := true;
    END;
    IF NOT v_err THEN
        RAISE EXCEPTION 'ÉCHEC TEST 5 : bilan avant état REALISEE doit être interdit (RG8)';
    END IF;

    -- TEST 6 : Annulation libère la salle ET v_calendrier affiche ANNULEE avec salle NULL
    CALL sp_annuler_activite(v_act_id, v_pres_id);
    IF NOT EXISTS (SELECT 1 FROM reservation WHERE id_reservation = v_res_id AND statut = 'ANNULEE') THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6a : l''annulation d''activité doit annuler la réservation associée';
    END IF;
    SELECT etat, salle_nom INTO v_cal_etat, v_cal_salle FROM v_calendrier WHERE id_activite = v_act_id;
    IF v_cal_etat <> 'ANNULEE' OR v_cal_salle IS NOT NULL THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6b : v_calendrier doit afficher ANNULEE avec salle libérée (etat=%, salle=%)',
            v_cal_etat, v_cal_salle;
    END IF;

    -- TEST 7 : Cycle complet VALIDEE -> REALISEE -> bilan -> CLOTUREE (RG9 verrouille)
    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    ) VALUES (
        v_club_id, v_type_id, 'Act Bilan ' || substr(v_suffix, 1, 5),
        TIMESTAMP '2026-11-15 10:00:00', TIMESTAMP '2026-11-15 12:00:00',
        50, 1200.00, 'VALIDEE', v_pres_id
    ) RETURNING id_activite INTO v_act_id;

    CALL sp_marquer_realisee(v_act_id, v_pres_id);
    INSERT INTO bilan (id_activite, nb_participants_reels, budget_reel, synthese, saisi_par)
    VALUES (v_act_id, 48, 1150.00, 'Succès total', v_pres_id);

    CALL sp_cloturer_activite(v_act_id, v_rve_id);

    v_err := false;
    BEGIN
        UPDATE bilan SET synthese = 'Tentative modification' WHERE id_activite = v_act_id;
    EXCEPTION WHEN check_violation THEN
        v_err := true;
    END;
    IF NOT v_err THEN
        RAISE EXCEPTION 'ÉCHEC TEST 7 : bilan d''une activité CLOTUREE doit être verrouillé (RG9)';
    END IF;

    RAISE NOTICE 'TOUS LES TESTS M4/M7 SQL ONT REUSSI.';
END
$$;

ROLLBACK;
