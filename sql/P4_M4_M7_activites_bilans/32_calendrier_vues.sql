-- =============================================================================
-- P4 | Module : M4/M7 (Vues calendrier et suivi)
-- Fichier : 32_calendrier_vues.sql
-- Objets attendus :
--   - Vues : v_calendrier, v_activites_club, v_taux_realisation
-- =============================================================================

-- 1. Vue calendrier : créneaux et états des activités
CREATE OR REPLACE VIEW v_calendrier AS
SELECT
    a.id_activite,
    a.id_club,
    a.id_type,
    ta.libelle AS type_activite,
    a.titre,
    a.date_debut,
    a.date_fin,
    a.etat,
    a.nb_participants_prevus,
    a.budget_prevu
FROM activite a
INNER JOIN type_activite ta
    ON ta.id_type = a.id_type
WHERE a.etat NOT IN ('BROUILLON', 'REFUSEE', 'ANNULEE', 'ARCHIVEE')
ORDER BY a.date_debut ASC, a.id_activite ASC;

-- 2. Vue activités par club : volumes, budgets et bilans associés
CREATE OR REPLACE VIEW v_activites_club AS
SELECT
    a.id_club,
    COUNT(a.id_activite) AS nb_activites_total,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'BROUILLON') AS nb_brouillon,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'SOUMISE') AS nb_soumises,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'EN_EXAMEN') AS nb_en_examen,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'VALIDEE') AS nb_validees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'REALISEE') AS nb_realisees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'CLOTUREE') AS nb_cloturees,
    COUNT(a.id_activite) FILTER (WHERE a.etat = 'ANNULEE') AS nb_annulees,
    COALESCE(SUM(a.budget_prevu), 0.00) AS budget_prevu_total,
    COALESCE(SUM(b.budget_reel), 0.00) AS budget_reel_total,
    COALESCE(SUM(b.nb_participants_reels), 0) AS participants_reels_total,
    COUNT(b.id_bilan) AS nb_bilans_crees,
    COUNT(b.id_bilan) FILTER (WHERE b.etat_bilan = 'VALIDE') AS nb_bilans_valides
FROM activite a
LEFT JOIN bilan b
    ON b.id_activite = a.id_activite
GROUP BY a.id_club
ORDER BY a.id_club ASC;

-- 3. Vue taux de réalisation : ratio sécurisé contre la division par zéro
CREATE OR REPLACE VIEW v_taux_realisation AS
SELECT
    a.id_club,
    COUNT(a.id_activite) FILTER (WHERE a.etat IN ('VALIDEE', 'REALISEE', 'CLOTUREE')) AS nb_activites_engagees,
    COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE')) AS nb_activites_realisees,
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
            COUNT(b.id_bilan) FILTER (WHERE b.etat_bilan = 'VALIDE')::NUMERIC
            / NULLIF(
                COUNT(a.id_activite) FILTER (WHERE a.etat IN ('REALISEE', 'CLOTUREE')),
                0
            )::NUMERIC
        ) * 100,
        2
    ) AS taux_bilans_valides_pct
FROM activite a
LEFT JOIN bilan b
    ON b.id_activite = a.id_activite
GROUP BY a.id_club
ORDER BY a.id_club ASC;
