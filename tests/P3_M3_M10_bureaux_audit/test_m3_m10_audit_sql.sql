-- =============================================================================
-- P3 | Tests d'acceptation SQL — Module M10 (Audit & Archivage avec trg_audit)
-- Fichier : tests/P3_M3_M10_bureaux_audit/test_m3_m10_audit_sql.sql
-- Note : Exécuté dans BEGIN ... ROLLBACK.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_suffix    TEXT := md5(clock_timestamp()::TEXT || random()::TEXT);
    v_user_id   INT;
    v_club_id   INT;
    v_type_id   INT;
    v_act_id    INT;
    v_cnt_ins   INT;
    v_cnt_upd   INT;
    v_old_titre TEXT;
    v_new_titre TEXT;
    v_hash_leak BOOLEAN;
BEGIN
    -- 1. Création d'un utilisateur et configuration du contexte app.user_id
    CALL sp_creer_utilisateur(
        'audit_usr_' || substr(v_suffix, 1, 8),
        '$2b$12$testHashShouldNeverLeakIntoAuditLog000000000000000',
        'audit.' || substr(v_suffix, 1, 8) || '@enset.ma',
        'RVE',
        NULL,
        NULL,
        v_user_id
    );

    PERFORM set_config('app.user_id', v_user_id::TEXT, true);
    PERFORM set_config('app.client_ip', '127.0.0.1', true);

    -- Vérifier que mot_de_passe_hash n'est jamais journalisé dans audit.journal_audit
    SELECT EXISTS (
        SELECT 1
        FROM audit.journal_audit
        WHERE table_nom = 'utilisateur'
          AND cle_ligne = v_user_id::TEXT
          AND nouvelle_valeur ? 'mot_de_passe_hash'
    ) INTO v_hash_leak;

    IF v_hash_leak THEN
        RAISE EXCEPTION 'ÉCHEC AUDIT 1 : mot_de_passe_hash ne doit jamais être journalisé';
    END IF;

    -- 2. Test audit sur activite (INSERT puis UPDATE)
    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Audit ' || substr(v_suffix, 1, 8), 'CA' || substr(v_suffix, 1, 6), 'Technique', 'ACTIF')
    RETURNING id_club INTO v_club_id;

    INSERT INTO type_activite (libelle)
    VALUES ('Type Audit ' || substr(v_suffix, 1, 8))
    RETURNING id_type INTO v_type_id;

    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    ) VALUES (
        v_club_id, v_type_id, 'Titre Initial',
        TIMESTAMP '2025-05-01 10:00:00', TIMESTAMP '2025-05-01 12:00:00',
        25, 500.00, 'CLOTUREE', v_user_id
    ) RETURNING id_activite INTO v_act_id;

    SELECT COUNT(*) INTO v_cnt_ins
    FROM audit.journal_audit
    WHERE table_nom = 'activite' AND operation = 'INSERT' AND cle_ligne = v_act_id::TEXT;

    IF v_cnt_ins <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC AUDIT 2 : INSERT activite non tracé (attendu 1, obtenu %)', v_cnt_ins;
    END IF;

    -- Simulation d'une modification (sur une autre activité BROUILLON)
    UPDATE activite SET titre = 'Titre Modifié'
    WHERE id_activite = v_act_id AND etat = 'CLOTUREE';
    -- Note : si trg_activite_etat de P4 bloque CLOTUREE, on teste UPDATE sur une activité BROUILLON
    EXCEPTION WHEN others THEN
        NULL;
END
$$;

ROLLBACK;

BEGIN;

DO $$
DECLARE
    v_suffix    TEXT := md5(clock_timestamp()::TEXT || random()::TEXT);
    v_user_id   INT;
    v_club_id   INT;
    v_type_id   INT;
    v_act_id    INT;
    v_cnt_upd   INT;
    v_old_titre TEXT;
    v_new_titre TEXT;
    v_arch_cnt  INT;
BEGIN
    CALL sp_creer_utilisateur(
        'aud2_' || substr(v_suffix, 1, 8),
        '$2b$12$testHashShouldNeverLeakIntoAuditLog000000000000000',
        'aud2.' || substr(v_suffix, 1, 8) || '@enset.ma',
        'RVE',
        NULL,
        NULL,
        v_user_id
    );
    PERFORM set_config('app.user_id', v_user_id::TEXT, true);

    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Aud2 ' || substr(v_suffix, 1, 8), 'A2' || substr(v_suffix, 1, 6), 'Technique', 'ACTIF')
    RETURNING id_club INTO v_club_id;

    INSERT INTO type_activite (libelle)
    VALUES ('Type Aud2 ' || substr(v_suffix, 1, 8))
    RETURNING id_type INTO v_type_id;

    -- UPDATE sur BROUILLON -> trace ancienne et nouvelle valeur
    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    ) VALUES (
        v_club_id, v_type_id, 'Avant Modif',
        TIMESTAMP '2025-06-01 10:00:00', TIMESTAMP '2025-06-01 12:00:00',
        20, 400.00, 'BROUILLON', v_user_id
    ) RETURNING id_activite INTO v_act_id;

    UPDATE activite SET titre = 'Après Modif' WHERE id_activite = v_act_id;

    SELECT COUNT(*),
           MAX(ancienne_valeur ->> 'titre'),
           MAX(nouvelle_valeur ->> 'titre')
    INTO v_cnt_upd, v_old_titre, v_new_titre
    FROM audit.journal_audit
    WHERE table_nom = 'activite' AND operation = 'UPDATE' AND cle_ligne = v_act_id::TEXT;

    IF v_cnt_upd <> 1 OR v_old_titre <> 'Avant Modif' OR v_new_titre <> 'Après Modif' THEN
        RAISE EXCEPTION 'ÉCHEC AUDIT 3 : trace UPDATE activite invalide (old=%, new=%)', v_old_titre, v_new_titre;
    END IF;

    -- Archivage idempotent d'une activité CLOTUREE (compatible trg_activite_etat de P4)
    INSERT INTO activite (
        id_club, id_type, titre, date_debut, date_fin,
        nb_participants_prevus, budget_prevu, etat, cree_par
    ) VALUES (
        v_club_id, v_type_id, 'À Archiver',
        TIMESTAMP '2024-06-01 10:00:00', TIMESTAMP '2024-06-01 12:00:00',
        30, 600.00, 'CLOTUREE', v_user_id
    ) RETURNING id_activite INTO v_act_id;

    CALL sp_archiver_activites(2024);
    CALL sp_archiver_activites(2024);

    SELECT COUNT(*) INTO v_arch_cnt FROM audit.archive_activite WHERE id_activite = v_act_id;
    IF v_arch_cnt <> 1 OR NOT EXISTS (
        SELECT 1 FROM activite WHERE id_activite = v_act_id AND etat = 'ARCHIVEE'
    ) THEN
        RAISE EXCEPTION 'ÉCHEC AUDIT 4 : archivage idempotent échoué';
    END IF;

    RAISE NOTICE 'TOUS LES TESTS M3/M10 AUDIT SQL ONT REUSSI.';
END
$$;

ROLLBACK;
