-- =============================================================================
-- P2 | Tests d'acceptation SQL — Module M2 (Clubs, membres, ADE, parrains)
-- Fichier : tests/P2_M2_clubs/test_m2_sql.sql
-- Exécution : psql -v ON_ERROR_STOP=1 -f tests/P2_M2_clubs/test_m2_sql.sql
-- Note : Tout s'exécute dans une transaction annulée (ROLLBACK).
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_club_actif     INT;
    v_club_suspendu  INT;
    v_etud1          INT;
    v_etud2          INT;
    v_etud3          INT;
    v_adhesion       INT;
    v_adhesion2      INT;
    v_erreur         BOOLEAN;
    v_date_fin       DATE;
    v_date_debut     DATE;
    v_fonction       VARCHAR;
    v_effectif       INT;
    v_nb             INT;
    v_actif          BOOLEAN;
    v_ade            INT;
    v_parrain        INT;
    v_total          INT;
    v_inseres        INT;
    v_rejetes        INT;
    v_max_rapport    INT;
BEGIN
    -- =========================================================================
    -- 0. Données de test (isolées par le ROLLBACK final)
    -- =========================================================================
    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Test P2 Actif', 'CTP2A', 'Test', 'ACTIF')
    RETURNING id_club INTO v_club_actif;

    INSERT INTO club (nom, sigle, domaine, etat)
    VALUES ('Club Test P2 Suspendu', 'CTP2S', 'Test', 'SUSPENDU')
    RETURNING id_club INTO v_club_suspendu;

    INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
    VALUES ('TP2-0001', 'Test', 'Alice', 'Génie Informatique', 2, 'tp2.alice@test.ma')
    RETURNING id_etudiant INTO v_etud1;

    INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
    VALUES ('TP2-0002', 'Test', 'Bob', 'Génie Civil', 1, 'tp2.bob@test.ma')
    RETURNING id_etudiant INTO v_etud2;

    INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
    VALUES ('TP2-0003', 'Test', 'Carl', 'Génie Civil', 3, 'tp2.carl@test.ma')
    RETURNING id_etudiant INTO v_etud3;

    -- =========================================================================
    -- TEST 1 : ajout d'un membre à un club ACTIF
    -- =========================================================================
    CALL sp_ajouter_membre(v_club_actif, v_etud1, 'Membre', DATE '2025-10-01', v_adhesion);
    IF v_adhesion IS NULL THEN
        RAISE EXCEPTION 'ÉCHEC TEST 1 : adhésion non créée';
    END IF;

    SELECT COUNT(*) INTO v_nb
    FROM adhesion
    WHERE id_adhesion = v_adhesion;
    IF v_nb <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 1 : adhésion introuvable';
    END IF;
    RAISE NOTICE 'TEST 1 OK : ajout d''un membre à un club ACTIF';

    -- =========================================================================
    -- TEST 2 : impossible d'inscrire deux fois (adhésion ouverte identique)
    -- =========================================================================
    v_erreur := false;
    BEGIN
        CALL sp_ajouter_membre(v_club_actif, v_etud1, 'Membre', DATE '2025-11-01', v_adhesion2);
    EXCEPTION WHEN unique_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 2 : doublon d''adhésion ouverte accepté';
    END IF;
    RAISE NOTICE 'TEST 2 OK : doublon d''adhésion ouverte refusé';

    -- =========================================================================
    -- TEST 3 : impossible d'inscrire deux fois le même étudiant dans le même
    --          club à la même date (contrainte UNIQUE directe)
    -- =========================================================================
    v_erreur := false;
    BEGIN
        INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut)
        VALUES (v_etud1, v_club_actif, 'Membre', DATE '2025-10-01');
    EXCEPTION WHEN unique_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 3 : doublon (étudiant, club, date) accepté';
    END IF;
    RAISE NOTICE 'TEST 3 OK : doublon (étudiant, club, date) refusé';

    -- =========================================================================
    -- TEST 4 : impossible d'ajouter un membre à un club SUSPENDU
    -- =========================================================================
    v_erreur := false;
    BEGIN
        CALL sp_ajouter_membre(v_club_suspendu, v_etud2, 'Membre', DATE '2025-10-01', v_adhesion2);
    EXCEPTION WHEN check_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 4 : ajout accepté dans un club SUSPENDU';
    END IF;
    RAISE NOTICE 'TEST 4 OK : ajout dans un club SUSPENDU refusé';

    -- =========================================================================
    -- TEST 5 : vues v_membres_actifs_club et v_effectif_club
    -- =========================================================================
    SELECT COUNT(*) INTO v_nb
    FROM v_membres_actifs_club
    WHERE id_club = v_club_actif
      AND id_etudiant = v_etud1
      AND fonction = 'Membre';
    IF v_nb <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 5 : membre absent de v_membres_actifs_club';
    END IF;

    SELECT effectif INTO v_effectif
    FROM v_effectif_club
    WHERE id_club = v_club_actif;
    IF v_effectif <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 5 : effectif attendu 1, obtenu %', v_effectif;
    END IF;
    RAISE NOTICE 'TEST 5 OK : vues membres actifs et effectif';

    -- =========================================================================
    -- TEST 6 : sortie d'un membre (sp_sortir_membre) puis réadhésion
    -- =========================================================================
    -- 6.1 : date de sortie antérieure à la date d'adhésion -> refusée
    v_erreur := false;
    BEGIN
        CALL sp_sortir_membre(v_adhesion, DATE '2025-09-30');
    EXCEPTION WHEN check_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : date de sortie antérieure à l''adhésion acceptée';
    END IF;

    -- 6.2 : sortie valide
    CALL sp_sortir_membre(v_adhesion, DATE '2026-01-31');
    SELECT date_fin INTO v_date_fin
    FROM adhesion
    WHERE id_adhesion = v_adhesion;
    IF v_date_fin IS DISTINCT FROM DATE '2026-01-31' THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : date_fin non renseignée';
    END IF;

    v_erreur := false;
    BEGIN
        CALL sp_sortir_membre(v_adhesion, DATE '2026-02-01');
    EXCEPTION WHEN check_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : sortie d''un membre déjà sorti acceptée';
    END IF;

    CALL sp_ajouter_membre(v_club_actif, v_etud1, 'Trésorier', DATE '2026-02-01', v_adhesion2);
    IF v_adhesion2 IS NULL THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : réadhésion après sortie refusée';
    END IF;

    SELECT effectif INTO v_effectif
    FROM v_effectif_club
    WHERE id_club = v_club_actif;
    IF v_effectif <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6 : effectif attendu 1 après réadhésion, obtenu %', v_effectif;
    END IF;
    RAISE NOTICE 'TEST 6 OK : sortie de membre et réadhésion';

    -- =========================================================================
    -- TEST 6b : valeurs par défaut de sp_ajouter_membre (fonction, date)
    -- =========================================================================
    CALL sp_ajouter_membre(v_club_actif, v_etud2, NULL, NULL, v_adhesion2);
    SELECT fonction, date_debut INTO v_fonction, v_date_debut
    FROM adhesion
    WHERE id_adhesion = v_adhesion2;
    IF v_fonction <> 'Membre' OR v_date_debut <> CURRENT_DATE THEN
        RAISE EXCEPTION 'ÉCHEC TEST 6b : valeurs par défaut non appliquées (fonction=%, date=%)',
            v_fonction, v_date_debut;
    END IF;
    RAISE NOTICE 'TEST 6b OK : fonction par défaut Membre et date du jour';

    -- =========================================================================
    -- TEST 7 : un parrainage vise exactement un club OU l'ADE
    -- =========================================================================
    INSERT INTO ade (nom, annee_univ, date_debut, date_fin)
    VALUES ('ADE Test P2', '2025-2026', DATE '2025-09-01', DATE '2026-08-31')
    RETURNING id_ade INTO v_ade;

    INSERT INTO parrain (nom, prenom, email)
    VALUES ('ParrainTest', 'Paul', 'tp2.paul@test.ma')
    RETURNING id_parrain INTO v_parrain;

    -- 7.1 : club ET ADE -> refusé
    v_erreur := false;
    BEGIN
        INSERT INTO parrainage (id_parrain, id_club, id_ade, date_debut)
        VALUES (v_parrain, v_club_actif, v_ade, DATE '2025-09-01');
    EXCEPTION WHEN check_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 7 : parrainage club + ADE accepté';
    END IF;

    -- 7.2 : ni club NI ADE -> refusé
    v_erreur := false;
    BEGIN
        INSERT INTO parrainage (id_parrain, date_debut)
        VALUES (v_parrain, DATE '2025-09-01');
    EXCEPTION WHEN check_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 7 : parrainage sans cible accepté';
    END IF;

    -- 7.3 : club seul -> accepté
    INSERT INTO parrainage (id_parrain, id_club, date_debut)
    VALUES (v_parrain, v_club_actif, DATE '2025-09-01');

    -- 7.4 : ADE seule -> acceptée
    INSERT INTO parrainage (id_parrain, id_ade, date_debut)
    VALUES (v_parrain, v_ade, DATE '2025-09-02');
    RAISE NOTICE 'TEST 7 OK : contrainte du parrainage (un club ou l''ADE)';

    -- =========================================================================
    -- TEST 8 : suppression physique interdite si historique, suppression
    --          logique autorisée
    -- =========================================================================
    v_erreur := false;
    BEGIN
        DELETE FROM etudiant WHERE id_etudiant = v_etud1;
    EXCEPTION WHEN foreign_key_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 8 : suppression physique d''un étudiant avec historique acceptée';
    END IF;

    CALL sp_supprimer_etudiant(v_etud1);

    SELECT actif INTO v_actif
    FROM etudiant
    WHERE id_etudiant = v_etud1;
    IF v_actif THEN
        RAISE EXCEPTION 'ÉCHEC TEST 8 : étudiant toujours actif après suppression logique';
    END IF;

    SELECT COUNT(*) INTO v_nb
    FROM adhesion
    WHERE id_etudiant = v_etud1
      AND date_fin IS NULL;
    IF v_nb <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 8 : adhésion ouverte non clôturée après suppression logique';
    END IF;

    -- Un étudiant supprimé logiquement ne peut plus adhérer
    v_erreur := false;
    BEGIN
        CALL sp_ajouter_membre(v_club_actif, v_etud1, 'Membre', DATE '2026-03-01', v_adhesion2);
    EXCEPTION WHEN check_violation THEN
        v_erreur := true;
    END;
    IF NOT v_erreur THEN
        RAISE EXCEPTION 'ÉCHEC TEST 8 : ajout d''un étudiant supprimé logiquement accepté';
    END IF;

    -- Un étudiant sans historique peut être supprimé physiquement
    DELETE FROM etudiant WHERE id_etudiant = v_etud3;
    SELECT COUNT(*) INTO v_nb
    FROM etudiant
    WHERE id_etudiant = v_etud3;
    IF v_nb <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 8 : suppression physique d''un étudiant sans historique impossible';
    END IF;
    RAISE NOTICE 'TEST 8 OK : suppression physique interdite avec historique, logique autorisée';

    -- =========================================================================
    -- TEST 9 : import CSV — doublons et lignes invalides rejetés et listés
    -- =========================================================================
    SELECT COALESCE(MAX(id_rapport), 0) INTO v_max_rapport
    FROM etudiant_import_rapport;

    DELETE FROM etudiant_import_staging;

    INSERT INTO etudiant_import_staging
        (cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance)
    VALUES
        -- ligne valide
        ('IMP-P2-0001', 'Import',   'Sara',      'Génie Informatique', '2', 'tp2.sara.import@test.ma',   '0600000001', '2003-04-12'),
        -- doublon avec un étudiant déjà en base (TP2-0001)
        ('TP2-0001',    'Doublon',  'Base',      'Génie Civil',        '1', 'tp2.doublon.base@test.ma',  '0600000002', '2003-05-01'),
        -- doublon dans le même fichier (IMP-P2-0001)
        ('IMP-P2-0001', 'Doublon',  'Fichier',   'Génie Civil',        '3', 'tp2.doublon.fichier@test.ma','0600000003', '2003-06-01'),
        -- année d'étude invalide
        ('IMP-P2-0004', 'Annee',    'Invalide',  'Génie Civil',        '9', 'tp2.annee.invalide@test.ma','0600000004', '2003-07-01'),
        -- nom obligatoire manquant
        ('IMP-P2-0005', '',         'SansNom',   'Génie Civil',        '1', 'tp2.sansnom@test.ma',       '0600000005', '2003-08-01');

    CALL sp_importer_etudiants(v_total, v_inseres, v_rejetes);

    IF v_total <> 5 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : total attendu 5, obtenu %', v_total;
    END IF;
    IF v_inseres <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : insérés attendus 1, obtenus %', v_inseres;
    END IF;
    IF v_rejetes <> 4 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : rejetés attendus 4, obtenus %', v_rejetes;
    END IF;

    SELECT COUNT(*) INTO v_nb
    FROM etudiant
    WHERE cne_massar = 'IMP-P2-0001';
    IF v_nb <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : étudiant valide non importé';
    END IF;

    SELECT COUNT(*) INTO v_nb
    FROM etudiant_import_rapport
    WHERE id_rapport > v_max_rapport
      AND statut = 'REJETEE'
      AND motif IS NOT NULL;
    IF v_nb <> 4 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : lignes rejetées absentes du rapport (% au lieu de 4)', v_nb;
    END IF;

    SELECT COUNT(*) INTO v_nb
    FROM etudiant_import_rapport
    WHERE id_rapport > v_max_rapport
      AND statut = 'IMPORTEE';
    IF v_nb <> 1 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : ligne importée absente du rapport';
    END IF;

    SELECT COUNT(*) INTO v_nb
    FROM etudiant_import_staging;
    IF v_nb <> 0 THEN
        RAISE EXCEPTION 'ÉCHEC TEST 9 : staging non vidé après import';
    END IF;
    RAISE NOTICE 'TEST 9 OK : import CSV avec rapport des lignes rejetées';

    RAISE NOTICE '=== Tous les tests P2 / M2 sont passés ===';
END
$$;

ROLLBACK;
