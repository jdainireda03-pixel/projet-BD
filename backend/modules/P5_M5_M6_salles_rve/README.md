# API P5 — M5/M6 (Salles, réservations, validation RVE et notifications)

API REST Python (**FastAPI + psycopg 3 + Pydantic v2**) alignée sur l'architecture de P2.
Elle s'appuie directement sur les tables P1 (`01_schema.sql`) et les objets SQL de
`sql/P5_M5_M6_salles_validation/` (`40_`, `41_`, `42_`).

## Démarrage

```bash
pip install -r backend/modules/P5_M5_M6_salles_rve/requirements.txt

cd backend
uvicorn modules.P5_M5_M6_salles_rve.app:app --reload --port 8000
```

Documentation Swagger interactive : `http://localhost:8000/docs`.

## Montage dans l'application principale (P1)

```python
from modules.P5_M5_M6_salles_rve.errors import register_error_handlers
from modules.P5_M5_M6_salles_rve.routers import (
    notifications,
    reservations,
    rooms,
    validation,
)

register_error_handlers(app)
app.include_router(rooms.router, prefix="/rooms", tags=["rooms"])
app.include_router(reservations.router, prefix="/reservations", tags=["reservations"])
app.include_router(validation.router, prefix="/validation", tags=["validation"])
app.include_router(notifications.router, prefix="/notifications", tags=["notifications"])
```

## Endpoints

| Méthode | Chemin | Description |
| :--- | :--- | :--- |
| `GET` | `/health` | Vérification réelle PostgreSQL (`SELECT 1`, HTTP 503 si hors ligne) |
| `GET` | `/rooms/summary?mois=YYYY-MM` | KPI agrégés temps réel depuis PostgreSQL |
| `GET` | `/rooms` | Liste paginée filtrable + taux mensuel `fn_taux_occupation_mois` |
| `GET` / `POST` / `DELETE` | `/rooms/buildings`, `/rooms/buildings/{id}` | Gestion complète des bâtiments |
| `GET` | `/rooms/available?from=&to=&capacity=` | Salles libres (`fn_salles_libres`) |
| `GET` | `/rooms/planning?from=&to=&id_salle=` | Planning d'occupation (`v_planning_salle`) |
| `GET` | `/rooms/occupancy?mois=&id_salle=` | Taux d'occupation mensuel (toutes les salles via `fn_taux_occupation_mois`) |
| `GET` / `POST` / `PATCH` / `PUT` / `DELETE` | `/rooms`, `/rooms/{id}` | CRUD complet des salles |
| `GET` / `POST` | `/rooms/{id}/unavailabilities` | Indisponibilités planifiées (travaux, examens) |
| `DELETE` | `/rooms/unavailabilities/{id}` | Supprimer une indisponibilité |
| `GET` | `/reservations/activities` | Activités éligibles issues de PostgreSQL |
| `GET` / `POST` | `/reservations` | Liste paginée avec `en_conflit`/`has_indisponibilite`/`capacite_insuffisante` SQL + `sp_demander_reservation` |
| `GET` | `/reservations/{id}` | Détail d'une réservation |
| `PATCH` | `/reservations/{id}/accept` | Acceptation en isolation **`SERIALIZABLE`** (409 si conflit) |
| `PATCH` | `/reservations/{id}/reject` | Refus (`sp_traiter_reservation`) |
| `PATCH` | `/reservations/{id}/cancel` | Annulation (`sp_annuler_reservation`) |
| `GET` | `/validation/actors` | Utilisateurs actifs et rôles (jamais de `mot_de_passe_hash`) |
| `GET` | `/validation/queue` | File RVE (`v_file_validation`, avec `reservation_en_conflit`) |
| `GET` | `/validation/history` | Historique des décisions RVE (filtrable par `id_activite`) |
| `POST` | `/validation/{activityId}/examine` | Passage `SOUMISE → EN_EXAMEN` (`sp_passer_en_examen`) |
| `POST` | `/validation/{activityId}/decision` | Décision atomique (`sp_decider_activite` + SMTP optionnel) |
| `GET` | `/notifications` | Notifications + `unread_count` (`fn_nb_notifications_non_lues`) |
| `PATCH` | `/notifications/{id}/read` | Marquer comme lue (`sp_marquer_notification_lue`) |
| `PATCH` | `/notifications/read-all` | Tout marquer comme lu (`sp_marquer_toutes_notifications_lues`) |

## Codes d'erreur HTTP (SQLSTATE → HTTP)

| SQLSTATE | HTTP | Signification |
| :--- | :--- | :--- |
| `23P01` | `409` | Conflit horaire / contrainte GiST `ex_no_overlap` / indisponibilité |
| `40001` / `40P01` | `409` | Conflit de concurrence `SERIALIZABLE` / deadlock |
| `23505` / `23503` | `409` | Doublon ou clé étrangère encore référencée |
| `42501` | `403` | Droits insuffisants (rôle non autorisé pour la décision RVE) |
| `23514` / `22023` | `422` | Violation règle métier (RG2 commentaire manquant, RG4 capacité, état invalide) |
| `P0002` | `404` | Ressource introuvable |

## Variables SMTP (optionnel)

```env
SMTP_ENABLED=false
SMTP_HOST=smtp.example.com
SMTP_PORT=587
SMTP_USER=
SMTP_PASSWORD=
SMTP_FROM=rve@enset.ma
SMTP_USE_TLS=true
```
