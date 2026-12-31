# P4 — Activités, calendrier et bilans (M4 & M7)

## État de réalisation

- **SQL (`sql/P4_M4_M7_activites_bilans/`) :**
  - `30_activites.sql` : référentiel `type_activite`, graphe `transition_etat` aligné sur P1/P5, index GiST `idx_activite_club_periode_gist`, déclencheur `trg_activite_etat` (RG6/RG9, autorisant `CLOTUREE -> ARCHIVEE` pour P3 et renseignant `soumise_le`), `fn_conflit_club`, `sp_soumettre_activite` (contrôle club `ACTIF`, permission, budget > 0, réservation de salle, notification RVE), `sp_marquer_realisee`, `sp_marquer_realisees_passees`, `sp_cloturer_activite`, `sp_annuler_activite` (libérant les réservations), et `GRANT`s.
  - `31_bilan.sql` : déclencheur `trg_bilan_controle` aligné sur le schéma `bilan(id_activite PK)` de P1 (RG8 saisie uniquement en `REALISEE`, RG9 verrouillage en `CLOTUREE`/`ARCHIVEE`).
  - `32_calendrier_vues.sql` : vues `v_calendrier` (avec club, type, salle et conservation des activités `ANNULEE`), `v_activites_club` et `v_taux_realisation` (`security_invoker = true`).
  - `33_jeu_essai_activites.sql` : 60 activités sur 2025–2026 couvrant tous les états P1, avec intervenants, bilans et présences.
- **API FastAPI (`backend/modules/P4_M4_M7_activites/routers.py`) :**
  - `GET/POST/PATCH/DELETE /activities`, `/activities/{id}/submit|cancel|realize|close`, `/activities/{id}/speakers`, `/activities/{id}/report`, `/activities/{id}/attendance`, `/activities/{id}/files`, et `GET /calendar` (format FullCalendar).

## Vérification

- Tests SQL : `tests/P4_M4_M7_activites/test_m4_m7_sql.sql`
- Tests API (`pytest`) : `tests/P4_M4_M7_activites/test_m4_m7_api.py`
