# Interface P5 — M5/M6 (100% dynamique sur FastAPI + PostgreSQL 15)

Aucune donnée statique, aucun mock et aucun mode démo : tous les écrans lisent et écrivent directement dans **PostgreSQL 15** via l'API FastAPI P5.

## Fonctionnalités

1. **Sélecteur d'utilisateur actif** : chargé dynamiquement depuis `GET /validation/actors` (`utilisateur JOIN role`, sans jamais exposer `mot_de_passe_hash`).
2. **Catalogue des salles** : recherche, filtres serveur (`id_batiment`, `etat`, `capacite_min`), pagination, taux d'occupation mensuel (`fn_taux_occupation_mois`), CRUD salles, gestion des bâtiments et des indisponibilités (`indisponibilite_salle`).
3. **Planning d'occupation** : grille hebdomadaire ancrée par défaut sur la semaine courante UTC (`v_planning_salle`), filtre par salle, clic sur un créneau pour pré-remplir une demande.
4. **Réservations & demandes** : activités chargées depuis `GET /reservations/activities`, suggestion temps réel via `fn_salles_libres()`, badges SQL (`Conflit RG5`, `Indispo`, `Cap. < public`), modales de refus/annulation, gestion `HTTP 409` / `SQLSTATE`.
5. **File de validation RVE** : file `v_file_validation` avec alerte conflit salle, action `Passer en examen` (`sp_passer_en_examen`), décisions atomiques (`sp_decider_activite`) et historique filtrable.
6. **Cloche de notifications** : scoped à l'utilisateur actif, rafraîchissement automatique toutes les 30 s, marquer lu / tout marquer lu (`sp_marquer_toutes_notifications_lues`).

## Lancement

```bash
# 1. PostgreSQL 15 + scripts P1..P5
docker compose up -d db
./scripts/db/init_db.sh

# 2. Backend FastAPI (port 8000)
pip install -r backend/modules/P5_M5_M6_salles_rve/requirements.txt
cd backend && uvicorn modules.P5_M5_M6_salles_rve.app:app --reload --port 8000

# 3. Frontend (port 5173)
cd frontend/modules/P5_M5_M6_salles_rve && python -m http.server 5173
```

Ouvrir `http://localhost:5173`. Si l'API tourne sur une autre URL, cliquer sur **Configurer l'API** dans la barre latérale.
