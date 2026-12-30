# P3 — Bureaux, mandats et historique

## État de réalisation

Les fonctions métier des mandats et de l’archivage sont disponibles sous PostgreSQL 15. Les routes et composants d’interface sont des modules à intégrer à l’application commune, dont la pile reste à définir dans ce dépôt. Le journal d’audit, son écran et son API restent à réaliser. La route HTTP de lancement de l’archivage reste à raccorder à l’application hôte.

## SQL

Après `01_schema.sql`, exécuter les scripts P3 dans l’ordre numérique. `20_bureaux.sql` utilise les tables du schéma initial et crée la contrainte de chevauchement, les postes, les déclencheurs métier, les procédures et les vues. `22_archivage.sql` crée la procédure d’archivage et la vue historique. `23_jeu_essai_bureaux.sql` ajoute un club fictif et trois années de mandats. `21_audit.sql` reste à compléter.

Un titulaire doit être adhérent actif du club à la date de référence. Pour un mandat terminé, cette date est son début. Pour un mandat en cours, il s’agit de la plus tardive entre aujourd’hui et son début. La procédure `sp_ouvrir_mandat` termine le mandat en cours du club dans la même transaction. Les dates prévues du mandat terminé sont conservées.

L’archivage utilise l’année civile de début de l’activité. `CALL sp_archiver_activites(2025)` copie les activités clôturées et leur bilan dans `audit.archive_activite`, puis passe leur état à `ARCHIVEE`. Une nouvelle exécution ne crée pas de copie supplémentaire. La vue historique réunit les activités courantes et les copies archivées.

## API et interface

`backend/modules/P3_M3_M10_bureaux_audit/bureaux.mjs` exporte `monterBureaux(router, pool)` pour un routeur compatible Express et un pool PostgreSQL. Les routes couvrent les mandats d’un club, les titulaires et les historiques des bureaux et activités. `archiverActivites(pool, annee)` exécute la procédure d’archivage pour le traitement annuel de l’application hôte.

`frontend/modules/P3_M3_M10_bureaux_audit/bureaux.js` exporte `afficherBureau(element, idClub, base)`, `afficherHistorique(element, base)` et `afficherHistoriqueBureaux(element, base)`. `base` est le préfixe des routes de l’API. Le bureau permet la création et la modification des mandats, l’affectation et le retrait des titulaires. L’historique des activités propose des filtres et un export CSV.

## Vérification

Sur une base de test initialisée, exécuter `tests/P3_M3_M10_bureaux_audit/test_bureaux.sql` avec `psql -v ON_ERROR_STOP=1`. Les données de test sont annulées en fin de transaction. Le test d’archivage nécessite un utilisateur de référence dans la base et signale son absence par un avis.

Les tests des routes avec un pool simulé s’exécutent avec `node --test tests/P3_M3_M10_bureaux_audit/test_bureaux.mjs`. Le raccordement au serveur et au layout communs reste à vérifier avec les autres modules.
