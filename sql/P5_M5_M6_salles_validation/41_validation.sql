-- =============================================================================
-- P5 | Module : M6 (Validation par la RVE)
-- Fichier : 41_validation.sql
-- SGBD    : PostgreSQL 15
-- Description :
--   - Table : validation (idempotente, alignée avec P1 01_schema.sql)
--   - Transitions RVE complémentaires dans transition_etat (compatibles P1/P4)
--   - Index sur validation (id_activite, id_validateur)
--   - Procédure atomique : sp_decider_activite (transaction unique, ROLLBACK si erreur)
--   - Vue : v_file_validation (activités SOUMISE / EN_EXAMEN triées par date)
--   - Droits PostgreSQL : app_rw, app_ro, app_admin
-- Rejouable : oui
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Table validation (alignée strictement sur 01_schema.sql de P1)
-- -----------------------------------------------------------------------------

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

CREATE INDEX IF NOT EXISTS idx_validation_activite
    ON validation (id_activite, date_decision DESC);

CREATE INDEX IF NOT EXISTS idx_validation_validateur
    ON validation (id_validateur);

-- -----------------------------------------------------------------------------
-- 2. Transitions d'état RVE dans transition_etat (compatibles P1 & P4)
--    Remarque d'alignement : le schéma P1 (01_schema.sql) n'inclut pas 'MODIFICATION'
--    dans chk_activite_etat ; une décision 'MODIFICATION' renvoie donc l'activité
--    à 'BROUILLON' (modifiable puis re-soumissible par le club).
-- -----------------------------------------------------------------------------

INSERT INTO transition_etat (etat_source, etat_cible, role_autorise) VALUES
    ('SOUMISE',   'EN_EXAMEN', 'RVE'),
    ('SOUMISE',   'VALIDEE',   'RVE'),
    ('SOUMISE',   'REFUSEE',   'RVE'),
    ('SOUMISE',   'BROUILLON', 'RVE'),
    ('EN_EXAMEN', 'VALIDEE',   'RVE'),
    ('EN_EXAMEN', 'REFUSEE',   'RVE'),
    ('EN_EXAMEN', 'BROUILLON', 'RVE')
ON CONFLICT DO NOTHING;

-- -----------------------------------------------------------------------------
-- 3. Vue : v_file_validation
--    Activités SOUMISE ou EN_EXAMEN enrichies du club, du type, du créateur
--    et de la salle/réservation associée, triées par date de soumission puis début.
-- -----------------------------------------------------------------------------

CREATE OR REPLACE VIEW v_file_validation AS
SELECT
    a.id_activite,
    a.titre,
    a.description,
    a.objectifs,
    a.date_debut,
    a.date_fin,
    a.nb_participants_prevus,
    a.budget_prevu,
    a.etat,
    a.cree_le,
    a.soumise_le,
    c.id_club,
    c.nom            AS club_nom,
    c.sigle          AS club_sigle,
    c.domaine        AS club_domaine,
    t.id_type,
    t.libelle        AS type_activite,
    u.id_utilisateur AS cree_par_id,
    u.login          AS cree_par_login,
    u.email          AS cree_par_email,
    res.id_reservation,
    res.statut       AS reservation_statut,
    res.id_salle,
    res.salle_nom,
    res.batiment_nom,
    res.salle_capacite,
    res.reservation_en_conflit,
    (
        SELECT v.date_decision
        FROM validation v
        WHERE v.id_activite = a.id_activite
        ORDER BY v.date_decision DESC, v.id_validation DESC
        LIMIT 1
    ) AS derniere_decision_le,
    (
        SELECT COUNT(*)::INT
        FROM validation v
        WHERE v.id_activite = a.id_activite
    ) AS nb_decisions
FROM activite a
JOIN club c ON c.id_club = a.id_club
JOIN type_activite t ON t.id_type = a.id_type
JOIN utilisateur u ON u.id_utilisateur = a.cree_par
LEFT JOIN LATERAL (
    SELECT
        r.id_reservation,
        r.statut,
        s.id_salle,
        s.nom      AS salle_nom,
        b.nom      AS batiment_nom,
        s.capacite AS salle_capacite,
        (
            r.statut = 'EN_ATTENTE' AND EXISTS (
                SELECT 1 FROM reservation r2
                WHERE r2.id_salle = r.id_salle
                  AND r2.id_reservation <> r.id_reservation
                  AND r2.statut = 'ACCEPTEE'
                  AND tsrange(r2.debut, r2.fin) && tsrange(r.debut, r.fin)
            )
        ) AS reservation_en_conflit
    FROM reservation r
    JOIN salle s ON s.id_salle = r.id_salle
    JOIN batiment b ON b.id_batiment = s.id_batiment
    WHERE r.id_activite = a.id_activite
      AND r.statut IN ('ACCEPTEE', 'EN_ATTENTE')
    ORDER BY
        CASE r.statut WHEN 'ACCEPTEE' THEN 1 ELSE 2 END,
        r.id_reservation DESC
    LIMIT 1
) res ON true
WHERE a.etat IN ('SOUMISE', 'EN_EXAMEN')
ORDER BY a.soumise_le ASC NULLS LAST, a.date_debut ASC, a.id_activite ASC;

-- -----------------------------------------------------------------------------
-- 4. Procédure atomique : sp_decider_activite (RG2)
--    Dans une seule transaction :
--      1. Valide les arguments (décision valide, commentaire obligatoire si REFUSEE)
--      2. Vérifie que le validateur existe et dispose du rôle RVE/ADMIN (ou permission)
--      3. Verrouille l'activité et vérifie etat IN ('SOUMISE', 'EN_EXAMEN')
--      4. Insère la ligne de validation
--      5. Met à jour l'état de l'activité
--      6. Crée la notification destinée au créateur de l'activité
--    Toute erreur interrompt la procédure : ROLLBACK complet (rien n'est écrit).
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_decider_activite(
    IN  p_id_activite   INT,
    IN  p_decision      VARCHAR,
    IN  p_commentaire   TEXT,
    IN  p_id_validateur INT,
    OUT p_id_validation INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_activite        activite%ROWTYPE;
    v_role_validateur VARCHAR(30);
    v_commentaire     TEXT;
    v_nouvel_etat     VARCHAR(20);
    v_decision        VARCHAR(20);
    v_titre_notif     VARCHAR(150);
    v_message_notif   TEXT;
    v_ancien_app_role TEXT;
BEGIN
    v_decision    := upper(btrim(COALESCE(p_decision, '')));
    v_commentaire := NULLIF(btrim(COALESCE(p_commentaire, '')), '');

    -- 1. Validation des entrées
    IF v_decision NOT IN ('VALIDEE', 'REFUSEE', 'MODIFICATION') THEN
        RAISE EXCEPTION 'Décision invalide "%". Valeurs autorisées : VALIDEE, REFUSEE, MODIFICATION.', p_decision
            USING ERRCODE = '22023';
    END IF;

    -- RG2 : commentaire obligatoire en cas de refus
    IF v_decision = 'REFUSEE' AND v_commentaire IS NULL THEN
        RAISE EXCEPTION 'Un commentaire justificatif est obligatoire pour refuser une activité (RG2).'
            USING ERRCODE = '23514';
    END IF;

    -- 2. Vérifier le validateur et ses droits
    SELECT r.code
    INTO v_role_validateur
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE u.id_utilisateur = p_id_validateur
      AND u.actif = true
      AND (u.verrouille_jusqua IS NULL OR u.verrouille_jusqua <= (now() AT TIME ZONE 'UTC'));

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Validateur introuvable, inactif ou verrouillé : %', p_id_validateur
            USING ERRCODE = 'P0002';
    END IF;

    IF v_role_validateur NOT IN ('RVE', 'ADMIN') THEN
        RAISE EXCEPTION 'Droits insuffisants : le rôle "%" ne peut pas prendre de décision RVE (RG2).', v_role_validateur
            USING ERRCODE = '42501';
    END IF;

    -- 3. Verrouiller l'activité et vérifier son état (RG2)
    SELECT *
    INTO v_activite
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité introuvable : %', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_activite.etat NOT IN ('SOUMISE', 'EN_EXAMEN') THEN
        RAISE EXCEPTION 'Décision impossible : l''activité #% est à l''état "%" (attendu : SOUMISE ou EN_EXAMEN, RG2).',
            p_id_activite, v_activite.etat
            USING ERRCODE = '23514';
    END IF;

    -- Mapping décision -> état cible (compatible avec chk_activite_etat de P1)
    v_nouvel_etat := CASE v_decision
        WHEN 'VALIDEE'      THEN 'VALIDEE'
        WHEN 'REFUSEE'      THEN 'REFUSEE'
        WHEN 'MODIFICATION' THEN 'BROUILLON'
    END;

    v_titre_notif := CASE v_decision
        WHEN 'VALIDEE'      THEN 'Activité validée par la RVE'
        WHEN 'REFUSEE'      THEN 'Activité refusée par la RVE'
        WHEN 'MODIFICATION' THEN 'Modification demandée par la RVE'
    END;

    v_message_notif := CASE v_decision
        WHEN 'VALIDEE' THEN
            format('Votre activité "%s" a été validée par la RVE.%s',
                v_activite.titre,
                CASE WHEN v_commentaire IS NOT NULL THEN ' Commentaire : ' || v_commentaire ELSE '' END)
        WHEN 'REFUSEE' THEN
            format('Votre activité "%s" a été refusée par la RVE. Motif : %s',
                v_activite.titre, v_commentaire)
        WHEN 'MODIFICATION' THEN
            format('Des modifications ont été demandées sur votre activité "%s" (retour en BROUILLON).%s',
                v_activite.titre,
                CASE WHEN v_commentaire IS NOT NULL THEN ' Précisions : ' || v_commentaire ELSE '' END)
    END;

    -- 4. Enregistrer la décision dans validation
    INSERT INTO validation (
        id_activite, id_validateur, decision, commentaire, date_decision
    ) VALUES (
        p_id_activite, p_id_validateur, v_decision, v_commentaire, (now() AT TIME ZONE 'UTC')
    )
    RETURNING id_validation INTO p_id_validation;

    -- 5. Mettre à jour l'état de l'activité (compatible avec trg_activite_etat de P4)
    v_ancien_app_role := current_setting('app.role', true);
    PERFORM set_config('app.role', 'RVE', true);

    UPDATE activite
    SET etat = v_nouvel_etat
    WHERE id_activite = p_id_activite;

    PERFORM set_config('app.role', COALESCE(v_ancien_app_role, ''), true);

    -- Si l'activité est refusée, libérer automatiquement les réservations de salle associées (RG5)
    IF v_decision = 'REFUSEE' AND to_regclass('public.reservation') IS NOT NULL THEN
        UPDATE reservation
        SET statut      = 'ANNULEE',
            traite_par  = p_id_validateur,
            traite_le   = (now() AT TIME ZONE 'UTC'),
            motif_refus = COALESCE(motif_refus, 'Activité refusée par la RVE')
        WHERE id_activite = p_id_activite
          AND statut IN ('EN_ATTENTE', 'ACCEPTEE');
    END IF;

    -- 6. Créer la notification atomiquement (si la table notification est présente)
    IF to_regclass('public.notification') IS NULL THEN
        RAISE EXCEPTION 'Table notification absente : exécuter 42_notifications.sql avant sp_decider_activite.'
            USING ERRCODE = '42P01';
    END IF;

    INSERT INTO notification (id_utilisateur, titre, message, lien)
    VALUES (
        v_activite.cree_par,
        v_titre_notif,
        v_message_notif,
        format('/activities/%s', p_id_activite)
    );
END;
$$;

-- -----------------------------------------------------------------------------
-- 4b. Procédure : sp_passer_en_examen (SOUMISE -> EN_EXAMEN par la RVE)
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_passer_en_examen(
    IN p_id_activite   INT,
    IN p_id_validateur INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_activite        activite%ROWTYPE;
    v_role_validateur VARCHAR(30);
    v_ancien_app_role TEXT;
BEGIN
    SELECT r.code
    INTO v_role_validateur
    FROM utilisateur u
    JOIN role r ON r.id_role = u.id_role
    WHERE u.id_utilisateur = p_id_validateur
      AND u.actif = true
      AND (u.verrouille_jusqua IS NULL OR u.verrouille_jusqua <= (now() AT TIME ZONE 'UTC'));

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Validateur introuvable, inactif ou verrouillé : %', p_id_validateur
            USING ERRCODE = 'P0002';
    END IF;

    IF v_role_validateur NOT IN ('RVE', 'ADMIN') THEN
        RAISE EXCEPTION 'Droits insuffisants : le rôle "%" ne peut pas prendre en charge une activité RVE.', v_role_validateur
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_activite
    FROM activite
    WHERE id_activite = p_id_activite
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité introuvable : %', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_activite.etat <> 'SOUMISE' THEN
        RAISE EXCEPTION 'Seule une activité SOUMISE peut passer à EN_EXAMEN (état actuel : %).', v_activite.etat
            USING ERRCODE = '23514';
    END IF;

    v_ancien_app_role := current_setting('app.role', true);
    PERFORM set_config('app.role', 'RVE', true);

    UPDATE activite
    SET etat = 'EN_EXAMEN'
    WHERE id_activite = p_id_activite;

    PERFORM set_config('app.role', COALESCE(v_ancien_app_role, ''), true);
END;
$$;

-- -----------------------------------------------------------------------------
-- 5. Privilèges PostgreSQL
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT SELECT ON v_file_validation TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_decider_activite(INT, VARCHAR, TEXT, INT, INT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_passer_en_examen(INT, INT) TO app_rw;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT SELECT ON v_file_validation TO app_ro;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT SELECT ON v_file_validation TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_decider_activite(INT, VARCHAR, TEXT, INT, INT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_passer_en_examen(INT, INT) TO app_admin;
    END IF;
END
$$;
