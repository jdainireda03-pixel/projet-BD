-- =============================================================================
-- P4 | Module : M4/M7 - Jeu d'essai des activités
-- Fichier : 33_jeu_essai_activites.sql
-- Contenu : 60 activités sur deux années (2025-2026), tous états représentés
-- =============================================================================

SELECT set_config('app.role', 'PRESIDENT', true);

DELETE FROM activite
WHERE titre LIKE 'Seed P4 #%';

INSERT INTO activite (
    id_club, id_type, titre, date_debut, date_fin,
    nb_participants_prevus, budget_prevu, cree_par
)
SELECT
    ((gs - 1) % 3) + 1,
    (SELECT id_type FROM type_activite ORDER BY id_type LIMIT 1),
    'Seed P4 #' || gs || ' (' || EXTRACT(YEAR FROM (TIMESTAMP '2025-01-10 09:00:00' + ((gs - 1) * INTERVAL '12 days')))::INT || ')',
    TIMESTAMP '2025-01-10 09:00:00' + ((gs - 1) * INTERVAL '12 days'),
    TIMESTAMP '2025-01-10 11:00:00' + ((gs - 1) * INTERVAL '12 days'),
    20 + ((gs * 5) % 80),
    ROUND((250.00 + ((gs * 75) % 1500))::NUMERIC, 2),
    1
FROM generate_series(1, 60) AS gs;

SELECT set_config('app.role', 'PRESIDENT', true);
UPDATE activite
SET etat = 'SOUMISE',
    soumise_le = COALESCE(soumise_le, CURRENT_TIMESTAMP)
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) IN (1, 2, 3, 4, 5, 6, 7);

SELECT set_config('app.role', 'RVE', true);
UPDATE activite
SET etat = 'EN_EXAMEN'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) IN (2, 3, 4, 5, 6, 7);

UPDATE activite
SET etat = 'MODIFICATION'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) = 3;

UPDATE activite
SET etat = 'REFUSEE'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) = 4;

UPDATE activite
SET etat = 'VALIDEE'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) IN (5, 6, 7);

UPDATE activite
SET etat = 'REALISEE'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) IN (6, 7);

UPDATE activite
SET etat = 'CLOTUREE'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) = 7;

SELECT set_config('app.role', 'PRESIDENT', true);
UPDATE activite
SET etat = 'ANNULEE'
WHERE titre LIKE 'Seed P4 #%'
  AND ((SUBSTRING(titre FROM '#([0-9]+)')::INT - 1) % 9) = 8;

SELECT etat, COUNT(*) AS nb
FROM activite
WHERE titre LIKE 'Seed P4 #%'
GROUP BY etat
ORDER BY etat;
