# P5 — Salles, réservations et validation par la RVE

- **Modules** : M5, M6
- **Branche Git** : `feature/P5-salles-validation` (relecture par **P1**)
- **Relecture assignée** : relit **P1**

## Livrables attendus

- **SQL (`sql/P5_M5_M6_salles_validation/`)** :
  - `40_salles_reservations.sql` : tables `batiment`, `salle`, `reservation`, `indisponibilite_salle`, contrainte d'exclusion `ex_no_overlap` (`EXCLUDE USING gist`), `sp_demander_reservation`, `sp_traiter_reservation` (`SERIALIZABLE` / verrou ligne), `fn_salles_libres`, vue `v_planning_salle`, `v_taux_occupation_salle`, index
  - `41_validation.sql` : table `validation`, procédure `sp_decider_activite` (transaction unique avec `ROLLBACK`), vue `v_file_validation`
  - `42_notifications.sql` : table `notification`
  - `43_jeu_essai_reservations.sql` : 12 salles, 80 réservations (avec conflits volontaires)
- **API (`backend/modules/P5_M5_M6_salles_rve/`)** :
  - CRUD `/rooms`, `GET /rooms/available`, `POST /reservations`, `PATCH /reservations/{id}/accept|reject|cancel` (gestion HTTP 409)
  - `GET /validation/queue`, `POST /validation/{activityId}/decision`
  - `GET /notifications`, `PATCH /notifications/{id}/read`, e-mail SMTP optionnel
- **Interface (`frontend/modules/P5_M5_M6_salles_rve/`)** :
  - Catalogue des salles, planning d'occupation, demande avec suggestion des salles libres
  - Tableau RVE (file de validation, détail, Valider/Refuser/Demander modification), cloche de notifications
- **Documentation & Tests (`docs/P5_salles_reservations_rve/`, `tests/P5_M5_M6_salles_rve/`)** :
  - Protocole de test de concurrence (2 transactions simultanées sur le même créneau)
  - Refus capacité insuffisante ; refus RVE sans commentaire ; atomicité validation/état/notification
