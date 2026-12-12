# P6 — Documents, tableau de bord, qualité et tests

- **Modules** : M8, M9
- **Branche Git** : `feature/P6-documents-dashboard` (relecture par **P3** et **P4**)

## Livrables attendus

- **SQL (`sql/P6_M8_M9_stats_global/`)** :
  - `50_stats_vues.sql` : tables `modele_document`, `document_genere`, séquence `seq_ref_document`, vues matérialisées `mv_stats_club_annee`, `mv_stats_mensuelles`, vues (`v_kpi_global`, `v_stats_club`, `v_evolution_mensuelle`, `v_budget_comparatif`), fonctions (`fn_donnees_trombinoscope`, `fn_donnees_affiche`), procédure `sp_enregistrer_document`, index
  - `99_jeu_essai_complet.sql` : jeu d'essai global cohérent assemblant P2 à P5
- **API (`backend/modules/P6_M8_M9_docs_dashboard/`)** :
  - `GET /documents/trombinoscope/club/{id}`, `/trombinoscope/ade`, `/poster/{activityId}`, `/authorization/{activityId}`, `/attendance/{activityId}`, `/certificate/{activityId}/{studentId}` (PDF en flux)
  - `GET /dashboard/kpi`, `/by-club`, `/monthly`, `/budget`, `/rooms`, `/export.csv`
- **Interface (`frontend/modules/P6_M8_M9_docs_dashboard/`)** :
  - Tableau de bord (cartes KPI, histogramme mensuel, secteur par type, tableau clubs, filtre année, export CSV)
  - Centre de documents (liste, boutons Générer/Télécharger/Imprimer)
- **Qualité, Docs & Tests (`docs/P6_documents_dashboard_qualite/`, `tests/P6_M8_M9_docs_dashboard/`)** :
  - Maquettes (tableau de bord, modèles PDF), plan et rapport de tests de recette, manuel utilisateur avec captures
  - Cohérence totaux dashboard vs requête de contrôle ; conformité PDF (pagination trombinoscope 12 photos/page) ; performance < 1 s sur 10 000 activités simulées
