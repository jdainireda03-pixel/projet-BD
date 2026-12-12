-- =============================================================================
-- P1 | Tests d'acceptation SQL — Module M1 (Droits, RLS, Verrouillage)
-- Fichier : tests/P1_M1_auth/test_m1_sql.sql
-- Exécution : psql -v ON_ERROR_STOP=1 -f tests/P1_M1_auth/test_m1_sql.sql
-- Note : Tout s'exécute dans une transaction annulée (ROLLBACK) pour rester
--        sans effet sur les données existantes.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_club_a       INT;
    v_club_b       INT;
    v_user_id      INT;
    v_count        INT;
    v_rows_updated INT;
    v_perm_ok      BOOLEAN;
    v_rls_blocked  BOOLEAN := false;
    v_ro_blocked   BOOLEAN := false;
BEGIN
    -- 1. Préparation des données de test
    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Test A', 'CTA_TEST', 'Technique', 'ACTIF')
    RETURNING id_club INTO v_club_a;

    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Test B', 'CTB_TEST', 'Culturel', 'ACTIF')
    RETURNING id_club INTO v_club_b;

    CALL sp_creer_utilisateur(
        'president_test_p1',
        '$2b$12$exempleHashBcryptTestUniquementPourTests',
        'president_test_p1@enset.ma',
        'PRESIDENT',
        NULL,
        NULL,
        v_user_id
    );

    -- Vérifier que la permission CLUB_GERER est active pour ce président
    SELECT fn_verifier_permission(v_user_id, 'CLUB_GERER') INTO v_perm_ok;
    IF NOT v_perm_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 1 : permission CLUB_GERER attendue à true';
    END IF;

    -- 2. Test verrouillage après 5 échecs (sp_verrouiller_compte)
    FOR i IN 1..5 LOOP
        CALL sp_verrouiller_compte(v_user_id, 15);
    END LOOP;

    SELECT fn_verifier_permission(v_user_id, 'CLUB_GERER') INTO v_perm_ok;
    IF v_perm_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 2 : un compte verrouillé ne doit plus être autorisé';
    END IF;

    -- Déverrouiller puis désactiver le compte (actif = false)
    UPDATE utilisateur
    SET actif = false, verrouille_jusqua = NULL, tentatives_echec = 0
    WHERE id_utilisateur = v_user_id;

    SELECT fn_verifier_permission(v_user_id, 'CLUB_GERER') INTO v_perm_ok;
    IF v_perm_ok THEN
        RAISE EXCEPTION 'ÉCHEC TEST 3 : un compte inactif ne doit plus être autorisé';
    END IF;

    -- 3. Test RLS : un président (app_rw + app.club_id) ne lit ni ne modifie un autre club
    EXECUTE format('SET LOCAL app.club_id = %L', v_club_a);
    SET LOCAL ROLE app_rw;

    SELECT count(*) INTO v_count
    FROM club
    WHERE id_club IN (v_club_a, v_club_b);

    IF v_count <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 4 : RLS doit limiter la lecture à 1 club, obtenu %', v_count;
    END IF;

    UPDATE club SET description = 'modification interdite'
    WHERE id_club = v_club_b;
    GET DIAGNOSTICS v_rows_updated = ROW_COUNT;
    IF v_rows_updated <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 5 : un président a pu modifier un autre club';
    END IF;

    BEGIN
        INSERT INTO club (nom, sigle, domaine, etat)
        VALUES ('Club Interdit', 'CINT_TEST', 'Sportif', 'ACTIF');
    EXCEPTION WHEN insufficient_privilege THEN
        v_rls_blocked := true;
    END;

    RESET ROLE;
    RESET app.club_id;

    -- 4. Test rôle lecture seule app_ro : pas d'accès à mot_de_passe_hash ni DML
    SET LOCAL ROLE app_ro;
    BEGIN
        PERFORM mot_de_passe_hash FROM utilisateur LIMIT 1;
    EXCEPTION WHEN insufficient_privilege THEN
        v_ro_blocked := true;
    END;
    RESET ROLE;

    IF NOT v_rls_blocked THEN
        RAISE EXCEPTION 'ÉCHEC TEST 5b : un président ne doit pas pouvoir créer un autre club via RLS';
    END IF;

    IF NOT v_ro_blocked THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : app_ro ne doit pas pouvoir lire mot_de_passe_hash';
    END IF;

    RAISE NOTICE 'TOUS LES TESTS M1 SQL ONT REUSSI.';
END
$$;

ROLLBACK;
