# Tests d'acceptation et de charge

Chaque dossier correspond aux tests SQL, API et intégration d'une tâche (`P1` à `P6`) :
- `P1_M1_auth/` : droits, RLS, verrouillage compte, non-retour du hash, injection SQL
- `P2_M2_clubs/` : doublons adhésion, club suspendu, import CSV, contrainte parrainage
- `P3_M3_M10_bureaux_audit/` : mandat actif unique, non-adhérent au bureau, audit, archivage, charge
- `P4_M4_M7_activites/` : matrice de transitions, soumission, bilan, calendrier
- `P5_M5_M6_salles_rve/` : concurrence réservations simultanées, capacité, validation RVE atomique
- `P6_M8_M9_docs_dashboard/` : totaux dashboard, PDFs, performance (< 1 s sur 10 000 activités), recette globale
