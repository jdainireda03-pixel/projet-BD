-- =============================================================================
-- P4 | Module : M4 (Activités et cycle de vie)
-- Fichier : 30_activites.sql
-- Objets attendus :
--   - Tables : type_activite, activite, intervenant, activite_intervenant,
--              presence, activite_fichier, transition_etat
--   - Déclencheur : trg_activite_etat
--   - Procédures : sp_soumettre_activite, sp_marquer_realisee, sp_annuler_activite
--   - Fonction : fn_conflit_club
--   - Index : idx_activite_club_etat, idx_activite_dates, index GiST sur tsrange
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

-- -----------------------------------------------------------------------------
-- 1. Tables référentielles et métier
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS type_activite (
    id_type SERIAL PRIMARY KEY,
    libelle VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS transition_etat (
    etat_source   VARCHAR(30) NOT NULL,
    etat_cible    VARCHAR(30) NOT NULL,
    role_autorise VARCHAR(30) NOT NULL,
    PRIMARY KEY (etat_source, etat_cible, role_autorise)
);

CREATE TABLE IF NOT EXISTS activite (
    id_activite            SERIAL PRIMARY KEY,
    id_club                INTEGER NOT NULL,
    id_type                INTEGER NOT NULL REFERENCES type_activite(id_type),
    titre                  VARCHAR(200) NOT NULL,
    description            TEXT,
    objectifs              TEXT,
    date_debut             TIMESTAMP NOT NULL,
    date_fin               TIMESTAMP NOT NULL,
    nb_participants_prevus INTEGER NOT NULL DEFAULT 0 CHECK (nb_participants_prevus >= 0),
    budget_prevu           NUMERIC(10, 2) NOT NULL DEFAULT 0.00 CHECK (budget_prevu >= 0),
    etat                   VARCHAR(30) NOT NULL DEFAULT 'BROUILLON'
                           CHECK (etat IN (
                               'BROUILLON',
                               'SOUMISE',
                               'EN_EXAMEN',
                               'VALIDEE',
                               'REFUSEE',
                               'MODIFICATION',
                               'REALISEE',
                               'CLOTUREE',
                               'ANNULEE',
                               'ARCHIVEE'
                           )),
    cree_par               INTEGER NOT NULL,
    cree_le                TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    soumise_le             TIMESTAMP,
    CONSTRAINT chk_activite_dates CHECK (date_fin > date_debut)
    -- Décommenter une fois les tables P1/P2 créées dans la même base :
    -- , CONSTRAINT fk_activite_club FOREIGN KEY (id_club) REFERENCES club(id_club)
    -- , CONSTRAINT fk_activite_cree_par FOREIGN KEY (cree_par) REFERENCES utilisateur(id_utilisateur)
);

CREATE TABLE IF NOT EXISTS intervenant (
    id_intervenant SERIAL PRIMARY KEY,
    nom            VARCHAR(150) NOT NULL,
    qualite        VARCHAR(120),
    organisme      VARCHAR(150),
    contact        VARCHAR(150)
);

CREATE TABLE IF NOT EXISTS activite_intervenant (
    id_activite    INTEGER NOT NULL REFERENCES activite(id_activite) ON DELETE CASCADE,
    id_intervenant INTEGER NOT NULL REFERENCES intervenant(id_intervenant),
    PRIMARY KEY (id_activite, id_intervenant)
);

CREATE TABLE IF NOT EXISTS presence (
    id_activite INTEGER NOT NULL REFERENCES activite(id_activite) ON DELETE CASCADE,
    id_etudiant INTEGER NOT NULL,
    present     BOOLEAN NOT NULL DEFAULT TRUE,
    PRIMARY KEY (id_activite, id_etudiant)
    -- Décommenter une fois la table P2 créée :
    -- , CONSTRAINT fk_presence_etudiant FOREIGN KEY (id_etudiant) REFERENCES etudiant(id_etudiant)
);

CREATE TABLE IF NOT EXISTS activite_fichier (
    id_fichier  SERIAL PRIMARY KEY,
    id_activite INTEGER NOT NULL REFERENCES activite(id_activite) ON DELETE CASCADE,
    type        VARCHAR(30) NOT NULL CHECK (type IN ('PHOTO', 'FICHE', 'AUTRE')),
    chemin      VARCHAR(255) NOT NULL,
    ajoute_le   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- -----------------------------------------------------------------------------
-- 2. Transitions d'état par défaut (à aligner avec P1 / P5 si besoin)
-- -----------------------------------------------------------------------------

INSERT INTO transition_etat (etat_source, etat_cible, role_autorise) VALUES
    ('BROUILLON',    'SOUMISE',      'PRESIDENT'),
    ('BROUILLON',    'SOUMISE',      'BUREAU'),
    ('MODIFICATION', 'SOUMISE',      'PRESIDENT'),
    ('MODIFICATION', 'SOUMISE',      'BUREAU'),
    ('REFUSEE',      'BROUILLON',    'PRESIDENT'),
    ('SOUMISE',      'EN_EXAMEN',    'RVE'),
    ('EN_EXAMEN',    'VALIDEE',      'RVE'),
    ('EN_EXAMEN',    'REFUSEE',      'RVE'),
    ('EN_EXAMEN',    'MODIFICATION', 'RVE'),
    ('VALIDEE',      'REALISEE',     'PRESIDENT'),
    ('VALIDEE',      'REALISEE',     'RVE'),
    ('REALISEE',     'CLOTUREE',     'RVE'),
    ('CLOTUREE',     'ARCHIVEE',     'RVE'),
    ('BROUILLON',    'ANNULEE',      'PRESIDENT'),
    ('SOUMISE',      'ANNULEE',      'PRESIDENT'),
    ('VALIDEE',      'ANNULEE',      'PRESIDENT'),
    ('VALIDEE',      'ANNULEE',      'RVE')
ON CONFLICT DO NOTHING;

-- -----------------------------------------------------------------------------
-- 3. Index de recherche et de chevauchement temporel
-- -----------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_activite_club_etat
    ON activite (id_club, etat);

CREATE INDEX IF NOT EXISTS idx_activite_dates
    ON activite (date_debut, date_fin);

CREATE INDEX IF NOT EXISTS idx_activite_club_periode_gist
    ON activite USING gist (id_club, tsrange(date_debut, date_fin, '[)'));

-- -----------------------------------------------------------------------------
-- 4. Déclencheur de contrôle du cycle de vie (RG6 / RG9)
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_trg_activite_etat()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_role VARCHAR(30);
BEGIN
    -- Verrouillage des activités clôturées ou archivées (RG9)
    IF OLD.etat IN ('CLOTUREE', 'ARCHIVEE') AND NEW.etat IS DISTINCT FROM OLD.etat THEN
        RAISE EXCEPTION 'Activité % verrouillée : transition interdite depuis l''état %', OLD.id_activite, OLD.etat;
    END IF;

    IF OLD.etat = 'CLOTUREE' AND (
        NEW.titre IS DISTINCT FROM OLD.titre
        OR NEW.date_debut IS DISTINCT FROM OLD.date_debut
        OR NEW.date_fin IS DISTINCT FROM OLD.date_fin
        OR NEW.budget_prevu IS DISTINCT FROM OLD.budget_prevu
    ) THEN
        RAISE EXCEPTION 'Activité % clôturée : modification des données métier interdite', OLD.id_activite;
    END IF;

    -- Contrôle des transitions d'état via transition_etat (RG6)
    IF NEW.etat IS DISTINCT FROM OLD.etat THEN
        v_role := COALESCE(NULLIF(current_setting('app.role', true), ''), 'PRESIDENT');

        IF v_role <> 'ADMIN' AND NOT EXISTS (
            SELECT 1
            FROM transition_etat t
            WHERE t.etat_source = OLD.etat
              AND t.etat_cible = NEW.etat
              AND t.role_autorise = v_role
        ) THEN
            RAISE EXCEPTION 'Transition d''état interdite : % -> % pour le rôle %',
                OLD.etat, NEW.etat, v_role;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_activite_etat ON activite;

CREATE TRIGGER trg_activite_etat
    BEFORE UPDATE ON activite
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_activite_etat();

-- -----------------------------------------------------------------------------
-- 5. Fonction de détection de conflit d'horaire pour un club
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_conflit_club(
    p_id_club            INTEGER,
    p_date_debut         TIMESTAMP,
    p_date_fin           TIMESTAMP,
    p_id_activite_exclue INTEGER DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_conflit BOOLEAN;
BEGIN
    IF p_date_fin <= p_date_debut THEN
        RAISE EXCEPTION 'Intervalle invalide : date_fin doit être supérieure à date_debut';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM activite a
        WHERE a.id_club = p_id_club
          AND a.etat NOT IN ('BROUILLON', 'REFUSEE', 'ANNULEE', 'ARCHIVEE')
          AND (p_id_activite_exclue IS NULL OR a.id_activite <> p_id_activite_exclue)
          AND tsrange(a.date_debut, a.date_fin, '[)') && tsrange(p_date_debut, p_date_fin, '[)')
    ) INTO v_conflit;

    RETURN v_conflit;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Procédures métier : soumission, réalisation, annulation
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_soumettre_activite(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act activite%ROWTYPE;
BEGIN
    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite;
    END IF;

    IF btrim(COALESCE(v_act.titre, '')) = '' THEN
        RAISE EXCEPTION 'Impossible de soumettre : le titre de l''activité est obligatoire';
    END IF;

    IF v_act.budget_prevu <= 0 THEN
        RAISE EXCEPTION 'Impossible de soumettre : le budget prévisionnel doit être strictement positif';
    END IF;

    IF fn_conflit_club(v_act.id_club, v_act.date_debut, v_act.date_fin, v_act.id_activite) THEN
        RAISE EXCEPTION 'Conflit détecté : le club % a déjà une activité sur ce créneau', v_act.id_club;
    END IF;

    UPDATE activite
    SET etat = 'SOUMISE',
        soumise_le = CURRENT_TIMESTAMP
    WHERE id_activite = p_id_activite;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_marquer_realisee(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act activite%ROWTYPE;
BEGIN
    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite;
    END IF;

    IF v_act.etat <> 'VALIDEE' THEN
        RAISE EXCEPTION 'Seule une activité VALIDEE peut passer à REALISEE (état actuel : %)', v_act.etat;
    END IF;

    UPDATE activite
    SET etat = 'REALISEE'
    WHERE id_activite = p_id_activite;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_annuler_activite(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act activite%ROWTYPE;
BEGIN
    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite;
    END IF;

    IF v_act.etat IN ('REALISEE', 'CLOTUREE', 'ARCHIVEE') THEN
        RAISE EXCEPTION 'Impossible d''annuler une activité déjà %', v_act.etat;
    END IF;

    UPDATE activite
    SET etat = 'ANNULEE'
    WHERE id_activite = p_id_activite;

    -- Libération automatique des réservations si la table reservation existe déjà (RG5)
    IF to_regclass('public.reservation') IS NOT NULL THEN
        EXECUTE 'UPDATE reservation SET statut = ''ANNULEE'' WHERE id_activite = $1 AND statut IN (''EN_ATTENTE'', ''ACCEPTEE'')'
        USING p_id_activite;
    END IF;
END;
$$;
