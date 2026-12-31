#!/usr/bin/env bash
# Démarre toute la stack (PostgreSQL 15 + Adminer + API unifiée FastAPI P1–P6 + Frontend React),
# initialise la base de données et exécute optionnellement tous les tests.
#
# Usage :
#   ./scripts/run_app.sh                # Lance DB + Adminer + init SQL + API unifiée
#   ./scripts/run_app.sh --test         # Lance tout puis exécute les tests (SQL, API, concurrence)
#   ./scripts/run_app.sh --reset        # Réinitialise la base avant de relancer les scripts SQL
#   ./scripts/run_app.sh --reset --test # Base propre + démarrage + suite complète de tests
#   ./scripts/run_app.sh --skip-db-init # Démarre sans ré-exécuter les scripts SQL
#   ./scripts/run_app.sh --stop         # Arrête tous les conteneurs Docker Compose
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

DO_RESET=false
SKIP_DB_INIT=false
RUN_TESTS=false
DO_STOP=false

usage() {
  cat <<'EOF'
Usage: ./scripts/run_app.sh [OPTIONS]

Options:
  --reset         Réinitialise complètement la base (reset_db.sql) avant init SQL
  --skip-db-init  Ne ré-exécute pas les scripts SQL d'initialisation
  --test          Exécute tous les tests après le démarrage (SQL, API P1–P6, concurrence)
  --stop          Arrête les conteneurs Docker Compose (docker compose down)
  -h, --help      Affiche cette aide
EOF
}

for arg in "$@"; do
  case "$arg" in
    --reset)        DO_RESET=true ;;
    --skip-db-init) SKIP_DB_INIT=true ;;
    --test)         RUN_TESTS=true ;;
    --stop)         DO_STOP=true ;;
    -h|--help)      usage; exit 0 ;;
    *)
      echo "Option inconnue : $arg" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if ! command -v docker >/dev/null 2>&1; then
  echo "Erreur : Docker n'est pas installé ou introuvable dans le PATH." >&2
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "Erreur : le plugin 'docker compose' n'est pas disponible." >&2
  exit 1
fi

if $DO_STOP; then
  echo ">>> Arrêt des services Docker Compose..."
  docker compose down
  exit 0
fi

# 1. Fichier .env
if [[ ! -f "$ROOT_DIR/.env" ]]; then
  echo ">>> .env absent : copie depuis .env.example"
  cp "$ROOT_DIR/.env.example" "$ROOT_DIR/.env"
fi

set -a
# shellcheck disable=SC1091
source "$ROOT_DIR/.env"
set +a

DB_NAME="${POSTGRES_DB:-parauniversitaire}"
DB_USER="${POSTGRES_USER:-app_admin}"
API_PORT="${API_PORT:-8000}"
FRONTEND_PORT="${FRONTEND_PORT:-5173}"
ADMINER_PORT="${ADMINER_PORT:-8080}"

SQL_SCRIPTS=(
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

SQL_TESTS=(
  "tests/P1_M1_auth/test_m1_sql.sql"
  "tests/P2_M2_clubs/test_m2_sql.sql"
  "tests/P3_M3_M10_bureaux_audit/test_bureaux.sql"
  "tests/P3_M3_M10_bureaux_audit/test_m3_m10_audit_sql.sql"
  "tests/P4_M4_M7_activites/test_m4_m7_sql.sql"
  "tests/P5_M5_M6_salles_rve/test_m5_m6_sql.sql"
  "tests/P6_M8_M9_docs_dashboard/test_m8_m9_sql.sql"
)

run_sql_file() {
  local file_path="$1"
  docker compose exec -T db psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" < "$file_path"
}

# 2. Démarrage PostgreSQL 15 + Adminer
echo ">>> Démarrage de PostgreSQL 15 et Adminer..."
docker compose up -d db adminer

echo ">>> Attente de la disponibilité de PostgreSQL..."
DB_READY=false
for _ in $(seq 1 30); do
  if docker compose exec -T db pg_isready -U "$DB_USER" -d "$DB_NAME" >/dev/null 2>&1; then
    DB_READY=true
    break
  fi
  sleep 1
done

if ! $DB_READY; then
  echo "Erreur : PostgreSQL n'est pas prêt après 30 secondes." >&2
  docker compose logs --tail=50 db >&2
  exit 1
fi

# 3. Initialisation / réinitialisation SQL (via le conteneur db, sans dépendre de psql local)
if $DO_RESET; then
  echo ">>> Réinitialisation de la base $DB_NAME..."
  run_sql_file "$ROOT_DIR/sql/P1_M1_conception_auth/reset_db.sql"
fi

if ! $SKIP_DB_INIT; then
  echo ">>> Exécution des scripts SQL (P1 -> P6)..."
  for script in "${SQL_SCRIPTS[@]}"; do
    echo "    - $script"
    run_sql_file "$ROOT_DIR/sql/$script"
  done
  echo ">>> Initialisation SQL terminée."
fi

# 4. Build et démarrage de l'API unifiée FastAPI + Frontend React (Nginx)
echo ">>> Construction et démarrage de l'API FastAPI et du Frontend React..."
docker compose up -d --build api frontend

wait_http() {
  local url="$1"
  local label="$2"
  echo ">>> Attente de $label ($url) ..."
  for _ in $(seq 1 30); do
    if command -v curl >/dev/null 2>&1; then
      if curl -fsS "$url" >/dev/null 2>&1; then
        return 0
      fi
    elif python3 -c "import urllib.request; urllib.request.urlopen('$url', timeout=2)" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "Erreur : $label ne répond pas sur $url après 30 secondes." >&2
  return 1
}

if ! wait_http "http://localhost:${API_PORT}/health" "l'API"; then
  docker compose logs --tail=50 api >&2
  exit 1
fi

if ! wait_http "http://localhost:${FRONTEND_PORT}" "le Frontend"; then
  docker compose logs --tail=50 frontend >&2
  exit 1
fi

cat <<EOF

====================================================================
 Application complète prête !
====================================================================
 Frontend React        : http://localhost:${FRONTEND_PORT}
 API unifiée (Swagger) : http://localhost:${API_PORT}/docs
 Santé de l'API        : http://localhost:${API_PORT}/health
 Adminer (PostgreSQL)  : http://localhost:${ADMINER_PORT}

 Comptes de démonstration (99_jeu_essai_complet.sql) :
   admin          / Admin@2026!   (ADMIN)
   rve_demo       / Demo@2026!    (RVE)
   admin_salles   / Demo@2026!    (ADMINISTRATION)
   president_csr  / Demo@2026!    (PRESIDENT)
   bureau_csr     / Demo@2026!    (BUREAU)
   etudiant_demo  / Demo@2026!    (ETUDIANT)
   parrain_demo   / Demo@2026!    (PARRAIN)
====================================================================
EOF

# 5. Exécution optionnelle de la suite complète de tests
if $RUN_TESTS; then
  echo ""
  echo ">>> [1/4] Tests d'acceptation SQL (P1 -> P6)..."
  for sql_test in "${SQL_TESTS[@]}"; do
    echo "    - $sql_test"
    run_sql_file "$ROOT_DIR/$sql_test"
  done

  echo ""
  echo ">>> [2/4] Tests API unifiée P1–P6 & E2E métier (pytest)..."
  # test_integration_api.py est exécuté séparément ci-dessous car main.py désactive
  # ALLOW_LEGACY_X_USER_ID globalement pour l'API unifiée JWT.
  docker compose run --rm --no-deps \
    -v "$ROOT_DIR/tests:/tests:ro" \
    api pytest -v --ignore=/tests/P5_M5_M6_salles_rve/test_integration_api.py

  echo ""
  echo ">>> [3/4] Tests d'intégration P5 (processus isolé)..."
  docker compose run --rm --no-deps \
    -e PYTHONPATH=/app \
    -v "$ROOT_DIR/tests:/tests:ro" \
    api python -m unittest discover -s /tests/P5_M5_M6_salles_rve -p test_integration_api.py -v

  echo ""
  echo ">>> [4/4] Test de concurrence P5 (SERIALIZABLE)..."
  docker compose run --rm --no-deps \
    -v "$ROOT_DIR/tests:/tests:ro" \
    api python /tests/P5_M5_M6_salles_rve/test_concurrence.py

  echo ""
  echo ">>> Tous les tests sont passés avec succès."
  echo ">>> Astuce : relancer './scripts/run_app.sh --reset' pour retrouver un jeu de données propre."
fi
