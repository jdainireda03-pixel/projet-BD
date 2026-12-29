-- =============================================================================
-- P5 | Module : M6 (Notifications)
-- Fichier : 42_notifications.sql
-- SGBD    : PostgreSQL 15
-- Description :
--   - Table : notification (idempotente, alignée avec P1 01_schema.sql)
--   - Index : notifications non lues (partiel) + historique par utilisateur
--   - Fonction : fn_nb_notifications_non_lues
--   - Procédures : sp_creer_notification, sp_marquer_notification_lue
--   - Droits PostgreSQL : app_rw, app_ro, app_admin
-- Rejouable : oui
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Table notification (alignée strictement sur 01_schema.sql de P1)
-- -----------------------------------------------------------------------------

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

-- -----------------------------------------------------------------------------
-- 2. Index de performance
-- -----------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_notification_utilisateur_date
    ON notification (id_utilisateur, cree_le DESC);

CREATE INDEX IF NOT EXISTS idx_notification_utilisateur_non_lue
    ON notification (id_utilisateur, cree_le DESC)
    WHERE lu = false;

-- -----------------------------------------------------------------------------
-- 3. Fonctions et procédures utilitaires
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_nb_notifications_non_lues(
    p_id_utilisateur INT
)
RETURNS INT
LANGUAGE sql
STABLE
AS $$
    SELECT COUNT(*)::INT
    FROM notification
    WHERE id_utilisateur = p_id_utilisateur
      AND lu = false;
$$;

CREATE OR REPLACE PROCEDURE sp_creer_notification(
    IN  p_id_utilisateur  INT,
    IN  p_titre           VARCHAR,
    IN  p_message         TEXT,
    IN  p_lien            VARCHAR,
    OUT p_id_notification INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NULLIF(btrim(COALESCE(p_titre, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Le titre de la notification est obligatoire.'
            USING ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(COALESCE(p_message, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Le message de la notification est obligatoire.'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO notification (id_utilisateur, titre, message, lien)
    VALUES (p_id_utilisateur, btrim(p_titre), btrim(p_message), NULLIF(btrim(COALESCE(p_lien, '')), ''))
    RETURNING id_notification INTO p_id_notification;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_marquer_notification_lue(
    IN p_id_notification INT,
    IN p_id_utilisateur  INT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE notification
    SET lu = true
    WHERE id_notification = p_id_notification
      AND (p_id_utilisateur IS NULL OR id_utilisateur = p_id_utilisateur);

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Notification introuvable : %', p_id_notification
            USING ERRCODE = 'P0002';
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_marquer_toutes_notifications_lues(
    IN  p_id_utilisateur  INT,
    OUT p_nb_mises_a_jour INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE notification
    SET lu = true
    WHERE id_utilisateur = p_id_utilisateur
      AND lu = false;
    GET DIAGNOSTICS p_nb_mises_a_jour = ROW_COUNT;
END;
$$;

-- -----------------------------------------------------------------------------
-- 4. Privilèges PostgreSQL
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT EXECUTE ON FUNCTION fn_nb_notifications_non_lues(INT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_creer_notification(INT, VARCHAR, TEXT, VARCHAR, INT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_marquer_notification_lue(INT, INT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_marquer_toutes_notifications_lues(INT, INT) TO app_rw;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT EXECUTE ON FUNCTION fn_nb_notifications_non_lues(INT) TO app_ro;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT EXECUTE ON FUNCTION fn_nb_notifications_non_lues(INT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_creer_notification(INT, VARCHAR, TEXT, VARCHAR, INT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_marquer_notification_lue(INT, INT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_marquer_toutes_notifications_lues(INT, INT) TO app_admin;
    END IF;
END
$$;
