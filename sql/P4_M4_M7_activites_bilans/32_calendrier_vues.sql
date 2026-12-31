-- =============================================================================
-- P4 | Module : M4/M7 (Vues calendrier et suivi)
-- Fichier : 32_calendrier_vues.sql
-- SGBD    : PostgreSQL 15
-- Objets  : v_calendrier, v_activites_club, v_taux_realisation + GRANTs
-- =============================================================================

-- 1. Vue calendrier : expose club, type, salle réservée et état (y compris ANNULEE)
CREATE OR REPLACE VIEW v_calendrier WITH (security_invoker = true) AS
SELECT
    a.id_activite,
    a.id_club,
    c.nom            AS club_nom,
    c.sigle          AS club_sigle,
    a.id_type,
    ta.libelle       AS type_activite,
    a.titre,
    a.date_debut,
    a.date_fin,
    a.etat,
    a.nb_participants_prevus,
    a.budget_prevu,
    res.id_salle,
    res.salle_nom,
    res.batiment_nom,
    res.reservation_statut
FROM activite a
JOIN club c          ON c.id_club = a.id_club
JOIN type_activite ta ON ta.id_type = a.id_type
LEFT JOIN LATERAL (
    SELECT
        r.id_salle,
        s.nom      AS salle_nom,
        bt.nom     AS batiment_nom,
        r.statut   AS reservation_statut
    FROM reservation r
    JOIN salle s     ON s.id_salle = r.id_salle
    JOIN batiment bt ON bt.id_batiment = s.id_batiment
    WHERE r.id_activite = a.id_activite
      AND r.statut IN ('ACCEPTEE', 'EN_ATTENTE')
    ORDER BY CASE r.statut WHEN 'ACCEPTEE' THEN 1 ELSE 2 END, r.id_reservation DESC
    LIMIT 1
) res ON true
WHERE a.etat NOT IN ('BROUILLON', 'REFUSEE', 'ARCHIVEE')
ORDER BY a.date_debut ASC, a.id_activite ASC;

-- 2. Vue activités par club : volumes, budgets et bilans associés
CREATE OR REPLACE VIEW v_activites_club WITH (security_invoker = true) AS
SELECT
    a.id_club,
    c.nom AS club_nom,
    COUNT(a.id_activite) AS nb_activites_total,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'BROUILLON') AS nb_brouillon,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'SOUMISE')   AS nb_soumises,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'EN_EXAMEN') AS nb_en_examen,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'VALIDEE')   AS nb_validees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'REALISEE')  AS nb_realisees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'CLOTUREE')  AS nb_cloturees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'ANNULEE')   AS nb_annulees,
    COALESCE(SUM(a.budget_prevu), 0.00)           AS budget_prevu_total,
    COALESCE(SUM(b.budget_reel), 0.00)            AS budget_reel_total,
    COALESCE(SUM(b.nb_participants_reels), 0)     AS participants_reels_total,
    COUNT(b.id_activite)                          AS nb_bilans_saisis,
    COUNT(b.id_activite) FILTER (WHERE a.etat = 'CLOTUREE') AS nb_bilans_clotures
FROM activite a
JOIN club c ON c.id_club = a.id_club
LEFT JOIN bilan b ON b.id_activite = a.id_activite
GROUP BY a.id_club, c.nom
ORDER BY a.id_club ASC;

-- 3. Vue taux de réalisation : ratio sécurisé contre la division par zéro
CREATE OR REPLACE VIEW v_taux_realisation WITH (security_invoker = true) AS
SELECT
    a.id_club,
    c.nom AS club_nom,
    COUNT(a.id_activite) FILTER (WHERE a.etat IN ('VALIDEE', 'REALISEE', 'CLOTUREE')) AS nb_activites_engagees,
    COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE'))            AS nb_activites_realisees,
    ROUND(
        (
            COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE'))::NUMERIC
            / NULLIF(
                COUNT(a.id_activite) FILTER (WHERE a.etat IN ('VALIDEE', 'REALISEE', 'CLOTUREE')),
                0
            )::NUMERIC
        ) * 100,
        2
    ) AS taux_realisation_pct,
    ROUND(
        (
            COUNT(b.id_activite)::NUMERIC
            / NULLIF(
                COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE')),
                0
            )::NUMERIC
        ) * 100,
        2
    ) AS taux_bilans_saisis_pct
FROM activite a
JOIN club c ON c.id_club = a.id_club
LEFT JOIN bilan b ON b.id_activite = a.id_activite
GROUP BY a.id_club, c.nom
ORDER BY a.id_club ASC;

-- 4. Privilèges PostgreSQL
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT SELECT ON v_calendrier, v_activites_club, v_taux_realisation TO app_rw;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT SELECT ON v_calendrier, v_activites_club, v_taux_realisation TO app_ro;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT SELECT ON v_calendrier, v_activites_club, v_taux_realisation TO app_admin;
    END IF;
END
$$;
