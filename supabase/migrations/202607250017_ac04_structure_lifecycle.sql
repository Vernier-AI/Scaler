create type scaler.structure_lifecycle_state as enum (
  'draft', 'experimental', 'candidate', 'official', 'rejected', 'deprecated'
);

create type scaler.critical_error_severity as enum ('safe', 'caution', 'danger', 'critical');
create type scaler.critical_error_status as enum ('active', 'resolved');

create table scaler.rollback_proofs (
  rollback_proof_id uuid primary key,
  restored_hash text not null check (restored_hash ~ '^[0-9a-f]{64}$'),
  expected_hash text not null check (expected_hash ~ '^[0-9a-f]{64}$'),
  verified_at timestamptz not null,
  verifier_actor_id uuid not null references scaler.actors (actor_id),
  operation_outcome scaler.operation_outcome not null check (operation_outcome = 'ROLLBACK'),
  check (restored_hash = expected_hash)
);

create table scaler.structure_definitions (
  structure_id uuid primary key,
  name text not null,
  version integer not null check (version > 0),
  lifecycle_state scaler.structure_lifecycle_state not null default 'draft',
  schema_contract jsonb not null check (jsonb_typeof(schema_contract) = 'object'),
  owner_actor_id uuid not null references scaler.actors (actor_id),
  qualified_use_count integer not null default 0 check (qualified_use_count >= 0),
  distinct_human_count integer not null default 0 check (distinct_human_count >= 0),
  workflow_count integer not null default 0 check (workflow_count >= 0),
  first_used_at timestamptz,
  experimental_started_at timestamptz,
  verified_rollback_proof_ref uuid references scaler.rollback_proofs (rollback_proof_id),
  last_transition_id uuid references scaler.governance_transitions (transition_id),
  created_at timestamptz not null,
  unique (name, version),
  check ((qualified_use_count = 0) = (first_used_at is null)),
  check (
    (lifecycle_state = 'draft' and experimental_started_at is null)
    or lifecycle_state in ('rejected', 'deprecated')
    or (lifecycle_state in ('experimental', 'candidate', 'official') and experimental_started_at is not null)
  )
);

create table scaler.structure_qualified_uses (
  structure_qualified_use_id uuid primary key,
  structure_id uuid not null references scaler.structure_definitions (structure_id),
  workflow_key text not null check (btrim(workflow_key) <> ''),
  human_actor_id uuid not null references scaler.actors (actor_id),
  execution_environment text not null,
  completed_at timestamptz not null,
  result_artifact_ref text not null check (btrim(result_artifact_ref) <> ''),
  unique (structure_id, workflow_key, human_actor_id, completed_at),
  check (execution_environment = 'production')
);

create table scaler.critical_errors (
  critical_error_id uuid primary key,
  affected_refs text[] not null check (cardinality(affected_refs) > 0),
  severity scaler.critical_error_severity not null,
  importance integer not null check (importance between 30 and 100),
  urgency text not null,
  blast_radius text not null,
  detected_at timestamptz not null,
  reporter_actor_id uuid not null references scaler.actors (actor_id),
  responsible_owner_actor_id uuid not null references scaler.actors (actor_id),
  status scaler.critical_error_status not null
);

create table scaler.structure_promotion_error_scope (
  structure_id uuid not null references scaler.structure_definitions (structure_id),
  critical_error_id uuid not null references scaler.critical_errors (critical_error_id),
  scoped_at timestamptz not null,
  primary key (structure_id, critical_error_id)
);

create table scaler.structure_lifecycle_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal between 1 and 6),
  stable_key text not null unique,
  structure_id uuid not null unique references scaler.structure_definitions (structure_id),
  expected_state scaler.structure_lifecycle_state not null
);

create function scaler.validate_new_structure_definition() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.lifecycle_state <> 'draft'
     or new.experimental_started_at is not null
     or new.qualified_use_count <> 0
     or new.distinct_human_count <> 0
     or new.workflow_count <> 0
     or new.first_used_at is not null
     or new.verified_rollback_proof_ref is not null
     or new.last_transition_id is not null then
    raise exception 'StructureDefinition must begin as an empty draft; lifecycle changes require GovernanceTransition'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger structure_definitions_validate_insert
before insert on scaler.structure_definitions
for each row execute function scaler.validate_new_structure_definition();

create function scaler.guard_structure_definition_update() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_setting('scaler.structure_transition_context', true) is distinct from 'on' then
    raise exception 'StructureDefinition lifecycle is transition-only' using errcode = '55000';
  end if;
  return new;
end;
$$;

create trigger structure_definitions_guard_update
before update or delete on scaler.structure_definitions
for each row execute function scaler.guard_structure_definition_update();

create function scaler.reject_structure_evidence_mutation() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception '% is immutable execution evidence', tg_table_name using errcode = '55000';
end;
$$;

create trigger structure_qualified_uses_reject_mutation
before update or delete on scaler.structure_qualified_uses
for each row execute function scaler.reject_structure_evidence_mutation();

create trigger rollback_proofs_reject_mutation
before update or delete on scaler.rollback_proofs
for each row execute function scaler.reject_structure_evidence_mutation();

create trigger structure_lifecycle_fixture_cases_reject_mutation
before update or delete on scaler.structure_lifecycle_fixture_cases
for each row execute function scaler.reject_mutation();

create function scaler.apply_structure_lifecycle_transition(
  p_structure_id uuid,
  p_to_state scaler.structure_lifecycle_state,
  p_requested_by_actor_id uuid,
  p_requested_at timestamptz,
  p_policy_version_id uuid,
  p_rationale text,
  p_verified_rollback_proof_ref uuid default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_structure scaler.structure_definitions%rowtype;
  transition_id uuid := extensions.gen_random_uuid();
  use_count integer;
  human_count integer;
  distinct_workflow_count integer;
  earliest_use timestamptz;
  blocking_reason text;
  actor_is_human boolean;
  requester_role text;
begin
  select * into current_structure
  from scaler.structure_definitions
  where structure_id = p_structure_id
  for update;

  if not found then
    raise exception 'unknown StructureDefinition %', p_structure_id;
  end if;

  select actor_kind = 'human', actor_role into actor_is_human, requester_role
  from scaler.actors where actor_id = p_requested_by_actor_id;
  if actor_is_human is distinct from true then
    blocking_reason := 'only a human may request a structure lifecycle transition';
  elsif p_to_state = current_structure.lifecycle_state then
    blocking_reason := 'target lifecycle state equals current state';
  elsif not (
    (current_structure.lifecycle_state = 'draft' and p_to_state in ('experimental', 'rejected'))
    or (current_structure.lifecycle_state = 'experimental' and p_to_state in ('candidate', 'rejected'))
    or (current_structure.lifecycle_state = 'candidate' and p_to_state in ('official', 'rejected'))
    or (current_structure.lifecycle_state = 'official' and p_to_state = 'deprecated')
  ) then
    blocking_reason := 'transition is not present in structure_lifecycle_transition_table';
  end if;

  select count(*), count(distinct human_actor_id), count(distinct workflow_key), min(completed_at)
    into use_count, human_count, distinct_workflow_count, earliest_use
  from scaler.structure_qualified_uses
  where structure_id = p_structure_id and completed_at <= p_requested_at;

  if blocking_reason is null and p_to_state = 'candidate' then
    if current_structure.experimental_started_at is null then
      blocking_reason := 'candidate requires a prior experimental transition';
    elsif p_requested_at < current_structure.experimental_started_at + interval '14 days' then
      blocking_reason := 'candidate requires 14 elapsed days from experimental_started_at';
    elsif use_count < 5 then
      blocking_reason := 'candidate requires 5 qualified uses';
    end if;
  end if;

  if blocking_reason is null and p_to_state = 'official' then
    if current_structure.experimental_started_at is null
       or p_requested_at < current_structure.experimental_started_at + interval '30 days' then
      blocking_reason := 'official requires 30 elapsed days from experimental_started_at';
    elsif use_count < 10 then
      blocking_reason := 'official requires 10 qualified uses';
    elsif human_count < 2 then
      blocking_reason := 'official requires 2 distinct humans';
    elsif distinct_workflow_count < 2 then
      blocking_reason := 'official requires 2 distinct workflows';
    elsif p_verified_rollback_proof_ref is null or not exists (
      select 1 from scaler.rollback_proofs proof
      where proof.rollback_proof_id = p_verified_rollback_proof_ref
        and proof.operation_outcome = 'ROLLBACK'
        and proof.restored_hash = proof.expected_hash
        and proof.verified_at <= p_requested_at
    ) then
      blocking_reason := 'official requires a verified rollback_proof_ref';
    elsif exists (
      select 1
      from scaler.structure_promotion_error_scope scope
      join scaler.critical_errors error on error.critical_error_id = scope.critical_error_id
      where scope.structure_id = p_structure_id
        and error.status = 'active'
        and error.severity in ('danger', 'critical')
    ) then
      blocking_reason := 'official requires zero active danger or critical errors in structure_promotion_error_scope';
    end if;
  end if;

  insert into scaler.governance_transitions (
    transition_id, target_ref, from_status, to_status, requested_by_actor_id,
    responsible_owner_actor_id, policy_version_id, requested_at, effective_at,
    rationale, operation_outcome
  ) values (
    transition_id, 'StructureDefinition:' || p_structure_id::text,
    current_structure.lifecycle_state::text, p_to_state::text, p_requested_by_actor_id,
    current_structure.owner_actor_id, p_policy_version_id, p_requested_at,
    case when blocking_reason is null then p_requested_at end,
    case when blocking_reason is null then p_rationale else p_rationale || ' [HOLD: ' || blocking_reason || ']' end,
    case when blocking_reason is null then 'PASS'::scaler.operation_outcome else 'HOLD'::scaler.operation_outcome end
  );

  if blocking_reason is not null then
    return transition_id;
  end if;

  insert into scaler.approval_votes (
    approval_vote_id, transition_id, approver_actor_id, approver_role,
    outcome, satisfies_requirement_keys, decided_at, rationale
  ) values (
    extensions.gen_random_uuid(), transition_id, p_requested_by_actor_id, requester_role,
    'approve', array['human_requester'], p_requested_at,
    'The authorized human lifecycle request is the approval act for this effective transition.'
  );

  perform set_config('scaler.structure_transition_context', 'on', true);
  update scaler.structure_definitions
  set lifecycle_state = p_to_state,
      qualified_use_count = use_count,
      distinct_human_count = human_count,
      workflow_count = distinct_workflow_count,
      first_used_at = earliest_use,
      experimental_started_at = case
        when p_to_state = 'experimental' then p_requested_at
        else current_structure.experimental_started_at
      end,
      verified_rollback_proof_ref = case
        when p_to_state = 'official' then p_verified_rollback_proof_ref
        else current_structure.verified_rollback_proof_ref
      end,
      last_transition_id = transition_id
  where structure_id = p_structure_id;
  perform set_config('scaler.structure_transition_context', 'off', true);

  return transition_id;
end;
$$;

alter table scaler.structure_definitions enable row level security;
alter table scaler.structure_qualified_uses enable row level security;
alter table scaler.rollback_proofs enable row level security;
alter table scaler.critical_errors enable row level security;
alter table scaler.structure_promotion_error_scope enable row level security;
alter table scaler.structure_lifecycle_fixture_cases enable row level security;

revoke all on scaler.structure_definitions from public;
revoke all on scaler.structure_qualified_uses from public;
revoke all on scaler.rollback_proofs from public;
revoke all on scaler.critical_errors from public;
revoke all on scaler.structure_promotion_error_scope from public;
revoke all on scaler.structure_lifecycle_fixture_cases from public;
revoke all on function scaler.apply_structure_lifecycle_transition(
  uuid, scaler.structure_lifecycle_state, uuid, timestamptz, uuid, text, uuid
) from public;

comment on function scaler.apply_structure_lifecycle_transition is
  'Fail-closed lifecycle gate. Every attempt appends PASS or HOLD GovernanceTransition before any state change.';
