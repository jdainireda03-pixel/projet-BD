-- =============================================================================
-- P6 | Modules : M8 & M9 (Documents PDF, vues analytiques et tableau de bord)
-- Fichier : 50_stats_vues.sql
-- SGBD    : PostgreSQL 15
-- Contenu :
--   - Modèles de documents initiaux (modele_document)
--   - Index sur document_genere(id_activite), (type, genere_le DESC), (id_club)
--   - Vues matérialisées : mv_stats_club_annee, mv_stats_mensuelles + index UNIQUE
--     pour REFRESH MATERIALIZED VIEW CONCURRENTLY
--   - Vues analytiques : v_kpi_global, v_stats_club (RANK), v_evolution_mensuelle,
--     v_budget_comparatif (ROLLUP)
--   - Fonctions PDF : fn_donnees_trombinoscope, fn_donnees_affiche
--   - Procédure : sp_enregistrer_document
--   - Privilèges PostgreSQL : app_rw, app_ro, app_admin
-- Rejouable : oui
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Modèles de documents par défaut et index document_genere
-- -----------------------------------------------------------------------------

INSERT INTO modele_document (type, nom_fichier_modele, version)
SELECT v.type, v.nom_fichier_modele, v.version
FROM (VALUES
    ('AFFICHE',        'modele_affiche_v1.pdf',        '1.0'),
    ('AUTORISATION',   'modele_autorisation_v1.pdf',   '1.0'),
    ('FICHE_ACTIVITE', 'modele_presence_v1.pdf',       '1.0'),
    ('ATTESTATION',    'modele_attestation_v1.pdf',    '1.0'),
    ('BILAN',          'modele_bilan_v1.pdf',          '1.0'),
    ('TROMBINOSCOPE',  'modele_trombinoscope_v1.pdf',  '1.0')
) AS v(type, nom_fichier_modele, version)
WHERE NOT EXISTS (
    SELECT 1 FROM modele_document m WHERE m.type = v.type AND m.version = v.version
);

CREATE INDEX IF NOT EXISTS idx_document_genere_activite
    ON document_genere (id_activite);

CREATE INDEX IF NOT EXISTS idx_document_genere_type_date
    ON document_genere (type, genere_le DESC);

CREATE INDEX IF NOT EXISTS idx_document_genere_club
    ON document_genere (id_club);

-- -----------------------------------------------------------------------------
-- 2. Fonction utilitaire d'année universitaire (ex. 2025-10-01 -> '2025-2026')
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_annee_univ_de_date(p_date TIMESTAMP)
RETURNS VARCHAR(9)
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN EXTRACT(MONTH FROM p_date) >= 9 THEN
            EXTRACT(YEAR FROM p_date)::INT::TEXT || '-' || (EXTRACT(YEAR FROM p_date)::INT + 1)::TEXT
        ELSE
            (EXTRACT(YEAR FROM p_date)::INT - 1)::TEXT || '-' || EXTRACT(YEAR FROM p_date)::INT::TEXT
    END;
$$;

-- -----------------------------------------------------------------------------
-- 3. Vues matérialisées (rafraîchissables via REFRESH MATERIALIZED VIEW CONCURRENTLY)
-- -----------------------------------------------------------------------------

DROP VIEW IF EXISTS v_kpi_global, v_stats_club, v_evolution_mensuelle, v_budget_comparatif CASCADE;

DROP MATERIALIZED VIEW IF EXISTS mv_stats_club_annee CASCADE;
CREATE MATERIALIZED VIEW mv_stats_club_annee AS
SELECT
    c.id_club,
    c.nom                                                        AS club_nom,
    c.sigle                                                      AS club_sigle,
    c.domaine,
    fn_annee_univ_de_date(a.date_debut)                          AS annee_univ,
    COUNT(a.id_activite)::INT                                    AS nb_activites,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'VALIDEE')::INT  AS nb_validees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'REALISEE')::INT AS nb_realisees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'CLOTUREE')::INT AS nb_cloturees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'ANNULEE')::INT  AS nb_annulees,
    COALESCE(SUM(a.nb_participants_prevus), 0)::INT              AS participants_prevus_total,
    COALESCE(SUM(b.nb_participants_reels), 0)::INT               AS participants_reels_total,
    ROUND(COALESCE(AVG(b.nb_participants_reels), 0)::NUMERIC, 2) AS participants_moyen,
    COALESCE(SUM(a.budget_prevu), 0.00)::NUMERIC(12, 2)          AS budget_prevu_total,
    COALESCE(SUM(b.budget_reel), 0.00)::NUMERIC(12, 2)           AS budget_reel_total,
    COALESCE(
        SUM(b.budget_reel - a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL),
        0.00
    )::NUMERIC(12, 2)                                            AS ecart_budget,
    COUNT(b.prix_obtenus) FILTER (WHERE NULLIF(btrim(b.prix_obtenus), '') IS NOT NULL)::INT AS nb_prix_obtenus,
    ROUND(AVG(b.note_satisfaction)::NUMERIC, 2)                  AS note_moyenne,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'ARCHIVEE')::INT AS nb_archivees,
    COUNT(b.id_activite)::INT                                    AS nb_bilans,
    COALESCE(
        SUM(a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL),
        0.00
    )::NUMERIC(12, 2)                                            AS budget_prevu_bilan_total
FROM activite a
JOIN club c ON c.id_club = a.id_club
LEFT JOIN bilan b ON b.id_activite = a.id_activite
GROUP BY c.id_club, c.nom, c.sigle, c.domaine, fn_annee_univ_de_date(a.date_debut);

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_stats_club_annee
    ON mv_stats_club_annee (id_club, annee_univ);

DROP MATERIALIZED VIEW IF EXISTS mv_stats_mensuelles CASCADE;
CREATE MATERIALIZED VIEW mv_stats_mensuelles AS
SELECT
    fn_annee_univ_de_date(a.date_debut)                          AS annee_univ,
    date_trunc('month', a.date_debut)::DATE                      AS mois,
    to_char(date_trunc('month', a.date_debut), 'YYYY-MM')        AS annee_mois,
    t.id_type,
    t.libelle                                                    AS type_activite,
    COUNT(a.id_activite)::INT                                    AS nb_activites,
    COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE', 'ARCHIVEE'))::INT AS nb_realisees_cloturees,
    COALESCE(SUM(b.nb_participants_reels), 0)::INT               AS participants_reels_total,
    COALESCE(SUM(a.budget_prevu), 0.00)::NUMERIC(12, 2)          AS budget_prevu_total,
    COALESCE(SUM(b.budget_reel), 0.00)::NUMERIC(12, 2)           AS budget_reel_total
FROM activite a
JOIN type_activite t ON t.id_type = a.id_type
LEFT JOIN bilan b ON b.id_activite = a.id_activite
GROUP BY
    fn_annee_univ_de_date(a.date_debut),
    date_trunc('month', a.date_debut)::DATE,
    to_char(date_trunc('month', a.date_debut), 'YYYY-MM'),
    t.id_type,
    t.libelle;

CREATE UNIQUE INDEX IF NOT EXISTS uq_mv_stats_mensuelles
    ON mv_stats_mensuelles (mois, id_type);

-- -----------------------------------------------------------------------------
-- 4. Vues analytiques du tableau de bord (M9)
-- -----------------------------------------------------------------------------

CREATE OR REPLACE VIEW v_kpi_global AS
SELECT
    fn_annee_univ_de_date(a.date_debut) AS annee_univ,
    (SELECT COUNT(*)::INT FROM club WHERE etat = 'ACTIF')        AS nb_clubs_actifs,
    (SELECT COUNT(*)::INT FROM etudiant WHERE actif = true)      AS nb_etudiants_actifs,
    COUNT(a.id_activite)::INT                                    AS nb_activites_total,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'BROUILLON')::INT AS nb_brouillon,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'SOUMISE')::INT  AS nb_soumises,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'EN_EXAMEN')::INT AS nb_en_examen,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'VALIDEE')::INT  AS nb_validees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'REFUSEE')::INT  AS nb_refusees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'REALISEE')::INT AS nb_realisees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'CLOTUREE')::INT AS nb_cloturees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'ANNULEE')::INT  AS nb_annulees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'ARCHIVEE')::INT AS nb_archivees,
    COALESCE(SUM(b.nb_participants_reels), 0)::INT               AS participants_reels_total,
    ROUND(COALESCE(AVG(b.nb_participants_reels), 0)::NUMERIC, 2) AS participants_moyen,
    COALESCE(SUM(a.budget_prevu), 0.00)::NUMERIC(12, 2)          AS budget_prevu_total,
    COALESCE(SUM(b.budget_reel), 0.00)::NUMERIC(12, 2)           AS budget_reel_total,
    COALESCE(
        SUM(b.budget_reel - a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL),
        0.00
    )::NUMERIC(12, 2)                                            AS ecart_budget_total,
    COUNT(b.prix_obtenus) FILTER (WHERE NULLIF(btrim(b.prix_obtenus), '') IS NOT NULL)::INT AS nb_prix_obtenus,
    ROUND(
        (
            COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE', 'ARCHIVEE'))::NUMERIC
            / NULLIF(
                COUNT(a.id_activite) FILTER (WHERE a.etat IN ('VALIDEE', 'REALISEE', 'CLOTUREE', 'ARCHIVEE')),
                0
            )::NUMERIC
        ) * 100,
        2
    ) AS taux_realisation_pct,
    COUNT(b.id_activite)::INT                                    AS nb_bilans,
    COALESCE(
        SUM(a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL),
        0.00
    )::NUMERIC(12, 2)                                            AS budget_prevu_bilan_total
FROM activite a
LEFT JOIN bilan b ON b.id_activite = a.id_activite
GROUP BY fn_annee_univ_de_date(a.date_debut);

CREATE OR REPLACE VIEW v_stats_club AS
SELECT
    m.*,
    RANK() OVER (PARTITION BY m.annee_univ ORDER BY m.nb_activites DESC, m.participants_reels_total DESC) AS classement
FROM mv_stats_club_annee m
ORDER BY m.annee_univ DESC, classement ASC, m.club_nom ASC;

CREATE OR REPLACE VIEW v_evolution_mensuelle AS
SELECT
    annee_univ,
    mois,
    annee_mois,
    id_type,
    type_activite,
    nb_activites,
    nb_realisees_cloturees,
    participants_reels_total,
    budget_prevu_total,
    budget_reel_total
FROM mv_stats_mensuelles
ORDER BY mois ASC, type_activite ASC;

CREATE OR REPLACE VIEW v_budget_comparatif AS
SELECT
    fn_annee_univ_de_date(a.date_debut)                          AS annee_univ,
    c.nom                                                        AS club_nom,
    COUNT(a.id_activite)::INT                                    AS nb_activites,
    COALESCE(SUM(a.budget_prevu), 0.00)::NUMERIC(12, 2)          AS budget_prevu_total,
    COALESCE(SUM(b.budget_reel), 0.00)::NUMERIC(12, 2)           AS budget_reel_total,
    COALESCE(
        SUM(b.budget_reel - a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL),
        0.00
    )::NUMERIC(12, 2)                                            AS ecart_budget,
    (GROUPING(fn_annee_univ_de_date(a.date_debut)) = 1 OR GROUPING(c.nom) = 1) AS is_sous_total,
    COUNT(b.id_activite)::INT                                    AS nb_bilans,
    COALESCE(
        SUM(a.budget_prevu) FILTER (WHERE b.id_activite IS NOT NULL),
        0.00
    )::NUMERIC(12, 2)                                            AS budget_prevu_bilan_total
FROM activite a
JOIN club c ON c.id_club = a.id_club
LEFT JOIN bilan b ON b.id_activite = a.id_activite
GROUP BY ROLLUP (fn_annee_univ_de_date(a.date_debut), c.nom)
ORDER BY annee_univ NULLS LAST, club_nom NULLS LAST;

-- -----------------------------------------------------------------------------
-- 5. Fonctions et procédure de génération de documents (M8)
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_donnees_trombinoscope(p_id_club INT)
RETURNS TABLE (
    id_club     INT,
    club_nom    VARCHAR(120),
    club_sigle  VARCHAR(20),
    logo_path   VARCHAR(255),
    id_etudiant INT,
    cne_massar  VARCHAR(30),
    nom         VARCHAR(100),
    prenom      VARCHAR(100),
    filiere     VARCHAR(100),
    annee_etude INT,
    fonction    VARCHAR(60),
    photo_path  VARCHAR(255)
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        v.id_club,
        v.club_nom,
        v.club_sigle,
        c.logo_path,
        v.id_etudiant,
        v.cne_massar,
        v.nom,
        v.prenom,
        v.filiere,
        v.annee_etude,
        v.fonction,
        v.photo_path
    FROM v_membres_actifs_club v
    JOIN club c ON c.id_club = v.id_club
    WHERE v.id_club = p_id_club
    ORDER BY
        CASE
            WHEN lower(v.fonction) LIKE 'président%' THEN 0
            WHEN lower(v.fonction) LIKE 'vice%' THEN 1
            WHEN lower(v.fonction) <> 'membre' THEN 2
            ELSE 3
        END,
        v.nom ASC,
        v.prenom ASC;
$$;

CREATE OR REPLACE FUNCTION fn_donnees_affiche(p_id_activite INT)
RETURNS TABLE (
    id_activite            INT,
    titre                  VARCHAR(200),
    description            TEXT,
    objectifs              TEXT,
    date_debut             TIMESTAMP,
    date_fin               TIMESTAMP,
    nb_participants_prevus INT,
    budget_prevu           NUMERIC(10, 2),
    etat                   VARCHAR(20),
    id_club                INT,
    club_nom               VARCHAR(120),
    club_sigle             VARCHAR(20),
    club_logo_path         VARCHAR(255),
    club_email             VARCHAR(150),
    type_activite          VARCHAR(60),
    salle_nom              VARCHAR(80),
    batiment_nom           VARCHAR(100),
    intervenants           TEXT
)
LANGUAGE sql
STABLE
AS $$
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
        c.id_club,
        c.nom AS club_nom,
        c.sigle AS club_sigle,
        c.logo_path AS club_logo_path,
        c.email_contact AS club_email,
        t.libelle AS type_activite,
        res.salle_nom,
        res.batiment_nom,
        COALESCE(
            (
                SELECT string_agg(
                    i.nom || COALESCE(' (' || NULLIF(i.qualite, '') || ')', ''),
                    ', ' ORDER BY i.id_intervenant
                )
                FROM activite_intervenant ai
                JOIN intervenant i ON i.id_intervenant = ai.id_intervenant
                WHERE ai.id_activite = a.id_activite
            ),
            ''
        ) AS intervenants
    FROM activite a
    JOIN club c ON c.id_club = a.id_club
    JOIN type_activite t ON t.id_type = a.id_type
    LEFT JOIN LATERAL (
        SELECT s.nom AS salle_nom, b.nom AS batiment_nom
        FROM reservation r
        JOIN salle s ON s.id_salle = r.id_salle
        JOIN batiment b ON b.id_batiment = s.id_batiment
        WHERE r.id_activite = a.id_activite
          AND r.statut IN ('ACCEPTEE', 'EN_ATTENTE')
        ORDER BY CASE r.statut WHEN 'ACCEPTEE' THEN 1 ELSE 2 END, r.id_reservation DESC
        LIMIT 1
    ) res ON true
    WHERE a.id_activite = p_id_activite;
$$;

CREATE OR REPLACE PROCEDURE sp_enregistrer_document(
    IN  p_type             VARCHAR,
    IN  p_id_activite      INT,
    IN  p_id_club          INT,
    IN  p_chemin           VARCHAR,
    IN  p_hash_sha256      CHAR(64),
    IN  p_genere_par       INT,
    OUT p_id_document      INT,
    OUT p_numero_reference VARCHAR
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_type   VARCHAR(30);
    v_prefix VARCHAR(3);
    v_seq    BIGINT;
    v_annee  TEXT;
BEGIN
    v_type := upper(btrim(COALESCE(p_type, '')));
    IF v_type NOT IN ('AFFICHE', 'AUTORISATION', 'FICHE_ACTIVITE', 'ATTESTATION', 'BILAN', 'TROMBINOSCOPE') THEN
        RAISE EXCEPTION 'Type de document invalide : %', p_type
            USING ERRCODE = '22023';
    END IF;

    v_prefix := CASE v_type
        WHEN 'AFFICHE'        THEN 'AFF'
        WHEN 'AUTORISATION'   THEN 'AUT'
        WHEN 'FICHE_ACTIVITE' THEN 'FIC'
        WHEN 'ATTESTATION'    THEN 'ATT'
        WHEN 'BILAN'          THEN 'BIL'
        WHEN 'TROMBINOSCOPE'  THEN 'TRO'
    END;

    v_seq := nextval('seq_ref_document');
    v_annee := to_char((now() AT TIME ZONE 'UTC'), 'YYYY');
    p_numero_reference := format('%s-%s-%s', v_prefix, v_annee, lpad(v_seq::TEXT, 4, '0'));

    INSERT INTO document_genere (
        type, id_activite, id_club, chemin, hash_sha256, genere_par, numero_reference
    ) VALUES (
        v_type, p_id_activite, p_id_club, p_chemin, p_hash_sha256, p_genere_par, p_numero_reference
    )
    RETURNING id_document INTO p_id_document;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Privilèges PostgreSQL
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        ALTER MATERIALIZED VIEW mv_stats_club_annee OWNER TO app_rw;
        ALTER MATERIALIZED VIEW mv_stats_mensuelles OWNER TO app_rw;
        GRANT SELECT ON mv_stats_club_annee, mv_stats_mensuelles TO app_rw;
        GRANT SELECT ON v_kpi_global, v_stats_club, v_evolution_mensuelle, v_budget_comparatif TO app_rw;
        GRANT EXECUTE ON FUNCTION fn_annee_univ_de_date(TIMESTAMP) TO app_rw;
        GRANT EXECUTE ON FUNCTION fn_donnees_trombinoscope(INT) TO app_rw;
        GRANT EXECUTE ON FUNCTION fn_donnees_affiche(INT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_enregistrer_document(VARCHAR, INT, INT, VARCHAR, CHAR, INT, INT, VARCHAR) TO app_rw;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT SELECT ON mv_stats_club_annee, mv_stats_mensuelles TO app_ro;
        GRANT SELECT ON v_kpi_global, v_stats_club, v_evolution_mensuelle, v_budget_comparatif TO app_ro;
        GRANT EXECUTE ON FUNCTION fn_annee_univ_de_date(TIMESTAMP) TO app_ro;
        GRANT EXECUTE ON FUNCTION fn_donnees_trombinoscope(INT) TO app_ro;
        GRANT EXECUTE ON FUNCTION fn_donnees_affiche(INT) TO app_ro;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT SELECT ON mv_stats_club_annee, mv_stats_mensuelles TO app_admin;
        GRANT SELECT ON v_kpi_global, v_stats_club, v_evolution_mensuelle, v_budget_comparatif TO app_admin;
        GRANT EXECUTE ON FUNCTION fn_annee_univ_de_date(TIMESTAMP) TO app_admin;
        GRANT EXECUTE ON FUNCTION fn_donnees_trombinoscope(INT) TO app_admin;
        GRANT EXECUTE ON FUNCTION fn_donnees_affiche(INT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_enregistrer_document(VARCHAR, INT, INT, VARCHAR, CHAR, INT, INT, VARCHAR) TO app_admin;
    END IF;
END
$$;
