#!/usr/bin/env bash
# Sauvegarde planifiée PostgreSQL via pg_dump (P1)
# Exemple cron (tous les jours à 02h00) :
#   0 2 * * * /chemin/vers/scripts/backup/backup_db.sh >> /var/log/projet_bd_backup.log 2>&1
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BACKUP_DIR="${BACKUP_DIR:-$ROOT_DIR/backups}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"

DB_HOST="${POSTGRES_HOST:-localhost}"
DB_PORT="${POSTGRES_PORT:-5432}"
DB_NAME="${POSTGRES_DB:-parauniversitaire}"
DB_USER="${POSTGRES_USER:-app_admin}"

mkdir -p "$BACKUP_DIR"

TIMESTAMP="$(date -u +%Y%m%d_%H%M%S)"
OUT_FILE="$BACKUP_DIR/${DB_NAME}_${TIMESTAMP}.dump"

echo ">>> Sauvegarde de $DB_NAME vers $OUT_FILE"
pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -Fc -f "$OUT_FILE" "$DB_NAME"

# Rotation des anciennes sauvegardes
find "$BACKUP_DIR" -type f -name "${DB_NAME}_*.dump" -mtime "+$RETENTION_DAYS" -delete
echo ">>> Sauvegarde terminée."
