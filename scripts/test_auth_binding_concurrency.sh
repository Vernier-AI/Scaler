#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 "${repo_root}/scripts/check_runtime_governance_contract.py"

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  echo "Authentication binding concurrency acceptance requires a running Docker daemon." >&2
  exit 2
fi

container_name="scaler-auth-binding-concurrency-${RANDOM}-$$"
cleanup() {
  docker rm -f "${container_name}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker create --name "${container_name}" \
  --env POSTGRES_PASSWORD=scaler_acceptance \
  --env POSTGRES_DB=scaler_acceptance \
  postgres:16-alpine >/dev/null
docker start "${container_name}" >/dev/null

for _ in $(seq 1 30); do
  if docker exec "${container_name}" pg_isready -U postgres -d scaler_acceptance >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
docker exec "${container_name}" pg_isready -U postgres -d scaler_acceptance >/dev/null

{
  while IFS= read -r migration_file; do
    sed -n '1,$p' "${repo_root}/${migration_file}"
    printf '\n'
  done < <(git -C "${repo_root}" ls-files 'supabase/migrations/*.sql')
  sed -n '1,$p' "${repo_root}/supabase/seed_production_bootstrap.sql"
} | docker exec --interactive "${container_name}" \
  psql -U postgres -d scaler_acceptance -v ON_ERROR_STOP=1 >/dev/null

docker exec "${container_name}" psql -U postgres -d scaler_acceptance \
  -v ON_ERROR_STOP=1 -c "alter table scaler.actor_auth_bindings drop constraint actor_auth_bindings_actor_window_excl; alter table scaler.actor_auth_bindings drop constraint actor_auth_bindings_auth_user_window_excl;" \
  >/dev/null
sed -n '1,$p' "${repo_root}/supabase/migrations/20260726043100_actor_auth_binding_overlap_constraints.sql" \
  | docker exec --interactive "${container_name}" \
    psql -U postgres -d scaler_acceptance -v ON_ERROR_STOP=1 >/dev/null
if [[ "$(docker exec "${container_name}" psql -U postgres -d scaler_acceptance -Atqc "select count(*) from pg_constraint where conrelid = 'scaler.actor_auth_bindings'::regclass and conname in ('actor_auth_bindings_actor_window_excl', 'actor_auth_bindings_auth_user_window_excl')")" != "2" ]]; then
  echo "Forward auth-binding overlap migration did not restore both constraints" >&2
  exit 1
fi
echo "Forward auth-binding overlap migration PASS"

run_overlap_case() {
  local case_name="$1"
  local expected_constraint="$2"
  local first_values="$3"
  local contender_values="$4"
  local first_log="/tmp/${case_name}-first.log"
  local contender_log="/tmp/${case_name}-contender.log"
  local ready_path="/tmp/${case_name}.ready"
  local first_pid
  local first_insert_visible="f"

  docker exec "${container_name}" psql -U postgres -d scaler_acceptance \
    -v ON_ERROR_STOP=1 -c "begin; insert into scaler.actor_auth_bindings values (${first_values}); copy (select '') to program 'touch ${ready_path}'; select pg_sleep(20); commit;" \
    >"${first_log}" 2>&1 &
  first_pid=$!

  for _ in $(seq 1 20); do
    if docker exec "${container_name}" test -f "${ready_path}"; then
      first_insert_visible="t"
      break
    fi
    if ! kill -0 "${first_pid}" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done
  if [[ "${first_insert_visible}" != "t" ]]; then
    wait "${first_pid}" || true
    echo "${case_name}: first transaction did not reach its uncommitted insert" >&2
    sed -n '1,120p' "${first_log}" >&2
    exit 1
  fi

  if docker exec "${container_name}" psql -U postgres -d scaler_acceptance \
    -v ON_ERROR_STOP=1 -c "insert into scaler.actor_auth_bindings values (${contender_values});" \
    >"${contender_log}" 2>&1; then
    wait "${first_pid}" || true
    echo "${case_name}: overlapping concurrent binding was accepted" >&2
    exit 1
  fi
  wait "${first_pid}"
  if ! grep -Fq "${expected_constraint}" "${contender_log}"; then
    echo "${case_name}: contender failed for an unexpected reason" >&2
    sed -n '1,120p' "${contender_log}" >&2
    exit 1
  fi
  echo "PASS ${case_name} ${expected_constraint}"
}

run_overlap_case \
  "actor-window-race" "actor_auth_bindings_actor_window_excl" \
  "'f5000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001', 'f5000000-0000-0000-0000-000000000101', 'acceptance_fixture', '2030-01-01T00:00:00Z', '2030-06-01T00:00:00Z', '00000000-0000-0000-0000-000000000003', repeat('1', 64), 'First concurrent actor-window acceptance record.'" \
  "'f5000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001', 'f5000000-0000-0000-0000-000000000102', 'acceptance_fixture', '2030-03-01T00:00:00Z', '2030-09-01T00:00:00Z', '00000000-0000-0000-0000-000000000003', repeat('2', 64), 'Competing actor-window acceptance record.'"

run_overlap_case \
  "auth-user-window-race" "actor_auth_bindings_auth_user_window_excl" \
  "'f5000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000002', 'f5000000-0000-0000-0000-000000000201', 'acceptance_fixture', '2030-01-01T00:00:00Z', '2030-06-01T00:00:00Z', '00000000-0000-0000-0000-000000000003', repeat('3', 64), 'First concurrent Auth-user acceptance record.'" \
  "'f5000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000003', 'f5000000-0000-0000-0000-000000000201', 'acceptance_fixture', '2030-03-01T00:00:00Z', '2030-09-01T00:00:00Z', '00000000-0000-0000-0000-000000000003', repeat('4', 64), 'Competing Auth-user acceptance record.'"

echo "Authentication binding concurrency acceptance PASS"
