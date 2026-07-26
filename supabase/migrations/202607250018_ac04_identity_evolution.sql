create table scaler.identity_evolution_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal between 1 and 6),
  graph_version_id uuid not null unique references scaler.graph_versions (graph_version_id),
  expected_identity_map jsonb not null check (jsonb_typeof(expected_identity_map) = 'array'),
  expected_alias_history jsonb not null check (jsonb_typeof(expected_alias_history) = 'array'),
  expected_resolution_history jsonb not null check (jsonb_typeof(expected_resolution_history) = 'array'),
  expected_state_hash text not null check (expected_state_hash ~ '^[0-9a-f]{64}$')
);

create function scaler.validate_merge_split_decision() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  candidate_refs text[];
begin
  if not exists (
    select 1
    from scaler.actors actor
    where actor.actor_id = new.decided_by_actor_id
      and actor.actor_kind = 'human'
  ) then
    raise exception 'merge and split decisions require a human resolver';
  end if;

  if not exists (
    select 1
    from scaler.governance_transitions transition
    where transition.transition_id = new.governance_transition_id
      and transition.operation_outcome = 'PASS'
      and transition.effective_at is not null
      and transition.effective_at = new.decided_at
  ) then
    raise exception 'merge and split decisions require an effective PASS GovernanceTransition';
  end if;

  if not exists (
    select 1
    from scaler.graph_versions version
    where version.graph_version_id = new.graph_version_id
      and version.created_at = new.decided_at
  ) then
    raise exception 'merge and split decisions must be pinned to their effective GraphVersion';
  end if;

  select resolution.candidate_entity_refs into candidate_refs
  from scaler.resolution_cases resolution
  where resolution.resolution_case_id = new.resolution_case_id;

  if cardinality(array(select distinct ref from unnest(new.input_entity_refs) ref))
       <> cardinality(new.input_entity_refs)
     or cardinality(array(select distinct ref from unnest(new.output_entity_refs) ref))
       <> cardinality(new.output_entity_refs) then
    raise exception 'merge and split entity references must be unique';
  end if;

  if exists (
    select 1
    from unnest(new.input_entity_refs || new.output_entity_refs) ref
    where not (ref = any(candidate_refs))
  ) then
    raise exception 'merge and split decisions must stay inside the ResolutionCase';
  end if;

  if (new.operation = 'merge'
      and (cardinality(new.input_entity_refs) < 2 or cardinality(new.output_entity_refs) <> 1))
     or (new.operation = 'split'
      and (cardinality(new.input_entity_refs) <> 1 or cardinality(new.output_entity_refs) < 2)) then
    raise exception 'merge requires many-to-one and split requires one-to-many identity refs';
  end if;

  if exists (
    select 1
    from scaler.merge_split_decisions prior
    where prior.resolution_case_id = new.resolution_case_id
      and prior.decided_at >= new.decided_at
  ) then
    raise exception 'resolution decisions must append in effective-time order';
  end if;

  if (select count(*)
      from scaler.source_revisions revision
      where revision.source_revision_id = any(new.source_revision_refs))
     <> cardinality(new.source_revision_refs) then
    raise exception 'merge and split decisions require resolved SourceRevisions';
  end if;

  return new;
end;
$$;

create trigger merge_split_decisions_validate
before insert on scaler.merge_split_decisions
for each row execute function scaler.validate_merge_split_decision();

create trigger identity_evolution_fixture_cases_reject_mutation
before update or delete on scaler.identity_evolution_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.identity_evolution_fixture_cases enable row level security;
revoke all on scaler.identity_evolution_fixture_cases from public;
revoke all on function scaler.validate_merge_split_decision() from public;

comment on table scaler.identity_evolution_fixture_cases is
  'Immutable exact identity, alias, and resolution-history oracle for every AC04 historical GraphVersion.';
comment on function scaler.validate_merge_split_decision() is
  'Fails closed unless an append-only merge or split is an effective, human-authored, source-grounded resolution pinned to one GraphVersion.';
