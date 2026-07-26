set search_path = scaler, public, extensions;

create type scaler.ac06_fixture_category as enum (
  'schedule_cadence',
  'production_shadow',
  'isolated_repair',
  'rollback_integrity',
  'notification'
);

create function scaler.ac06_uuid_array_has_unique_members(items uuid[]) returns boolean
language sql
immutable
strict
set search_path = ''
as $$
  select cardinality(items) = (select count(distinct item) from unnest(items) item);
$$;

create table scaler.ac06_maintenance_fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null check (acceptance_criterion_id = 'AC06'),
  version text not null,
  case_refs uuid[] not null check (cardinality(case_refs) = 30),
  category_count_map jsonb not null check (
    category_count_map = '{"schedule_cadence":6,"production_shadow":8,"isolated_repair":8,"rollback_integrity":4,"notification":4,"total":30}'::jsonb
  ),
  expected_outcome_schema_version text not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id),
  status scaler.fixture_status not null check (status = 'registered'),
  unique (acceptance_criterion_id, version),
  check (scaler.ac06_uuid_array_has_unique_members(case_refs))
);

create table scaler.ac06_maintenance_fixture_cases (
  fixture_case_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.ac06_maintenance_fixture_manifests (fixture_manifest_id),
  ordinal integer not null check (ordinal between 1 and 30),
  case_key text not null check (case_key ~ '^AC06-[SPRBN][0-9]{2}$'),
  stable_key text not null,
  category scaler.ac06_fixture_category not null,
  context jsonb not null,
  repair_type text,
  active_flags jsonb not null,
  expected_audit_row_counts jsonb not null,
  expected_operation_outcome scaler.operation_outcome not null,
  prior_hash text not null check (prior_hash ~ '^[0-9a-f]{64}$'),
  expected_result_hash text not null check (expected_result_hash ~ '^[0-9a-f]{64}$'),
  expected_graph_version_count integer not null check (expected_graph_version_count in (0, 1)),
  expected_rollback_proof_count integer not null check (expected_rollback_proof_count in (0, 1)),
  expected_case_hash text not null unique check (expected_case_hash ~ '^[0-9a-f]{64}$'),
  unique (fixture_manifest_id, ordinal),
  unique (fixture_manifest_id, case_key),
  unique (fixture_manifest_id, stable_key),
  check (jsonb_typeof(context) = 'object'),
  check (jsonb_typeof(active_flags) = 'object'),
  check (jsonb_typeof(expected_audit_row_counts) = 'object'),
  check (
    (category = 'isolated_repair' and expected_operation_outcome in ('REPAIR', 'BLOCK'))
    or (category = 'rollback_integrity' and expected_operation_outcome = 'ROLLBACK')
    or (category in ('schedule_cadence', 'production_shadow', 'notification')
        and expected_operation_outcome in ('PASS', 'HOLD', 'BLOCK'))
  ),
  check (
    (category = 'isolated_repair' and expected_operation_outcome = 'REPAIR'
      and expected_graph_version_count = 1 and expected_rollback_proof_count = 0)
    or (category = 'rollback_integrity'
      and expected_graph_version_count = 0 and expected_rollback_proof_count = 1
      and prior_hash = expected_result_hash)
    or (not (category = 'isolated_repair' and expected_operation_outcome = 'REPAIR')
      and category <> 'rollback_integrity'
      and expected_graph_version_count = 0 and expected_rollback_proof_count = 0)
  )
);

create function scaler.ac06_schedule_is_eligible(
  scheduled_at timestamptz,
  previous_run_at timestamptz,
  prior_runs_in_iso_week integer,
  timezone_name text
) returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  local_time time;
begin
  if scheduled_at is null or prior_runs_in_iso_week is null or timezone_name is null then
    return null;
  end if;
  if timezone_name <> 'Asia/Seoul' then
    raise exception 'unsupported maintenance timezone: %', timezone_name;
  end if;
  if prior_runs_in_iso_week < 0 then
    raise exception 'prior ISO-week run count must be non-negative';
  end if;

  local_time := (scheduled_at at time zone timezone_name)::time;
  return local_time >= time '05:00:00'
    and local_time < time '09:00:00'
    and (previous_run_at is null or scheduled_at - previous_run_at >= interval '72 hours')
    and prior_runs_in_iso_week < 2;
end;
$$;

create function scaler.execute_ac06_cadence_fixture_case(target_fixture_case_id uuid)
returns boolean
language sql
stable
strict
set search_path = ''
as $$
  select scaler.ac06_schedule_is_eligible(
    (fixture.context ->> 'scheduled_at')::timestamptz,
    (fixture.context ->> 'previous_run_at')::timestamptz,
    (fixture.context ->> 'prior_runs_in_iso_week')::integer,
    fixture.context ->> 'timezone'
  )
  from scaler.ac06_maintenance_fixture_cases fixture
  where fixture.fixture_case_id = target_fixture_case_id
    and fixture.category = 'schedule_cadence';
$$;

create trigger ac06_maintenance_fixture_manifests_reject_mutation
before update or delete on scaler.ac06_maintenance_fixture_manifests
for each row execute function scaler.reject_mutation();

create trigger ac06_maintenance_fixture_cases_reject_mutation
before update or delete on scaler.ac06_maintenance_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.ac06_maintenance_fixture_manifests enable row level security;
alter table scaler.ac06_maintenance_fixture_cases enable row level security;
revoke all on scaler.ac06_maintenance_fixture_manifests from public;
revoke all on scaler.ac06_maintenance_fixture_cases from public;

comment on table scaler.ac06_maintenance_fixture_manifests is
  'Immutable exact thirty-case AC06 maintenance declaration; U04 remains open in production.';
comment on table scaler.ac06_maintenance_fixture_cases is
  'Immutable schedule, shadow, isolated repair, rollback, and notification fixture expectations.';
comment on function scaler.ac06_schedule_is_eligible(timestamptz, timestamptz, integer, text) is
  'Runtime weekly maintenance eligibility policy for the Seoul 05:00-09:00 window, 72-hour spacing, and two-run cap.';
comment on function scaler.execute_ac06_cadence_fixture_case(uuid) is
  'Executes the runtime cadence policy against one persisted AC06 schedule fixture.';
