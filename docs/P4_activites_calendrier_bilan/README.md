# P4 — Activités, calendrier et bilans

- **Modules** : M4, M7
- **Branche Git** : `feature/P4-activites-bilans` (relecture par **P1**)
- **Relecture assignée** : relit **P6**

## Livrables attendus

- **SQL (`sql/P4_M4_M7_activites_bilans/`)** :
  - `30_activites.sql` : tables `type_activite`, `activite`, `intervenant`, `activite_intervenant`, `presence`, `activite_fichier`, `transition_etat`, déclencheur `trg_activite_etat`, procédures `sp_soumettre_activite`, `sp_marquer_realisee`, `sp_annuler_activite`, fonction `fn_conflit_club`, index (`idx_activite_club_etat`, `idx_activite_dates`, index GiST sur `tsrange`)
  - `31_bilan.sql` : table `bilan`, déclencheur RG8/RG9 (bilan uniquement si `REALISEE`, verrouillage si `CLOTUREE`)
  - `32_calendrier_vues.sql` : vues `v_calendrier`, `v_activites_club`, `v_taux_realisation`
  - `33_jeu_essai_activites.sql` : 60 activités sur deux années, tous états représentés
- **API (`backend/modules/P4_M4_M7_activites/`)** :
  - CRUD `/activities`, `POST /activities/{id}/submit`, `POST /activities/{id}/cancel`, filtres
  - `GET /calendar` (format compatible FullCalendar)
  - `PUT /activities/{id}/report`, `POST /activities/{id}/attendance`, `POST /activities/{id}/files`
- **Interface (`frontend/modules/P4_M4_M7_activites/`)** :
  - Formulaire de proposition en étapes (infos, lieu, budget, intervenants)
  - Calendrier mensuel/hebdomadaire avec filtres et code couleur par état
  - Fiche d'activité (chronologie des états), saisie du bilan, liste de présence, suivi président
- **Tests (`tests/P4_M4_M7_activites/`)** :
  - Matrice complète des transitions d'états (autorisées et interdites)
  - Refus de soumission sans budget/lieu ; refus de bilan sur activité non réalisée
  - Cohérence calendrier après annulation et libération de salle ; `EXPLAIN ANALYZE` sur `v_calendrier`
