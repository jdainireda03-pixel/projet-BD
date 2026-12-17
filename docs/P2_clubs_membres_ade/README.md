# P2 — Clubs, membres, ADE et marraines/parrains

- **Modules** : M2
- **Branche Git** : `feature/P2-clubs-membres` (relecture par **P3**)
- **Relecture assignée** : relit **P3**

## Livrables attendus

- **SQL (`sql/P2_M2_clubs_membres/`)** :
  - `10_club_membres.sql` : index, vues, procédures, déclencheur anti-suppression physique, import CSV
  - `11_jeu_essai_clubs.sql` : 10 clubs, 120 étudiants, 5 marraines/parrains, adhésions, ADE
- **API (`backend/modules/P2_M2_clubs/`)** :
  - CRUD `/clubs`, `/students`, `/ade`, `/sponsors`
  - `POST /clubs/{id}/members`, `PATCH /clubs/{id}/members/{id}/leave`
  - `GET /clubs?domaine=&etat=&q=` (pagination/tri), `GET /clubs/{id}/members?actifs=true`
  - `POST /students/import` (CSV), `POST /students/{id}/photo` (<= 2 Mo, jpg/png, renommage sécurisé)
- **Interface (`frontend/modules/P2_M2_clubs/`)** :
  - Liste des clubs en cartes, fiche club (Présentation, Membres, Bureau, Activités), formulaire d'adhésion, autocomplétion étudiant
  - Pages ADE, marraines/parrains, trombinoscope à l'écran
- **Documentation (`docs/P2_clubs_membres_ade/`)** :
  - Manuel utilisateur de M2 (avec P6)
- **Tests (`tests/P2_M2_clubs/`)** :
  - Doublon d'adhésion même club/même date refusé ; ajout dans un club `SUSPENDU` refusé
  - Import CSV avec doublon : ligne rejetée et listée dans le rapport
  - Contrainte parrainage : vise exactement un club ou l'ADE (`num_nonnulls(id_club, id_ade) = 1`)

---

## 1. Modèle de données (fourni par P1, `01_schema.sql`)

Les tables `etudiant`, `club`, `adhesion`, `ade`, `ade_membre`, `parrain` et `parrainage`
sont créées par `sql/P1_M1_conception_auth/01_schema.sql`, avec les contraintes
`UNIQUE`, `CHECK` et les clés étrangères `fk_*`. P2 ne modifie pas ce schéma.

## 2. Objets livrés par P2 (`sql/P2_M2_clubs_membres/10_club_membres.sql`)

### Index

| Index | Table / colonnes | Rôle |
| :--- | :--- | :--- |
| `idx_adhesion_club` | `adhesion (id_club, date_fin)` | Historique et membres actifs par club |
| `idx_etudiant_nom` | `etudiant (lower(nom), lower(prenom))` | Autocomplétion insensible à la casse |
| `idx_adhesion_club_etudiant_actifs` | `adhesion (id_club, id_etudiant) WHERE date_fin IS NULL` | Index partiel des membres actifs |
| `idx_club_domaine_etat` | `club (domaine, etat)` | Filtre `GET /clubs?domaine=&etat=` |
| `idx_adhesion_etudiant`, `idx_ade_membre_etudiant`, `idx_parrainage_club`, `idx_parrainage_ade` | — | Jointures et filtres |

### Vues

- **`v_membres_actifs_club`** : `id_club`, `club_nom`, `club_sigle`, `id_etudiant`,
  `cne_massar`, `nom`, `prenom`, `filiere`, `annee_etude`, `email`, `photo_path`,
  `id_adhesion`, `fonction`, `date_debut`. Adhésions ouvertes (`date_fin IS NULL`)
  d'étudiants actifs. Utilisée par le trombinoscope (P6) et `GET /clubs/{id}/members?actifs=true`.
- **`v_effectif_club`** : `id_club`, `nom`, `sigle`, `domaine`, `etat`, `effectif`
  (nombre de membres actifs et actifs de l'établissement).
- Les deux vues sont créées avec `security_invoker = true` : la RLS de P1 sur `club`
  reste ainsi appliquée quand `app_rw` ou `app_ro` interroge la vue.

### Procédures

- **`sp_ajouter_membre(p_id_club, p_id_etudiant, p_fonction, p_date_debut, OUT p_id_adhesion)`**
  - refuse un club inexistant ou non `ACTIF` (`SUSPENDU`, `DISSOUS`),
  - refuse un étudiant inexistant ou supprimé logiquement (`actif = false`),
  - refuse une adhésion ouverte identique,
  - refuse un doublon `(id_etudiant, id_club, date_debut)`.
  - `p_fonction` NULL ou vide est remplacé par `'Membre'` (tronquée à 60 caractères) ;
    `p_date_debut` NULL est remplacé par la date du jour. En PL/pgSQL :
    `CALL sp_ajouter_membre(1, 12, 'Membre', DATE '2025-10-01', v_id_adhesion);`
- **`sp_sortir_membre(p_id_adhesion, p_date_fin DEFAULT CURRENT_DATE)`** : renseigne
  `date_fin` (`NULL` explicite = date du jour). Refuse une adhésion déjà clôturée ou une
  `date_fin` antérieure au début.
- **`sp_supprimer_etudiant(p_id_etudiant)`** : suppression logique (`actif = false`),
  annule les adhésions futures et clôture les adhésions en cours.
- **`sp_importer_etudiants(OUT p_total, OUT p_inseres, OUT p_rejetes)`** : import CSV (voir §3).

### Déclencheur

- **`trg_etudiant_no_delete`** (`BEFORE DELETE` sur `etudiant`) : interdit la suppression
  physique d'un étudiant qui possède un historique (`adhesion`, `ade_membre`,
  `bureau_membre`, `presence`, `utilisateur`).

## 3. Import CSV des étudiants

1. Charger le fichier dans la table de staging (colonnes texte pour ne pas échouer
   sur une ligne invalide) :

   ```sql
   \copy etudiant_import_staging (cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance) FROM 'scripts/seed/etudiants_exemple.csv' WITH (FORMAT csv, HEADER true)
   ```

2. Exécuter (les `NULL` correspondent aux paramètres `OUT` ; la procédure
   renvoie le total, le nombre d'insérés et le nombre de rejetés) :

   ```sql
   CALL sp_importer_etudiants(NULL, NULL, NULL);
   ```

3. Consulter le rapport :

   ```sql
   SELECT id_ligne, cne_massar, email, statut, motif
   FROM etudiant_import_rapport
   WHERE statut = 'REJETEE'
   ORDER BY id_rapport;
   ```

Contrôles appliqués par ligne : champs obligatoires (`cne_massar`, `nom`, `prenom`,
`filiere`, `email`), format de l'email, `annee_etude` dans (1 à 5), date de
naissance facultative au format `AAAA-MM-JJ`, valeurs trop longues, doublons
`cne_massar`/`email` contre la base et contre les lignes précédentes du fichier.
Une ligne invalide n'interrompt pas l'import. Chaque ligne produit une ligne
dans `etudiant_import_rapport` (`IMPORTEE` ou `REJETEE` + `motif`). Le staging est
vidé à la fin de l'appel.

Script d'exemple complet : `scripts/seed/import_etudiants.sql`.

## 4. Jeu d'essai (`11_jeu_essai_clubs.sql`)

- 10 clubs : 8 `ACTIF` (`CSR`, `CCA`, `CS`, `CDD`, `CE`, `CIC`, `CHC`, `CDE`),
  1 `SUSPENDU` (`CMPE`), 1 `DISSOUS` (`CMT`).
- 120 étudiants (`M1600000001` à `M1600000120`), filières et années variées.
- Adhésions : 1 adhésion principale par étudiant (clôturée pour 1 étudiant sur 7 :
  ancien membre), adhésion secondaire ouverte pour 1 étudiant sur 5, historique
  clôturé dans le club suspendu pour 1 étudiant sur 11 (`gs % 11 = 0`).
- 2 bureaux ADE (`2024-2025`, `2025-2026`) avec 12 membres chacun.
- 5 marraines/parrains et 5 parrainages (club ou ADE, contrainte respectée).

Le script est rejouable (`ON CONFLICT DO NOTHING` / `WHERE NOT EXISTS`).

## 5. Exécution et tests

```bash
# Ordre d'exécution (depuis la racine du dépôt) :
psql -v ON_ERROR_STOP=1 -f sql/P1_M1_conception_auth/01_schema.sql
psql -v ON_ERROR_STOP=1 -f sql/P1_M1_conception_auth/02_roles_grants.sql
psql -v ON_ERROR_STOP=1 -f sql/P2_M2_clubs_membres/10_club_membres.sql
psql -v ON_ERROR_STOP=1 -f sql/P2_M2_clubs_membres/11_jeu_essai_clubs.sql

# Tests d'acceptation (transaction annulée en fin de script) :
psql -v ON_ERROR_STOP=1 -f tests/P2_M2_clubs/test_m2_sql.sql
```

Les tests couvrent : ajout à un club `ACTIF`, refus du doublon d'adhésion
(ouverte et même date), refus d'ajout dans un club `SUSPENDU`, vues des membres
actifs et effectif, sortie/réadhésion, contrainte de parrainage (un club ou l'ADE),
suppression physique interdite avec historique et suppression logique, import CSV
avec lignes rejetées listées dans le rapport.

## 6. API (`backend/modules/P2_M2_clubs/`)

API FastAPI + psycopg 3 (détail dans `backend/modules/P2_M2_clubs/README.md`) :

- CRUD `/clubs`, `/students`, `/ade`, `/sponsors` ; listes paginées et triées
  (`page`, `limit`, `sort`, `order`), filtres (`q`, `etat`, `domaine`, `actif`...).
- `GET /clubs/{id}/members?actifs=true` : membres actifs (`v_membres_actifs_club`)
  ou historique complet si `actifs=false`.
- `POST /clubs/{id}/members` : appelle `sp_ajouter_membre` (club ACTIF, étudiant
  actif, doublons refusés). `PATCH /clubs/{id}/members/{id}/leave` : appelle
  `sp_sortir_membre`.
- `DELETE /students/{id}` : suppression logique via `sp_supprimer_etudiant`.
- `POST /students/import` : import CSV via `etudiant_import_staging` + `COPY` +
  `sp_importer_etudiants`, réponse avec total/insérés/rejetés et lignes du rapport.
- `POST /students/{id}/photo` : JPG/PNG, 2 Mo max, renommage sécurisé
  (`uploads/etudiants/<uuid>.<ext>`).
- Erreurs PostgreSQL converties en HTTP (409 conflit, 422 règle métier, 404 introuvable).

## 7. Reste à faire (P2)

- Interface (`frontend/modules/P2_M2_clubs/`) : cartes clubs, fiche club, adhésions,
  ADE, parrains, trombinoscope.
- Tests API (pytest) des endpoints et du cas « président limité à son club ».
- Manuel utilisateur M2 (avec P6).
