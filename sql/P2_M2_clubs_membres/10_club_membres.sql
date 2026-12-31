-- =============================================================================
-- P2 | Module : M2 (Clubs, membres, ADE et marraines/parrains)
-- Fichier : 10_club_membres.sql
-- SGBD    : PostgreSQL 15
-- Prérequis : P1_M1_conception_auth/01_schema.sql (tables etudiant, club,
--             adhesion, ade, ade_membre, parrain, parrainage) et
--             P1_M1_conception_auth/02_roles_grants.sql (rôles app_rw, app_ro,
--             app_admin).
-- Contenu :
--   - Index : idx_adhesion_club, idx_etudiant_nom, index partiel membres actifs
--   - Vues : v_membres_actifs_club, v_effectif_club
--   - Procédures : sp_ajouter_membre, sp_sortir_membre, sp_supprimer_etudiant
--   - Déclencheur anti-suppression physique d'un étudiant avec historique
--   - Import CSV des étudiants (staging + COPY + rapport des lignes rejetées)
-- Script rejouable (idempotent).
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- -----------------------------------------------------------------------------
-- 1. Index
-- -----------------------------------------------------------------------------

-- Historique et membres actifs d'un club
CREATE INDEX IF NOT EXISTS idx_adhesion_club
    ON adhesion (id_club, date_fin);

-- Recherche d'étudiant insensible à la casse (autocomplétion)
CREATE INDEX IF NOT EXISTS idx_etudiant_nom
    ON etudiant (lower(nom), lower(prenom));

-- Index partiel : uniquement les adhésions ouvertes (membres actifs)
CREATE INDEX IF NOT EXISTS idx_adhesion_club_etudiant_actifs
    ON adhesion (id_club, id_etudiant)
    WHERE date_fin IS NULL;

CREATE INDEX IF NOT EXISTS idx_adhesion_etudiant
    ON adhesion (id_etudiant);

-- Filtre GET /clubs?domaine=&etat=
CREATE INDEX IF NOT EXISTS idx_club_domaine_etat
    ON club (domaine, etat);

CREATE INDEX IF NOT EXISTS idx_ade_membre_etudiant
    ON ade_membre (id_etudiant);

CREATE INDEX IF NOT EXISTS idx_parrainage_club
    ON parrainage (id_club);

CREATE INDEX IF NOT EXISTS idx_parrainage_ade
    ON parrainage (id_ade);

-- -----------------------------------------------------------------------------
-- 2. Vues
-- -----------------------------------------------------------------------------

-- Membres actifs d'un club (utilisée par le trombinoscope de P6)
CREATE OR REPLACE VIEW v_membres_actifs_club WITH (security_invoker = true) AS
SELECT
    c.id_club,
    c.nom          AS club_nom,
    c.sigle        AS club_sigle,
    e.id_etudiant,
    e.cne_massar,
    e.nom,
    e.prenom,
    e.filiere,
    e.annee_etude,
    e.email,
    e.photo_path,
    a.id_adhesion,
    a.fonction,
    a.date_debut
FROM adhesion a
JOIN club c     ON c.id_club = a.id_club
JOIN etudiant e ON e.id_etudiant = a.id_etudiant
WHERE a.date_fin IS NULL
  AND e.actif = true;

-- Effectif (membres actifs et étudiants actifs) par club
CREATE OR REPLACE VIEW v_effectif_club WITH (security_invoker = true) AS
SELECT
    c.id_club,
    c.nom,
    c.sigle,
    c.domaine,
    c.etat,
    COUNT(e.id_etudiant) AS effectif
FROM club c
LEFT JOIN adhesion a ON a.id_club = c.id_club
                    AND a.date_fin IS NULL
LEFT JOIN etudiant e ON e.id_etudiant = a.id_etudiant
                    AND e.actif = true
GROUP BY c.id_club, c.nom, c.sigle, c.domaine, c.etat;

-- -----------------------------------------------------------------------------
-- 3. Procédures d'adhésion
-- -----------------------------------------------------------------------------

-- Ajoute un membre à un club.
-- Règles : club ACTIF, étudiant existant et actif, pas d'adhésion ouverte
-- identique (même étudiant, même club), pas de doublon (étudiant, club, date).
-- p_fonction NULL ou vide -> 'Membre' ; p_date_debut NULL -> date du jour.
CREATE OR REPLACE PROCEDURE sp_ajouter_membre(
    IN  p_id_club     INT,
    IN  p_id_etudiant INT,
    IN  p_fonction    VARCHAR,
    IN  p_date_debut  DATE,
    OUT p_id_adhesion INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_etat_club  VARCHAR(20);
    v_actif_etud BOOLEAN;
    v_fonction   VARCHAR(60);
    v_date_debut DATE;
BEGIN
    -- Verrouille la ligne du club pour sérialiser les ajouts concurrents
    SELECT etat INTO v_etat_club
    FROM club
    WHERE id_club = p_id_club
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Club introuvable : %', p_id_club
            USING ERRCODE = 'P0002';
    END IF;

    IF v_etat_club <> 'ACTIF' THEN
        RAISE EXCEPTION 'Impossible d''ajouter un membre : le club % est à l''état %',
            p_id_club, v_etat_club
            USING ERRCODE = '23514';
    END IF;

    SELECT actif INTO v_actif_etud
    FROM etudiant
    WHERE id_etudiant = p_id_etudiant;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Étudiant introuvable : %', p_id_etudiant
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_actif_etud THEN
        RAISE EXCEPTION 'Étudiant % supprimé logiquement (actif = false)', p_id_etudiant
            USING ERRCODE = '23514';
    END IF;

    -- Adhésion ouverte identique déjà présente
    IF EXISTS (
        SELECT 1
        FROM adhesion
        WHERE id_etudiant = p_id_etudiant
          AND id_club = p_id_club
          AND date_fin IS NULL
    ) THEN
        RAISE EXCEPTION 'Adhésion refusée : l''étudiant % est déjà membre du club %',
            p_id_etudiant, p_id_club
            USING ERRCODE = '23505';
    END IF;

    v_fonction   := left(COALESCE(NULLIF(trim(p_fonction), ''), 'Membre'), 60);
    v_date_debut := COALESCE(p_date_debut, CURRENT_DATE);

    BEGIN
        INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut)
        VALUES (p_id_etudiant, p_id_club, v_fonction, v_date_debut)
        RETURNING id_adhesion INTO p_id_adhesion;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'Adhésion refusée : une adhésion existe déjà pour cet étudiant, ce club et la date %',
            v_date_debut
            USING ERRCODE = '23505';
    END;
END;
$$;

-- Renseigne la date de fin d'une adhésion ouverte (sortie du club).
CREATE OR REPLACE PROCEDURE sp_sortir_membre(
    IN p_id_adhesion INT,
    IN p_date_fin    DATE DEFAULT CURRENT_DATE
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_date_debut  DATE;
    v_date_fin    DATE;
    v_date_sortie DATE;
BEGIN
    SELECT date_debut, date_fin INTO v_date_debut, v_date_fin
    FROM adhesion
    WHERE id_adhesion = p_id_adhesion
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Adhésion introuvable : %', p_id_adhesion
            USING ERRCODE = 'P0002';
    END IF;

    IF v_date_fin IS NOT NULL THEN
        RAISE EXCEPTION 'Le membre est déjà sorti du club (date de fin : %)', v_date_fin
            USING ERRCODE = '23514';
    END IF;

    v_date_sortie := COALESCE(p_date_fin, CURRENT_DATE);

    IF v_date_sortie < v_date_debut THEN
        RAISE EXCEPTION 'Date de sortie (%) antérieure à la date d''adhésion (%)',
            v_date_sortie, v_date_debut
            USING ERRCODE = '23514';
    END IF;

    UPDATE adhesion
    SET date_fin = v_date_sortie
    WHERE id_adhesion = p_id_adhesion;
END;
$$;

-- -----------------------------------------------------------------------------
-- 4. Comptes automatiques, rôles dynamiques et suppression logique / réactivation
-- -----------------------------------------------------------------------------

-- Recalcule dynamiquement le rôle applicatif d'un étudiant selon ses mandats EN_COURS :
--   1) Titulaire du poste 'Président' dans un mandat EN_COURS (adhésion active) -> PRESIDENT
--   2) Titulaire d'un autre poste de bureau dans un mandat EN_COURS -> BUREAU
--   3) Sinon -> ETUDIANT
-- Ne modifie jamais les comptes staff (ADMIN, RVE, ADMINISTRATION, PARRAIN).
CREATE OR REPLACE FUNCTION fn_sync_student_role(p_id_etudiant INT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_actif          BOOLEAN;
    v_target_code    VARCHAR(30);
    v_target_role_id INT;
BEGIN
    IF p_id_etudiant IS NULL THEN
        RETURN;
    END IF;

    SELECT actif INTO v_actif
    FROM etudiant
    WHERE id_etudiant = p_id_etudiant;

    IF COALESCE(v_actif, false) THEN
        IF EXISTS (
            SELECT 1
            FROM bureau_membre bm
            JOIN mandat m ON m.id_mandat = bm.id_mandat
            JOIN poste p  ON p.id_poste = bm.id_poste
            JOIN adhesion a ON a.id_club = m.id_club
                           AND a.id_etudiant = bm.id_etudiant
                           AND a.date_fin IS NULL
            WHERE bm.id_etudiant = p_id_etudiant
              AND m.etat = 'EN_COURS'
              AND lower(p.libelle) LIKE 'président%'
        ) THEN
            v_target_code := 'PRESIDENT';
        ELSIF EXISTS (
            SELECT 1
            FROM bureau_membre bm
            JOIN mandat m ON m.id_mandat = bm.id_mandat
            JOIN adhesion a ON a.id_club = m.id_club
                           AND a.id_etudiant = bm.id_etudiant
                           AND a.date_fin IS NULL
            WHERE bm.id_etudiant = p_id_etudiant
              AND m.etat = 'EN_COURS'
        ) THEN
            v_target_code := 'BUREAU';
        ELSE
            v_target_code := 'ETUDIANT';
        END IF;
    ELSE
        v_target_code := 'ETUDIANT';
    END IF;

    SELECT id_role INTO v_target_role_id
    FROM role
    WHERE code = v_target_code;

    IF v_target_role_id IS NULL THEN
        RETURN;
    END IF;

    UPDATE utilisateur u
    SET id_role = v_target_role_id
    FROM role r
    WHERE u.id_etudiant = p_id_etudiant
      AND u.id_role = r.id_role
      AND r.code IN ('ETUDIANT', 'BUREAU', 'PRESIDENT')
      AND u.id_role <> v_target_role_id;
END;
$$;

-- Provisionnement et synchronisation automatiques du compte utilisateur d'un étudiant :
--   - INSERT : crée le compte ETUDIANT (login = email, mdp initial = ENSET@<cne_massar>, doit_changer_mdp = true)
--   - UPDATE : synchronise email/login, mdp initial si CNE corrigé avant 1re connexion, statut actif & bureaux
CREATE OR REPLACE FUNCTION fn_trg_etudiant_sync_utilisateur()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_role_etud INT;
    v_new_email VARCHAR(150);
    v_old_email VARCHAR(150);
    v_new_cne   VARCHAR(30);
    v_old_cne   VARCHAR(30);
BEGIN
    SELECT id_role INTO v_role_etud
    FROM role
    WHERE code = 'ETUDIANT';

    v_new_email := lower(btrim(NEW.email));
    v_new_cne   := btrim(NEW.cne_massar);

    IF TG_OP = 'INSERT' THEN
        IF v_role_etud IS NOT NULL
           AND NOT EXISTS (
               SELECT 1
               FROM utilisateur u
               WHERE u.id_etudiant = NEW.id_etudiant
                  OR lower(u.login) = v_new_email
                  OR lower(u.email) = v_new_email
           ) THEN
            INSERT INTO utilisateur (
                login, mot_de_passe_hash, email, id_role,
                id_etudiant, actif, doit_changer_mdp
            ) VALUES (
                v_new_email,
                crypt('ENSET@' || v_new_cne, gen_salt('bf', 8)),
                v_new_email,
                v_role_etud,
                NEW.id_etudiant,
                NEW.actif,
                true
            );
        END IF;
        RETURN NEW;
    END IF;

    -- TG_OP = 'UPDATE'
    v_old_email := lower(btrim(OLD.email));
    v_old_cne   := btrim(OLD.cne_massar);

    -- Synchroniser email / login canonique si l'e-mail change
    IF v_new_email IS DISTINCT FROM v_old_email THEN
        UPDATE utilisateur
        SET login = CASE WHEN lower(login) = v_old_email THEN v_new_email ELSE login END,
            email = CASE WHEN lower(email) = v_old_email THEN v_new_email ELSE email END
        WHERE id_etudiant = NEW.id_etudiant
          AND (lower(login) = v_old_email OR lower(email) = v_old_email);
    END IF;

    -- Si le CNE est corrigé avant la première connexion, régénérer le mot de passe temporaire
    IF v_new_cne IS DISTINCT FROM v_old_cne THEN
        UPDATE utilisateur
        SET mot_de_passe_hash = crypt('ENSET@' || v_new_cne, gen_salt('bf', 8))
        WHERE id_etudiant = NEW.id_etudiant
          AND doit_changer_mdp = true
          AND derniere_connexion IS NULL;
    END IF;

    -- Synchroniser activation / désactivation du compte
    IF NEW.actif IS DISTINCT FROM OLD.actif THEN
        UPDATE utilisateur
        SET actif = NEW.actif
        WHERE id_etudiant = NEW.id_etudiant;

        IF NOT NEW.actif THEN
            UPDATE session_token
            SET utilise = true
            WHERE utilise = false
              AND id_utilisateur IN (
                  SELECT id_utilisateur FROM utilisateur WHERE id_etudiant = NEW.id_etudiant
              );

            DELETE FROM bureau_membre bm
            USING mandat m
            WHERE bm.id_mandat = m.id_mandat
              AND m.etat = 'EN_COURS'
              AND bm.id_etudiant = NEW.id_etudiant;
        ELSIF v_role_etud IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM utilisateur WHERE id_etudiant = NEW.id_etudiant)
              AND NOT EXISTS (
                  SELECT 1 FROM utilisateur
                  WHERE lower(login) = v_new_email OR lower(email) = v_new_email
              ) THEN
            INSERT INTO utilisateur (
                login, mot_de_passe_hash, email, id_role,
                id_etudiant, actif, doit_changer_mdp
            ) VALUES (
                v_new_email,
                crypt('ENSET@' || v_new_cne, gen_salt('bf', 8)),
                v_new_email,
                v_role_etud,
                NEW.id_etudiant,
                true,
                true
            );
        END IF;

        PERFORM fn_sync_student_role(NEW.id_etudiant);
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_etudiant_sync_utilisateur ON etudiant;
CREATE TRIGGER trg_etudiant_sync_utilisateur
    AFTER INSERT OR UPDATE OF email, cne_massar, actif ON etudiant
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_etudiant_sync_utilisateur();

-- Sortie d'un club : retire le membre de tout bureau EN_COURS de ce club et recalcule son rôle
CREATE OR REPLACE FUNCTION fn_trg_adhesion_sync_bureau_role()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_etud_id INT;
    v_club_id INT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_etud_id := OLD.id_etudiant;
        v_club_id := OLD.id_club;

        DELETE FROM bureau_membre bm
        USING mandat m
        WHERE bm.id_mandat = m.id_mandat
          AND m.etat = 'EN_COURS'
          AND m.id_club = v_club_id
          AND bm.id_etudiant = v_etud_id;

        PERFORM fn_sync_student_role(v_etud_id);
        RETURN OLD;
    END IF;

    -- TG_OP = 'UPDATE' (clôture d'une adhésion)
    IF NEW.date_fin IS NOT NULL AND NEW.date_fin IS DISTINCT FROM OLD.date_fin THEN
        v_etud_id := NEW.id_etudiant;
        v_club_id := NEW.id_club;

        DELETE FROM bureau_membre bm
        USING mandat m
        WHERE bm.id_mandat = m.id_mandat
          AND m.etat = 'EN_COURS'
          AND m.id_club = v_club_id
          AND bm.id_etudiant = v_etud_id
          AND NEW.date_fin <= GREATEST(m.date_debut, CURRENT_DATE);

        PERFORM fn_sync_student_role(v_etud_id);
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_adhesion_sync_bureau_role ON adhesion;
CREATE TRIGGER trg_adhesion_sync_bureau_role
    AFTER UPDATE OF date_fin OR DELETE ON adhesion
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_adhesion_sync_bureau_role();

-- Provisionnement automatique du compte PARRAIN à la création d'un encadrant
CREATE OR REPLACE FUNCTION fn_trg_parrain_sync_utilisateur()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_role_parrain INT;
    v_new_email    VARCHAR(150);
    v_old_email    VARCHAR(150);
BEGIN
    SELECT id_role INTO v_role_parrain
    FROM role
    WHERE code = 'PARRAIN';

    v_new_email := lower(btrim(NEW.email));

    IF TG_OP = 'INSERT' THEN
        IF v_role_parrain IS NOT NULL
           AND NOT EXISTS (
               SELECT 1
               FROM utilisateur u
               WHERE u.id_parrain = NEW.id_parrain
                  OR lower(u.login) = v_new_email
                  OR lower(u.email) = v_new_email
           ) THEN
            INSERT INTO utilisateur (
                login, mot_de_passe_hash, email, id_role,
                id_parrain, actif, doit_changer_mdp
            ) VALUES (
                v_new_email,
                crypt('ENSET@Parrain', gen_salt('bf', 8)),
                v_new_email,
                v_role_parrain,
                NEW.id_parrain,
                true,
                true
            );
        END IF;
        RETURN NEW;
    END IF;

    v_old_email := lower(btrim(OLD.email));
    IF v_new_email IS DISTINCT FROM v_old_email THEN
        UPDATE utilisateur
        SET login = CASE WHEN lower(login) = v_old_email THEN v_new_email ELSE login END,
            email = CASE WHEN lower(email) = v_old_email THEN v_new_email ELSE email END
        WHERE id_parrain = NEW.id_parrain
          AND (lower(login) = v_old_email OR lower(email) = v_old_email);
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_parrain_sync_utilisateur ON parrain;
CREATE TRIGGER trg_parrain_sync_utilisateur
    AFTER INSERT OR UPDATE OF email ON parrain
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_parrain_sync_utilisateur();

-- Nettoie le compte auto-provisionné jamais utilisé lors de la suppression d'un parrain sans historique
CREATE OR REPLACE FUNCTION fn_trg_parrain_before_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    DELETE FROM utilisateur u
    WHERE u.id_parrain = OLD.id_parrain
      AND u.derniere_connexion IS NULL
      AND u.doit_changer_mdp = true
      AND NOT EXISTS (SELECT 1 FROM session_token s   WHERE s.id_utilisateur = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM reset_token r     WHERE r.id_utilisateur = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM activite a        WHERE a.cree_par = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM bilan b           WHERE b.saisi_par = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM reservation rs    WHERE rs.demande_par = u.id_utilisateur OR rs.traite_par = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM validation v      WHERE v.id_validateur = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM document_genere d WHERE d.genere_par = u.id_utilisateur)
      AND NOT EXISTS (SELECT 1 FROM notification n    WHERE n.id_utilisateur = u.id_utilisateur);
    RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_parrain_before_delete ON parrain;
CREATE TRIGGER trg_parrain_before_delete
    BEFORE DELETE ON parrain
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_parrain_before_delete();

-- Interdit la suppression physique d'un étudiant ayant un historique métier ou un compte déjà utilisé.
-- Un étudiant fraîchement créé sans historique et dont le compte auto-provisionné n'a jamais servi
-- reste supprimable physiquement (son compte vierge est nettoyé automatiquement).
CREATE OR REPLACE FUNCTION fn_trg_etudiant_no_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM adhesion      WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM ade_membre    WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM bureau_membre WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM presence      WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (
        SELECT 1
        FROM utilisateur u
        JOIN role r ON r.id_role = u.id_role
        WHERE u.id_etudiant = OLD.id_etudiant
          AND (
              u.derniere_connexion IS NOT NULL
              OR u.doit_changer_mdp = false
              OR r.code <> 'ETUDIANT'
              OR EXISTS (SELECT 1 FROM session_token s   WHERE s.id_utilisateur = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM reset_token rt    WHERE rt.id_utilisateur = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM activite a        WHERE a.cree_par = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM bilan b           WHERE b.saisi_par = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM reservation rs    WHERE rs.demande_par = u.id_utilisateur OR rs.traite_par = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM validation v      WHERE v.id_validateur = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM document_genere d WHERE d.genere_par = u.id_utilisateur)
              OR EXISTS (SELECT 1 FROM notification n    WHERE n.id_utilisateur = u.id_utilisateur)
          )
    ) THEN
        RAISE EXCEPTION
            'Suppression physique interdite : l''étudiant % possède un historique. Utilisez la suppression logique (sp_supprimer_etudiant).',
            OLD.id_etudiant
            USING ERRCODE = '23503';
    END IF;

    -- Nettoyer le compte auto-provisionné vierge afin de respecter la contrainte FK
    DELETE FROM utilisateur
    WHERE id_etudiant = OLD.id_etudiant;

    RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_etudiant_no_delete ON etudiant;

CREATE TRIGGER trg_etudiant_no_delete
    BEFORE DELETE ON etudiant
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_etudiant_no_delete();

-- Suppression logique : désactive l'étudiant (et son compte utilisateur via déclencheur),
-- retire ses postes de bureau en cours, et clôture ses adhésions clubs et ADE ouvertes.
CREATE OR REPLACE PROCEDURE sp_supprimer_etudiant(
    IN p_id_etudiant INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE etudiant
    SET actif = false
    WHERE id_etudiant = p_id_etudiant;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Étudiant introuvable : %', p_id_etudiant
            USING ERRCODE = 'P0002';
    END IF;

    -- Adhésions clubs futures non commencées : annulées
    DELETE FROM adhesion
    WHERE id_etudiant = p_id_etudiant
      AND date_fin IS NULL
      AND date_debut > CURRENT_DATE;

    -- Adhésions clubs en cours : clôturées à la date du jour
    UPDATE adhesion
    SET date_fin = CURRENT_DATE
    WHERE id_etudiant = p_id_etudiant
      AND date_fin IS NULL;

    -- Adhésions ADE futures non commencées : annulées ; en cours : clôturées
    DELETE FROM ade_membre
    WHERE id_etudiant = p_id_etudiant
      AND date_fin IS NULL
      AND date_debut > CURRENT_DATE;

    UPDATE ade_membre
    SET date_fin = CURRENT_DATE
    WHERE id_etudiant = p_id_etudiant
      AND date_fin IS NULL;
END;
$$;

-- Réactivation logique : réactive l'étudiant et son compte utilisateur associé.
CREATE OR REPLACE PROCEDURE sp_reactiver_etudiant(
    IN p_id_etudiant INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE etudiant
    SET actif = true
    WHERE id_etudiant = p_id_etudiant;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Étudiant introuvable : %', p_id_etudiant
            USING ERRCODE = 'P0002';
    END IF;
END;
$$;

-- -----------------------------------------------------------------------------
-- 5. Import CSV des étudiants
-- -----------------------------------------------------------------------------
-- Utilisation (psql, depuis la racine du dépôt) :
--   \copy etudiant_import_staging (cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance) FROM 'scripts/seed/etudiants_exemple.csv' WITH (FORMAT csv, HEADER true)
--   CALL sp_importer_etudiants();
--   SELECT * FROM etudiant_import_rapport WHERE statut = 'REJETEE' ORDER BY id_rapport;
-- Voir aussi scripts/seed/import_etudiants.sql.

-- Table de staging (colonnes texte pour ne pas échouer sur une ligne invalide)
CREATE TABLE IF NOT EXISTS etudiant_import_staging (
    id_ligne       SERIAL,
    cne_massar     VARCHAR(30),
    nom            VARCHAR(100),
    prenom         VARCHAR(100),
    filiere        VARCHAR(100),
    annee_etude    VARCHAR(10),
    email          VARCHAR(150),
    telephone      VARCHAR(30),
    date_naissance VARCHAR(30),
    CONSTRAINT pk_etudiant_import_staging PRIMARY KEY (id_ligne)
);

-- Rapport d'import : une ligne par ligne du fichier (importée ou rejetée)
CREATE TABLE IF NOT EXISTS etudiant_import_rapport (
    id_rapport  SERIAL,
    date_import TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    id_ligne    INT,
    cne_massar  VARCHAR(30),
    email       VARCHAR(150),
    statut      VARCHAR(10)  NOT NULL,
    motif       TEXT,
    CONSTRAINT pk_etudiant_import_rapport PRIMARY KEY (id_rapport),
    CONSTRAINT chk_etudiant_import_rapport_statut CHECK (statut IN ('IMPORTEE', 'REJETEE'))
);

-- Valide et importe les lignes présentes dans etudiant_import_staging.
-- Contrôles : champs obligatoires, format email, année dans (1..5),
-- date de naissance, doublons (base et fichier). Le staging est vidé à la fin.
CREATE OR REPLACE PROCEDURE sp_importer_etudiants(
    OUT p_total   INT,
    OUT p_inseres INT,
    OUT p_rejetes INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    r            RECORD;
    v_cne        VARCHAR(30);
    v_nom        VARCHAR(100);
    v_prenom     VARCHAR(100);
    v_filiere    VARCHAR(100);
    v_email      VARCHAR(150);
    v_tel        VARCHAR(30);
    v_annee      INT;
    v_date_naiss DATE;
    v_motif      TEXT;
BEGIN
    p_total   := 0;
    p_inseres := 0;
    p_rejetes := 0;

    FOR r IN SELECT * FROM etudiant_import_staging ORDER BY id_ligne LOOP
        p_total := p_total + 1;
        v_cne        := NULLIF(trim(COALESCE(r.cne_massar, '')), '');
        v_nom        := NULLIF(trim(COALESCE(r.nom, '')), '');
        v_prenom     := NULLIF(trim(COALESCE(r.prenom, '')), '');
        v_filiere    := NULLIF(trim(COALESCE(r.filiere, '')), '');
        v_email      := NULLIF(trim(COALESCE(r.email, '')), '');
        v_tel        := NULLIF(trim(COALESCE(r.telephone, '')), '');
        v_annee      := NULL;
        v_date_naiss := NULL;
        v_motif      := NULL;

        IF v_cne IS NULL THEN
            v_motif := 'CNE/MASSAR obligatoire';
        ELSIF v_nom IS NULL THEN
            v_motif := 'Nom obligatoire';
        ELSIF v_prenom IS NULL THEN
            v_motif := 'Prénom obligatoire';
        ELSIF v_filiere IS NULL THEN
            v_motif := 'Filière obligatoire';
        ELSIF v_email IS NULL THEN
            v_motif := 'Email obligatoire';
        ELSIF v_email !~ '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' THEN
            v_motif := 'Format d''email invalide';
        ELSIF NULLIF(trim(COALESCE(r.annee_etude, '')), '') IS NULL THEN
            v_motif := 'Année d''étude obligatoire';
        ELSIF trim(r.annee_etude) !~ '^[1-5]$' THEN
            v_motif := 'Année d''étude invalide (valeurs admises : 1 à 5)';
        ELSE
            v_annee := trim(r.annee_etude)::INT;
        END IF;

        -- Date de naissance facultative
        IF v_motif IS NULL
           AND NULLIF(trim(COALESCE(r.date_naissance, '')), '') IS NOT NULL THEN
            BEGIN
                v_date_naiss := trim(r.date_naissance)::DATE;
            EXCEPTION WHEN others THEN
                v_motif := 'Date de naissance invalide (format attendu : AAAA-MM-JJ)';
            END;
        END IF;

        -- Insertion : un doublon (base ou fichier) est capté par la contrainte UNIQUE
        IF v_motif IS NULL THEN
            BEGIN
                INSERT INTO etudiant (
                    cne_massar, nom, prenom, filiere, annee_etude,
                    email, telephone, date_naissance
                )                 VALUES (
                    v_cne, v_nom, v_prenom, v_filiere, v_annee,
                    v_email, v_tel, v_date_naiss
                );
            EXCEPTION
                WHEN unique_violation THEN
                    v_motif := 'Doublon : CNE/MASSAR ou email déjà présent (base ou fichier)';
                WHEN string_data_right_truncation THEN
                    v_motif := 'Valeur trop longue pour une colonne';
            END;
        END IF;

        IF v_motif IS NULL THEN
            p_inseres := p_inseres + 1;
            INSERT INTO etudiant_import_rapport (id_ligne, cne_massar, email, statut, motif)
            VALUES (r.id_ligne, v_cne, v_email, 'IMPORTEE', NULL);
        ELSE
            p_rejetes := p_rejetes + 1;
            INSERT INTO etudiant_import_rapport (id_ligne, cne_massar, email, statut, motif)
            VALUES (r.id_ligne, v_cne, v_email, 'REJETEE', v_motif);
        END IF;
    END LOOP;

    -- Le staging est vidé après chaque import
    DELETE FROM etudiant_import_staging;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Privilèges sur les nouveaux objets (rôles créés par P1)
-- -----------------------------------------------------------------------------

GRANT SELECT ON v_membres_actifs_club, v_effectif_club TO app_rw, app_ro, app_admin;

GRANT EXECUTE ON FUNCTION fn_sync_student_role(INT) TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_ajouter_membre      TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_sortir_membre       TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_supprimer_etudiant  TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_reactiver_etudiant  TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_importer_etudiants  TO app_rw, app_admin;

REVOKE ALL ON etudiant_import_staging, etudiant_import_rapport FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON etudiant_import_staging TO app_rw;
GRANT SELECT, INSERT ON etudiant_import_rapport TO app_rw;
GRANT SELECT ON etudiant_import_rapport TO app_ro;
GRANT ALL PRIVILEGES ON etudiant_import_staging, etudiant_import_rapport TO app_admin;
GRANT USAGE, SELECT ON SEQUENCE
    etudiant_import_staging_id_ligne_seq,
    etudiant_import_rapport_id_rapport_seq
TO app_rw, app_admin;
