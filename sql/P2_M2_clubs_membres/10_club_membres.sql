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
-- 4. Suppression logique des étudiants
-- -----------------------------------------------------------------------------

-- Interdit la suppression physique d'un étudiant ayant un historique.
CREATE OR REPLACE FUNCTION fn_trg_etudiant_no_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM adhesion      WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM ade_membre    WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM bureau_membre WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM presence      WHERE id_etudiant = OLD.id_etudiant)
    OR EXISTS (SELECT 1 FROM utilisateur   WHERE id_etudiant = OLD.id_etudiant) THEN
        RAISE EXCEPTION
            'Suppression physique interdite : l''étudiant % possède un historique. Utilisez la suppression logique (sp_supprimer_etudiant).',
            OLD.id_etudiant
            USING ERRCODE = '23503';
    END IF;

    RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_etudiant_no_delete ON etudiant;

CREATE TRIGGER trg_etudiant_no_delete
    BEFORE DELETE ON etudiant
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_etudiant_no_delete();

-- Suppression logique : désactive l'étudiant et clôture ses adhésions ouvertes.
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

    -- Adhésions futures non commencées : annulées
    DELETE FROM adhesion
    WHERE id_etudiant = p_id_etudiant
      AND date_fin IS NULL
      AND date_debut > CURRENT_DATE;

    -- Adhésions en cours : clôturées à la date du jour
    UPDATE adhesion
    SET date_fin = CURRENT_DATE
    WHERE id_etudiant = p_id_etudiant
      AND date_fin IS NULL;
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

GRANT EXECUTE ON PROCEDURE sp_ajouter_membre    TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_sortir_membre     TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_supprimer_etudiant TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_importer_etudiants TO app_rw, app_admin;

REVOKE ALL ON etudiant_import_staging, etudiant_import_rapport FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON etudiant_import_staging TO app_rw;
GRANT SELECT, INSERT ON etudiant_import_rapport TO app_rw;
GRANT SELECT ON etudiant_import_rapport TO app_ro;
GRANT ALL PRIVILEGES ON etudiant_import_staging, etudiant_import_rapport TO app_admin;
GRANT USAGE, SELECT ON SEQUENCE
    etudiant_import_staging_id_ligne_seq,
    etudiant_import_rapport_id_rapport_seq
TO app_rw, app_admin;
