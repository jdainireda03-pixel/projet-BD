# P6 — Documents PDF, Tableau de Bord Analytique & Qualité (M8 & M9)

## État de réalisation (Backend, SQL, Jeu d'essai global & QA)

- **SQL (`sql/P6_M8_M9_stats_global/`) :**
  - `50_stats_vues.sql` : modèles de documents (`modele_document`), index sur `document_genere`, vues matérialisées `mv_stats_club_annee` et `mv_stats_mensuelles` (avec index `UNIQUE` permettant `REFRESH MATERIALIZED VIEW CONCURRENTLY`), vues analytiques `v_kpi_global`, `v_stats_club` (`RANK() OVER`), `v_evolution_mensuelle`, `v_budget_comparatif` (`GROUP BY ROLLUP`), fonctions `fn_donnees_trombinoscope` et `fn_donnees_affiche`, procédure `sp_enregistrer_document` (référence `seq_ref_document`), et `GRANT`s.
  - `99_jeu_essai_complet.sql` : assemblage cohérent des 7 rôles applicatifs liés aux entités P2 et rafraîchissement des vues matérialisées.
- **API FastAPI (`backend/modules/P6_M8_M9_docs_dashboard/`) :**
  - **M8 PDF (ReportLab + Pillow) :** `GET /documents`, `/documents/trombinoscope/club/{id}` (12 photos/page), `/documents/trombinoscope/ade`, `/documents/poster/{activityId}`, `/documents/authorization/{activityId}`, `/documents/attendance/{activityId}`, `/documents/certificate/{activityId}/{studentId}`.
  - **M9 Dashboard (`DASHBOARD_LIRE`) :** `GET /dashboard/kpi`, `/dashboard/by-club`, `/dashboard/monthly`, `/dashboard/budget`, `/dashboard/rooms`, `/dashboard/export.csv`, `POST /dashboard/refresh`.
- **Frontend :** laissé au collègue dans `frontend/modules/P6_M8_M9_docs_dashboard/` (tous les endpoints API sont documentés sur `/docs`).

## Plan de recette et vérifications

- Tests SQL : `tests/P6_M8_M9_docs_dashboard/test_m8_m9_sql.sql`
- Benchmark 10 000 activités : `tests/P6_M8_M9_docs_dashboard/benchmark_10k_dashboard.sql`
- Tests API PDF & Dashboard : `tests/P6_M8_M9_docs_dashboard/test_m8_m9_api.py`
