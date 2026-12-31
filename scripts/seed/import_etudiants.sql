-- =============================================================================
-- P2 | Import CSV des étudiants — exemple d'exécution (psql)
-- Usage (depuis la racine du dépôt) :
--   psql -v ON_ERROR_STOP=1 -h localhost -U app_admin -d parauniversitaire \
--        -f scripts/seed/import_etudiants.sql
-- Le fichier scripts/seed/etudiants_exemple.csv contient volontairement des
-- lignes rejetées (doublon, année invalide, email manquant) pour la démo.
-- =============================================================================

\copy etudiant_import_staging (cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance) FROM 'scripts/seed/etudiants_exemple.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')

CALL sp_importer_etudiants(NULL, NULL, NULL);

-- Rapport des lignes rejetées (avec le motif)
SELECT id_ligne, cne_massar, email, statut, motif
FROM etudiant_import_rapport
ORDER BY id_rapport DESC
LIMIT 20;
