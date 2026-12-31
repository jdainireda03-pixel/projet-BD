-- =============================================================================
-- P4 | Module : M7 (Bilans et clôture)
-- Fichier : 31_bilan.sql
-- Objets attendus :
--   - Table : bilan
--   - Déclencheur : interdit saisie si activité <> REALISEE (RG8) et verrouille CLOTUREE (RG9)
-- =============================================================================

-- TODO (P4 - Semaines 2-5) : Implémenter les bilans et règles RG8/RG9.


CREATE TABLE IF NOT EXISTS bilan (
    id_bilan              SERIAL PRIMARY KEY,
    id_activite           INTEGER NOT NULL UNIQUE REFERENCES activite(id_activite) ON DELETE RESTRICT,
    nb_participants_reels INTEGER NOT NULL DEFAULT 0 CHECK (nb_participants_reels >= 0),
    budget_reel           NUMERIC(10, 2) NOT NULL DEFAULT 0.00 CHECK (budget_reel >= 0),
    synthese              TEXT NOT NULL,
    points_forts          TEXT,
    difficultes           TEXT,
    recommandations       TEXT,
    soumis_par            INTEGER NOT NULL,
    soumis_le             TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    valide_par            INTEGER,
    valide_le             TIMESTAMP,
    etat_bilan            VARCHAR(20) NOT NULL DEFAULT 'BROUILLON'
                          CHECK (etat_bilan IN ('BROUILLON', 'SOUMIS', 'VALIDE'))
);

CREATE INDEX IF NOT EXISTS idx_bilan_activite ON bilan (id_activite);
CREATE INDEX IF NOT EXISTS idx_bilan_etat     ON bilan (etat_bilan);

-- RG8 : Un bilan ne peut être créé/soumis que pour une activité REALISEE ou CLOTUREE
CREATE OR REPLACE FUNCTION fn_trg_bilan_activite_etat()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_etat_act VARCHAR(30);
BEGIN
    SELECT etat INTO v_etat_act
    FROM activite
    WHERE id_activite = NEW.id_activite;

    IF v_etat_act IS NULL THEN
        RAISE EXCEPTION 'Activité % introuvable pour le bilan', NEW.id_activite;
    END IF;

    IF v_etat_act NOT IN ('REALISEE', 'CLOTUREE') THEN
        RAISE EXCEPTION 'RG8 : impossible d''associer un bilan à l''activité % (état actuel : %)',
            NEW.id_activite, v_etat_act;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_bilan_activite_etat ON bilan;

CREATE TRIGGER trg_bilan_activite_etat
    BEFORE INSERT OR UPDATE OF id_activite ON bilan
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_bilan_activite_etat();

-- RG9 : Un bilan validé est verrouillé contre toute modification
CREATE OR REPLACE FUNCTION fn_trg_bilan_verrou_valide()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.etat_bilan = 'VALIDE' THEN
        RAISE EXCEPTION 'RG9 : le bilan % est VALIDÉ et verrouillé contre toute modification', OLD.id_bilan;
    END IF;

    IF NEW.etat_bilan = 'VALIDE' AND NEW.valide_le IS NULL THEN
        NEW.valide_le := CURRENT_TIMESTAMP;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_bilan_verrou_valide ON bilan;

CREATE TRIGGER trg_bilan_verrou_valide
    BEFORE UPDATE ON bilan
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_bilan_verrou_valide();
