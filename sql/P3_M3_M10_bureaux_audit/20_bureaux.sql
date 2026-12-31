-- P3 | M3 : bureaux et mandats (PostgreSQL 15)
-- Les tables de base sont créées par 01_schema.sql.
CREATE EXTENSION IF NOT EXISTS btree_gist;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ex_mandat_club_dates' AND conrelid = 'mandat'::regclass) THEN
        ALTER TABLE mandat ADD CONSTRAINT ex_mandat_club_dates
            EXCLUDE USING gist (id_club WITH =, daterange(date_debut, date_fin, '[]') WITH &&)
            WHERE (etat = 'EN_COURS');
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_mandat_club ON mandat (id_club);
CREATE INDEX IF NOT EXISTS idx_bureau_membre_etudiant ON bureau_membre (id_etudiant);

INSERT INTO poste (libelle, ordre, obligatoire) VALUES
    ('Président', 1, true), ('Vice-président', 2, false),
    ('Secrétaire général', 3, true), ('Trésorier', 4, true),
    ('Responsable communication', 5, false)
ON CONFLICT (libelle) DO NOTHING;

-- La qualité d'adhérent est évaluée au début du mandat, ou à la date
-- du jour si le mandat est déjà en cours.
CREATE OR REPLACE FUNCTION fn_bureau_membre_check() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    m mandat%ROWTYPE;
    date_reference date;
    v_poste_libelle VARCHAR(60);
BEGIN
    SELECT * INTO m FROM mandat WHERE id_mandat = NEW.id_mandat FOR SHARE;
    IF NOT FOUND OR m.etat = 'ANNULE' THEN
        RAISE EXCEPTION 'Mandat absent ou annulé' USING ERRCODE = '23514';
    END IF;
    date_reference := CASE WHEN m.etat = 'TERMINE' THEN m.date_debut
                           ELSE greatest(m.date_debut, current_date) END;
    IF date_reference > m.date_fin OR NOT EXISTS (
        SELECT 1 FROM adhesion a JOIN etudiant e ON e.id_etudiant = a.id_etudiant AND e.actif
        WHERE a.id_club = m.id_club
        AND a.id_etudiant = NEW.id_etudiant AND a.date_debut <= date_reference
        AND (a.date_fin IS NULL OR a.date_fin >= date_reference)
    ) THEN
        RAISE EXCEPTION 'L’étudiant doit être adhérent du club à la date de référence' USING ERRCODE = '23514';
    END IF;

    -- Unicité de présidence active : un étudiant ne peut présider qu'un seul club à la fois
    IF m.etat = 'EN_COURS' THEN
        SELECT libelle INTO v_poste_libelle FROM poste WHERE id_poste = NEW.id_poste;
        IF lower(COALESCE(v_poste_libelle, '')) LIKE 'président%' AND EXISTS (
            SELECT 1
            FROM bureau_membre bm2
            JOIN mandat m2 ON m2.id_mandat = bm2.id_mandat
            JOIN poste p2  ON p2.id_poste = bm2.id_poste
            WHERE bm2.id_etudiant = NEW.id_etudiant
              AND m2.etat = 'EN_COURS'
              AND m2.id_club <> m.id_club
              AND lower(p2.libelle) LIKE 'président%'
        ) THEN
            RAISE EXCEPTION 'Cet étudiant est déjà président d''un autre club pour un mandat en cours.'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_bureau_membre_check ON bureau_membre;
CREATE TRIGGER trg_bureau_membre_check BEFORE INSERT OR UPDATE ON bureau_membre
FOR EACH ROW EXECUTE FUNCTION fn_bureau_membre_check();

CREATE OR REPLACE FUNCTION fn_mandat_verifier_membres() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    d date;
BEGIN
    d := CASE WHEN NEW.etat = 'TERMINE' THEN NEW.date_debut ELSE greatest(NEW.date_debut, current_date) END;
    IF NEW.etat <> 'ANNULE' AND EXISTS (
        SELECT 1 FROM bureau_membre bm WHERE bm.id_mandat = OLD.id_mandat AND NOT EXISTS (
            SELECT 1 FROM adhesion a JOIN etudiant e ON e.id_etudiant = a.id_etudiant AND e.actif
            WHERE a.id_club = NEW.id_club AND a.id_etudiant = bm.id_etudiant
            AND a.date_debut <= d AND (a.date_fin IS NULL OR a.date_fin >= d)
        )
    ) THEN
        RAISE EXCEPTION 'Les titulaires doivent être adhérents à la date de référence' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_mandat_verifier_membres ON mandat;
CREATE TRIGGER trg_mandat_verifier_membres BEFORE UPDATE OF id_club, date_debut, date_fin ON mandat
FOR EACH ROW EXECUTE FUNCTION fn_mandat_verifier_membres();

CREATE OR REPLACE FUNCTION fn_bureau_president_adhesion() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    ancien_club integer;
    ancienne_date date;
    nouveau_club integer;
    nouvelle_date date;
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        IF EXISTS (SELECT 1 FROM poste WHERE id_poste = OLD.id_poste AND libelle = 'Président') THEN
            SELECT id_club, CASE WHEN etat = 'TERMINE' THEN date_debut ELSE greatest(date_debut, current_date) END
            INTO ancien_club, ancienne_date FROM mandat WHERE id_mandat = OLD.id_mandat;
            UPDATE adhesion SET fonction = 'Membre'
            WHERE id_club = ancien_club AND id_etudiant = OLD.id_etudiant AND fonction = 'Président'
              AND date_debut <= ancienne_date AND (date_fin IS NULL OR date_fin >= ancienne_date)
              AND NOT EXISTS (
                SELECT 1 FROM bureau_membre bm JOIN mandat m ON m.id_mandat = bm.id_mandat
                JOIN poste p ON p.id_poste = bm.id_poste
                WHERE m.id_club = ancien_club AND bm.id_etudiant = OLD.id_etudiant
                  AND p.libelle = 'Président' AND (CASE WHEN m.etat = 'TERMINE' THEN m.date_debut
                      ELSE greatest(m.date_debut, current_date) END) = ancienne_date
              );
        END IF;
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        IF EXISTS (SELECT 1 FROM poste WHERE id_poste = NEW.id_poste AND libelle = 'Président') THEN
            SELECT id_club, CASE WHEN etat = 'TERMINE' THEN date_debut ELSE greatest(date_debut, current_date) END
            INTO nouveau_club, nouvelle_date FROM mandat WHERE id_mandat = NEW.id_mandat;
            UPDATE adhesion SET fonction = 'Président'
            WHERE id_club = nouveau_club AND id_etudiant = NEW.id_etudiant
              AND date_debut <= nouvelle_date AND (date_fin IS NULL OR date_fin >= nouvelle_date);
        END IF;
    END IF;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_bureau_president_adhesion ON bureau_membre;
CREATE TRIGGER trg_bureau_president_adhesion AFTER INSERT OR UPDATE OR DELETE ON bureau_membre
FOR EACH ROW EXECUTE FUNCTION fn_bureau_president_adhesion();

-- Synchronisation dynamique du rôle applicatif (PRESIDENT / BUREAU / ETUDIANT)
-- à chaque modification de bureau_membre ou de l'état d'un mandat.
CREATE OR REPLACE FUNCTION fn_bureau_sync_role() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF to_regprocedure('fn_sync_student_role(integer)') IS NULL THEN
        RETURN NULL;
    END IF;
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        PERFORM fn_sync_student_role(OLD.id_etudiant);
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        PERFORM fn_sync_student_role(NEW.id_etudiant);
    END IF;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_bureau_sync_role ON bureau_membre;
CREATE TRIGGER trg_bureau_sync_role AFTER INSERT OR UPDATE OR DELETE ON bureau_membre
FOR EACH ROW EXECUTE FUNCTION fn_bureau_sync_role();

CREATE OR REPLACE FUNCTION fn_mandat_sync_roles() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_rec RECORD;
BEGIN
    IF OLD.etat IS NOT DISTINCT FROM NEW.etat THEN
        RETURN NULL;
    END IF;

    -- Lorsqu'un mandat EN_COURS se termine ou est annulé, réinitialiser adhesion.fonction du président sortant
    IF OLD.etat = 'EN_COURS' AND NEW.etat <> 'EN_COURS' THEN
        UPDATE adhesion a
        SET fonction = 'Membre'
        WHERE a.id_club = NEW.id_club
          AND a.date_fin IS NULL
          AND lower(a.fonction) LIKE 'président%'
          AND a.id_etudiant IN (
              SELECT bm.id_etudiant
              FROM bureau_membre bm
              JOIN poste p ON p.id_poste = bm.id_poste
              WHERE bm.id_mandat = NEW.id_mandat
                AND lower(p.libelle) LIKE 'président%'
          )
          AND NOT EXISTS (
              SELECT 1
              FROM bureau_membre bm2
              JOIN mandat m2 ON m2.id_mandat = bm2.id_mandat
              JOIN poste p2  ON p2.id_poste = bm2.id_poste
              WHERE m2.id_club = NEW.id_club
                AND m2.etat = 'EN_COURS'
                AND bm2.id_etudiant = a.id_etudiant
                AND lower(p2.libelle) LIKE 'président%'
          );
    END IF;

    IF to_regprocedure('fn_sync_student_role(integer)') IS NOT NULL THEN
        FOR v_rec IN
            SELECT DISTINCT id_etudiant
            FROM bureau_membre
            WHERE id_mandat = NEW.id_mandat
        LOOP
            PERFORM fn_sync_student_role(v_rec.id_etudiant);
        END LOOP;
    END IF;

    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_mandat_sync_roles ON mandat;
CREATE TRIGGER trg_mandat_sync_roles AFTER UPDATE OF etat ON mandat
FOR EACH ROW EXECUTE FUNCTION fn_mandat_sync_roles();

CREATE OR REPLACE PROCEDURE sp_clore_mandat(p_id_mandat integer)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE mandat SET etat = 'TERMINE' WHERE id_mandat = p_id_mandat AND etat = 'EN_COURS';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mandat en cours introuvable' USING ERRCODE = 'P0002';
    END IF;
END $$;

-- Le verrou sur le club sérialise les ouvertures pour un même club.
CREATE OR REPLACE PROCEDURE sp_ouvrir_mandat(
    p_id_club integer, p_date_debut date, p_date_fin date, INOUT p_id_mandat integer DEFAULT NULL
)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_date_debut IS NULL OR p_date_fin IS NULL OR p_date_fin <= p_date_debut THEN
        RAISE EXCEPTION 'Dates de mandat invalides' USING ERRCODE = '23514';
    END IF;
    PERFORM 1 FROM club WHERE id_club = p_id_club FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Club introuvable' USING ERRCODE = 'P0002'; END IF;
    IF EXISTS (SELECT 1 FROM mandat WHERE id_club = p_id_club AND etat = 'EN_COURS' AND date_debut >= p_date_debut) THEN
        RAISE EXCEPTION 'Un mandat en cours commence à cette date ou après' USING ERRCODE = '23514';
    END IF;
    UPDATE mandat SET etat = 'TERMINE' WHERE id_club = p_id_club AND etat = 'EN_COURS';
    INSERT INTO mandat (id_club, annee_univ, date_debut, date_fin, etat)
    VALUES (p_id_club, to_char(p_date_debut, 'YYYY') || '-' || (extract(year FROM p_date_debut)::integer + 1)::text,
            p_date_debut, p_date_fin, 'EN_COURS') RETURNING id_mandat INTO p_id_mandat;
END $$;

CREATE OR REPLACE VIEW v_historique_bureaux WITH (security_invoker = true) AS
SELECT m.id_mandat, m.id_club, c.nom AS club_nom, m.annee_univ,
       m.date_debut, m.date_fin, m.etat, p.id_poste, p.libelle AS poste,
       p.ordre, e.id_etudiant, e.nom, e.prenom, e.photo_path
FROM mandat m JOIN club c ON c.id_club = m.id_club
JOIN bureau_membre bm ON bm.id_mandat = m.id_mandat
JOIN poste p ON p.id_poste = bm.id_poste
JOIN etudiant e ON e.id_etudiant = bm.id_etudiant;

CREATE OR REPLACE VIEW v_bureau_courant WITH (security_invoker = true) AS
SELECT * FROM v_historique_bureaux
WHERE etat = 'EN_COURS' AND current_date BETWEEN date_debut AND date_fin;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT SELECT ON v_historique_bureaux, v_bureau_courant TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_clore_mandat(integer) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_ouvrir_mandat(integer, date, date, integer) TO app_rw;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT SELECT ON v_historique_bureaux, v_bureau_courant TO app_ro;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT SELECT ON v_historique_bureaux, v_bureau_courant TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_clore_mandat(integer) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_ouvrir_mandat(integer, date, date, integer) TO app_admin;
    END IF;
END
$$;
