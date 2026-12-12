# P2 — Clubs, membres, ADE et marraines/parrains

- **Modules** : M2
- **Branche Git** : `feature/P2-clubs-membres` (relecture par **P3**)
- **Relecture assignée** : relit **P3**

## Livrables attendus

- **SQL (`sql/P2_M2_clubs_membres/`)** :
  - `10_club_membres.sql` : tables (`etudiant`, `club`, `adhesion`, `ade`, `ade_membre`, `parrain`, `parrainage`), index (`idx_adhesion_club`, `idx_etudiant_nom`, index partiel actifs), vues (`v_membres_actifs_club`, `v_effectif_club`), procédures (`sp_ajouter_membre`, `sp_sortir_membre`), déclencheur interdisant la suppression physique d'un étudiant avec historique, import CSV via table temporaire + `COPY`
  - `11_jeu_essai_clubs.sql` : 10 clubs, 120 étudiants, 5 marraines/parrains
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
