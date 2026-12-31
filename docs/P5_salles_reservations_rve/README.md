# P5 — Salles, réservations et validation par la RVE

- **Modules** : M5 (Salles & réservations), M6 (Validation RVE & notifications)
- **Branche Git locale** : `feature/P5-salles-validation` (relecture par **P1**)
- **Relecture assignée** : relit **P1**
- **SGBD cible** : PostgreSQL 15 (`btree_gist`)
- **Backend** : Python FastAPI + psycopg 3 + Pydantic v2
- **Frontend** : HTML5 / CSS3 / JS ES Modules (**100% dynamique**, aucune donnée statique/mock)

---

## 1. Contenu livré

### SQL (`sql/P5_M5_M6_salles_validation/`)
| Fichier | Rôle | Objets principaux |
| :--- | :--- | :--- |
| `40_salles_reservations.sql` | Salles, indisponibilités, réservations & concurrence (M5) | `batiment`, `salle`, `indisponibilite_salle`, `reservation`, contrainte GiST `ex_no_overlap`, index partiel `idx_reservation_en_attente`, `fn_salles_libres`, `fn_taux_occupation_mois`, `sp_demander_reservation`, `sp_traiter_reservation`, `sp_annuler_reservation`, `v_planning_salle`, `v_taux_occupation_salle` |
| `41_validation.sql` | Workflow de validation RVE atomique (M6) | `validation`, transitions RVE dans `transition_etat`, `sp_passer_en_examen`, `sp_decider_activite` (transaction unique avec `ROLLBACK`), `v_file_validation` (avec `reservation_en_conflit`) |
| `42_notifications.sql` | Notifications in-app (M6) | `notification`, index partiel `idx_notification_utilisateur_non_lue`, `fn_nb_notifications_non_lues`, `sp_creer_notification`, `sp_marquer_notification_lue`, `sp_marquer_toutes_notifications_lues` |
| `43_jeu_essai_reservations.sql` | Jeu d'essai rejouable | **3 bâtiments**, **12 salles** (1 en `MAINTENANCE`), **4 indisponibilités**, **80 réservations** ancrées sur la semaine courante dont conflits volontaires, validations et notifications d'exemple |

### Backend (`backend/modules/P5_M5_M6_salles_rve/`)
- Authentification/RBAC branchée sur **`fn_verifier_permission()`** de P1 (`auth.py`) + **`app.user_id`** pour le futur `trg_audit()` de P3
- Protection anti-IDOR sur `/notifications` (`GET`, `PATCH /{id}/read`, `PATCH /read-all`)
- Endpoints `/rooms` (+ `/summary`, `/buildings`, `/available`, `/planning`, `/planning/export.csv`, `/occupancy`, `/occupancy/export.csv`, `/unavailabilities`) ; invariants **RG4** garantis directement en base par les déclencheurs **`trg_salle_update_guard`** et **`trg_indisponibilite_no_overlap`** (`23P01` → **HTTP 409**)
- Endpoints `/reservations` (`GET /activities`, `POST`, `PATCH /{id}/accept` en **`SERIALIZABLE`**, `reject`, `cancel`)
- Endpoints `/validation` (`/actors` via `v_permissions_utilisateur`, `/queue`, `/history`, `POST /{activityId}/examine`, `POST /{activityId}/decision` + SMTP optionnel)
- Endpoints `/notifications` (`GET`, `PATCH /{id}/read`, `PATCH /read-all`)
- Conversion centralisée SQLSTATE → HTTP (`23P01` / `40001` / `40P01` → **409 Conflict**, `42501` → **403**, `23514` / `22023` → **422**, `P0002` → **404**)

> **Note de sécurité (dépendance P1 — JWT)** : en attendant la livraison du middleware JWT signé par P1 (`Authorization: Bearer <token>`), l'identité est résolue via un **pont temporaire** (`X-User-Id`) centralisé dans une seule fonction (`get_current_user_id` dans `auth.py`). Ce pont ne doit **pas** être exposé en production sans JWT signé.

### Frontend (`frontend/modules/P5_M5_M6_salles_rve/`)
- Catalogue des salles (filtres, jauges d'occupation, CRUD modal)
- Planning hebdomadaire d'occupation (grille salle × jour)
- Formulaire de demande avec **suggestion dynamique des salles libres** et gestion des conflits 409
- Tableau RVE (file de validation, détail, Valider / Demander modification / Refuser avec commentaire obligatoire)
- Cloche de notifications interactive (compteur non lues, marquer lu / tout marquer lu)

### Tests & Documentation
- `tests/P5_M5_M6_salles_rve/test_m5_m6_sql.sql` : 15 tests d'acceptation SQL (`BEGIN ... ROLLBACK`)
- `tests/P5_M5_M6_salles_rve/test_concurrence.py` : test multi-thread 2 sessions `SERIALIZABLE`
- `tests/P5_M5_M6_salles_rve/test_api_p5.py` : tests unitaires des schémas Pydantic et codes d'erreur HTTP
- `docs/P5_salles_reservations_rve/protocole_test_concurrence.md` : protocole pas-à-pas (manuel `psql` + automatisé Python)

---

## 2. Règles de gestion couvertes (RG2, RG4, RG5)

- **RG2 — Validation RVE** :
  - Seuls `RVE` / `ADMIN` peuvent appeler `sp_decider_activite` (`42501` sinon).
  - L'activité doit être à l'état `SOUMISE` ou `EN_EXAMEN` (`23514` sinon).
  - `decision = 'REFUSEE'` impose un commentaire non vide (vérifié en API, en procédure **et** par `chk_validation_commentaire`).
  - L'enregistrement dans `validation`, la mise à jour de `activite.etat` et la création de `notification` sont exécutés **atomiquement** dans la même transaction.
- **RG4 — Capacité et disponibilité** :
  - `salle.etat` doit être `DISPONIBLE` (refus si `MAINTENANCE`).
  - `salle.capacite >= activite.nb_participants_prevus`.
  - Aucune `indisponibilite_salle` ne doit chevaucher `[debut, fin)`.
- **RG5 — Non-chevauchement et concurrence** :
  - Contrainte PostgreSQL `EXCLUDE USING gist (id_salle WITH =, tsrange(debut, fin) WITH &&) WHERE (statut = 'ACCEPTEE')`.
  - Verrou de ligne (`FOR UPDATE`) sur `salle` et `reservation` + isolation `SERIALIZABLE` sur `PATCH /reservations/{id}/accept`.
  - Deux acceptations simultanées sur le même créneau → **1 seule réussit**, la seconde reçoit `HTTP 409` (`23P01` / `40001`).

---

## 3. Dépendances et point d'alignement avec P1 / P4 / P6

- **P1** : Schéma de base `01_schema.sql`, rôles `app_rw` / `app_ro` / `app_admin`.
  > **Point d'alignement `MODIFICATION` (P1 & P4)** : la contrainte `chk_activite_etat` de `01_schema.sql` (P1) autorise 9 états (`BROUILLON`, `SOUMISE`, `EN_EXAMEN`, `VALIDEE`, `REFUSEE`, `REALISEE`, `CLOTUREE`, `ANNULEE`, `ARCHIVEE`) mais pas encore `'MODIFICATION'` (utilisé dans la branche `feature/P4-activites-bilans`). Sans modifier `01_schema.sql` (conformément à la règle « tout changement de schéma passe par P1 »), `sp_decider_activite` mappe la décision `'MODIFICATION'` vers l'état `'BROUILLON'` (retour au club pour correction et re-soumission). Si P1 ajoute `'MODIFICATION'` à `chk_activite_etat`, il suffira d'adapter une ligne dans `sp_decider_activite`.
- **P3** : Le déclencheur `trg_audit()` pourra être attaché directement à `reservation` et `validation`.
- **P4** : `sp_decider_activite` positionne temporairement `app.role = 'RVE'` pour rester compatible avec `trg_activite_etat` de P4 ; `sp_annuler_activite` de P4 libère déjà automatiquement `public.reservation`.
- **P6** : Les vues `v_planning_salle`, `v_taux_occupation_salle` et les tables `reservation` / `validation` sont prêtes pour les tableaux de bord analytiques (M9).

---

## 4. Exécution rapide

```bash
# 1. Base de données PostgreSQL 15
docker compose up -d db
./scripts/db/init_db.sh

# 2. Tests SQL d'acceptation
psql -v ON_ERROR_STOP=1 -h localhost -U app_admin -d parauniversitaire \
  -f tests/P5_M5_M6_salles_rve/test_m5_m6_sql.sql

# 3. Test automatisé de concurrence
python tests/P5_M5_M6_salles_rve/test_concurrence.py

# 4. Backend FastAPI
pip install -r backend/modules/P5_M5_M6_salles_rve/requirements.txt
cd backend && uvicorn modules.P5_M5_M6_salles_rve.app:app --reload --port 8000

# 5. Frontend (Mode Démo immédiat ou API Live)
cd frontend/modules/P5_M5_M6_salles_rve && python -m http.server 5173
```
