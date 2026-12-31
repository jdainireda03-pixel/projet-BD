-- =============================================================================
-- P4 | Module : M4 (Activités et cycle de vie)
-- Fichier : 30_activites.sql
-- SGBD    : PostgreSQL 15
-- Objets  :
--   - Référentiel type_activite & graphe transition_etat (aligné P1/P5)
--   - Index : idx_activite_club_etat, idx_activite_dates, index GiST tsrange
--   - Déclencheur : trg_activite_etat (RG6 / RG9, autorise CLOTUREE -> ARCHIVEE)
--   - Fonction : fn_conflit_club
--   - Procédures : sp_soumettre_activite, sp_marquer_realisee,
--                  sp_marquer_realisees_passees, sp_cloturer_activite,
--                  sp_annuler_activite
--   - Privilèges : app_rw, app_ro, app_admin
-- Rejouable : oui
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

-- -----------------------------------------------------------------------------
-- 1. Données de référence : type_activite et transition_etat
-- -----------------------------------------------------------------------------

INSERT INTO type_activite (libelle) VALUES
    ('Conférence'),
    ('Atelier'),
    ('Compétition'),
    ('Sortie'),
    ('Culturelle'),
    ('Sportive'),
    ('Caritative')
ON CONFLICT (libelle) DO NOTHING;

DELETE FROM transition_etat
WHERE etat_source = 'MODIFICATION' OR etat_cible = 'MODIFICATION';

INSERT INTO transition_etat (etat_source, etat_cible, role_autorise) VALUES
    ('BROUILLON',  'SOUMISE',   'PRESIDENT'),
    ('BROUILLON',  'SOUMISE',   'BUREAU'),
    ('BROUILLON',  'ANNULEE',   'PRESIDENT'),
    ('BROUILLON',  'ANNULEE',   'BUREAU'),
    ('REFUSEE',    'BROUILLON', 'PRESIDENT'),
    ('REFUSEE',    'BROUILLON', 'BUREAU'),
    ('SOUMISE',    'EN_EXAMEN', 'RVE'),
    ('SOUMISE',    'VALIDEE',   'RVE'),
    ('SOUMISE',    'REFUSEE',   'RVE'),
    ('SOUMISE',    'BROUILLON', 'RVE'),
    ('SOUMISE',    'ANNULEE',   'PRESIDENT'),
    ('SOUMISE',    'ANNULEE',   'RVE'),
    ('EN_EXAMEN',  'VALIDEE',   'RVE'),
    ('EN_EXAMEN',  'REFUSEE',   'RVE'),
    ('EN_EXAMEN',  'BROUILLON', 'RVE'),
    ('EN_EXAMEN',  'ANNULEE',   'RVE'),
    ('VALIDEE',    'REALISEE',  'PRESIDENT'),
    ('VALIDEE',    'REALISEE',  'BUREAU'),
    ('VALIDEE',    'REALISEE',  'RVE'),
    ('VALIDEE',    'ANNULEE',   'PRESIDENT'),
    ('VALIDEE',    'ANNULEE',   'RVE'),
    ('REALISEE',   'CLOTUREE',  'RVE'),
    ('CLOTUREE',   'ARCHIVEE',  'RVE')
ON CONFLICT DO NOTHING;

-- -----------------------------------------------------------------------------
-- 2. Index de recherche et de chevauchement temporel
-- -----------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_activite_club_etat
    ON activite (id_club, etat);

CREATE INDEX IF NOT EXISTS idx_activite_dates
    ON activite (date_debut, date_fin);

CREATE INDEX IF NOT EXISTS idx_activite_club_periode_gist
    ON activite USING gist (id_club, tsrange(date_debut, date_fin, '[)'));

-- -----------------------------------------------------------------------------
-- 3. Déclencheur de contrôle du cycle de vie (RG6 / RG9)
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_trg_activite_etat()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_role TEXT;
BEGIN
    v_role := COALESCE(NULLIF(current_setting('app.role', true), ''), 'PRESIDENT');

    -- Verrouillage des activités archivées (état final irréversible)
    IF OLD.etat = 'ARCHIVEE' THEN
        RAISE EXCEPTION 'Activité % archivée : toute modification est interdite (RG9)', OLD.id_activite
            USING ERRCODE = '23514';
    END IF;

    -- Verrouillage des activités clôturées (RG9) : seule la transition CLOTUREE -> ARCHIVEE est admise
    IF OLD.etat = 'CLOTUREE' THEN
        IF NEW.etat IS NOT DISTINCT FROM OLD.etat THEN
            IF NEW.titre IS DISTINCT FROM OLD.titre
               OR NEW.description IS DISTINCT FROM OLD.description
               OR NEW.objectifs IS DISTINCT FROM OLD.objectifs
               OR NEW.date_debut IS DISTINCT FROM OLD.date_debut
               OR NEW.date_fin IS DISTINCT FROM OLD.date_fin
               OR NEW.nb_participants_prevus IS DISTINCT FROM OLD.nb_participants_prevus
               OR NEW.budget_prevu IS DISTINCT FROM OLD.budget_prevu
               OR NEW.id_club IS DISTINCT FROM OLD.id_club
               OR NEW.id_type IS DISTINCT FROM OLD.id_type THEN
                RAISE EXCEPTION 'Activité % clôturée : modification des données métier interdite (RG9)', OLD.id_activite
                    USING ERRCODE = '23514';
            END IF;
        ELSIF NEW.etat <> 'ARCHIVEE' THEN
            RAISE EXCEPTION 'Activité % clôturée : seule la transition vers ARCHIVEE est autorisée (RG9)', OLD.id_activite
                USING ERRCODE = '23514';
        END IF;
    END IF;

    -- Contrôle des transitions d'état via transition_etat (RG6)
    IF NEW.etat IS DISTINCT FROM OLD.etat THEN
        IF v_role <> 'ADMIN' AND NOT EXISTS (
            SELECT 1
            FROM transition_etat t
            WHERE t.etat_source = OLD.etat
              AND t.etat_cible = NEW.etat
              AND t.role_autorise = v_role
        ) THEN
            RAISE EXCEPTION 'Transition d''état interdite : % -> % pour le rôle %',
                OLD.etat, NEW.etat, v_role
                USING ERRCODE = '23514';
        END IF;

        IF NEW.etat = 'SOUMISE' AND NEW.soumise_le IS NULL THEN
            NEW.soumise_le := (now() AT TIME ZONE 'UTC');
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
-- 4. Fonction de détection de conflit d'horaire pour un club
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
        RAISE EXCEPTION 'Intervalle invalide : date_fin doit être supérieure à date_debut'
            USING ERRCODE = '22023';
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
-- 5. Procédures métier : soumission, réalisation, clôture, annulation
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_soumettre_activite(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act       activite%ROWTYPE;
    v_club_etat VARCHAR(20);
    v_role      VARCHAR(30);
    v_prev_role TEXT;
BEGIN
    -- Vérifier acteur actif et permission ACTIVITE_SOUMETTRE (RG2)
    SELECT r.code INTO v_role
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE u.id_utilisateur = p_id_acteur
      AND u.actif = true
      AND (u.verrouille_jusqua IS NULL OR u.verrouille_jusqua <= (now() AT TIME ZONE 'UTC'));

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Acteur introuvable, inactif ou verrouillé : %', p_id_acteur
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT fn_verifier_permission(p_id_acteur, 'ACTIVITE_SOUMETTRE') THEN
        RAISE EXCEPTION 'Droits insuffisants : permission ACTIVITE_SOUMETTRE requise (rôle %)', v_role
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_act.etat <> 'BROUILLON' THEN
        RAISE EXCEPTION 'Seule une activité BROUILLON peut être soumise (état actuel : %)', v_act.etat
            USING ERRCODE = '23514';
    END IF;

    SELECT etat INTO v_club_etat FROM club WHERE id_club = v_act.id_club;
    IF v_club_etat <> 'ACTIF' THEN
        RAISE EXCEPTION 'Impossible de soumettre : le club % est à l''état % (RG1/RG2)', v_act.id_club, v_club_etat
            USING ERRCODE = '23514';
    END IF;

    IF btrim(COALESCE(v_act.titre, '')) = '' THEN
        RAISE EXCEPTION 'Impossible de soumettre : le titre de l''activité est obligatoire'
            USING ERRCODE = '23514';
    END IF;

    IF v_act.budget_prevu <= 0 THEN
        RAISE EXCEPTION 'Impossible de soumettre : le budget prévisionnel doit être strictement positif'
            USING ERRCODE = '23514';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM reservation r
        WHERE r.id_activite = p_id_activite
          AND r.statut IN ('EN_ATTENTE', 'ACCEPTEE')
    ) THEN
        RAISE EXCEPTION 'Impossible de soumettre : aucun lieu / réservation de salle associé à l''activité %', p_id_activite
            USING ERRCODE = '23514';
    END IF;

    IF fn_conflit_club(v_act.id_club, v_act.date_debut, v_act.date_fin, v_act.id_activite) THEN
        RAISE EXCEPTION 'Conflit détecté : le club % a déjà une activité sur ce créneau', v_act.id_club
            USING ERRCODE = '23514';
    END IF;

    v_prev_role := current_setting('app.role', true);
    PERFORM set_config('app.role', v_role, true);

    UPDATE activite
    SET etat = 'SOUMISE',
        soumise_le = (now() AT TIME ZONE 'UTC')
    WHERE id_activite = p_id_activite;

    PERFORM set_config('app.role', COALESCE(v_prev_role, ''), true);

    -- Notifier la RVE de la nouvelle soumission
    INSERT INTO notification (id_utilisateur, titre, message, lien)
    SELECT u.id_utilisateur,
           'Nouvelle activité soumise',
           format('L''activité "%s" a été soumise pour validation RVE.', v_act.titre),
           'validation'
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE r.code = 'RVE'
      AND u.actif = true;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_marquer_realisee(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act       activite%ROWTYPE;
    v_role      VARCHAR(30);
    v_prev_role TEXT;
BEGIN
    SELECT r.code INTO v_role
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE u.id_utilisateur = p_id_acteur AND u.actif = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Acteur introuvable ou inactif : %', p_id_acteur
            USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_act.etat <> 'VALIDEE' THEN
        RAISE EXCEPTION 'Seule une activité VALIDEE peut passer à REALISEE (état actuel : %)', v_act.etat
            USING ERRCODE = '23514';
    END IF;

    v_prev_role := current_setting('app.role', true);
    PERFORM set_config('app.role', v_role, true);

    UPDATE activite
    SET etat = 'REALISEE'
    WHERE id_activite = p_id_activite;

    PERFORM set_config('app.role', COALESCE(v_prev_role, ''), true);
END;
$$;

-- Job quotidien : bascule en REALISEE les activités VALIDEE dont date_fin est passée
CREATE OR REPLACE PROCEDURE sp_marquer_realisees_passees(
    OUT p_nb_mises_a_jour INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_prev_role TEXT;
BEGIN
    v_prev_role := current_setting('app.role', true);
    PERFORM set_config('app.role', 'RVE', true);

    UPDATE activite
    SET etat = 'REALISEE'
    WHERE etat = 'VALIDEE'
      AND date_fin <= (now() AT TIME ZONE 'UTC');

    GET DIAGNOSTICS p_nb_mises_a_jour = ROW_COUNT;

    PERFORM set_config('app.role', COALESCE(v_prev_role, ''), true);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_cloturer_activite(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act       activite%ROWTYPE;
    v_role      VARCHAR(30);
    v_prev_role TEXT;
BEGIN
    SELECT r.code INTO v_role
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE u.id_utilisateur = p_id_acteur AND u.actif = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Acteur introuvable ou inactif : %', p_id_acteur
            USING ERRCODE = 'P0002';
    END IF;

    IF v_role NOT IN ('RVE', 'ADMIN') THEN
        RAISE EXCEPTION 'Seule la RVE ou ADMIN peut clôturer une activité (rôle %)', v_role
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_act.etat <> 'REALISEE' THEN
        RAISE EXCEPTION 'Seule une activité REALISEE peut être clôturée (état actuel : %)', v_act.etat
            USING ERRCODE = '23514';
    END IF;

    v_prev_role := current_setting('app.role', true);
    PERFORM set_config('app.role', v_role, true);

    UPDATE activite
    SET etat = 'CLOTUREE'
    WHERE id_activite = p_id_activite;

    PERFORM set_config('app.role', COALESCE(v_prev_role, ''), true);
END;
$$;

CREATE OR REPLACE PROCEDURE sp_annuler_activite(
    p_id_activite INTEGER,
    p_id_acteur   INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_act       activite%ROWTYPE;
    v_role      VARCHAR(30);
    v_prev_role TEXT;
BEGIN
    SELECT r.code INTO v_role
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE u.id_utilisateur = p_id_acteur AND u.actif = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Acteur introuvable ou inactif : %', p_id_acteur
            USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_act
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité % introuvable', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_act.etat IN ('REALISEE', 'CLOTUREE', 'ARCHIVEE', 'ANNULEE') THEN
        RAISE EXCEPTION 'Impossible d''annuler une activité déjà %', v_act.etat
            USING ERRCODE = '23514';
    END IF;

    v_prev_role := current_setting('app.role', true);
    PERFORM set_config('app.role', v_role, true);

    UPDATE activite
    SET etat = 'ANNULEE'
    WHERE id_activite = p_id_activite;

    PERFORM set_config('app.role', COALESCE(v_prev_role, ''), true);

    -- Libération automatique des réservations associées (RG5)
    IF to_regclass('public.reservation') IS NOT NULL THEN
        UPDATE reservation
        SET statut = 'ANNULEE',
            traite_par = p_id_acteur,
            traite_le = (now() AT TIME ZONE 'UTC'),
            motif_refus = COALESCE(motif_refus, 'Activité annulée')
        WHERE id_activite = p_id_activite
          AND statut IN ('EN_ATTENTE', 'ACCEPTEE');
    END IF;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Privilèges PostgreSQL
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT EXECUTE ON FUNCTION fn_conflit_club(INTEGER, TIMESTAMP, TIMESTAMP, INTEGER) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_soumettre_activite(INTEGER, INTEGER) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_marquer_realisee(INTEGER, INTEGER) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_marquer_realisees_passees(INTEGER) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_cloturer_activite(INTEGER, INTEGER) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_annuler_activite(INTEGER, INTEGER) TO app_rw;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT EXECUTE ON FUNCTION fn_conflit_club(INTEGER, TIMESTAMP, TIMESTAMP, INTEGER) TO app_ro;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT EXECUTE ON FUNCTION fn_conflit_club(INTEGER, TIMESTAMP, TIMESTAMP, INTEGER) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_soumettre_activite(INTEGER, INTEGER) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_marquer_realisee(INTEGER, INTEGER) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_marquer_realisees_passees(INTEGER) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_cloturer_activite(INTEGER, INTEGER) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_annuler_activite(INTEGER, INTEGER) TO app_admin;
    END IF;
END
$$;
