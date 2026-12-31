# Plan de Tests Global, Rapport d'Exécution, Benchmarks & Suivi Qualité (M1–M10)

**Projet :** Application de gestion des activités parauniversitaires — ENSET Mohammedia  
**Module responsable :** P6 — Qualité, tests transversaux, performances & recette globale  
**Environnement vérifié :** PostgreSQL 16 (Docker `projet_bd_postgres`), FastAPI / Python 3.12 (`projet_bd_api`), React 19 / Vite (`projet_bd_frontend`)  
**Verdict global de recette :** **VALIDÉ (100 % des suites automatisées, benchmarks et scénarios E2E réussis)**

---

## 1. Stratégie & périmètre de validation

La démarche qualité couvre l'ensemble des 10 modules (M1 à M10) selon une pyramide de tests à **5 niveaux complémentaires** :

1. **Tests base de données (SQL / PL/pgSQL) :** 7 suites exécutées via `psql -v ON_ERROR_STOP=1` sur une base fraîchement initialisée, vérifiant les contraintes d'intégrité, les triggers métier, les procédures stockées, les politiques RLS (*Row-Level Security*), les vues analytiques et les 9 règles de gestion (RG1–RG9).
2. **Tests API & logique métier (pytest) :** 13 tests d'intégration unifiés (M1–M10 + parcours métier transversaux) et 26 tests dédiés au module Salles/Réservations/RVE (P5).
3. **Tests de concurrence réelle :** exécution simultanée de deux sessions `SERIALIZABLE` synchronisées par barrière (`threading.Barrier`) tentant d'accepter deux réservations sur la même salle et le même créneau.
4. **Benchmarks de montée en charge (10 000+ lignes) :** mesures `EXPLAIN ANALYZE` sur les requêtes analytiques (P6), la détection de chevauchement GiST et la file d'attente (P5), ainsi que la consultation paginée du journal d'audit (P3), avec un seuil d'acceptation fixé à **`< 1 000 ms`**.
5. **Recette UI navigateur & contrôle visuel PDF :** vérification en conditions réelles (`1440×900`, 0 erreur console, 0 requête HTTP 4xx/5xx inattendue), compilation TypeScript/Vite sans erreur, et inspection visuelle page par page des 6 gabarits PDF rendus en images.

---

## 2. Synthèse globale des résultats d'exécution

| Catégorie | Suite / Script | Périmètre couvert | Résultat | Détail |
| :--- | :--- | :--- | :---: | :--- |
| **SQL M1** | `tests/P1_M1_auth/test_m1_sql.sql` | Schéma, 7 rôles, RBAC, sessions, RG1, RLS | **PASS** | 0 erreur (`ON_ERROR_STOP=1`) |
| **SQL M2** | `tests/P2_M2_clubs/test_m2_sql.sql` | Clubs, étudiants, adhésions, ADE, parrains, soft-delete, auto-compte | **PASS** | 0 erreur |
| **SQL M3** | `tests/P3_M3_M10_bureaux_audit/test_bureaux.sql` | Mandats, 1 seul `EN_COURS`/club, postes, renouvellement | **PASS** | 0 erreur |
| **SQL M3/M10** | `tests/P3_M3_M10_bureaux_audit/test_m3_m10_audit_sql.sql` | Triggers d'audit, immutabilité du journal, archivage | **PASS** | 0 erreur |
| **SQL M4/M7** | `tests/P4_M4_M7_activites/test_m4_m7_sql.sql` | Automate 8 états, bilans, présences, RG4/RG7/RG9 | **PASS** | 0 erreur |
| **SQL M5/M6** | `tests/P5_M5_M6_salles_rve/test_m5_m6_sql.sql` | Salles, GiST `ex_no_overlap`, validation RVE, notifications, RG5/RG6 | **PASS** | 0 erreur |
| **SQL M8/M9** | `tests/P6_M8_M9_docs_dashboard/test_m8_m9_sql.sql` | Références séquentielles, SHA-256, `v_kpi_global`, `ROLLUP`, vues matérialisées | **PASS** | 0 erreur |
| **API M1–M10** | `tests/P1..P6/test_*_api.py` + `test_business_logic_e2e.py` | Auth JWT, RBAC, clubs, étudiants, mandats, activités, bilans, PDF, dashboard, E2E métier | **PASS** | **13 / 13 tests réussis** |
| **API P5** | `tests/P5_M5_M6_salles_rve/test_api_p5.py` + `test_integration_api.py` | Salles, créneaux, réservations, validation RVE, notifications | **PASS** | **26 / 26 tests réussis** |
| **Concurrence** | `tests/P5_M5_M6_salles_rve/test_concurrence.py` | Double acceptation concurrente (`SERIALIZABLE` + `ex_no_overlap`) | **PASS** | 1 `OK`, 1 `CONFLICT (40001)` |
| **Benchmark P6** | `tests/P6_M8_M9_docs_dashboard/benchmark_10k_dashboard.sql` | 10 060 activités (KPI, ROLLUP, classement, mensuel, refresh MV) | **PASS** | Max `55.22 ms` (`< 1 000 ms`) |
| **Benchmark P5** | `tests/P5_M5_M6_salles_rve/benchmark_10k.sql` | 10 080 réservations (GiST overlap & file `EN_ATTENTE`) | **PASS** | `0.130 ms` / `0.892 ms` |
| **Benchmark P3** | `tests/P3_M3_M10_bureaux_audit/benchmark_audit_load.sql` | +10 000 lignes `journal_audit` | **PASS** | `1.811 ms` |
| **Build & UI** | `npm --prefix frontend run build` + Recette navigateur | Compilation production + 16 vues réelles (`admin`, `etud1001`, `etudiant_demo`) | **PASS** | 0 erreur console / 0 HTTP ≥ 400 |

---

## 3. Plan de tests fonctionnels & traçabilité des règles de gestion (RG1–RG9)

### 3.1 Vérification des règles de gestion

| Code | Règle de gestion | Mécanisme d'application | Preuve de validation | Statut |
| :---: | :--- | :--- | :--- | :---: |
| **RG1** | Unicité des comptes, des CNE/Massar, e-mails et contrôle RBAC strict | Contraintes `UNIQUE`, index `lower(login)`/`lower(email)`, `require_permission`, politiques RLS | `test_m1_sql.sql`, `test_m1_api.py`, `test_business_logic_e2e.py` | **CONFORME** |
| **RG2** | Un étudiant ne peut être membre actif d'un même club qu'une seule fois simultanément | Index partiel unique `adhesion(id_club, id_etudiant) WHERE date_fin IS NULL` | `test_m2_sql.sql`, `test_m2_api.py` | **CONFORME** |
| **RG3** | Un seul mandat `EN_COURS` par club ; un étudiant ne peut occuper qu'un poste par mandat et qu'une seule présidence active à la fois | Index partiel `mandat(id_club) WHERE etat = 'EN_COURS'`, `uq_bureau_membre_etudiant`, trigger `fn_bureau_membre_check` | `test_bureaux.sql`, `test_m3_m10_api.py`, `test_business_logic_e2e.py` | **CONFORME** |
| **RG4** | Transitions d'état contrôlées des activités (automate à 8 états selon rôle) | Trigger `fn_trg_activite_etat()` + `sp_changer_etat_activite` | `test_m4_m7_sql.sql`, `test_m4_m7_api.py` | **CONFORME** |
| **RG5** | Aucun chevauchement horaire de réservations `ACCEPTEE` pour une même salle | Contrainte d'exclusion GiST `ex_no_overlap` (`btree_gist`) + `SERIALIZABLE` | `test_m5_m6_sql.sql`, `test_concurrence.py`, `test_api_p5.py` | **CONFORME** |
| **RG6** | Refus RVE obligatoirement motivé et annulation cohérente des réservations liées | `sp_decider_activite` (contrôle commentaire + annulation `EN_ATTENTE`/`ACCEPTEE` sur refus) | `test_m5_m6_sql.sql`, `test_business_logic_e2e.py` | **CONFORME** |
| **RG7** | Bilan obligatoire avant clôture d'une activité réalisée | Trigger `fn_trg_activite_etat()` vérifiant l'existence dans `bilan` avant `CLOTUREE` | `test_m4_m7_sql.sql`, `test_m4_m7_api.py` | **CONFORME** |
| **RG8** | Traçabilité cryptographique et numérotation séquentielle des documents officiels PDF | `sp_enregistrer_document`, `document_genere.hash_sha256` (64 hex), références `PREFIX-YYYY-NNNN` | `test_m8_m9_sql.sql`, `test_m8_m9_api.py` | **CONFORME** |
| **RG9** | Immutabilité des activités clôturées, des étudiants (soft-delete) et du journal d'audit | Triggers `fn_trg_activite_etat`, `fn_trg_etudiant_no_delete`, `trg_journal_audit_immutable` | `test_m2_sql.sql`, `test_m3_m10_audit_sql.sql`, `test_m4_m7_sql.sql` | **CONFORME** |

### 3.2 Scénarios E2E transversaux vérifiés (`test_business_logic_e2e.py`)

| ID | Scénario testé | Comportement attendu & constaté | Résultat |
| :---: | :--- | :--- | :---: |
| **E2E-01** | Auto-création de compte lors de l'ajout d'un étudiant | Création immédiate d'un compte `ETUDIANT` (`login = lower(email)`, mot de passe `ENSET@<CNE>`, `doit_changer_mdp = true`) | **PASS** |
| **E2E-02** | Changement de mot de passe obligatoire au premier accès | Login accepté avec drapeau `doit_changer_mdp = true` ; réinitialisation à `false` après `POST /auth/change-password` | **PASS** |
| **E2E-03** | Escalade et rétrogradation dynamique du rôle (`ETUDIANT` ↔ `BUREAU` ↔ `PRESIDENT`) | Nomination au bureau → rôle `BUREAU` ; nomination président → rôle `PRESIDENT` ; changement de poste intra-mandat sans erreur `409` ; retrait ou clôture du mandat → retour automatique à `ETUDIANT` | **PASS** |
| **E2E-04** | Unicité d'une présidence active par étudiant | Tentative de nommer un président actif à la présidence d'un second club rejetée proprement (`409` / erreur SQL explicite) | **PASS** |
| **E2E-05** | Isolation multi-club RLS (`PRESIDENT` & `BUREAU`) | Résolution dynamique en base des `club_ids` actifs (pas de `club_id` figé dans le JWT) ; accès refusé (`403`) aux documents et données d'un autre club | **PASS** |
| **E2E-06** | Désactivation logique et réactivation complète d'un étudiant | `DELETE /students/{id}` ferme adhésions, retire des bureaux actifs, désactive le compte et révoque les sessions ; `POST /students/{id}/reactivate` restaure `actif = true` et réactive le compte | **PASS** |
| **E2E-07** | Confidentialité du rôle `ETUDIANT` | Un étudiant simple ne voit que sa propre fiche sur `GET /students`, uniquement sa ligne sur `/activities/{id}/attendance`, et ne peut générer que sa propre attestation | **PASS** |
| **E2E-08** | Cohérence RVE ↔ Salles | Le refus d'une activité par le RVE annule automatiquement ses réservations de salle ouvertes (`ANNULEE`) | **PASS** |
| **E2E-09** | Garde-fous d'administration | Impossible pour un administrateur de désactiver son propre compte ou de retirer les permissions critiques au rôle `ADMIN` | **PASS** |

---

## 4. Rapport des Benchmarks de Performance (10 000+ lignes)

Tous les benchmarks ont été exécutés en transaction isolée (`BEGIN ... ROLLBACK`) directement sur le serveur PostgreSQL 16 Docker hébergeant le schéma complet.

### 4.1 Benchmark P6 — Tableau de bord analytique (10 060 activités)

| Opération / Vue évaluée | Volume traité | Temps mesuré | Seuil cible | Verdicts & observations |
| :--- | :---: | :---: | :---: | :--- |
| `REFRESH MATERIALIZED VIEW mv_stats_club_annee` | 10 060 activités | **55,218 ms** | `< 1 000 ms` | **PASS** (18× sous le seuil) |
| `REFRESH MATERIALIZED VIEW mv_stats_mensuelles` | 10 060 activités | **49,626 ms** | `< 1 000 ms` | **PASS** (20× sous le seuil) |
| `SELECT * FROM v_kpi_global` | 10 060 activités | **24,820 ms** | `< 1 000 ms` | **PASS** (`HashAggregate`, 37 kB mémoire) |
| `SELECT * FROM v_activites_rollup` (`ROLLUP`) | 10 060 activités | **33,705 ms** | `< 1 000 ms` | **PASS** (`GroupAggregate` multi-niveaux) |
| `SELECT * FROM v_classement_clubs` (`RANK() OVER`) | 25 agrégats MV | **0,396 ms** | `< 1 000 ms` | **PASS** (lecture quasi-instantanée sur vue matérialisée) |
| `SELECT * FROM mv_stats_mensuelles` | 114 lignes MV | **0,377 ms** | `< 1 000 ms` | **PASS** (lecture quasi-instantanée) |

### 4.2 Benchmark P5 — Réservations & anti-chevauchement GiST (10 080 réservations)

| Requête | Sans index (`Seq Scan` forcé) | Avec index PostgreSQL | Gain mesuré | Index utilisé |
| :--- | :---: | :---: | :---: | :--- |
| Détection de chevauchement horaire sur une salle | `1,038 ms` | **0,130 ms** | **× 8,0** | `ex_no_overlap` (GiST `btree_gist`) |
| File des réservations `EN_ATTENTE` (512 / 10 080 lignes) | `2,977 ms` | **0,892 ms** | **× 3,3** | `idx_reservation_en_attente` (index partiel) |

**Extrait réel du plan `EXPLAIN ANALYZE` (chevauchement GiST) :**
```text
Bitmap Heap Scan on reservation  (cost=4.23..29.77 rows=8 width=20) (actual time=0.024..0.025 rows=0 loops=1)
  Recheck Cond: ((id_salle = 5) AND (tsrange(debut, fin) && '["2028-02-15 08:00:00","2028-02-15 12:00:00")'::tsrange) AND ((statut)::text = 'ACCEPTEE'::text))
  ->  Bitmap Index Scan on ex_no_overlap  (cost=0.00..4.23 rows=8 width=0) (actual time=0.022..0.022 rows=0 loops=1)
Planning Time: 0.150 ms
Execution Time: 0.130 ms
```

### 4.3 Benchmark P3 — Journal d'audit (+10 000 opérations)

| Requête | Plan retenu | Temps mesuré | Statut |
| :--- | :--- | :---: | :---: |
| Top 50 des opérations sur `activite` sur les 3 derniers jours | `Index Scan using idx_journal_audit_table_date` | **1,811 ms** | **PASS** |

### 4.4 Test de concurrence P5 (`test_concurrence.py`)

```text
[INFO] Salle=5, réservations concurrentes=#10081 et #10082
  - Session-A: OK
  - Session-B: CONFLICT (40001: could not serialize access due to read/write dependencies among transactions)
[SUCCES] Exactement 1 session a réussi et 1 a reçu une erreur de conflit claire.
```

---

## 5. Registre de suivi et résolution des anomalies (QA & Intégration)

Durant l'intégration transversale des modules P1 à P6 et les campagnes de tests (SQL, API, navigateur et inspection visuelle des PDF), **14 anomalies concrètes** ont été identifiées, corrigées à la source et re-vérifiées par tests de non-régression :

| ID | Module(s) | Sévérité | Description de l'anomalie détectée | Correction appliquée | Vérification |
| :---: | :---: | :---: | :--- | :--- | :---: |
| **BUG-01** | Global / SQL | Critique | Corruption des caractères accentués français lors de l'injection de scripts SQL via PowerShell sous Windows (page de code CP1252). | Normalisation UTF-8 explicite (`Get-Content -Raw -Encoding UTF8`), correction du jeu d'essai et des libellés UI. | Résolu & vérifié |
| **BUG-02** | P1 / P2 | Critique | Les étudiants ajoutés manuellement ou par CSV n'avaient pas de compte applicatif, et `utilisateur.login` (`VARCHAR(60)`) pouvait tronquer certains e-mails. | Élargissement `login` à `VARCHAR(150)`, ajout de `doit_changer_mdp`, trigger `trg_etudiant_sync_utilisateur` créant le compte (`ENSET@CNE`) automatiquement. | Résolu (`E2E-01/02`) |
| **BUG-03** | P2 / P3 | Critique | Le rôle applicatif (`ETUDIANT` / `BUREAU` / `PRESIDENT`) restait figé malgré les nominations, mutations ou clôtures de mandats. | Fonction `fn_sync_student_role(INT)` appelée par triggers sur `bureau_membre`, `mandat` et `adhesion` ; rafraîchissement live du profil dans l'UI. | Résolu (`E2E-03`) |
| **BUG-04** | P3 | Élevée | Un même étudiant pouvait théoriquement cumuler la présidence active de deux clubs simultanément. | Garde ajoutée dans `fn_bureau_membre_check` bloquant une seconde présidence `EN_COURS`. | Résolu (`E2E-04`) |
| **BUG-05** | P3 | Moyenne | Promouvoir un membre déjà présent dans le même mandat vers un autre poste levait un conflit `409 uq_bureau_membre_etudiant`. | Mise à jour atomique dans `assign_mandate_member` libérant l'ancien poste du mandat avant réaffectation. | Résolu (`E2E-03`) |
| **BUG-06** | P1 / P5 / P6 | Critique | Le `club_id` figé dans le JWT ne reflétait pas les membres de bureau multi-clubs, et les connexions P5 n'héritaient pas du contexte RLS/audit P1. | Résolution live `resolve_officer_club_ids` dans `deps.py`, politiques RLS multi-clubs séparées par virgules (fail-closed `'-1'`), et pont RLS/audit dans `P5/db.py`. | Résolu (`E2E-05`) |
| **BUG-07** | P2 | Élevée | Un étudiant désactivé disparaissait de la liste sans possibilité de le retrouver ni de le réactiver. | Ajout de `sp_reactiver_etudiant`, endpoint `POST /students/{id}/reactivate`, filtre `Actifs / Désactivés / Tous` et bouton `Réactiver` dans l'UI. | Résolu (`E2E-06`) |
| **BUG-08** | P2 / P4 / P6 | Élevée | Plusieurs endpoints de mutation (`/students`, `/ade`, `/sponsors`, `DELETE /clubs`) ou de lecture (`/students`, `/attendance`) manquaient de cloisons strictes pour `ETUDIANT` et `PARRAIN`. | Garde-fous staff sur toutes les mutations sensibles, restriction de `/students` et `/attendance` à soi-même pour `ETUDIANT`, masquage des CNE tiers dans les membres de club, blocage des PDF administratifs pour `PARRAIN`. | Résolu (`E2E-07`) |
| **BUG-09** | P4 | Moyenne | Le rôle `BUREAU` ne pouvait pas exécuter certaines transitions légitimes (`VALIDEE -> REALISEE`, `REFUSEE -> BROUILLON`, `BROUILLON -> ANNULEE`). | Matrice de transitions de `fn_trg_activite_etat()` alignée avec les droits opérationnels de `BUREAU`. | Résolu (`test_m4_m7_sql`) |
| **BUG-10** | P5 | Moyenne | Le refus d'une activité par le RVE laissait ses réservations de salle ouvertes, et une demande de salle ne notifiait pas `ADMINISTRATION`. | Auto-annulation des réservations dans `sp_decider_activite` sur `REFUSEE` et notification automatique des utilisateurs `ADMINISTRATION` dans `sp_demander_reservation`. | Résolu (`E2E-08`) |
| **BUG-11** | P1 | Moyenne | Un administrateur pouvait accidentellement désactiver son propre compte ou retirer ses permissions au rôle `ADMIN`. | Verrous métier serveur et masquage UI dans `router_admin.py` et `AdminView.tsx`. | Résolu (`E2E-09`) |
| **BUG-12** | UI / M2 | Mineure | Le formulaire d'ajout d'étudiant s'insérait dans le flux sous le tableau, obligeant l'utilisateur à faire défiler toute la liste. | Conversion en modale dédiée centrée pour l'ajout et la modification d'étudiant. | Résolu & capturé |
| **BUG-13** | P6 / M8 | Moyenne | Sur les PDF (Affiche, Trombinoscope), un nom de club long dans le pied de page gauche chevauchait la référence officielle centrée (`Réf. : ...`). | Troncature mesurée au millimètre (`_truncate_to_width` basé sur `stringWidth`) dans `_draw_footer()` et standardisation orthographique « ENSET Mohammedia ». | Résolu & vérifié visuellement |
| **BUG-14** | Seed / UI | Mineure | Les activités issues du script de peuplement portaient des intitulés techniques (`Seed P4 #N`) visibles dans l'application et les PDF. | Enrichissement idempotent dans `99_jeu_essai_complet.sql` avec des intitulés, descriptions et objectifs réalistes de vie associative ENSET. | Résolu & vérifié |

---

## 6. Conclusion & Décision de recette

- **Intégrité et sécurité :** toutes les règles métier critiques (RG1–RG9, RLS, immutabilité d'audit, anti-chevauchement GiST, verrouillage concurrent `SERIALIZABLE`) sont garanties **au niveau SGBDR PostgreSQL** et relayées de manière cohérente par l'API FastAPI et l'interface React.
- **Performance :** 100 % des requêtes analytiques, d'audit et de réservation s'exécutent en moins de **60 ms** sur des jeux de **10 000+ lignes** (objectif `< 1 000 ms`).
- **Qualité logicielle :** 7/7 suites SQL, 39/39 tests API/E2E (`13` unifiés + `26` P5), test de concurrence, build frontend et recette navigateur complète validés sans erreur.

> **Verdict final : Recette technique et fonctionnelle VALIDÉE.**
