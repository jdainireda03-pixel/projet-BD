# Application de Gestion des Activités Parauniversitaires

**Projet SGBDR — Cycle d'Ingénieur — ENSET Mohammadia**

---

## Vue d'ensemble

Plateforme de gestion des clubs étudiants, des adhésions, des bureaux et mandats, du cycle de vie des activités parauniversitaires, des réservations de salles, de la validation par la RVE, de l'audit/archivage et de la génération de documents PDF et tableaux de bord analytiques.

- **SGBD cible** : PostgreSQL 15
- **Spécification complète** : [Taches_detaillees_6_membres_Projet_SGBDR.pdf](docs/00_sujet/Taches_detaillees_6_membres_Projet_SGBDR.pdf)

---

## Répartition des tâches (P1 à P6)

| Membre | Rôle | Modules | Livrable principal | Dossier SQL | Dossier Docs |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **P1** | Chef de projet, architecte BD | Conception, M1 | MCD/MLD, schéma, droits | [sql/P1_M1_conception_auth](sql/P1_M1_conception_auth) | [docs/P1_conception_et_auth](docs/P1_conception_et_auth) |
| **P2** | Clubs, membres, ADE, parrains | M2 | CRUD, import, trombinoscope écran | [sql/P2_M2_clubs_membres](sql/P2_M2_clubs_membres) | [docs/P2_clubs_membres_ade](docs/P2_clubs_membres_ade) |
| **P3** | Bureaux, historique, audit | M3, M10 | Mandats, déclencheurs, archivage | [sql/P3_M3_M10_bureaux_audit](sql/P3_M3_M10_bureaux_audit) | [docs/P3_bureaux_historique_audit](docs/P3_bureaux_historique_audit) |
| **P4** | Activités, calendrier, bilans | M4, M7 | Cycle de vie, calendrier | [sql/P4_M4_M7_activites_bilans](sql/P4_M4_M7_activites_bilans) | [docs/P4_activites_calendrier_bilan](docs/P4_activites_calendrier_bilan) |
| **P5** | Salles, réservations, validation | M5, M6 | Transactions, file RVE | [sql/P5_M5_M6_salles_validation](sql/P5_M5_M6_salles_validation) | [docs/P5_salles_reservations_rve](docs/P5_salles_reservations_rve) |
| **P6** | Documents, tableau de bord, qualité | M8, M9 | PDF, statistiques, recette | [sql/P6_M8_M9_stats_global](sql/P6_M8_M9_stats_global) | [docs/P6_documents_dashboard_qualite](docs/P6_documents_dashboard_qualite) |

---

## Arborescence du dépôt

```text
projet-BD/
├── README.md
├── CONTRIBUTING.md                  # Workflow Git, conventions SQL & relecture croisée
├── docker-compose.yml               # Infrastructure Docker (PostgreSQL 15 + API + Frontend)
├── .env.example                     # Variables d'environnement modèles
├── docs/
│   ├── 00_sujet/                    # PDF des tâches détaillées
│   ├── P1_conception_et_auth/       # MCD, MLD, dictionnaire de données, M1
│   ├── P2_clubs_membres_ade/        # Documentation M2
│   ├── P3_bureaux_historique_audit/ # Documentation M3, M10
│   ├── P4_activites_calendrier_bilan/
│   ├── P5_salles_reservations_rve/  # Documentation M5, M6, protocole concurrence
│   └── P6_documents_dashboard_qualite/
├── sql/
│   ├── P1_M1_conception_auth/       # 01_schema.sql, 02_roles_grants.sql, reset_db.sql
│   ├── P2_M2_clubs_membres/         # 10_club_membres.sql, 11_jeu_essai_clubs.sql
│   ├── P3_M3_M10_bureaux_audit/     # 20_bureaux.sql, 21_audit.sql, 22_archivage.sql
│   ├── P4_M4_M7_activites_bilans/   # 30_activites.sql, 31_bilan.sql, 32_calendrier_vues.sql
│   ├── P5_M5_M6_salles_validation/  # 40_salles_reservations.sql, 41_validation.sql, 42_notifications.sql
│   └── P6_M8_M9_stats_global/       # 50_stats_vues.sql, 99_jeu_essai_complet.sql
├── backend/
│   └── modules/                     # API par tâche/module (P1..P6)
├── frontend/
│   └── modules/                     # Écrans par tâche/module + shared_layout
├── tests/
│   ├── P1_M1_auth/ ... P6_M8_M9_docs_dashboard/
└── scripts/
    ├── db/                          # Exécution séquentielle et reset de la base
    ├── backup/                      # Sauvegardes pg_dump (P1)
    └── seed/                        # Fichiers CSV de test (P2)
```

---

## Dépendances entre membres

| Qui fournit | À qui | Quoi | Échéance |
| :--- | :--- | :--- | :--- |
| P1 | Tous | MCD validé, schéma de base, rôles, conventions | Fin semaine 3 |
| P2 | P3, P6 | Tables `etudiant`, `club`, `adhesion`, vue des membres actifs | Semaine 3 |
| P4 | P5, P6 | Table `activite`, états, vue calendrier | Semaine 3-4 |
| P5 | P4, P6 | Tables `reservation` et `validation`, procédure de décision | Semaine 4-5 |
| P3 | Tous | Fonction `trg_audit` à attacher aux tables | Semaine 4 |
| P6 | Tous | Jeu d'essai global et plan de tests | Semaine 6-7 |

---

## Démarrage rapide (Base de données + API unifiée)

1. Copier `.env.example` vers `.env` et adapter les identifiants.
2. Lancer PostgreSQL 15 via `docker compose up -d db`.
3. Exécuter les scripts SQL dans l'ordre avec `./scripts/db/init_db.sh` (ou `./scripts/db/reset_db.sh` pour réinitialiser).
4. Lancer l'API unifiée FastAPI via `docker compose up -d --build api` (documentation OpenAPI disponible sur `http://localhost:8000/docs`).

### Comptes de démonstration (`99_jeu_essai_complet.sql`)

| Login | Rôle | Mot de passe (dev) |
| :--- | :--- | :--- |
| `admin` | `ADMIN` | `Admin@2026!` |
| `rve_demo` | `RVE` | `Demo@2026!` |
| `admin_salles` | `ADMINISTRATION` | `Demo@2026!` |
| `president_csr` | `PRESIDENT` | `Demo@2026!` |
| `bureau_csr` | `BUREAU` | `Demo@2026!` |
| `etudiant_demo` | `ETUDIANT` | `Demo@2026!` |
| `parrain_demo` | `PARRAIN` | `Demo@2026!` |
