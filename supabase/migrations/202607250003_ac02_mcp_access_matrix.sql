create type scaler.mcp_capability as enum ('query', 'propose', 'edit_candidate', 'request_approval', 'approve');
create type scaler.capability_grant_status as enum ('active', 'revoked');
create type scaler.access_decision_outcome as enum ('ALLOW', 'DENY');
create type scaler.mcp_fixture_grant_state as enum ('active', 'expired', 'future', 'revoked');

create table scaler.capability_grants (
  capability_grant_id uuid primary key,
  actor_id uuid not null references scaler.actors (actor_id),
  mcp_capability scaler.mcp_capability not null,
  resource_scope jsonb not null,
  governance_scope text not null,
  valid_from timestamptz not null,
  valid_to timestamptz not null,
  policy_version_id uuid not null,
  granted_by_transition_id uuid not null references scaler.governance_transitions (transition_id),
  status scaler.capability_grant_status not null,
  check (valid_from < valid_to),
  check (jsonb_typeof(resource_scope) = 'object')
);

create table scaler.capability_grant_attempts (
  capability_grant_attempt_id uuid primary key,
  actor_id uuid not null references scaler.actors (actor_id),
  mcp_capability scaler.mcp_capability not null,
  requested_valid_from timestamptz not null,
  requested_valid_to timestamptz not null,
  attempted_at timestamptz not null,
  operation_outcome scaler.operation_outcome not null check (operation_outcome = 'BLOCK'),
  reason_codes text[] not null check (cardinality(reason_codes) > 0),
  check (requested_valid_from < requested_valid_to)
);

create table scaler.access_decisions (
  access_decision_id uuid primary key,
  request_id uuid not null unique,
  request_fingerprint text not null check (request_fingerprint ~ '^[0-9a-f]{64}$'),
  actor_id uuid not null references scaler.actors (actor_id),
  mcp_capability scaler.mcp_capability not null,
  resource_scope jsonb not null,
  decision scaler.access_decision_outcome not null,
  reason_codes text[] not null check (cardinality(reason_codes) > 0),
  capability_grant_refs uuid[] not null,
  policy_version_ids uuid[] not null,
  evaluated_at timestamptz not null,
  evaluated_before_retrieval boolean not null check (evaluated_before_retrieval),
  check (jsonb_typeof(resource_scope) = 'object'),
  check ((decision = 'ALLOW') = (cardinality(capability_grant_refs) > 0))
);

create table scaler.query_executions (
  query_execution_id uuid primary key,
  request_id uuid not null unique,
  access_decision_id uuid not null unique references scaler.access_decisions (access_decision_id),
  requested_scope text not null,
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  started_at timestamptz not null,
  completed_at timestamptz not null,
  returned_row_count integer not null check (returned_row_count > 0),
  check (started_at <= completed_at)
);

create table scaler.mcp_access_fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null check (acceptance_criterion_id = 'AC02.2'),
  version text not null unique,
  case_refs uuid[] not null check (cardinality(case_refs) = 40),
  dimension_cardinalities jsonb not null,
  expected_values_hash text not null check (expected_values_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id)
);

create table scaler.mcp_access_fixture_cases (
  fixture_case_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.mcp_access_fixture_manifests (fixture_manifest_id),
  stable_key text not null unique,
  mcp_capability scaler.mcp_capability not null,
  grant_state scaler.mcp_fixture_grant_state not null,
  actor_id uuid not null references scaler.actors (actor_id),
  actor_kind scaler.actor_kind not null,
  request_at timestamptz not null,
  expected_decision scaler.access_decision_outcome not null,
  expected_grant_row_count integer not null check (expected_grant_row_count in (0, 1)),
  expected_returned_row_count integer not null check (expected_returned_row_count in (0, 1)),
  expected_reason_codes text[] not null check (cardinality(expected_reason_codes) > 0),
  expected_case_hash text not null check (expected_case_hash ~ '^[0-9a-f]{64}$'),
  unique (fixture_manifest_id, mcp_capability, grant_state, actor_kind),
  check ((expected_decision = 'DENY') = (expected_returned_row_count = 0))
);

create table scaler.mcp_access_fixture_results (
  fixture_result_id uuid primary key,
  fixture_case_id uuid not null unique references scaler.mcp_access_fixture_cases (fixture_case_id),
  access_decision_id uuid not null unique references scaler.access_decisions (access_decision_id),
  query_execution_id uuid unique references scaler.query_executions (query_execution_id),
  returned_row_count integer not null check (returned_row_count >= 0),
  graph_version_count_before integer not null,
  graph_version_count_after integer not null,
  graph_state_hash_before text not null check (graph_state_hash_before ~ '^[0-9a-f]{64}$'),
  graph_state_hash_after text not null check (graph_state_hash_after ~ '^[0-9a-f]{64}$'),
  result_hash text not null check (result_hash ~ '^[0-9a-f]{64}$'),
  completed_at timestamptz not null,
  check ((returned_row_count = 0) = (query_execution_id is null)),
  check (graph_version_count_before = graph_version_count_after),
  check (graph_state_hash_before = graph_state_hash_after)
);

create function scaler.validate_capability_grant() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.mcp_capability = 'approve' and exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.actor_id and actor.actor_kind = 'agent'
  ) then
    raise exception 'agents can never receive approve capability' using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_access_decision() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.decision = 'ALLOW' and exists (
    select 1 from unnest(new.capability_grant_refs) grant_ref
    where not exists (
      select 1 from scaler.capability_grants capability_grant
      where capability_grant.capability_grant_id = grant_ref
        and capability_grant.actor_id = new.actor_id
        and capability_grant.mcp_capability = new.mcp_capability
        and capability_grant.status = 'active'
        and new.evaluated_at >= capability_grant.valid_from
        and new.evaluated_at < capability_grant.valid_to
        and capability_grant.resource_scope = new.resource_scope
    )
  ) then
    raise exception 'ALLOW references an inactive, expired, future, revoked, or out-of-scope grant';
  end if;
  return new;
end;
$$;

create function scaler.validate_query_execution() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from scaler.access_decisions decision
    where decision.access_decision_id = new.access_decision_id
      and decision.request_id = new.request_id
      and decision.decision = 'ALLOW'
      and decision.evaluated_before_retrieval
      and decision.evaluated_at < new.started_at
  ) then
    raise exception 'QueryExecution requires a prior ALLOW AccessDecision';
  end if;
  return new;
end;
$$;

create function scaler.execute_mcp_access_fixture_case(requested_case_id uuid) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.mcp_access_fixture_cases%rowtype;
  decision_id uuid := scaler.fixture_uuid('access-decision:' || requested_case_id::text);
  request_id uuid := scaler.fixture_uuid('access-request:' || requested_case_id::text);
  execution_id uuid := scaler.fixture_uuid('query-execution:' || requested_case_id::text);
  result_id uuid := scaler.fixture_uuid('access-result:' || requested_case_id::text);
  grant_ids uuid[];
  resulting_decision scaler.access_decision_outcome;
  reason_codes text[];
  returned_rows integer := 0;
  graph_count_before integer;
  graph_count_after integer;
  graph_hash_before text;
  graph_hash_after text;
  request_fingerprint text;
begin
  select * into strict fixture
  from scaler.mcp_access_fixture_cases
  where fixture_case_id = requested_case_id;

  select count(*), encode(extensions.digest(convert_to(
    string_agg(graph_version_id::text || ':' || ledger_state_hash, E'\n' order by created_at, graph_version_id),
    'UTF8'), 'sha256'), 'hex')
  into graph_count_before, graph_hash_before
  from scaler.graph_versions;

  select coalesce(array_agg(capability_grant.capability_grant_id order by capability_grant.capability_grant_id), '{}')
  into grant_ids
  from scaler.capability_grants capability_grant
  where capability_grant.capability_grant_id = scaler.fixture_uuid(
      'grant:' || fixture.fixture_case_id::text
    )
    and capability_grant.actor_id = fixture.actor_id
    and capability_grant.mcp_capability = fixture.mcp_capability
    and capability_grant.status = 'active'
    and fixture.request_at >= capability_grant.valid_from
    and fixture.request_at < capability_grant.valid_to;

  resulting_decision := case when cardinality(grant_ids) > 0 then 'ALLOW' else 'DENY' end;
  reason_codes := case
    when resulting_decision = 'ALLOW' then array['active_capability_grant']
    when fixture.actor_kind = 'agent' and fixture.mcp_capability = 'approve'
      then array['agent_approve_prohibited']
    when fixture.grant_state = 'expired' then array['grant_expired']
    when fixture.grant_state = 'future' then array['grant_not_yet_valid']
    when fixture.grant_state = 'revoked' then array['grant_revoked']
    else array['no_active_capability_grant']
  end;
  request_fingerprint := encode(extensions.digest(convert_to(jsonb_build_object(
    'request_id', request_id,
    'actor_id', fixture.actor_id,
    'mcp_capability', fixture.mcp_capability,
    'resource_scope', jsonb_build_object('graph_version_id', 'a0000000-0000-0000-0000-000000000002'),
    'request_at', fixture.request_at
  )::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.access_decisions values (
    decision_id, request_id, request_fingerprint, fixture.actor_id, fixture.mcp_capability,
    jsonb_build_object('graph_version_id', 'a0000000-0000-0000-0000-000000000002'),
    resulting_decision, reason_codes, grant_ids,
    array['a2300000-0000-0000-0000-000000000001'::uuid],
    fixture.request_at, true
  );

  if resulting_decision = 'ALLOW' then
    select count(*) into returned_rows
    from scaler.graph_versions
    where graph_version_id = 'a0000000-0000-0000-0000-000000000002';
    insert into scaler.query_executions values (
      execution_id, request_id, decision_id, 'approved_current',
      'a0000000-0000-0000-0000-000000000002',
      fixture.request_at + interval '1 millisecond',
      fixture.request_at + interval '2 milliseconds', returned_rows
    );
  end if;

  select count(*), encode(extensions.digest(convert_to(
    string_agg(graph_version_id::text || ':' || ledger_state_hash, E'\n' order by created_at, graph_version_id),
    'UTF8'), 'sha256'), 'hex')
  into graph_count_after, graph_hash_after
  from scaler.graph_versions;

  insert into scaler.mcp_access_fixture_results values (
    result_id, requested_case_id, decision_id,
    case when resulting_decision = 'ALLOW' then execution_id end,
    returned_rows, graph_count_before, graph_count_after, graph_hash_before, graph_hash_after,
    encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', requested_case_id,
      'decision', resulting_decision,
      'reason_codes', reason_codes,
      'returned_row_count', returned_rows,
      'graph_state_hash_before', graph_hash_before,
      'graph_state_hash_after', graph_hash_after
    )::text, 'UTF8'), 'sha256'), 'hex'),
    fixture.request_at + interval '3 milliseconds'
  );
end;
$$;

create trigger capability_grants_validate
before insert on scaler.capability_grants
for each row execute function scaler.validate_capability_grant();

create trigger access_decisions_validate
before insert on scaler.access_decisions
for each row execute function scaler.validate_access_decision();

create trigger query_executions_validate
before insert on scaler.query_executions
for each row execute function scaler.validate_query_execution();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'capability_grants', 'capability_grant_attempts', 'access_decisions', 'query_executions',
    'mcp_access_fixture_manifests', 'mcp_access_fixture_cases', 'mcp_access_fixture_results'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
    execute format('alter table scaler.%I enable row level security', table_name);
  end loop;
end;
$$;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.capability_grants is 'Time-bounded, single-capability authorization; agents can never receive approve.';
comment on table scaler.access_decisions is 'Immutable allow or deny recorded before any retrieval surface executes.';
comment on table scaler.query_executions is 'Authorized executions only; denied requests never create a row.';
