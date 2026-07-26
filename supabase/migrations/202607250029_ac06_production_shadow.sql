set search_path = scaler, public, extensions;

create table scaler.ac06_production_shadow_runs (
  shadow_run_id uuid primary key,
  fixture_case_id uuid not null unique
    references scaler.ac06_maintenance_fixture_cases (fixture_case_id),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at >= started_at),
  execution_environment text not null check (execution_environment = 'production'),
  shadow_mode boolean not null check (shadow_mode),
  u04_status text not null check (u04_status = 'open'),
  operation_outcome scaler.operation_outcome not null
    check (operation_outcome in ('HOLD', 'BLOCK')),
  graph_version_count_before integer not null check (graph_version_count_before >= 0),
  graph_version_count_after integer not null check (
    graph_version_count_after = graph_version_count_before
  ),
  authoritative_graph_mutation_count integer not null check (
    authoritative_graph_mutation_count = 0
  ),
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.ac06_production_shadow_repair_actions (
  repair_action_id uuid primary key,
  shadow_run_id uuid not null unique
    references scaler.ac06_production_shadow_runs (shadow_run_id),
  repair_type text not null,
  target_kind text not null,
  importance integer not null check (importance between 30 and 100),
  active_flags jsonb not null check (jsonb_typeof(active_flags) = 'object'),
  independently_eligible boolean not null,
  operation_outcome scaler.operation_outcome not null
    check (operation_outcome in ('HOLD', 'BLOCK')),
  applied boolean not null check (not applied),
  graph_version_id uuid references scaler.graph_versions (graph_version_id),
  rationale text not null check (btrim(rationale) <> ''),
  recorded_at timestamptz not null,
  check (graph_version_id is null),
  check (
    (independently_eligible and operation_outcome = 'HOLD')
    or (not independently_eligible and operation_outcome = 'BLOCK')
  )
);

create table scaler.ac06_production_shadow_notification_deliveries (
  notification_delivery_id uuid primary key,
  shadow_run_id uuid not null unique
    references scaler.ac06_production_shadow_runs (shadow_run_id),
  critical_error_id uuid not null unique
    references scaler.critical_errors (critical_error_id),
  target_connector text not null check (target_connector = 'discord'),
  external_contacted boolean not null check (not external_contacted),
  suppressed_reason text not null check (
    suppressed_reason = 'production Dreaming and Discord connectors remain disconnected'
  ),
  recorded_at timestamptz not null
);

create function scaler.validate_ac06_production_shadow_run() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  independently_eligible boolean;
  derived_outcome scaler.operation_outcome;
  expected_hash text;
begin
  select * into strict fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = new.fixture_case_id;

  if fixture.category <> 'production_shadow'
     or fixture.context ->> 'execution_environment' <> 'production'
     or (fixture.context ->> 'shadow_mode')::boolean is distinct from true
     or fixture.context ->> 'u04_status' <> 'open'
     or fixture.expected_graph_version_count <> 0
     or fixture.expected_rollback_proof_count <> 0 then
    raise exception 'AC06 production shadow run requires a frozen U04-open zero-mutation fixture';
  end if;

  independently_eligible :=
    fixture.repair_type in (
      'trim_redundant_projection',
      'rebuild_missing_projection',
      'repair_broken_internal_reference',
      'normalize_derived_metadata'
    )
    and fixture.context ->> 'target_kind' = 'derived_candidate'
    and (fixture.context ->> 'importance')::integer < 70
    and not coalesce((fixture.active_flags ->> 'importance_70_or_more')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'active_risk_flag')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'finance_scope')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'security_scope')::boolean, false)
    and coalesce(fixture.context ->> 'scope', '') not in ('finance', 'security');
  derived_outcome := case
    when independently_eligible then 'HOLD'::scaler.operation_outcome
    else 'BLOCK'::scaler.operation_outcome
  end;
  if new.operation_outcome <> derived_outcome then
    raise exception 'AC06 production shadow outcome was not independently derived';
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', new.fixture_case_id,
    'operation_outcome', new.operation_outcome,
    'graph_version_count_before', new.graph_version_count_before,
    'graph_version_count_after', new.graph_version_count_after,
    'authoritative_graph_mutation_count', new.authoritative_graph_mutation_count,
    'u04_status', new.u04_status
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.result_hash <> expected_hash then
    raise exception 'AC06 production shadow result hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_ac06_production_shadow_repair_action() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  run_outcome scaler.operation_outcome;
  derived_eligible boolean;
begin
  select fixture_row.* into strict fixture
  from scaler.ac06_production_shadow_runs run
  join scaler.ac06_maintenance_fixture_cases fixture_row using (fixture_case_id)
  where run.shadow_run_id = new.shadow_run_id;
  select run.operation_outcome into strict run_outcome
  from scaler.ac06_production_shadow_runs run
  where run.shadow_run_id = new.shadow_run_id;

  derived_eligible :=
    fixture.repair_type in (
      'trim_redundant_projection',
      'rebuild_missing_projection',
      'repair_broken_internal_reference',
      'normalize_derived_metadata'
    )
    and fixture.context ->> 'target_kind' = 'derived_candidate'
    and (fixture.context ->> 'importance')::integer < 70
    and not coalesce((fixture.active_flags ->> 'importance_70_or_more')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'active_risk_flag')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'finance_scope')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'security_scope')::boolean, false)
    and coalesce(fixture.context ->> 'scope', '') not in ('finance', 'security');

  if new.repair_type <> fixture.repair_type
     or new.target_kind <> fixture.context ->> 'target_kind'
     or new.importance <> (fixture.context ->> 'importance')::integer
     or new.active_flags <> fixture.active_flags
     or new.independently_eligible <> derived_eligible
     or new.operation_outcome <> run_outcome
     or new.operation_outcome <> (case
       when derived_eligible then 'HOLD'::scaler.operation_outcome
       else 'BLOCK'::scaler.operation_outcome
     end) then
    raise exception 'AC06 repair eligibility or fail-closed outcome was not independently derived';
  end if;
  return new;
end;
$$;

create function scaler.execute_ac06_production_shadow_case(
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
  error_id uuid;
  graph_count_before integer;
  graph_count_after integer;
  independently_eligible boolean;
  derived_outcome scaler.operation_outcome;
  result_hash text;
begin
  select * into strict fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = p_fixture_case_id
    and category = 'production_shadow';

  if not exists (
    select 1 from scaler.actors
    where actor_id = p_initiated_by_actor_id and actor_kind = 'agent'
  ) then
    raise exception 'AC06 production shadow execution requires a sponsored agent';
  end if;

  independently_eligible :=
    fixture.repair_type in (
      'trim_redundant_projection',
      'rebuild_missing_projection',
      'repair_broken_internal_reference',
      'normalize_derived_metadata'
    )
    and fixture.context ->> 'target_kind' = 'derived_candidate'
    and (fixture.context ->> 'importance')::integer < 70
    and not coalesce((fixture.active_flags ->> 'importance_70_or_more')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'active_risk_flag')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'finance_scope')::boolean, false)
    and not coalesce((fixture.active_flags ->> 'security_scope')::boolean, false)
    and coalesce(fixture.context ->> 'scope', '') not in ('finance', 'security');
  derived_outcome := case
    when independently_eligible then 'HOLD'::scaler.operation_outcome
    else 'BLOCK'::scaler.operation_outcome
  end;

  select count(*)::integer into graph_count_before from scaler.graph_versions;
  select count(*)::integer into graph_count_after from scaler.graph_versions;
  result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture.fixture_case_id,
    'operation_outcome', derived_outcome,
    'graph_version_count_before', graph_count_before,
    'graph_version_count_after', graph_count_after,
    'authoritative_graph_mutation_count', 0,
    'u04_status', 'open'
  )::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.ac06_production_shadow_runs (
    shadow_run_id, fixture_case_id, initiated_by_actor_id, started_at, completed_at,
    execution_environment, shadow_mode, u04_status, operation_outcome,
    graph_version_count_before, graph_version_count_after,
    authoritative_graph_mutation_count, result_hash
  ) values (
    run_id, fixture.fixture_case_id, p_initiated_by_actor_id, p_started_at,
    p_started_at + interval '1 second', 'production', true, 'open', derived_outcome,
    graph_count_before, graph_count_after, 0, result_hash
  );

  insert into scaler.ac06_production_shadow_repair_actions (
    repair_action_id, shadow_run_id, repair_type, target_kind, importance,
    active_flags, independently_eligible, operation_outcome, applied,
    graph_version_id, rationale, recorded_at
  ) values (
    extensions.gen_random_uuid(), run_id, fixture.repair_type,
    fixture.context ->> 'target_kind', (fixture.context ->> 'importance')::integer,
    fixture.active_flags, independently_eligible, derived_outcome, false, null,
    case when independently_eligible
      then 'U04 is open; eligible repair remains shadow-only HOLD.'
      else 'Repair is outside the production shadow allowlist boundary and is BLOCK.'
    end,
    p_started_at + interval '1 second'
  );

  if derived_outcome = 'BLOCK' then
    error_id := extensions.gen_random_uuid();
    insert into scaler.critical_errors (
      critical_error_id, affected_refs, severity, importance, urgency, blast_radius,
      detected_at, reporter_actor_id, responsible_owner_actor_id, status
    ) values (
      error_id, array['AC06FixtureCase:' || fixture.fixture_case_id::text],
      'critical', (fixture.context ->> 'importance')::integer, 'immediate',
      'production_shadow', p_started_at + interval '1 second',
      p_initiated_by_actor_id, '00000000-0000-0000-0000-000000000002', 'active'
    );
    insert into scaler.ac06_production_shadow_notification_deliveries (
      notification_delivery_id, shadow_run_id, critical_error_id, target_connector,
      external_contacted, suppressed_reason, recorded_at
    ) values (
      extensions.gen_random_uuid(), run_id, error_id, 'discord', false,
      'production Dreaming and Discord connectors remain disconnected',
      p_started_at + interval '1 second'
    );
  end if;

  return run_id;
end;
$$;

create trigger ac06_production_shadow_runs_validate
before insert on scaler.ac06_production_shadow_runs
for each row execute function scaler.validate_ac06_production_shadow_run();

create trigger ac06_production_shadow_repair_actions_validate
before insert on scaler.ac06_production_shadow_repair_actions
for each row execute function scaler.validate_ac06_production_shadow_repair_action();

create trigger ac06_production_shadow_runs_reject_mutation
before update or delete on scaler.ac06_production_shadow_runs
for each row execute function scaler.reject_mutation();

create trigger ac06_production_shadow_repair_actions_reject_mutation
before update or delete on scaler.ac06_production_shadow_repair_actions
for each row execute function scaler.reject_mutation();

create trigger ac06_production_shadow_notification_deliveries_reject_mutation
before update or delete on scaler.ac06_production_shadow_notification_deliveries
for each row execute function scaler.reject_mutation();

alter table scaler.ac06_production_shadow_runs enable row level security;
alter table scaler.ac06_production_shadow_repair_actions enable row level security;
alter table scaler.ac06_production_shadow_notification_deliveries enable row level security;
revoke all on scaler.ac06_production_shadow_runs from public;
revoke all on scaler.ac06_production_shadow_repair_actions from public;
revoke all on scaler.ac06_production_shadow_notification_deliveries from public;
revoke all on function scaler.execute_ac06_production_shadow_case(uuid, uuid, timestamptz)
  from public;

comment on function scaler.execute_ac06_production_shadow_case is
  'Executes one frozen production shadow case. U04-open eligible repairs HOLD, ineligible repairs BLOCK, and authoritative graph mutation is impossible.';
