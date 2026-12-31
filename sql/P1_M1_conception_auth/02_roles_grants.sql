-- =============================================================================
-- P1 | Module : M1 (Rôles PostgreSQL, privilèges, RLS, fonctions et vues)
-- Fichier : 02_roles_grants.sql
-- SGBD    : PostgreSQL 15
-- =============================================================================

-- 1. Rôles PostgreSQL (création idempotente avec LOGIN pour app_rw/app_ro)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        CREATE ROLE app_admin NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        CREATE ROLE app_rw LOGIN PASSWORD 'change_me_rw_password';
    ELSE
        ALTER ROLE app_rw WITH LOGIN PASSWORD 'change_me_rw_password';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        CREATE ROLE app_ro LOGIN PASSWORD 'change_me_ro_password';
    ELSE
        ALTER ROLE app_ro WITH LOGIN PASSWORD 'change_me_ro_password';
    END IF;
END
$$;

-- 2. Révocation des droits par défaut sur PUBLIC
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA audit FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA audit FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA audit FROM PUBLIC;

-- 3. Privilèges par rôle et par table
-- app_admin : DDL & administration complète
GRANT ALL PRIVILEGES ON SCHEMA public, audit TO app_admin;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public, audit TO app_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public, audit TO app_admin;

-- app_rw : compte applicatif (DML uniquement, sans DDL ni suppression d'audit)
GRANT USAGE ON SCHEMA public, audit TO app_rw;
GRANT SELECT, INSERT, UPDATE, DELETE ON
    role, permission, role_permission,
    etudiant, club, adhesion, ade, ade_membre, parrain, parrainage,
    utilisateur, session_token, reset_token,
    poste, mandat, bureau_membre,
    type_activite, transition_etat, activite, intervenant, activite_intervenant,
    bilan, presence, activite_fichier,
    batiment, salle, indisponibilite_salle, reservation, validation, notification,
    modele_document, document_genere
TO app_rw;
GRANT SELECT, INSERT ON audit.journal_audit TO app_rw;
GRANT SELECT, INSERT ON audit.archive_activite TO app_rw;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public, audit TO app_rw;

-- app_ro : reporting / lecture seule (aucun accès aux tokens ni mot_de_passe_hash)
GRANT USAGE ON SCHEMA public, audit TO app_ro;
GRANT SELECT (id_utilisateur, login, email, id_role, id_etudiant, id_parrain, actif, doit_changer_mdp, derniere_connexion, cree_le)
    ON utilisateur TO app_ro;
GRANT SELECT ON
    role, permission, role_permission,
    etudiant, club, adhesion, ade, ade_membre, parrain, parrainage,
    poste, mandat, bureau_membre,
    type_activite, transition_etat, activite, intervenant, activite_intervenant,
    bilan, presence, activite_fichier,
    batiment, salle, indisponibilite_salle, reservation, validation,
    modele_document, document_genere,
    audit.journal_audit, audit.archive_activite
TO app_ro;

-- 4. Row Level Security (RLS) sur club et activite (RG7)
-- Lorsque app.club_id est défini dans la session (PRESIDENT ou BUREAU, mono ou multi-club CSV),
-- la lecture et la modification sont limitées strictement à ce(s) club(s).
-- Une valeur '-1' isole en mode fail-closed (aucun club visible).
ALTER TABLE club ENABLE ROW LEVEL SECURITY;
ALTER TABLE activite ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS pol_club_president ON club;
CREATE POLICY pol_club_president ON club
    FOR ALL
    TO app_rw, app_ro
    USING (
        CASE
            WHEN NULLIF(current_setting('app.club_id', true), '') IS NULL THEN true
            ELSE id_club = ANY(string_to_array(current_setting('app.club_id', true), ',')::INT[])
        END
    )
    WITH CHECK (
        CASE
            WHEN NULLIF(current_setting('app.club_id', true), '') IS NULL THEN true
            ELSE id_club = ANY(string_to_array(current_setting('app.club_id', true), ',')::INT[])
        END
    );

DROP POLICY IF EXISTS pol_activite_president ON activite;
CREATE POLICY pol_activite_president ON activite
    FOR ALL
    TO app_rw, app_ro
    USING (
        CASE
            WHEN NULLIF(current_setting('app.club_id', true), '') IS NULL THEN true
            ELSE id_club = ANY(string_to_array(current_setting('app.club_id', true), ',')::INT[])
        END
    )
    WITH CHECK (
        CASE
            WHEN NULLIF(current_setting('app.club_id', true), '') IS NULL THEN true
            ELSE id_club = ANY(string_to_array(current_setting('app.club_id', true), ',')::INT[])
        END
    );

-- 5. Fonctions, procédures et vues M1
CREATE OR REPLACE FUNCTION fn_verifier_permission(
    p_id_utilisateur  INT,
    p_code_permission VARCHAR
) RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM utilisateur u
        JOIN role_permission rp ON rp.id_role = u.id_role
        JOIN permission p ON p.id_permission = rp.id_permission
        WHERE u.id_utilisateur = p_id_utilisateur
          AND u.actif = true
          AND (u.verrouille_jusqua IS NULL OR u.verrouille_jusqua <= (now() AT TIME ZONE 'UTC'))
          AND p.code = p_code_permission
    );
$$;

CREATE OR REPLACE PROCEDURE sp_creer_utilisateur(
    IN  p_login             VARCHAR,
    IN  p_mot_de_passe_hash VARCHAR,
    IN  p_email             VARCHAR,
    IN  p_code_role         VARCHAR,
    IN  p_id_etudiant       INT,
    IN  p_id_parrain        INT,
    OUT p_id_utilisateur    INT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_id_role INT;
BEGIN
    SELECT id_role INTO v_id_role
    FROM role
    WHERE code = p_code_role;

    IF v_id_role IS NULL THEN
        RAISE EXCEPTION 'Rôle inconnu : %', p_code_role
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO utilisateur (
        login, mot_de_passe_hash, email, id_role, id_etudiant, id_parrain
    ) VALUES (
        p_login, p_mot_de_passe_hash, p_email, v_id_role, p_id_etudiant, p_id_parrain
    )
    RETURNING id_utilisateur INTO p_id_utilisateur;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_verrouiller_compte(
    IN p_id_utilisateur INT,
    IN p_duree_minutes  INT DEFAULT 15
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_tentatives INT;
BEGIN
    UPDATE utilisateur
    SET tentatives_echec = tentatives_echec + 1
    WHERE id_utilisateur = p_id_utilisateur
    RETURNING tentatives_echec INTO v_tentatives;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Utilisateur introuvable : %', p_id_utilisateur
            USING ERRCODE = 'P0002';
    END IF;

    IF v_tentatives >= 5 THEN
        UPDATE utilisateur
        SET verrouille_jusqua = (now() AT TIME ZONE 'UTC') + make_interval(mins => p_duree_minutes)
        WHERE id_utilisateur = p_id_utilisateur;
    END IF;
END;
$$;

CREATE OR REPLACE VIEW v_permissions_utilisateur AS
SELECT
    u.id_utilisateur,
    u.login,
    u.email,
    r.code    AS role_code,
    r.libelle AS role_libelle,
    u.actif,
    u.verrouille_jusqua,
    COALESCE(
        array_agg(p.code ORDER BY p.code) FILTER (WHERE p.code IS NOT NULL),
        ARRAY[]::VARCHAR[]
    ) AS permissions,
    u.doit_changer_mdp
FROM utilisateur u
JOIN role r ON r.id_role = u.id_role
LEFT JOIN role_permission rp ON rp.id_role = r.id_role
LEFT JOIN permission p ON p.id_permission = rp.id_permission
GROUP BY u.id_utilisateur, u.login, u.email, r.code, r.libelle, u.actif, u.verrouille_jusqua, u.doit_changer_mdp;

GRANT SELECT ON v_permissions_utilisateur TO app_rw, app_ro, app_admin;
GRANT EXECUTE ON FUNCTION fn_verifier_permission(INT, VARCHAR) TO app_rw, app_ro, app_admin;
GRANT EXECUTE ON PROCEDURE sp_creer_utilisateur TO app_rw, app_admin;
GRANT EXECUTE ON PROCEDURE sp_verrouiller_compte(INT, INT) TO app_rw, app_admin;

-- 6. Données de référence initiales (rôles et permissions)
INSERT INTO role (code, libelle) VALUES
    ('ADMIN',          'Administrateur système'),
    ('RVE',            'Responsable de la Vie Étudiante'),
    ('ADMINISTRATION', 'Administration / Gestion des salles'),
    ('PRESIDENT',      'Président de club'),
    ('BUREAU',         'Membre de bureau'),
    ('ETUDIANT',       'Étudiant'),
    ('PARRAIN',        'Marraine / Parrain')
ON CONFLICT (code) DO NOTHING;

INSERT INTO permission (code, description) VALUES
    ('USER_GERER',           'Créer, modifier et désactiver les utilisateurs'),
    ('ROLE_GERER',           'Gérer les rôles et la matrice de permissions'),
    ('CLUB_LIRE',            'Consulter la liste et les fiches des clubs'),
    ('CLUB_GERER',           'Créer et modifier les informations d''un club'),
    ('MEMBRE_GERER',         'Ajouter ou sortir un membre d''un club'),
    ('MANDAT_GERER',         'Ouvrir/clore un mandat et gérer le bureau'),
    ('ACTIVITE_CREER',       'Créer et modifier un brouillon d''activité'),
    ('ACTIVITE_SOUMETTRE',   'Soumettre une activité à la validation RVE'),
    ('ACTIVITE_VALIDER',     'Valider, refuser ou demander modification sur une activité'),
    ('ACTIVITE_BILAN',       'Saisir le bilan et les présences d''une activité réalisée'),
    ('SALLE_GERER',          'Gérer les bâtiments, salles et indisponibilités'),
    ('RESERVATION_DEMANDER', 'Demander une réservation de salle'),
    ('RESERVATION_TRAITER',  'Accepter ou refuser une demande de réservation'),
    ('AUDIT_LIRE',           'Consulter le journal d''audit'),
    ('ARCHIVE_EXECUTER',     'Archiver les activités clôturées'),
    ('DOCUMENT_GENERER',     'Générer et télécharger les documents PDF'),
    ('DASHBOARD_LIRE',       'Consulter le tableau de bord et exporter les statistiques')
ON CONFLICT (code) DO NOTHING;

-- Matrice par défaut (ADMIN a toutes les permissions)
INSERT INTO role_permission (id_role, id_permission)
SELECT r.id_role, p.id_permission
FROM role r
CROSS JOIN permission p
WHERE r.code = 'ADMIN'
ON CONFLICT DO NOTHING;

INSERT INTO role_permission (id_role, id_permission)
SELECT r.id_role, p.id_permission
FROM role r
JOIN permission p ON p.code IN (
    'CLUB_LIRE', 'ACTIVITE_VALIDER', 'AUDIT_LIRE', 'ARCHIVE_EXECUTER', 'DOCUMENT_GENERER', 'DASHBOARD_LIRE'
)
WHERE r.code = 'RVE'
ON CONFLICT DO NOTHING;

INSERT INTO role_permission (id_role, id_permission)
SELECT r.id_role, p.id_permission
FROM role r
JOIN permission p ON p.code IN (
    'CLUB_LIRE', 'SALLE_GERER', 'RESERVATION_TRAITER', 'DOCUMENT_GENERER', 'DASHBOARD_LIRE'
)
WHERE r.code = 'ADMINISTRATION'
ON CONFLICT DO NOTHING;

INSERT INTO role_permission (id_role, id_permission)
SELECT r.id_role, p.id_permission
FROM role r
JOIN permission p ON p.code IN (
    'CLUB_LIRE', 'CLUB_GERER', 'MEMBRE_GERER', 'MANDAT_GERER',
    'ACTIVITE_CREER', 'ACTIVITE_SOUMETTRE', 'ACTIVITE_BILAN',
    'RESERVATION_DEMANDER', 'DOCUMENT_GENERER'
)
WHERE r.code = 'PRESIDENT'
ON CONFLICT DO NOTHING;

INSERT INTO role_permission (id_role, id_permission)
SELECT r.id_role, p.id_permission
FROM role r
JOIN permission p ON p.code IN (
    'CLUB_LIRE', 'ACTIVITE_CREER', 'ACTIVITE_SOUMETTRE', 'ACTIVITE_BILAN', 'RESERVATION_DEMANDER', 'DOCUMENT_GENERER'
)
WHERE r.code = 'BUREAU'
ON CONFLICT DO NOTHING;

INSERT INTO role_permission (id_role, id_permission)
SELECT r.id_role, p.id_permission
FROM role r
JOIN permission p ON p.code IN ('CLUB_LIRE', 'DOCUMENT_GENERER')
WHERE r.code IN ('ETUDIANT', 'PARRAIN')
ON CONFLICT DO NOTHING;
