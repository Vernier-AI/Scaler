#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 "${repo_root}/scripts/check_ac01_contract.py"
python3 "${repo_root}/scripts/check_ac02_contract.py"
python3 "${repo_root}/scripts/check_ac02_mcp_contract.py"
python3 "${repo_root}/scripts/check_ac02_notion_contract.py"
python3 "${repo_root}/scripts/check_ac02_registry_contract.py"

sql_files=(
  "${repo_root}/supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
  "${repo_root}/supabase/migrations/202607250002_ac02_approval_lifecycle.sql"
  "${repo_root}/supabase/migrations/202607250003_ac02_mcp_access_matrix.sql"
  "${repo_root}/supabase/migrations/202607250004_ac02_notion_authorization_matrix.sql"
  "${repo_root}/supabase/migrations/202607250005_ac02_fixture_registry.sql"
  "${repo_root}/supabase/seed.sql"
  "${repo_root}/supabase/seed_ac02_approval_matrix.sql"
  "${repo_root}/supabase/seed_ac02_mcp_access_matrix.sql"
  "${repo_root}/supabase/seed_ac02_notion_authorization_matrix.sql"
  "${repo_root}/tests/ac02_fixture_registry_acceptance.sql"
)

if command -v psql >/dev/null 2>&1 && [[ -n "${DATABASE_URL:-}" ]]; then
  psql_args=("${DATABASE_URL}" -v ON_ERROR_STOP=1)
  for sql_file in "${sql_files[@]}"; do
    psql "${psql_args[@]}" -f "${sql_file}"
  done
  exit 0
fi

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  echo "AC02.3.2 requires DATABASE_URL plus psql, or a running Docker daemon." >&2
  exit 2
fi

container_name="scaler-ac02-registry-${RANDOM}-$$"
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
