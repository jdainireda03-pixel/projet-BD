# API P2 — M2 (Clubs, membres, ADE et marraines/parrains)

API REST Python (FastAPI + psycopg 3) du module M2. Elle lit et écrit dans les
tables PostgreSQL 15 de P1 et appelle les procédures et vues de
`sql/P2_M2_clubs_membres/10_club_membres.sql`.

## Démarrage

```bash
# Dépendances Python (Python 3.11+)
pip install -r backend/modules/P2_M2_clubs/requirements.txt

# Variables d'environnement (voir .env.example) :
#   POSTGRES_HOST, POSTGRES_PORT, POSTGRES_DB
#   DB_RW_USER / DB_RW_PASSWORD      (défaut : app_rw)
#   UPLOAD_DIR                       (défaut : <racine>/uploads)
#   CORS_ORIGINS                     (défaut : http://localhost:5173)

# Lancer l'API depuis le dossier backend/
cd backend
uvicorn modules.P2_M2_clubs.app:app --reload --port 8000
```

Documentation interactive : `http://localhost:8000/docs`.

Pour monter les routeurs dans l'application principale de P1 :

```python
from modules.P2_M2_clubs.routers import ade, clubs, sponsors, students
from modules.P2_M2_clubs.errors import register_error_handlers

register_error_handlers(app)  # erreurs PostgreSQL -> HTTP
app.include_router(clubs.router, prefix="/clubs", tags=["clubs"])
app.include_router(students.router, prefix="/students", tags=["students"])
app.include_router(ade.router, prefix="/ade", tags=["ade"])
app.include_router(sponsors.router, prefix="/sponsors", tags=["sponsors"])
```

## Endpoints

| Méthode | Chemin | Rôle |
| :--- | :--- | :--- |
| GET | `/clubs?domaine=&etat=&q=&page=&limit=&sort=&order=` | Liste paginée et triée des clubs (+ `effectif`) |
| POST | `/clubs` | Créer un club |
| GET | `/clubs/{id}` | Fiche club (+ `effectif`) |
| PATCH / PUT | `/clubs/{id}` | Modifier un club (champs fournis uniquement) |
| DELETE | `/clubs/{id}` | Supprimer un club (409 s'il est référencé) |
| GET | `/clubs/{id}/members?actifs=true` | Membres actifs (`v_membres_actifs_club`) ou historique complet |
| POST | `/clubs/{id}/members` | Adhésion via `sp_ajouter_membre` (`id_etudiant`, `fonction`, `date_debut`) |
| PATCH | `/clubs/{id}/members/{adhesion_id}/leave` | Sortie via `sp_sortir_membre` (`date_fin` facultative) |
| GET | `/students?q=&actif=&filiere=&annee_etude=&page=&limit=&sort=&order=` | Liste paginée et triée des étudiants |
| POST | `/students` | Créer un étudiant |
| GET | `/students/{id}` | Fiche étudiant |
| PATCH / PUT | `/students/{id}` | Modifier un étudiant |
| DELETE | `/students/{id}` | Suppression logique via `sp_supprimer_etudiant` |
| POST | `/students/import` | Import CSV (champ `file`) via staging + `sp_importer_etudiants` |
| POST | `/students/{id}/photo` | Photo (champ `file`, max 2 Mo, JPG/PNG) |
| GET | `/ade?annee_univ=&page=&limit=&sort=&order=` | Liste paginée des bureaux ADE (+ `nb_membres`) |
| POST | `/ade` | Créer un bureau ADE |
| GET | `/ade/{id}` | Fiche ADE |
| PATCH / PUT | `/ade/{id}` | Modifier un bureau ADE |
| DELETE | `/ade/{id}` | Supprimer un bureau ADE |
| GET | `/ade/{id}/members` | Membres du bureau ADE (photo comprise) |
| GET | `/sponsors?q=&page=&limit=&sort=&order=` | Liste paginée des marraines/parrains |
| POST | `/sponsors` | Créer une marraine/un parrain |
| GET | `/sponsors/{id}` | Fiche marraine/parrain |
| PATCH / PUT | `/sponsors/{id}` | Modifier une marraine/un parrain |
| DELETE | `/sponsors/{id}` | Supprimer (409 si un parrainage existe) |
| GET | `/health` | Vérification de vie |

Les listes renvoient `{"items": [...], "total": N, "page": P, "limit": L}`.
Les noms de champs JSON sont ceux des colonnes SQL (`snake_case`).

### Import CSV

`POST /students/import` reçoit un fichier CSV UTF-8 avec l'en-tête
`cne_massar,nom,prenom,filiere,annee_etude,email,telephone,date_naissance`
(voir `scripts/seed/etudiants_exemple.csv`). Le fichier est chargé par `COPY`
dans `etudiant_import_staging`, puis `CALL sp_importer_etudiants(...)` insère
les lignes valides et écrit le rapport. Réponse :

```json
{
  "total": 6,
  "inseres": 4,
  "rejetes": 2,
  "lignes": [
    {"id_ligne": 1, "cne_massar": "M1700000001", "email": "...", "statut": "IMPORTEE", "motif": null},
    {"id_ligne": 3, "cne_massar": "M1700000001", "email": "...", "statut": "REJETEE", "motif": "Doublon : ..."}
  ]
}
```

Un verrou consultatif `pg_advisory_xact_lock` sérialise les imports
simultanés (la table de staging est partagée). Le staging est vidé avant et
après chaque import.

### Photo étudiant

`POST /students/{id}/photo` accepte un JPG ou PNG de 2 Mo maximum. Le format
est vérifié par les octets d'en-tête, pas par le nom du fichier. Le fichier
est enregistré sous `uploads/etudiants/<uuid>.<jpg|png>` (nom aléatoire),
`etudiant.photo_path` est mis à jour et l'ancienne photo est supprimée.

## Erreurs

Un gestionnaire central convertit les erreurs PostgreSQL en réponses JSON
`{"detail": "..."}` :

| SQLSTATE | HTTP | Cas |
| :--- | :--- | :--- |
| `23505` | 409 | Doublon (CNE, email, nom/sigle de club, adhésion ouverte) |
| `23503` | 409 | Suppression d'une ligne encore référencée |
| `23514` | 422 | Règle métier des procédures (club non ACTIF, étudiant inactif, déjà sorti...) |
| `23502`, `22001`, `22P02`, `22P04` | 422 | Champ obligatoire, valeur trop longue, type ou CSV invalide |
| `P0002` | 404 | Élément introuvable dans une procédure |

## Droits et RLS

L'API se connecte avec le rôle applicatif `app_rw` (DML uniquement, créé par
P1). L'authentification et le contrôle de permission (`fn_verifier_permission`)
sont fournis par P1 ; les routeurs P2 sont prêts à recevoir ce middleware.
La RLS de P1 sur `club` s'applique si la session définit `app.club_id`.

## Fichiers

- `app.py` : application FastAPI autonome.
- `config.py` : variables d'environnement.
- `db.py` : pool de connexions `psycopg_pool`.
- `errors.py` : conversion SQLSTATE -> HTTP.
- `schemas.py` : modèles Pydantic.
- `routers/clubs.py`, `routers/students.py`, `routers/ade.py`, `routers/sponsors.py`.
- `requirements.txt` : dépendances Python.
