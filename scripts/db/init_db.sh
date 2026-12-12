#!/usr/bin/env bash
# Exécution séquentielle de tous les scripts SQL (PostgreSQL 15)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SQL_DIR="$ROOT_DIR/sql"

DB_HOST="${POSTGRES_HOST:-localhost}"
DB_PORT="${POSTGRES_PORT:-5432}"
DB_NAME="${POSTGRES_DB:-parauniversitaire}"
DB_USER="${POSTGRES_USER:-app_admin}"

SCRIPTS=(
  "P1_M1_conception_auth/01_schema.sql"
  "P1_M1_conception_auth/02_roles_grants.sql"
  "P2_M2_clubs_membres/10_club_membres.sql"
  "P2_M2_clubs_membres/11_jeu_essai_clubs.sql"
  "P3_M3_M10_bureaux_audit/20_bureaux.sql"
  "P3_M3_M10_bureaux_audit/21_audit.sql"
  "P3_M3_M10_bureaux_audit/22_archivage.sql"
  "P3_M3_M10_bureaux_audit/23_jeu_essai_bureaux.sql"
  "P4_M4_M7_activites_bilans/30_activites.sql"
  "P4_M4_M7_activites_bilans/31_bilan.sql"
  "P4_M4_M7_activites_bilans/32_calendrier_vues.sql"
  "P4_M4_M7_activites_bilans/33_jeu_essai_activites.sql"
  "P5_M5_M6_salles_validation/40_salles_reservations.sql"
  "P5_M5_M6_salles_validation/41_validation.sql"
  "P5_M5_M6_salles_validation/42_notifications.sql"
  "P5_M5_M6_salles_validation/43_jeu_essai_reservations.sql"
  "P6_M8_M9_stats_global/50_stats_vues.sql"
  "P6_M8_M9_stats_global/99_jeu_essai_complet.sql"
)

for script in "${SCRIPTS[@]}"; do
  echo ">>> Exécution de $script"
  psql -v ON_ERROR_STOP=1 -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -f "$SQL_DIR/$script"
done

echo ">>> Initialisation SQL terminée avec succès."
