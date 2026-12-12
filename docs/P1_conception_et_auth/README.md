# P1 — Chef de projet et architecte base de données

- **Modules** : Conception globale, M1 (authentification et droits)
- **Branche Git** : `feature/P1-conception-auth` (relecture par **P5**)
- **Relecture assignée** : relit **P4** et **P5**

## Livrables attendus

- **Conception (`docs/P1_conception_et_auth/`)** :
  - Liste des acteurs et règles de gestion (RG1 à RG9)
  - MCD (Looping / draw.io), MLD en 3FN, dictionnaire de données
  - Rapport final
- **SQL (`sql/P1_M1_conception_auth/`)** :
  - `01_schema.sql` (schémas `public` et `audit`, tables `role`, `permission`, `role_permission`, `utilisateur`, `session_token` / `reset_token` et ordre de création)
  - `02_roles_grants.sql` (`app_rw`, `app_ro`, `app_admin`, `REVOKE ALL ON PUBLIC`, RLS optionnelle sur `club` et `activite`, `fn_verifier_permission`, `sp_creer_utilisateur`, `sp_verrouiller_compte`, `v_permissions_utilisateur`)
  - `reset_db.sql`
- **API (`backend/modules/P1_M1_auth/`)** :
  - `POST /auth/login`, `/auth/logout`, `/auth/refresh`, `/auth/forgot-password`, `/auth/reset-password`
  - CRUD `/users`, `/roles`, `/permissions` (ADMIN)
  - Middleware d'autorisation, validation, CORS, rate limiting sur `/auth/login`
- **Interface (`frontend/modules/P1_M1_auth/` & `shared_layout/`)** :
  - Écrans : connexion, mot de passe oublié, gestion des utilisateurs, matrice rôles/permissions, profil
  - Garde de routes, menu dynamique, layout commun (partagé avec P2 et P6)
- **Infrastructure & Ops** :
  - `docker-compose.yml` (PostgreSQL + API + front)
  - Sauvegarde `pg_dump` planifiée (`scripts/backup/`)
- **Tests (`tests/P1_M1_auth/`)** :
  - Un président ne peut pas lire ni modifier un autre club (API + SQL rôle restreint)
  - Compte inactif/verrouillé refusé ; aucun hash retourné par l'API
  - Protection contre l'injection SQL (requêtes préparées)
