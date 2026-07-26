#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 "${repo_root}/scripts/check_ac01_contract.py"
python3 "${repo_root}/scripts/check_ac02_mcp_contract.py"
python3 "${repo_root}/scripts/check_ac04_temporal_evolution_contract.py"
python3 "${repo_root}/scripts/check_ac05_retrieval_fixture_manifest_contract.py"
python3 "${repo_root}/scripts/check_ac05_query_execution_contract.py"
python3 "${repo_root}/scripts/check_ac05_grounded_projection_contract.py"

sql_files=(
  "${repo_root}/supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
  "${repo_root}/supabase/migrations/202607250002_ac02_approval_lifecycle.sql"
  "${repo_root}/supabase/migrations/202607250003_ac02_mcp_access_matrix.sql"
  "${repo_root}/supabase/migrations/202607250016_ac04_temporal_evolution.sql"
  "${repo_root}/supabase/migrations/202607250025_ac05_retrieval_fixture_manifest.sql"
  "${repo_root}/supabase/migrations/202607250026_ac05_query_execution.sql"
  "${repo_root}/supabase/migrations/202607250027_ac05_grounded_projection.sql"
  "${repo_root}/supabase/seed.sql"
  "${repo_root}/supabase/seed_ac04_temporal_evolution.sql"
  "${repo_root}/supabase/seed_ac05_retrieval_fixture_manifest.sql"
  "${repo_root}/supabase/seed_ac05_grounded_projection.sql"
  "${repo_root}/supabase/seed_ac05_query_execution.sql"
  "${repo_root}/tests/ac05_grounded_projection_acceptance.sql"
)

if command -v psql >/dev/null 2>&1 && [[ -n "${DATABASE_URL:-}" ]]; then
  psql_args=("${DATABASE_URL}" -v ON_ERROR_STOP=1)
  for sql_file in "${sql_files[@]}"; do
    psql "${psql_args[@]}" -f "${sql_file}"
  done
  exit 0
fi

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  echo "AC05 Sub-AC 3 requires DATABASE_URL plus psql, or a running Docker daemon." >&2
  exit 2
fi

container_name="scaler-ac05-grounded-projection-${RANDOM}-$$"
cleanup() {
  docker rm -f "${container_name}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker run --detach --name "${container_name}" \
  --env POSTGRES_PASSWORD=scaler_acceptance \
  --env POSTGRES_DB=scaler_acceptance \
  postgres:16-alpine >/dev/null

for _ in $(seq 1 30); do
  if docker exec "${container_name}" pg_isready -U postgres -d scaler_acceptance >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
docker exec "${container_name}" pg_isready -U postgres -d scaler_acceptance >/dev/null

for sql_file in "${sql_files[@]}"; do
  docker exec --interactive "${container_name}" \
    psql -U postgres -d scaler_acceptance -v ON_ERROR_STOP=1 < "${sql_file}"
done
