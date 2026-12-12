# P3 — Bureaux, mandats, historique et audit

- **Modules** : M3, M10
- **Branche Git** : `feature/P3-bureaux-audit` (relecture par **P2**)
- **Relecture assignée** : relit **P2** et **P6**

## Livrables attendus

- **SQL (`sql/P3_M3_M10_bureaux_audit/`)** :
  - `20_bureaux.sql` : tables `mandat`, `poste`, `bureau_membre`, contrainte d'exclusion GiST (`btree_gist`) sur un seul mandat `EN_COURS` par club, `trg_bureau_membre_check`, `sp_clore_mandat`, `sp_ouvrir_mandat`, vues `v_bureau_courant`, `v_historique_bureaux`
  - `21_audit.sql` : table `journal_audit`, fonction déclencheur générique `trg_audit()` (attachée à `club`, `adhesion`, `mandat`, `activite`, `reservation`, `validation`, `utilisateur`), index `(table_nom, date_op)`
  - `22_archivage.sql` : table `archive_activite`, procédure `sp_archiver_activites(annee)`, vue `v_historique_activites`
  - `23_jeu_essai_bureaux.sql` : jeu d'essai bureaux sur 3 années
- **API (`backend/modules/P3_M3_M10_bureaux_audit/`)** :
  - CRUD `/clubs/{id}/mandates`, `POST /mandates/{id}/members`, `DELETE /mandates/{id}/members/{poste}`
  - `GET /history/activities`, `GET /history/bureaux`, `GET /audit` (ADMIN et RVE)
  - `POST /archive/run?annee=` (RVE)
- **Interface (`frontend/modules/P3_M3_M10_bureaux_audit/`)** :
  - Écran « Bureau » dans la fiche club (postes avec photo, changement de titulaire, nouveau mandat)
  - Écran « Historique » avec filtres et export ; écran « Journal d'audit » en lecture seule (avant/après)
- **Tests (`tests/P3_M3_M10_bureaux_audit/`)** :
  - Refus d'un second mandat actif pour le même club
  - Refus d'un non-adhérent au bureau ; unicité du titulaire d'un poste
  - Trace d'audit sur modification d'activité ; idempotence de l'archivage ; tests de charge sur `journal_audit`
