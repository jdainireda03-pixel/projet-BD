-- =============================================================================
-- P1 | Module : Conception globale & M1 (Authentification et droits)
-- Fichier : 01_schema.sql
-- SGBD    : PostgreSQL 15
-- Description : Création des schémas (public, audit), des extensions et de
--               l'ensemble des tables du modèle relationnel en 3FN, dans
--               l'ordre strict des dépendances référentielles.
-- =============================================================================

-- 1. Schémas et extensions
CREATE SCHEMA IF NOT EXISTS audit;

CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 2. Référentiels de sécurité (M1 - P1)
CREATE TABLE IF NOT EXISTS role (
    id_role SERIAL,
    code    VARCHAR(30)  NOT NULL,
    libelle VARCHAR(100) NOT NULL,
    CONSTRAINT pk_role PRIMARY KEY (id_role),
    CONSTRAINT uq_role_code UNIQUE (code),
    CONSTRAINT chk_role_code CHECK (
        code IN ('ADMIN', 'RVE', 'ADMINISTRATION', 'PRESIDENT', 'BUREAU', 'ETUDIANT', 'PARRAIN')
    )
);

CREATE TABLE IF NOT EXISTS permission (
    id_permission SERIAL,
    code          VARCHAR(60) NOT NULL,
    description   TEXT,
    CONSTRAINT pk_permission PRIMARY KEY (id_permission),
    CONSTRAINT uq_permission_code UNIQUE (code)
);

CREATE TABLE IF NOT EXISTS role_permission (
    id_role       INT NOT NULL,
    id_permission INT NOT NULL,
    CONSTRAINT pk_role_permission PRIMARY KEY (id_role, id_permission),
    CONSTRAINT fk_role_permission_role FOREIGN KEY (id_role)
        REFERENCES role (id_role) ON DELETE CASCADE,
    CONSTRAINT fk_role_permission_permission FOREIGN KEY (id_permission)
        REFERENCES permission (id_permission) ON DELETE CASCADE
);

-- 3. Entités de base M2 (P2) nécessaires aux FKs utilisateur
CREATE TABLE IF NOT EXISTS etudiant (
    id_etudiant    SERIAL,
    cne_massar     VARCHAR(30)  NOT NULL,
    nom            VARCHAR(100) NOT NULL,
    prenom         VARCHAR(100) NOT NULL,
    filiere        VARCHAR(100) NOT NULL,
    annee_etude    INT          NOT NULL,
    email          VARCHAR(150) NOT NULL,
    telephone      VARCHAR(30),
    photo_path     VARCHAR(255),
    date_naissance DATE,
    actif          BOOLEAN      NOT NULL DEFAULT true,
    CONSTRAINT pk_etudiant PRIMARY KEY (id_etudiant),
    CONSTRAINT uq_etudiant_cne UNIQUE (cne_massar),
    CONSTRAINT uq_etudiant_email UNIQUE (email),
    CONSTRAINT chk_etudiant_annee CHECK (annee_etude BETWEEN 1 AND 5)
);

CREATE TABLE IF NOT EXISTS club (
    id_club       SERIAL,
    nom           VARCHAR(120) NOT NULL,
    sigle         VARCHAR(20),
    logo_path     VARCHAR(255),
    domaine       VARCHAR(60)  NOT NULL,
    description   TEXT,
    date_creation DATE,
    etat          VARCHAR(20)  NOT NULL DEFAULT 'ACTIF',
    email_contact VARCHAR(150),
    CONSTRAINT pk_club PRIMARY KEY (id_club),
    CONSTRAINT uq_club_nom UNIQUE (nom),
    CONSTRAINT uq_club_sigle UNIQUE (sigle),
    CONSTRAINT chk_club_etat CHECK (etat IN ('ACTIF', 'SUSPENDU', 'DISSOUS'))
);

CREATE TABLE IF NOT EXISTS ade (
    id_ade     SERIAL,
    nom        VARCHAR(120) NOT NULL,
    annee_univ VARCHAR(9)   NOT NULL,
    date_debut DATE         NOT NULL,
    date_fin   DATE         NOT NULL,
    CONSTRAINT pk_ade PRIMARY KEY (id_ade),
    CONSTRAINT chk_ade_dates CHECK (date_fin > date_debut)
);

CREATE TABLE IF NOT EXISTS parrain (
    id_parrain  SERIAL,
    nom         VARCHAR(100) NOT NULL,
    prenom      VARCHAR(100) NOT NULL,
    civilite    VARCHAR(10),
    fonction    VARCHAR(100),
    departement VARCHAR(100),
    email       VARCHAR(150) NOT NULL,
    telephone   VARCHAR(30),
    photo_path  VARCHAR(255),
    CONSTRAINT pk_parrain PRIMARY KEY (id_parrain),
    CONSTRAINT uq_parrain_email UNIQUE (email),
    CONSTRAINT chk_parrain_civilite CHECK (civilite IS NULL OR civilite IN ('Mme', 'M.'))
);

-- 4. Comptes utilisateurs et jetons (M1 - P1)
CREATE TABLE IF NOT EXISTS utilisateur (
    id_utilisateur     SERIAL,
    login              VARCHAR(150) NOT NULL,
    mot_de_passe_hash  VARCHAR(255) NOT NULL,
    email              VARCHAR(150) NOT NULL,
    id_role            INT          NOT NULL,
    id_etudiant        INT,
    id_parrain         INT,
    actif              BOOLEAN      NOT NULL DEFAULT true,
    doit_changer_mdp   BOOLEAN      NOT NULL DEFAULT false,
    derniere_connexion TIMESTAMP,
    tentatives_echec   INT          NOT NULL DEFAULT 0,
    verrouille_jusqua  TIMESTAMP,
    cree_le            TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_utilisateur PRIMARY KEY (id_utilisateur),
    CONSTRAINT uq_utilisateur_login UNIQUE (login),
    CONSTRAINT uq_utilisateur_email UNIQUE (email),
    CONSTRAINT fk_utilisateur_role FOREIGN KEY (id_role)
        REFERENCES role (id_role),
    CONSTRAINT fk_utilisateur_etudiant FOREIGN KEY (id_etudiant)
        REFERENCES etudiant (id_etudiant),
    CONSTRAINT fk_utilisateur_parrain FOREIGN KEY (id_parrain)
        REFERENCES parrain (id_parrain),
    CONSTRAINT chk_utilisateur_tentatives CHECK (tentatives_echec >= 0)
);

CREATE TABLE IF NOT EXISTS session_token (
    id_session     SERIAL,
    token_hash     VARCHAR(255) NOT NULL,
    id_utilisateur INT          NOT NULL,
    expire_le      TIMESTAMP    NOT NULL,
    utilise        BOOLEAN      NOT NULL DEFAULT false,
    cree_le        TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_session_token PRIMARY KEY (id_session),
    CONSTRAINT uq_session_token_hash UNIQUE (token_hash),
    CONSTRAINT fk_session_token_utilisateur FOREIGN KEY (id_utilisateur)
        REFERENCES utilisateur (id_utilisateur) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS reset_token (
    id_reset       SERIAL,
    token_hash     VARCHAR(255) NOT NULL,
    id_utilisateur INT          NOT NULL,
    expire_le      TIMESTAMP    NOT NULL,
    utilise        BOOLEAN      NOT NULL DEFAULT false,
    cree_le        TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_reset_token PRIMARY KEY (id_reset),
    CONSTRAINT uq_reset_token_hash UNIQUE (token_hash),
    CONSTRAINT fk_reset_token_utilisateur FOREIGN KEY (id_utilisateur)
        REFERENCES utilisateur (id_utilisateur) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_utilisateur_role ON utilisateur (id_role);
CREATE INDEX IF NOT EXISTS idx_session_token_utilisateur ON session_token (id_utilisateur);
CREATE INDEX IF NOT EXISTS idx_reset_token_utilisateur ON reset_token (id_utilisateur);

-- 5. Associations M2 (P2)
CREATE TABLE IF NOT EXISTS adhesion (
    id_adhesion SERIAL,
    id_etudiant INT         NOT NULL,
    id_club     INT         NOT NULL,
    fonction    VARCHAR(60) NOT NULL DEFAULT 'Membre',
    date_debut  DATE        NOT NULL,
    date_fin    DATE,
    CONSTRAINT pk_adhesion PRIMARY KEY (id_adhesion),
    CONSTRAINT fk_adhesion_etudiant FOREIGN KEY (id_etudiant)
        REFERENCES etudiant (id_etudiant),
    CONSTRAINT fk_adhesion_club FOREIGN KEY (id_club)
        REFERENCES club (id_club),
    CONSTRAINT chk_adhesion_dates CHECK (date_fin IS NULL OR date_fin >= date_debut),
    CONSTRAINT uq_adhesion_etudiant_club_date UNIQUE (id_etudiant, id_club, date_debut)
);

CREATE TABLE IF NOT EXISTS ade_membre (
    id_ade      INT         NOT NULL,
    id_etudiant INT         NOT NULL,
    fonction    VARCHAR(80) NOT NULL,
    date_debut  DATE        NOT NULL,
    date_fin    DATE,
    CONSTRAINT pk_ade_membre PRIMARY KEY (id_ade, id_etudiant, date_debut),
    CONSTRAINT fk_ade_membre_ade FOREIGN KEY (id_ade)
        REFERENCES ade (id_ade) ON DELETE CASCADE,
    CONSTRAINT fk_ade_membre_etudiant FOREIGN KEY (id_etudiant)
        REFERENCES etudiant (id_etudiant),
    CONSTRAINT chk_ade_membre_dates CHECK (date_fin IS NULL OR date_fin >= date_debut)
);

CREATE TABLE IF NOT EXISTS parrainage (
    id_parrainage SERIAL,
    id_parrain    INT  NOT NULL,
    id_club       INT,
    id_ade        INT,
    date_debut    DATE NOT NULL,
    date_fin      DATE,
    CONSTRAINT pk_parrainage PRIMARY KEY (id_parrainage),
    CONSTRAINT fk_parrainage_parrain FOREIGN KEY (id_parrain)
        REFERENCES parrain (id_parrain),
    CONSTRAINT fk_parrainage_club FOREIGN KEY (id_club)
        REFERENCES club (id_club),
    CONSTRAINT fk_parrainage_ade FOREIGN KEY (id_ade)
        REFERENCES ade (id_ade),
    CONSTRAINT chk_parrainage_cible CHECK (num_nonnulls(id_club, id_ade) = 1),
    CONSTRAINT chk_parrainage_dates CHECK (date_fin IS NULL OR date_fin >= date_debut)
);

-- 6. Bureaux et mandats M3 (P3)
CREATE TABLE IF NOT EXISTS poste (
    id_poste    SERIAL,
    libelle     VARCHAR(80) NOT NULL,
    ordre       INT         NOT NULL DEFAULT 1,
    obligatoire BOOLEAN     NOT NULL DEFAULT false,
    CONSTRAINT pk_poste PRIMARY KEY (id_poste),
    CONSTRAINT uq_poste_libelle UNIQUE (libelle)
);

CREATE TABLE IF NOT EXISTS mandat (
    id_mandat  SERIAL,
    id_club    INT         NOT NULL,
    annee_univ VARCHAR(9)  NOT NULL,
    date_debut DATE        NOT NULL,
    date_fin   DATE        NOT NULL,
    etat       VARCHAR(20) NOT NULL DEFAULT 'EN_COURS',
    CONSTRAINT pk_mandat PRIMARY KEY (id_mandat),
    CONSTRAINT fk_mandat_club FOREIGN KEY (id_club)
        REFERENCES club (id_club),
    CONSTRAINT chk_mandat_dates CHECK (date_fin > date_debut),
    CONSTRAINT chk_mandat_etat CHECK (etat IN ('EN_COURS', 'TERMINE', 'ANNULE'))
);

CREATE TABLE IF NOT EXISTS bureau_membre (
    id_mandat   INT NOT NULL,
    id_poste    INT NOT NULL,
    id_etudiant INT NOT NULL,
    CONSTRAINT pk_bureau_membre PRIMARY KEY (id_mandat, id_poste),
    CONSTRAINT fk_bureau_membre_mandat FOREIGN KEY (id_mandat)
        REFERENCES mandat (id_mandat) ON DELETE CASCADE,
    CONSTRAINT fk_bureau_membre_poste FOREIGN KEY (id_poste)
        REFERENCES poste (id_poste),
    CONSTRAINT fk_bureau_membre_etudiant FOREIGN KEY (id_etudiant)
        REFERENCES etudiant (id_etudiant),
    CONSTRAINT uq_bureau_membre_etudiant UNIQUE (id_mandat, id_etudiant)
);

-- 7. Activités et bilans M4/M7 (P4)
CREATE TABLE IF NOT EXISTS type_activite (
    id_type SERIAL,
    libelle VARCHAR(60) NOT NULL,
    CONSTRAINT pk_type_activite PRIMARY KEY (id_type),
    CONSTRAINT uq_type_activite_libelle UNIQUE (libelle)
);

CREATE TABLE IF NOT EXISTS transition_etat (
    etat_source   VARCHAR(20) NOT NULL,
    etat_cible    VARCHAR(20) NOT NULL,
    role_autorise VARCHAR(30) NOT NULL,
    CONSTRAINT pk_transition_etat PRIMARY KEY (etat_source, etat_cible, role_autorise)
);

CREATE TABLE IF NOT EXISTS activite (
    id_activite            SERIAL,
    id_club                INT            NOT NULL,
    id_type                INT            NOT NULL,
    titre                  VARCHAR(200)   NOT NULL,
    description            TEXT,
    objectifs              TEXT,
    date_debut             TIMESTAMP      NOT NULL,
    date_fin               TIMESTAMP      NOT NULL,
    nb_participants_prevus INT            NOT NULL,
    budget_prevu           NUMERIC(10, 2) NOT NULL DEFAULT 0,
    etat                   VARCHAR(20)    NOT NULL DEFAULT 'BROUILLON',
    cree_par               INT            NOT NULL,
    cree_le                TIMESTAMP      NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    soumise_le             TIMESTAMP,
    CONSTRAINT pk_activite PRIMARY KEY (id_activite),
    CONSTRAINT fk_activite_club FOREIGN KEY (id_club)
        REFERENCES club (id_club),
    CONSTRAINT fk_activite_type FOREIGN KEY (id_type)
        REFERENCES type_activite (id_type),
    CONSTRAINT fk_activite_cree_par FOREIGN KEY (cree_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT chk_activite_dates CHECK (date_fin > date_debut),
    CONSTRAINT chk_activite_participants CHECK (nb_participants_prevus > 0),
    CONSTRAINT chk_activite_budget CHECK (budget_prevu >= 0),
    CONSTRAINT chk_activite_etat CHECK (
        etat IN ('BROUILLON', 'SOUMISE', 'EN_EXAMEN', 'VALIDEE', 'REFUSEE', 'REALISEE', 'CLOTUREE', 'ANNULEE', 'ARCHIVEE')
    )
);

CREATE TABLE IF NOT EXISTS intervenant (
    id_intervenant SERIAL,
    nom            VARCHAR(120) NOT NULL,
    qualite        VARCHAR(120),
    organisme      VARCHAR(150),
    contact        VARCHAR(150),
    CONSTRAINT pk_intervenant PRIMARY KEY (id_intervenant)
);

CREATE TABLE IF NOT EXISTS activite_intervenant (
    id_activite    INT NOT NULL,
    id_intervenant INT NOT NULL,
    CONSTRAINT pk_activite_intervenant PRIMARY KEY (id_activite, id_intervenant),
    CONSTRAINT fk_activite_intervenant_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT fk_activite_intervenant_intervenant FOREIGN KEY (id_intervenant)
        REFERENCES intervenant (id_intervenant)
);

CREATE TABLE IF NOT EXISTS bilan (
    id_activite           INT            NOT NULL,
    nb_participants_reels INT,
    budget_reel           NUMERIC(10, 2),
    synthese              TEXT,
    points_forts          TEXT,
    difficultes           TEXT,
    prix_obtenus          TEXT,
    note_satisfaction     NUMERIC(3, 1),
    saisi_par             INT            NOT NULL,
    saisi_le              TIMESTAMP      NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_bilan PRIMARY KEY (id_activite),
    CONSTRAINT fk_bilan_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT fk_bilan_saisi_par FOREIGN KEY (saisi_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT chk_bilan_participants CHECK (nb_participants_reels IS NULL OR nb_participants_reels >= 0),
    CONSTRAINT chk_bilan_budget CHECK (budget_reel IS NULL OR budget_reel >= 0),
    CONSTRAINT chk_bilan_note CHECK (note_satisfaction IS NULL OR (note_satisfaction >= 0 AND note_satisfaction <= 10))
);

CREATE TABLE IF NOT EXISTS presence (
    id_activite INT     NOT NULL,
    id_etudiant INT     NOT NULL,
    present     BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT pk_presence PRIMARY KEY (id_activite, id_etudiant),
    CONSTRAINT fk_presence_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT fk_presence_etudiant FOREIGN KEY (id_etudiant)
        REFERENCES etudiant (id_etudiant)
);

CREATE TABLE IF NOT EXISTS activite_fichier (
    id_fichier  SERIAL,
    id_activite INT          NOT NULL,
    type        VARCHAR(20)  NOT NULL,
    chemin      VARCHAR(255) NOT NULL,
    CONSTRAINT pk_activite_fichier PRIMARY KEY (id_fichier),
    CONSTRAINT fk_activite_fichier_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT chk_activite_fichier_type CHECK (type IN ('PHOTO', 'FICHE', 'AUTRE'))
);

-- 8. Salles, réservations, validation et notifications M5/M6 (P5)
CREATE TABLE IF NOT EXISTS batiment (
    id_batiment SERIAL,
    nom         VARCHAR(100) NOT NULL,
    code        VARCHAR(20),
    CONSTRAINT pk_batiment PRIMARY KEY (id_batiment),
    CONSTRAINT uq_batiment_nom UNIQUE (nom),
    CONSTRAINT uq_batiment_code UNIQUE (code)
);

CREATE TABLE IF NOT EXISTS salle (
    id_salle    SERIAL,
    nom         VARCHAR(80) NOT NULL,
    id_batiment INT         NOT NULL,
    capacite    INT         NOT NULL,
    equipements JSONB       NOT NULL DEFAULT '[]'::jsonb,
    etat        VARCHAR(20) NOT NULL DEFAULT 'DISPONIBLE',
    CONSTRAINT pk_salle PRIMARY KEY (id_salle),
    CONSTRAINT fk_salle_batiment FOREIGN KEY (id_batiment)
        REFERENCES batiment (id_batiment),
    CONSTRAINT uq_salle_batiment_nom UNIQUE (id_batiment, nom),
    CONSTRAINT chk_salle_capacite CHECK (capacite > 0),
    CONSTRAINT chk_salle_etat CHECK (etat IN ('DISPONIBLE', 'MAINTENANCE'))
);

CREATE TABLE IF NOT EXISTS indisponibilite_salle (
    id_indisponibilite SERIAL,
    id_salle           INT          NOT NULL,
    debut              TIMESTAMP    NOT NULL,
    fin                TIMESTAMP    NOT NULL,
    motif              VARCHAR(150) NOT NULL,
    CONSTRAINT pk_indisponibilite_salle PRIMARY KEY (id_indisponibilite),
    CONSTRAINT fk_indisponibilite_salle FOREIGN KEY (id_salle)
        REFERENCES salle (id_salle) ON DELETE CASCADE,
    CONSTRAINT chk_indisponibilite_dates CHECK (fin > debut)
);

CREATE TABLE IF NOT EXISTS reservation (
    id_reservation SERIAL,
    id_salle       INT         NOT NULL,
    id_activite    INT         NOT NULL,
    debut          TIMESTAMP   NOT NULL,
    fin            TIMESTAMP   NOT NULL,
    statut         VARCHAR(20) NOT NULL DEFAULT 'EN_ATTENTE',
    motif_refus    TEXT,
    demande_par    INT         NOT NULL,
    traite_par     INT,
    traite_le      TIMESTAMP,
    CONSTRAINT pk_reservation PRIMARY KEY (id_reservation),
    CONSTRAINT fk_reservation_salle FOREIGN KEY (id_salle)
        REFERENCES salle (id_salle),
    CONSTRAINT fk_reservation_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT fk_reservation_demande_par FOREIGN KEY (demande_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT fk_reservation_traite_par FOREIGN KEY (traite_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT chk_reservation_dates CHECK (fin > debut),
    CONSTRAINT chk_reservation_statut CHECK (statut IN ('EN_ATTENTE', 'ACCEPTEE', 'REFUSEE', 'ANNULEE'))
);

CREATE TABLE IF NOT EXISTS validation (
    id_validation SERIAL,
    id_activite   INT         NOT NULL,
    id_validateur INT         NOT NULL,
    decision      VARCHAR(20) NOT NULL,
    commentaire   TEXT,
    date_decision TIMESTAMP   NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_validation PRIMARY KEY (id_validation),
    CONSTRAINT fk_validation_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT fk_validation_validateur FOREIGN KEY (id_validateur)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT chk_validation_decision CHECK (decision IN ('VALIDEE', 'REFUSEE', 'MODIFICATION')),
    CONSTRAINT chk_validation_commentaire CHECK (decision <> 'REFUSEE' OR commentaire IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS notification (
    id_notification SERIAL,
    id_utilisateur  INT          NOT NULL,
    titre           VARCHAR(150) NOT NULL,
    message         TEXT         NOT NULL,
    lien            VARCHAR(255),
    lu              BOOLEAN      NOT NULL DEFAULT false,
    cree_le         TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_notification PRIMARY KEY (id_notification),
    CONSTRAINT fk_notification_utilisateur FOREIGN KEY (id_utilisateur)
        REFERENCES utilisateur (id_utilisateur) ON DELETE CASCADE
);

-- 9. Documents générés M8 (P6)
CREATE SEQUENCE IF NOT EXISTS seq_ref_document START 1;

CREATE TABLE IF NOT EXISTS modele_document (
    id_modele          SERIAL,
    type               VARCHAR(30)  NOT NULL,
    nom_fichier_modele VARCHAR(255) NOT NULL,
    version            VARCHAR(20)  NOT NULL DEFAULT '1.0',
    CONSTRAINT pk_modele_document PRIMARY KEY (id_modele),
    CONSTRAINT chk_modele_document_type CHECK (
        type IN ('AFFICHE', 'AUTORISATION', 'FICHE_ACTIVITE', 'ATTESTATION', 'BILAN', 'TROMBINOSCOPE')
    )
);

CREATE TABLE IF NOT EXISTS document_genere (
    id_document      SERIAL,
    type             VARCHAR(30)  NOT NULL,
    id_activite      INT,
    id_club          INT,
    chemin           VARCHAR(255) NOT NULL,
    hash_sha256      CHAR(64)     NOT NULL,
    genere_par       INT          NOT NULL,
    genere_le        TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    numero_reference VARCHAR(40)  NOT NULL,
    CONSTRAINT pk_document_genere PRIMARY KEY (id_document),
    CONSTRAINT uq_document_genere_ref UNIQUE (numero_reference),
    CONSTRAINT fk_document_genere_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE SET NULL,
    CONSTRAINT fk_document_genere_club FOREIGN KEY (id_club)
        REFERENCES club (id_club) ON DELETE SET NULL,
    CONSTRAINT fk_document_genere_utilisateur FOREIGN KEY (genere_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT chk_document_genere_type CHECK (
        type IN ('AFFICHE', 'AUTORISATION', 'FICHE_ACTIVITE', 'ATTESTATION', 'BILAN', 'TROMBINOSCOPE')
    )
);

-- 10. Audit et archivage dans le schéma audit (M10 - P3)
CREATE TABLE IF NOT EXISTS audit.journal_audit (
    id_audit        BIGSERIAL,
    table_nom       VARCHAR(100) NOT NULL,
    operation       VARCHAR(10)  NOT NULL,
    cle_ligne       TEXT         NOT NULL,
    ancienne_valeur JSONB,
    nouvelle_valeur JSONB,
    id_utilisateur  INT,
    date_op         TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    adresse_ip      INET,
    CONSTRAINT pk_journal_audit PRIMARY KEY (id_audit),
    CONSTRAINT chk_journal_audit_op CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE'))
);

CREATE TABLE IF NOT EXISTS audit.archive_activite (
    id_archive     SERIAL,
    id_activite    INT          NOT NULL,
    club_nom       VARCHAR(120) NOT NULL,
    titre          VARCHAR(200) NOT NULL,
    date_debut     TIMESTAMP    NOT NULL,
    date_fin       TIMESTAMP    NOT NULL,
    bilan_resume   JSONB,
    date_archivage TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'UTC'),
    CONSTRAINT pk_archive_activite PRIMARY KEY (id_archive),
    CONSTRAINT uq_archive_activite_id UNIQUE (id_activite)
);

-- Migrations idempotentes sur utilisateur (compatibilité avec bases existantes)
ALTER TABLE utilisateur ALTER COLUMN login TYPE VARCHAR(150);
ALTER TABLE utilisateur ADD COLUMN IF NOT EXISTS doit_changer_mdp BOOLEAN NOT NULL DEFAULT false;

CREATE INDEX IF NOT EXISTS idx_utilisateur_etudiant
    ON utilisateur (id_etudiant) WHERE id_etudiant IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_utilisateur_parrain
    ON utilisateur (id_parrain) WHERE id_parrain IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_utilisateur_lower_login
    ON utilisateur (lower(login));
CREATE INDEX IF NOT EXISTS idx_utilisateur_lower_email
    ON utilisateur (lower(email));
