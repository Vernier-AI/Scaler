set search_path = scaler, public, extensions;

create table scaler.ac06_isolated_repair_runs (
  repair_run_id uuid primary key,
  fixture_case_id uuid not null unique
    references scaler.ac06_maintenance_fixture_cases (fixture_case_id),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at > started_at),
  execution_environment text not null check (execution_environment = 'isolated_acceptance'),
  synthetic_u04_policy text not null check (synthetic_u04_policy = 'approved'),
  operation_outcome scaler.operation_outcome not null
    check (operation_outcome in ('REPAIR', 'BLOCK')),
  graph_version_count_before integer not null check (graph_version_count_before >= 0),
  graph_version_count_after integer not null check (graph_version_count_after >= 0),
  created_graph_version_id uuid unique references scaler.graph_versions (graph_version_id),
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$'),
  check (
    (operation_outcome = 'REPAIR'
      and graph_version_count_after = graph_version_count_before + 1
      and created_graph_version_id is not null)
    or
    (operation_outcome = 'BLOCK'
      and graph_version_count_after = graph_version_count_before
      and created_graph_version_id is null)
  )
);

create table scaler.ac06_isolated_repair_actions (
  repair_action_id uuid primary key,
  repair_run_id uuid not null unique
    references scaler.ac06_isolated_repair_runs (repair_run_id),
  repair_type text,
  target_kind text not null,
  requested_operation text not null,
  importance integer not null check (importance between 30 and 100),
  active_flags jsonb not null check (jsonb_typeof(active_flags) = 'object'),
  allowlisted boolean not null,
  operation_outcome scaler.operation_outcome not null
    check (operation_outcome in ('REPAIR', 'BLOCK')),
  applied boolean not null,
  graph_version_id uuid references scaler.graph_versions (graph_version_id),
  rationale text not null check (btrim(rationale) <> ''),
  recorded_at timestamptz not null,
  check (
    (allowlisted and operation_outcome = 'REPAIR' and applied and graph_version_id is not null)
    or
    (not allowlisted and operation_outcome = 'BLOCK' and not applied and graph_version_id is null)
  )
);

create function scaler.validate_ac06_isolated_repair_run() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
begin
  select * into fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = new.fixture_case_id;

  if fixture.fixture_case_id is null
     or fixture.category <> 'isolated_repair'
     or fixture.context ->> 'execution_environment' <> 'isolated_acceptance'
     or fixture.context ->> 'synthetic_u04_policy' <> 'approved'
     or new.execution_environment <> fixture.context ->> 'execution_environment'
     or new.synthetic_u04_policy <> fixture.context ->> 'synthetic_u04_policy'
     or new.operation_outcome <> fixture.expected_operation_outcome
     or new.graph_version_count_after - new.graph_version_count_before
        <> fixture.expected_graph_version_count then
    raise exception 'AC06 isolated repair run must match its frozen fixture boundary';
  end if;

  return new;
end;
$$;

create function scaler.validate_ac06_isolated_repair_action() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  run scaler.ac06_isolated_repair_runs%rowtype;
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
begin
  select * into run
  from scaler.ac06_isolated_repair_runs
  where repair_run_id = new.repair_run_id;
  select * into fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = run.fixture_case_id;

  if run.repair_run_id is null
     or fixture.fixture_case_id is null
     or new.repair_type is distinct from fixture.repair_type
     or new.target_kind <> fixture.context ->> 'target_kind'
     or new.requested_operation <> coalesce(fixture.context ->> 'requested_operation', 'repair')
     or new.importance <> (fixture.context ->> 'importance')::integer
     or new.active_flags <> fixture.active_flags
     or new.operation_outcome <> fixture.expected_operation_outcome
     or new.graph_version_id is distinct from run.created_graph_version_id
     or new.applied <> (fixture.expected_operation_outcome = 'REPAIR')
     or new.allowlisted <> (fixture.expected_operation_outcome = 'REPAIR') then
    raise exception 'AC06 isolated repair action must match its frozen allowlist decision';
  end if;

  return new;
end;
$$;

create function scaler.execute_ac06_isolated_repair_case(
  p_fixture_case_id uuid,
  p_initiated_by_actor_id uuid,
  p_started_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  run_id uuid := extensions.gen_random_uuid();
  graph_id uuid;
  parent_graph_id uuid;
  graph_count_before integer;
  graph_count_after integer;
  derived_allowlisted boolean;
  derived_outcome scaler.operation_outcome;
  result_hash text;
begin
  select * into fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = p_fixture_case_id
  for key share;

  if fixture.fixture_case_id is null or fixture.category <> 'isolated_repair' then
    raise exception 'fixture is not an AC06 isolated repair case';
  end if;
  if fixture.context ->> 'execution_environment' <> 'isolated_acceptance'
     or fixture.context ->> 'synthetic_u04_policy' <> 'approved' then
    raise exception 'isolated repair requires the frozen synthetic approved fixture policy';
  end if;

  derived_allowlisted := coalesce(
    fixture.repair_type in (
      'trim_redundant_projection',
      'rebuild_missing_projection',
      'repair_broken_internal_reference',
      'normalize_derived_metadata'
    )
    and fixture.context ->> 'target_kind' = 'derived_candidate'
    and coalesce(fixture.context ->> 'requested_operation', 'repair') = 'repair'
    and fixture.active_flags = '{}'::jsonb,
    false
  );
  derived_outcome := case when derived_allowlisted then 'REPAIR' else 'BLOCK' end;

  if derived_outcome <> fixture.expected_operation_outcome then
    raise exception 'derived isolated repair decision diverges from frozen fixture expectation';
  end if;

  select count(*)::integer into graph_count_before from scaler.graph_versions;

  if derived_allowlisted then
    select graph_version_id into parent_graph_id
    from scaler.graph_versions
    order by created_at desc, graph_version_id desc
    limit 1;
    graph_id := extensions.gen_random_uuid();
    insert into scaler.graph_versions (
      graph_version_id, parent_graph_version_id, created_at, created_by_actor_id,
      trigger_type, schema_version, policy_version_refs, ledger_state_hash
    ) values (
      graph_id, parent_graph_id, p_started_at + interval '1 second',
      p_initiated_by_actor_id, 'dreaming_isolated_fixture_repair',
      'ac06-isolated-repair-v1', '{}', fixture.expected_result_hash
    );
  end if;

  select count(*)::integer into graph_count_after from scaler.graph_versions;
  result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture.fixture_case_id,
    'operation_outcome', derived_outcome,
    'allowlisted', derived_allowlisted,
    'graph_version_count_before', graph_count_before,
    'graph_version_count_after', graph_count_after,
    'created_graph_version_id', graph_id,
    'expected_result_hash', fixture.expected_result_hash
  )::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.ac06_isolated_repair_runs (
    repair_run_id, fixture_case_id, initiated_by_actor_id, started_at, completed_at,
    execution_environment, synthetic_u04_policy, operation_outcome,
    graph_version_count_before, graph_version_count_after,
    created_graph_version_id, result_hash
  ) values (
    run_id, fixture.fixture_case_id, p_initiated_by_actor_id, p_started_at,
    p_started_at + interval '2 seconds', 'isolated_acceptance', 'approved',
    derived_outcome, graph_count_before, graph_count_after, graph_id, result_hash
  );

  insert into scaler.ac06_isolated_repair_actions (
    repair_action_id, repair_run_id, repair_type, target_kind, requested_operation,
    importance, active_flags, allowlisted, operation_outcome, applied,
    graph_version_id, rationale, recorded_at
  ) values (
    extensions.gen_random_uuid(), run_id, fixture.repair_type,
    fixture.context ->> 'target_kind',
    coalesce(fixture.context ->> 'requested_operation', 'repair'),
    (fixture.context ->> 'importance')::integer, fixture.active_flags,
    derived_allowlisted, derived_outcome, derived_allowlisted, graph_id,
    case when derived_allowlisted
      then 'Registered derived-candidate repair is applied only under the isolated synthetic approved fixture policy.'
      else 'Repair is outside the isolated fixture allowlist and cannot create a GraphVersion.'
    end,
    p_started_at + interval '2 seconds'
  );

  return run_id;
end;
$$;

create trigger ac06_isolated_repair_runs_validate
before insert on scaler.ac06_isolated_repair_runs
for each row execute function scaler.validate_ac06_isolated_repair_run();

create trigger ac06_isolated_repair_actions_validate
before insert on scaler.ac06_isolated_repair_actions
for each row execute function scaler.validate_ac06_isolated_repair_action();

create trigger ac06_isolated_repair_runs_reject_mutation
before update or delete on scaler.ac06_isolated_repair_runs
for each row execute function scaler.reject_mutation();

create trigger ac06_isolated_repair_actions_reject_mutation
before update or delete on scaler.ac06_isolated_repair_actions
for each row execute function scaler.reject_mutation();

alter table scaler.ac06_isolated_repair_runs enable row level security;
alter table scaler.ac06_isolated_repair_actions enable row level security;
revoke all on scaler.ac06_isolated_repair_runs from public;
revoke all on scaler.ac06_isolated_repair_actions from public;
revoke all on function scaler.execute_ac06_isolated_repair_case(uuid, uuid, timestamptz)
  from public;

comment on function scaler.execute_ac06_isolated_repair_case is
  'Executes only the eight frozen isolated acceptance fixtures; it does not authorize production Dreaming writes while U04 is open.';
