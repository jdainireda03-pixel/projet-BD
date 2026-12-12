#!/usr/bin/env bash
# Réinitialise la base puis ré-exécute les scripts SQL numérotés
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DB_HOST="${POSTGRES_HOST:-localhost}"
DB_PORT="${POSTGRES_PORT:-5432}"
DB_NAME="${POSTGRES_DB:-parauniversitaire}"
DB_USER="${POSTGRES_USER:-app_admin}"

echo ">>> Réinitialisation de la base $DB_NAME..."
psql -v ON_ERROR_STOP=1 -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
  -f "$ROOT_DIR/sql/P1_M1_conception_auth/reset_db.sql"

"$ROOT_DIR/scripts/db/init_db.sh"
