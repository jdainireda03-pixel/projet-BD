-- =============================================================================
-- P4 | Module : M7 (Bilans et clôture)
-- Fichier : 31_bilan.sql
-- SGBD    : PostgreSQL 15
-- Aligné sur le schéma P1 (01_schema.sql) : bilan(id_activite PK, ...)
-- Objets  :
--   - Index : idx_bilan_saisi_par
--   - Déclencheur : trg_bilan_controle (RG8 saisie si REALISEE, RG9 verrou CLOTUREE)
-- Rejouable : oui
-- =============================================================================

CREATE INDEX IF NOT EXISTS idx_bilan_saisi_par ON bilan (saisi_par);

-- RG8 : Un bilan ne peut être saisi/modifié que si l'activité est REALISEE.
-- RG9 : Une activité CLOTUREE ou ARCHIVEE verrouille le bilan en écriture et suppression.
CREATE OR REPLACE FUNCTION fn_trg_bilan_controle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_id_act   INTEGER;
    v_etat_act VARCHAR(20);
BEGIN
    v_id_act := COALESCE(NEW.id_activite, OLD.id_activite);

    SELECT etat INTO v_etat_act
    FROM activite
    WHERE id_activite = v_id_act;

    IF v_etat_act IS NULL THEN
        RAISE EXCEPTION 'Activité % introuvable pour le bilan', v_id_act
            USING ERRCODE = 'P0002';
    END IF;

    IF v_etat_act IN ('CLOTUREE', 'ARCHIVEE') THEN
        RAISE EXCEPTION 'RG9 : l''activité % est % — son bilan est verrouillé contre toute modification',
            v_id_act, v_etat_act
            USING ERRCODE = '23514';
    END IF;

    IF TG_OP IN ('INSERT', 'UPDATE') AND v_etat_act <> 'REALISEE' THEN
        RAISE EXCEPTION 'RG8 : impossible de saisir un bilan pour l''activité % (état actuel : %, attendu : REALISEE)',
            v_id_act, v_etat_act
            USING ERRCODE = '23514';
    END IF;

    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        NEW.saisi_le := COALESCE(NEW.saisi_le, now() AT TIME ZONE 'UTC');
        RETURN NEW;
    END IF;

    RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_bilan_activite_etat ON bilan;
DROP TRIGGER IF EXISTS trg_bilan_verrou_valide ON bilan;
DROP TRIGGER IF EXISTS trg_bilan_controle ON bilan;

CREATE TRIGGER trg_bilan_controle
    BEFORE INSERT OR UPDATE OR DELETE ON bilan
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_bilan_controle();
