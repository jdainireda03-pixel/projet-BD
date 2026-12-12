# Scripts SQL (PostgreSQL 15)

Tous les scripts doivent être **numérotés**, **rejouables** (idempotents dans la mesure du possible) et respecter les conventions :
- `snake_case`
- Clés primaires : `id_<table>`
- Clés étrangères : `fk_<table>_<ref>`
- Index : `idx_<table>_<colonne>`
- Montants : `NUMERIC(10,2)` ; Dates : `TIMESTAMP` (UTC)

## Ordre d'exécution

1. `P1_M1_conception_auth/01_schema.sql`
2. `P1_M1_conception_auth/02_roles_grants.sql`
3. `P2_M2_clubs_membres/10_club_membres.sql`
4. `P2_M2_clubs_membres/11_jeu_essai_clubs.sql`
5. `P3_M3_M10_bureaux_audit/20_bureaux.sql`
6. `P3_M3_M10_bureaux_audit/21_audit.sql`
7. `P3_M3_M10_bureaux_audit/22_archivage.sql`
8. `P3_M3_M10_bureaux_audit/23_jeu_essai_bureaux.sql`
9. `P4_M4_M7_activites_bilans/30_activites.sql`
10. `P4_M4_M7_activites_bilans/31_bilan.sql`
11. `P4_M4_M7_activites_bilans/32_calendrier_vues.sql`
12. `P4_M4_M7_activites_bilans/33_jeu_essai_activites.sql`
13. `P5_M5_M6_salles_validation/40_salles_reservations.sql`
14. `P5_M5_M6_salles_validation/41_validation.sql`
15. `P5_M5_M6_salles_validation/42_notifications.sql`
16. `P5_M5_M6_salles_validation/43_jeu_essai_reservations.sql`
17. `P6_M8_M9_stats_global/50_stats_vues.sql`
18. `P6_M8_M9_stats_global/99_jeu_essai_complet.sql`

Utiliser `../scripts/db/init_db.sh` pour tout exécuter dans l'ordre, ou `P1_M1_conception_auth/reset_db.sql` pour réinitialiser la base.
