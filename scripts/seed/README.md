# Jeux de données CSV (P2 — Import étudiants)

Fichiers utilisés par `POST /students/import` et les tests d'import :

- `etudiants_exemple.csv` : 6 lignes (4 valides, 2 rejetées volontairement :
  doublon dans le fichier, année d'étude invalide, email manquant).
- `import_etudiants.sql` : script psql d'exemple (`\copy` vers
  `etudiant_import_staging`, puis `CALL sp_importer_etudiants(...)` et lecture
  du rapport `etudiant_import_rapport`).

Voir `docs/P2_clubs_membres_ade/README.md` (§3) pour le détail.
