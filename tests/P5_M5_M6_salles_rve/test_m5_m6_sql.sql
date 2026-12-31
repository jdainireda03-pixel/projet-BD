-- =============================================================================
-- P5 | Tests d'acceptation SQL — Modules M5 & M6
-- Fichier : tests/P5_M5_M6_salles_rve/test_m5_m6_sql.sql
-- Exécution : psql -v ON_ERROR_STOP=1 -f tests/P5_M5_M6_salles_rve/test_m5_m6_sql.sql
-- Note : Tout s'exécute dans une transaction annulée (ROLLBACK) pour ne laisser
--        aucune donnée parasite en base.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_role_rve     INT;
    v_role_adm     INT;
    v_role_pres    INT;
    v_rve_id       INT;
    v_adm_id       INT;
    v_pres_id      INT;
    v_club_id      INT;
    v_type_id      INT;
    v_bat_id       INT;
    v_salle_grande INT;
    v_salle_petite INT;
    v_salle_maint  INT;
    v_act_soumise  INT;
    v_act_brouillon INT;
    v_act_grande   INT;
    v_act_refus    INT;
    v_res_1        INT;
    v_res_2        INT;
    v_val_id       INT;
    v_cnt          INT;
    v_ok           BOOLEAN;
BEGIN
    -- -------------------------------------------------------------------------
    -- 0. Données de test isolées
    -- -------------------------------------------------------------------------
    SELECT id_role INTO v_role_rve  FROM role WHERE code = 'RVE';
    SELECT id_role INTO v_role_adm  FROM role WHERE code = 'ADMINISTRATION';
    SELECT id_role INTO v_role_pres FROM role WHERE code = 'PRESIDENT';

    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('test_p5_rve', '$2b$12$testHashP5Rve', 'test_p5_rve@enset.ma', v_role_rve, true)
    RETURNING id_utilisateur INTO v_rve_id;

    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('test_p5_adm', '$2b$12$testHashP5Adm', 'test_p5_adm@enset.ma', v_role_adm, true)
    RETURNING id_utilisateur INTO v_adm_id;

    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('test_p5_pres', '$2b$12$testHashP5Pres', 'test_p5_pres@enset.ma', v_role_pres, true)
    RETURNING id_utilisateur INTO v_pres_id;

    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Test P5', 'CTP5', 'Technique', 'ACTIF')
    RETURNING id_club INTO v_club_id;

    INSERT INTO type_activite (libelle)
    VALUES ('Type Test P5')
    RETURNING id_type INTO v_type_id;

    INSERT INTO batiment (nom, code)
    VALUES ('Bâtiment Test P5', 'TP5')
    RETURNING id_batiment INTO v_bat_id;

    INSERT INTO salle (nom, id_batiment, capacite, equipements, etat)
    VALUES ('Grande Salle P5', v_bat_id, 150, '["projecteur","sono"]'::jsonb, 'DISPONIBLE')
    RETURNING id_salle INTO v_salle_grande;

    INSERT INTO salle (nom, id_batiment, capacite, equipements, etat)
    VALUES ('Petite Salle P5', v_bat_id, 25, '["tableau_blanc"]'::jsonb, 'DISPONIBLE')
    RETURNING id_salle INTO v_salle_petite;

    INSERT INTO salle (nom, id_batiment, capacite, equipements, etat)
    VALUES ('Salle Maintenance P5', v_bat_id, 100, '[]'::jsonb, 'MAINTENANCE')
    RETURNING id_salle INTO v_salle_maint;

    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par, soumise_le
    ) VALUES (
        v_club_id, v_type_id, 'Conférence IA Test P5',
        TIMESTAMP '2026-10-10 09:00:00', TIMESTAMP '2026-10-10 12:00:00',
        80, 3000.00, 'SOUMISE', v_pres_id, now() AT TIME ZONE 'UTC'
    ) RETURNING id_activite INTO v_act_soumise;

    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    ) VALUES (
        v_club_id, v_type_id, 'Brouillon Test P5',
        TIMESTAMP '2026-10-12 14:00:00', TIMESTAMP '2026-10-12 16:00:00',
        20, 500.00, 'BROUILLON', v_pres_id
    ) RETURNING id_activite INTO v_act_brouillon;

    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par, soumise_le
    ) VALUES (
        v_club_id, v_type_id, 'Grand Gala Test P5',
        TIMESTAMP '2026-10-10 10:00:00', TIMESTAMP '2026-10-10 13:00:00',
        120, 5000.00, 'SOUMISE', v_pres_id, now() AT TIME ZONE 'UTC'
    ) RETURNING id_activite INTO v_act_grande;

    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par, soumise_le
    ) VALUES (
        v_club_id, v_type_id, 'Activité Refus Test P5',
        TIMESTAMP '2026-10-15 09:00:00', TIMESTAMP '2026-10-15 11:00:00',
        40, 1000.00, 'SOUMISE', v_pres_id, now() AT TIME ZONE 'UTC'
    ) RETURNING id_activite INTO v_act_refus;

    -- -------------------------------------------------------------------------
    -- TEST 1 : Capacité insuffisante refusée par sp_demander_reservation (RG4)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        CALL sp_demander_reservation(
            v_act_soumise, v_salle_petite,
            TIMESTAMP '2026-10-10 09:00:00', TIMESTAMP '2026-10-10 12:00:00',
            v_pres_id, v_res_1
        );
    EXCEPTION WHEN check_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 1 : capacité insuffisante (25 < 80) aurait dû être refusée';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 2 : Salle en MAINTENANCE refusée (RG4)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        CALL sp_demander_reservation(
            v_act_soumise, v_salle_maint,
            TIMESTAMP '2026-10-10 09:00:00', TIMESTAMP '2026-10-10 12:00:00',
            v_pres_id, v_res_1
        );
    EXCEPTION WHEN check_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 2 : salle en MAINTENANCE aurait dû être refusée';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 3 : Indisponibilité planifiée refusée (RG4)
    -- -------------------------------------------------------------------------
    INSERT INTO indisponibilite_salle (id_salle, debut, fin, motif)
    VALUES (v_salle_grande, TIMESTAMP '2026-10-20 08:00:00', TIMESTAMP '2026-10-20 18:00:00', 'Examens test');

    v_ok := false;
    BEGIN
        CALL sp_demander_reservation(
            v_act_soumise, v_salle_grande,
            TIMESTAMP '2026-10-20 10:00:00', TIMESTAMP '2026-10-20 12:00:00',
            v_pres_id, v_res_1
        );
    EXCEPTION WHEN exclusion_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 3 : réservation sur indisponibilité aurait dû être refusée';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 4 : fn_salles_libres exclut maintenance, capacité faible et indispo
    -- -------------------------------------------------------------------------
    SELECT COUNT(*) INTO v_cnt
    FROM fn_salles_libres(TIMESTAMP '2026-10-20 10:00:00', TIMESTAMP '2026-10-20 12:00:00', 50)
    WHERE id_salle IN (v_salle_grande, v_salle_petite, v_salle_maint);
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 4 : aucune des 3 salles de test ne doit être libre (obtenu %)', v_cnt;
    END IF;

    SELECT COUNT(*) INTO v_cnt
    FROM fn_salles_libres(TIMESTAMP '2026-10-10 09:00:00', TIMESTAMP '2026-10-10 12:00:00', 50)
    WHERE id_salle = v_salle_grande;
    IF v_cnt <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 4b : Grande Salle P5 devrait être libre sur le créneau du 2026-10-10';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 5 : Deux demandes EN_ATTENTE puis conflit à l'acceptation (RG5)
    -- -------------------------------------------------------------------------
    CALL sp_demander_reservation(
        v_act_soumise, v_salle_grande,
        TIMESTAMP '2026-10-10 09:00:00', TIMESTAMP '2026-10-10 12:00:00',
        v_pres_id, v_res_1
    );
    CALL sp_demander_reservation(
        v_act_grande, v_salle_grande,
        TIMESTAMP '2026-10-10 10:00:00', TIMESTAMP '2026-10-10 13:00:00',
        v_pres_id, v_res_2
    );

    -- Accepter la première -> succès
    CALL sp_traiter_reservation(v_res_1, true, v_adm_id, NULL);

    -- Accepter la seconde (chevauchement 10:00-12:00) -> exclusion_violation (23P01)
    v_ok := false;
    BEGIN
        CALL sp_traiter_reservation(v_res_2, true, v_adm_id, NULL);
    EXCEPTION WHEN exclusion_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 5 : deuxième acceptation chevauchante aurait dû lever 23P01';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 6 : Contrainte directe ex_no_overlap sur INSERT ACCEPTEE (RG5)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
        VALUES (
            v_salle_grande, v_act_grande,
            TIMESTAMP '2026-10-10 11:00:00', TIMESTAMP '2026-10-10 14:00:00',
            'ACCEPTEE', v_pres_id
        );
    EXCEPTION WHEN exclusion_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : contrainte GiST ex_no_overlap aurait dû bloquer l''INSERT';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 7 : Refus de la RVE sans commentaire bloqué par la base (RG2)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        CALL sp_decider_activite(v_act_refus, 'REFUSEE', NULL, v_rve_id, v_val_id);
    EXCEPTION WHEN check_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 7 : refus RVE sans commentaire aurait dû être refusé';
    END IF;

    -- Vérifier qu'aucune ligne validation ni notification n'a été écrite (atomicité)
    SELECT COUNT(*) INTO v_cnt FROM validation WHERE id_activite = v_act_refus;
    IF v_cnt <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 7b : aucune validation ne doit être écrite après échec';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 8 : Contrainte CHECK directe sur validation (decision = REFUSEE sans commentaire)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        INSERT INTO validation (id_activite, id_validateur, decision, commentaire)
        VALUES (v_act_refus, v_rve_id, 'REFUSEE', NULL);
    EXCEPTION WHEN check_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 8 : chk_validation_commentaire aurait dû bloquer l''INSERT';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 9 : Décision sur activité BROUILLON refusée (RG2)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        CALL sp_decider_activite(v_act_brouillon, 'VALIDEE', 'OK', v_rve_id, v_val_id);
    EXCEPTION WHEN check_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : décision RVE sur activité BROUILLON aurait dû être refusée';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 10 : Droit insuffisant (PRESIDENT ne peut pas décider RVE)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        CALL sp_decider_activite(v_act_soumise, 'VALIDEE', 'Auto-validation interdite', v_pres_id, v_val_id);
    EXCEPTION WHEN insufficient_privilege THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 10 : un PRESIDENT ne doit pas pouvoir valider via sp_decider_activite';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 11 : Atomicité succès validation + état + notification (RG2)
    -- -------------------------------------------------------------------------
    SELECT COUNT(*) INTO v_cnt FROM notification WHERE id_utilisateur = v_pres_id;
    CALL sp_decider_activite(v_act_soumise, 'VALIDEE', 'Dossier approuvé.', v_rve_id, v_val_id);

    IF NOT EXISTS (SELECT 1 FROM validation WHERE id_validation = v_val_id AND decision = 'VALIDEE') THEN
        RAISE EXCEPTION 'ÉCHEC TEST 11a : ligne validation manquante';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM activite WHERE id_activite = v_act_soumise AND etat = 'VALIDEE') THEN
        RAISE EXCEPTION 'ÉCHEC TEST 11b : état de l''activité non mis à jour vers VALIDEE';
    END IF;

    IF (SELECT COUNT(*) FROM notification WHERE id_utilisateur = v_pres_id) <> v_cnt + 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 11c : notification non créée lors de la validation';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 12 : Vérification des vues v_file_validation, v_planning_salle, v_taux_occupation_salle
    -- -------------------------------------------------------------------------
    IF EXISTS (SELECT 1 FROM v_file_validation WHERE id_activite = v_act_soumise) THEN
        RAISE EXCEPTION 'ÉCHEC TEST 12a : une activité VALIDEE ne doit plus apparaître dans v_file_validation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM v_file_validation WHERE id_activite = v_act_refus) THEN
        RAISE EXCEPTION 'ÉCHEC TEST 12b : une activité SOUMISE doit apparaître dans v_file_validation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM v_planning_salle WHERE id_salle = v_salle_grande AND statut = 'ACCEPTEE') THEN
        RAISE EXCEPTION 'ÉCHEC TEST 12c : v_planning_salle doit exposer la réservation acceptée';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM v_taux_occupation_salle WHERE id_salle = v_salle_grande AND heures_reservees = 3.00) THEN
        RAISE EXCEPTION 'ÉCHEC TEST 12d : v_taux_occupation_salle doit calculer 3.00 h réservées';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 13 : fn_taux_occupation_mois retourne aussi les salles à 0.00%
    -- -------------------------------------------------------------------------
    IF NOT EXISTS (
        SELECT 1 FROM fn_taux_occupation_mois(DATE '2026-10-01')
        WHERE id_salle = v_salle_petite AND heures_reservees = 0.00 AND taux_occupation_pct = 0.00
    ) THEN
        RAISE EXCEPTION 'ÉCHEC TEST 13 : fn_taux_occupation_mois doit inclure les salles sans réservation (0.00%%)';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 14 : sp_passer_en_examen (SOUMISE -> EN_EXAMEN)
    -- -------------------------------------------------------------------------
    CALL sp_passer_en_examen(v_act_refus, v_rve_id);
    IF NOT EXISTS (SELECT 1 FROM activite WHERE id_activite = v_act_refus AND etat = 'EN_EXAMEN') THEN
        RAISE EXCEPTION 'ÉCHEC TEST 14 : sp_passer_en_examen doit passer l''activité à EN_EXAMEN';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 15 : sp_marquer_toutes_notifications_lues
    -- -------------------------------------------------------------------------
    CALL sp_marquer_toutes_notifications_lues(v_pres_id, v_cnt);
    IF v_cnt < 1 OR fn_nb_notifications_non_lues(v_pres_id) <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 15 : toutes les notifications doivent être marquées lues';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 16 : trg_salle_update_guard bloque MAINTENANCE si rés. ACCEPTEE future
    -- -------------------------------------------------------------------------
    -- Créer une réservation ACCEPTEE explicitement dans le futur (+30 jours)
    CALL sp_demander_reservation(
        v_act_soumise, v_salle_grande,
        (now() AT TIME ZONE 'UTC') + INTERVAL '30 days',
        (now() AT TIME ZONE 'UTC') + INTERVAL '30 days 2 hours',
        v_pres_id, v_res_2
    );
    CALL sp_traiter_reservation(v_res_2, true, v_adm_id, NULL);

    v_ok := false;
    BEGIN
        UPDATE salle SET etat = 'MAINTENANCE' WHERE id_salle = v_salle_grande;
    EXCEPTION WHEN exclusion_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 16 : trg_salle_update_guard aurait dû bloquer MAINTENANCE';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 17 : trg_salle_update_guard bloque réduction de capacité (RG4)
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        UPDATE salle SET capacite = 20 WHERE id_salle = v_salle_grande;
    EXCEPTION WHEN exclusion_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 17 : trg_salle_update_guard aurait dû bloquer réduction capacité (20 < 80)';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 18 : trg_indisponibilite_no_overlap bloque indispo sur rés. ACCEPTEE
    -- -------------------------------------------------------------------------
    v_ok := false;
    BEGIN
        INSERT INTO indisponibilite_salle (id_salle, debut, fin, motif)
        VALUES (
            v_salle_grande,
            TIMESTAMP '2026-10-10 10:00:00',
            TIMESTAMP '2026-10-10 11:00:00',
            'Conflit trigger test'
        );
    EXCEPTION WHEN exclusion_violation THEN
        v_ok := true;
    END;
    IF NOT v_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 18 : trg_indisponibilite_no_overlap aurait dû bloquer l''INSERT';
    END IF;

    -- -------------------------------------------------------------------------
    -- TEST 19 : Exécution réelle sous rôle restreint app_rw (zéro GRANT manquant)
    -- -------------------------------------------------------------------------
    SET LOCAL ROLE app_rw;
    PERFORM * FROM fn_salles_libres(TIMESTAMP '2026-11-01 09:00:00', TIMESTAMP '2026-11-01 11:00:00', 10);
    PERFORM * FROM fn_taux_occupation_mois(DATE '2026-10-01');
    PERFORM * FROM v_planning_salle LIMIT 5;
    PERFORM * FROM v_file_validation LIMIT 5;
    PERFORM fn_nb_notifications_non_lues(v_pres_id);

    -- Créer une demande via app_rw (vérifie DML + EXECUTE + séquences)
    CALL sp_demander_reservation(
        v_act_brouillon, v_salle_petite,
        TIMESTAMP '2026-11-05 14:00:00', TIMESTAMP '2026-11-05 16:00:00',
        v_pres_id, v_res_2
    );
    CALL sp_traiter_reservation(v_res_2, true, v_adm_id, NULL);
    CALL sp_annuler_reservation(v_res_2, v_adm_id, 'Nettoyage test app_rw');
    RESET ROLE;

    RAISE NOTICE 'TOUS LES 19 TESTS M5/M6 (P5, DONT TRIGGERS RG4 & ROLE app_rw) ONT REUSSI.';
END
$$;

ROLLBACK;
