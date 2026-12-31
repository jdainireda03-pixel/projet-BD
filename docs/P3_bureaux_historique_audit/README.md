# P3 — Bureaux, mandats, historique et audit (M3 & M10)

## État de réalisation

Le module P3 est complet côté base de données et API FastAPI :

- **SQL (`sql/P3_M3_M10_bureaux_audit/`) :**
  - `20_bureaux.sql` : contrainte d'exclusion GiST `ex_mandat_club_dates`, postes de bureau, déclencheurs d'appartenance au club et synchronisation `'Président'`, procédures `sp_ouvrir_mandat` / `sp_clore_mandat`, vues `v_historique_bureaux` et `v_bureau_courant` (`security_invoker = true`), et `GRANT`s pour `app_rw`/`app_ro`/`app_admin`.
  - `21_audit.sql` : index `(table_nom, date_op DESC)` et `(id_utilisateur, date_op DESC)` sur `audit.journal_audit`, fonction déclencheur `trg_audit()` (`SECURITY DEFINER`, filtrant `mot_de_passe_hash` sur `utilisateur`, capturant `app.user_id` et `app.client_ip`) attachée aux 7 tables (`club`, `adhesion`, `mandat`, `activite`, `reservation`, `validation`, `utilisateur`).
  - `22_archivage.sql` : procédure idempotente `sp_archiver_activites(annee)` (positionnant `app.role = 'RVE'` pour compatibilité avec `trg_activite_etat` de P4), vue `v_historique_activites`, et `GRANT`s.
  - `23_jeu_essai_bureaux.sql` : mandats sur 3 années universitaires pour les clubs actifs (avec repli autonome si base vide).
- **API FastAPI (`backend/modules/P3_M3_M10_bureaux_audit/routers.py`) :**
  - `GET/POST /clubs/{id}/mandates`, `GET/PATCH/DELETE /mandates/{id}`, `POST /mandates/{id}/close`, `POST /mandates/{id}/members`, `DELETE /mandates/{id}/members/{poste}`
  - `GET /history/bureaux?club=`, `GET /history/activities?club=&annee=&type=`
  - `GET /audit?table=&user=&du=&au=` (`AUDIT_LIRE`)
  - `POST /archive/run?annee=` (`ARCHIVE_EXECUTER`)

## Vérification

- Tests SQL : `tests/P3_M3_M10_bureaux_audit/test_bureaux.sql` et `tests/P3_M3_M10_bureaux_audit/test_m3_m10_audit_sql.sql`
- Test de charge audit (10 000 lignes) : `tests/P3_M3_M10_bureaux_audit/benchmark_audit_load.sql`
- Tests API (`pytest`) : `tests/P3_M3_M10_bureaux_audit/test_m3_m10_api.py`
