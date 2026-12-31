-- =============================================================================
-- P3 | Module : M10 (Journal d'audit)
-- Fichier : 21_audit.sql
-- SGBD    : PostgreSQL 15
-- Contenu :
--   - Index sur audit.journal_audit (table_nom, date_op DESC) et (id_utilisateur, date_op DESC)
--   - Fonction déclencheur générique : trg_audit()
--   - Attachement aux 7 tables : club, adhesion, mandat, activite, reservation,
--     validation, utilisateur
-- =============================================================================

-- 1. Index de recherche sur le journal d'audit
CREATE INDEX IF NOT EXISTS idx_journal_audit_table_date
    ON audit.journal_audit (table_nom, date_op DESC);

CREATE INDEX IF NOT EXISTS idx_journal_audit_user
    ON audit.journal_audit (id_utilisateur, date_op DESC);

-- 2. Fonction déclencheur générique d'audit (INSERT / UPDATE / DELETE)
CREATE OR REPLACE FUNCTION trg_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, audit
AS $$
DECLARE
    v_old     JSONB;
    v_new     JSONB;
    v_ref     JSONB;
    v_cle     TEXT;
    v_user_id INT;
    v_ip      INET;
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        v_old := to_jsonb(OLD);
        IF TG_TABLE_NAME = 'utilisateur' THEN
            v_old := v_old - 'mot_de_passe_hash';
        END IF;
    END IF;

    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        v_new := to_jsonb(NEW);
        IF TG_TABLE_NAME = 'utilisateur' THEN
            v_new := v_new - 'mot_de_passe_hash';
        END IF;
    END IF;

    v_ref := COALESCE(v_new, v_old);
    v_cle := CASE TG_TABLE_NAME
        WHEN 'club'        THEN v_ref ->> 'id_club'
        WHEN 'adhesion'    THEN v_ref ->> 'id_adhesion'
        WHEN 'mandat'      THEN v_ref ->> 'id_mandat'
        WHEN 'activite'    THEN v_ref ->> 'id_activite'
        WHEN 'reservation' THEN v_ref ->> 'id_reservation'
        WHEN 'validation'  THEN v_ref ->> 'id_validation'
        WHEN 'utilisateur' THEN v_ref ->> 'id_utilisateur'
        ELSE COALESCE(v_ref::TEXT, '')
    END;

    BEGIN
        v_user_id := NULLIF(current_setting('app.user_id', true), '')::INT;
    EXCEPTION WHEN others THEN
        v_user_id := NULL;
    END;

    BEGIN
        v_ip := NULLIF(current_setting('app.client_ip', true), '')::INET;
    EXCEPTION WHEN others THEN
        v_ip := NULL;
    END;

    INSERT INTO audit.journal_audit (
        table_nom,
        operation,
        cle_ligne,
        ancienne_valeur,
        nouvelle_valeur,
        id_utilisateur,
        date_op,
        adresse_ip
    ) VALUES (
        TG_TABLE_NAME,
        TG_OP,
        COALESCE(v_cle, ''),
        v_old,
        v_new,
        v_user_id,
        now() AT TIME ZONE 'UTC',
        v_ip
    );

    RETURN COALESCE(NEW, OLD);
END;
$$;

-- 3. Attachement idempotent aux 7 tables critiques
DO $$
DECLARE
    v_tbl TEXT;
BEGIN
    FOREACH v_tbl IN ARRAY ARRAY[
        'club',
        'adhesion',
        'mandat',
        'activite',
        'reservation',
        'validation',
        'utilisateur'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS trg_audit_%I ON public.%I;', v_tbl, v_tbl);
        EXECUTE format(
            'CREATE TRIGGER trg_audit_%I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION trg_audit();',
            v_tbl, v_tbl
        );
    END LOOP;
END
$$;

-- 4. Privilèges PostgreSQL
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT EXECUTE ON FUNCTION trg_audit() TO app_rw;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT EXECUTE ON FUNCTION trg_audit() TO app_admin;
    END IF;
END
$$;
