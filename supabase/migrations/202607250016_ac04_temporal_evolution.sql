create table scaler.claims (
  claim_id uuid primary key,
  subject_ref text not null,
  predicate text not null,
  object_ref_or_value jsonb not null,
  created_at timestamptz not null
);

create table scaler.claim_revisions (
  claim_revision_id uuid primary key,
  claim_id uuid not null references scaler.claims (claim_id),
  revision integer not null check (revision > 0),
  content jsonb not null,
  epistemic_status scaler.epistemic_status not null,
  governance_status scaler.governance_status not null,
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  source_span_refs uuid[] not null check (cardinality(source_span_refs) > 0),
  observed_at timestamptz not null,
  valid_from timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  supersedes_claim_revision_id uuid references scaler.claim_revisions (claim_revision_id),
  unique (claim_id, revision),
  unique (claim_id, valid_from),
  check (observed_at <= valid_from)
);

create table scaler.relationship_assertions (
  relationship_assertion_id uuid primary key,
  relationship_lineage_id uuid not null,
  revision integer not null check (revision > 0),
  from_ref text not null,
  predicate text not null,
  to_ref text not null,
  epistemic_status scaler.epistemic_status not null,
  governance_status scaler.governance_status not null,
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  source_span_refs uuid[] not null check (cardinality(source_span_refs) > 0),
  observed_at timestamptz not null,
  valid_from timestamptz not null,
  supersedes_relationship_assertion_id uuid references scaler.relationship_assertions (relationship_assertion_id),
  unique (relationship_lineage_id, revision),
  unique (relationship_lineage_id, valid_from),
  check (observed_at <= valid_from)
);

create view scaler.claim_revision_history as
select
  revision.*,
  lead(revision.valid_from) over (
    partition by revision.claim_id order by revision.valid_from, revision.revision
  ) as valid_to
from scaler.claim_revisions revision;

create view scaler.relationship_assertion_history as
select
  assertion.*,
  lead(assertion.valid_from) over (
    partition by assertion.relationship_lineage_id order by assertion.valid_from, assertion.revision
  ) as valid_to
from scaler.relationship_assertions assertion;

create table scaler.decision_sets (
  decision_set_id uuid primary key,
  question text not null,
  owner_actor_id uuid not null references scaler.actors (actor_id),
  status text not null check (status in ('open', 'selected', 'composed', 'closed')),
  created_at timestamptz not null
);

create table scaler.plan_options (
  option_id uuid primary key,
  decision_set_id uuid not null references scaler.decision_sets (decision_set_id),
  stable_label text not null,
  owner_actor_id uuid not null references scaler.actors (actor_id),
  created_at timestamptz not null,
  unique (decision_set_id, stable_label)
);

create table scaler.plan_option_revisions (
  option_revision_id uuid primary key,
  option_id uuid not null references scaler.plan_options (option_id),
  revision integer not null check (revision > 0),
  thesis text not null,
  process jsonb not null,
  expected_outcomes jsonb not null,
  evidence_refs uuid[] not null check (cardinality(evidence_refs) > 0),
  epistemic_status scaler.epistemic_status not null,
  governance_status scaler.governance_status not null,
  valid_from timestamptz not null,
  created_at timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  supersedes_option_revision_id uuid references scaler.plan_option_revisions (option_revision_id),
  unique (option_id, revision),
  unique (option_id, valid_from),
  check (created_at <= valid_from)
);

create view scaler.plan_option_revision_history as
select
  revision.*,
  lead(revision.valid_from) over (
    partition by revision.option_id order by revision.valid_from, revision.revision
  ) as valid_to
from scaler.plan_option_revisions revision;

create table scaler.decision_selections (
  decision_selection_id uuid primary key,
  decision_set_id uuid not null references scaler.decision_sets (decision_set_id),
  selection_kind text not null check (selection_kind in ('selected', 'composed')),
  selected_option_revision_refs uuid[] not null check (cardinality(selected_option_revision_refs) > 0),
  governance_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  graph_version_id uuid not null unique references scaler.graph_versions (graph_version_id),
  decided_at timestamptz not null,
  minority_rationale text not null check (btrim(minority_rationale) <> '')
);

create table scaler.resolution_cases (
  resolution_case_id uuid primary key,
  candidate_entity_refs text[] not null check (cardinality(candidate_entity_refs) > 1),
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  source_span_refs uuid[] not null check (cardinality(source_span_refs) > 0),
  status text not null check (status in ('open', 'merged', 'split', 'closed')),
  blocked_reason text,
  opened_at timestamptz not null,
  opened_by_actor_id uuid not null references scaler.actors (actor_id)
);

create table scaler.alias_assertions (
  alias_assertion_id uuid primary key,
  alias_text text not null,
  entity_ref text not null,
  source_revision_id uuid not null references scaler.source_revisions (source_revision_id),
  source_span_refs uuid[] not null check (cardinality(source_span_refs) > 0),
  asserted_at timestamptz not null,
  epistemic_status scaler.epistemic_status not null,
  governance_status scaler.governance_status not null
);

create table scaler.merge_split_decisions (
  resolution_decision_id uuid primary key,
  resolution_case_id uuid not null references scaler.resolution_cases (resolution_case_id),
  operation text not null check (operation in ('merge', 'split')),
  input_entity_refs text[] not null check (cardinality(input_entity_refs) > 0),
  output_entity_refs text[] not null check (cardinality(output_entity_refs) > 0),
  decided_by_actor_id uuid not null references scaler.actors (actor_id),
  decided_at timestamptz not null,
  rationale text not null,
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  governance_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  graph_version_id uuid not null unique references scaler.graph_versions (graph_version_id)
);

create table scaler.graph_entity_identities (
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  entity_ref text not null,
  canonical_entity_ref text not null,
  resolution_decision_id uuid references scaler.merge_split_decisions (resolution_decision_id),
  primary key (graph_version_id, entity_ref)
);

create table scaler.temporal_evolution_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal between 1 and 10),
  stable_key text not null unique,
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  expected_snapshot_fragment jsonb not null,
  expected_fragment_hash text not null check (expected_fragment_hash ~ '^[0-9a-f]{64}$')
);

create function scaler.validate_temporal_revision() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  lineage_id uuid;
  prior_revision integer;
  prior_valid_from timestamptz;
  prior_id uuid;
  supersedes_id uuid;
begin
  if tg_table_name = 'claim_revisions' then
    lineage_id := new.claim_id;
    supersedes_id := new.supersedes_claim_revision_id;
    select revision, valid_from, claim_revision_id
      into prior_revision, prior_valid_from, prior_id
    from scaler.claim_revisions
    where claim_id = lineage_id
    order by revision desc limit 1;
  elsif tg_table_name = 'plan_option_revisions' then
    lineage_id := new.option_id;
    supersedes_id := new.supersedes_option_revision_id;
    select revision, valid_from, option_revision_id
      into prior_revision, prior_valid_from, prior_id
    from scaler.plan_option_revisions
    where option_id = lineage_id
    order by revision desc limit 1;
  else
    lineage_id := new.relationship_lineage_id;
    supersedes_id := new.supersedes_relationship_assertion_id;
    select revision, valid_from, relationship_assertion_id
      into prior_revision, prior_valid_from, prior_id
    from scaler.relationship_assertions
    where relationship_lineage_id = lineage_id
    order by revision desc limit 1;
  end if;

  if prior_revision is null then
    if new.revision <> 1 then
      raise exception '% lineage must begin at revision 1', tg_table_name;
    end if;
    if supersedes_id is not null then
      raise exception '% first revision cannot supersede another revision', tg_table_name;
    end if;
  elsif new.revision <> prior_revision + 1 or new.valid_from <= prior_valid_from then
    raise exception '% revisions must append monotonically with increasing valid_from', tg_table_name;
  elsif supersedes_id is distinct from prior_id then
    raise exception '% must supersede the immediately prior lineage revision', tg_table_name;
  end if;
  return new;
end;
$$;

create function scaler.validate_provenance_arrays() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  revision_refs uuid[];
  span_refs uuid[];
begin
  if tg_table_name = 'plan_option_revisions' then
    revision_refs := new.evidence_refs;
    span_refs := null;
  else
    revision_refs := new.source_revision_refs;
    span_refs := new.source_span_refs;
  end if;
  if (select count(*) from scaler.source_revisions where source_revision_id = any(revision_refs))
     <> cardinality(revision_refs) then
    raise exception '% source revision references must all resolve', tg_table_name;
  end if;
  if span_refs is not null and (
    select count(*)
    from scaler.source_spans
    where source_span_id = any(span_refs) and source_revision_id = any(revision_refs)
  ) <> cardinality(span_refs) then
    raise exception '% source spans must resolve inside cited SourceRevisions', tg_table_name;
  end if;
  return new;
end;
$$;

create function scaler.validate_decision_selection() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(distinct ref) from unnest(new.selected_option_revision_refs) ref)
     <> cardinality(new.selected_option_revision_refs) then
    raise exception 'decision selection revision references must be unique';
  end if;
  if (select count(*)
      from scaler.plan_option_revisions revision
      join scaler.plan_options option on option.option_id = revision.option_id
      where revision.option_revision_id = any(new.selected_option_revision_refs)
        and option.decision_set_id = new.decision_set_id)
     <> cardinality(new.selected_option_revision_refs) then
    raise exception 'decision selection references must resolve inside its DecisionSet';
  end if;
  if new.selection_kind = 'composed' and cardinality(new.selected_option_revision_refs) < 2 then
    raise exception 'composed decision requires at least two exact option revisions';
  end if;
  return new;
end;
$$;

create function scaler.temporal_snapshot(requested_graph_version_id uuid) returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
with requested as (
  select graph_version_id, created_at
  from scaler.graph_versions
  where graph_version_id = requested_graph_version_id
), current_claims as (
  select distinct on (revision.claim_id)
    revision.claim_id, revision.claim_revision_id, revision.revision, revision.content
  from scaler.claim_revisions revision cross join requested
  where revision.valid_from <= requested.created_at
  order by revision.claim_id, revision.valid_from desc, revision.revision desc
), current_options as (
  select distinct on (revision.option_id)
    option.stable_label, revision.option_revision_id, revision.revision, revision.thesis
  from scaler.plan_option_revisions revision
  join scaler.plan_options option on option.option_id = revision.option_id
  cross join requested
  where revision.valid_from <= requested.created_at
  order by revision.option_id, revision.valid_from desc, revision.revision desc
), current_relationships as (
  select distinct on (assertion.relationship_lineage_id)
    assertion.relationship_lineage_id, assertion.relationship_assertion_id,
    assertion.revision, assertion.from_ref, assertion.predicate, assertion.to_ref
  from scaler.relationship_assertions assertion cross join requested
  where assertion.valid_from <= requested.created_at
  order by assertion.relationship_lineage_id, assertion.valid_from desc, assertion.revision desc
), selection_history as (
  select selection.decision_selection_id, selection.selection_kind,
    selection.selected_option_revision_refs, selection.minority_rationale, selection.decided_at
  from scaler.decision_selections selection
  join scaler.graph_versions version on version.graph_version_id = selection.graph_version_id
  cross join requested
  where version.created_at <= requested.created_at
  order by version.created_at, selection.decision_selection_id
), identity_map as (
  select identity.entity_ref, identity.canonical_entity_ref
  from scaler.graph_entity_identities identity
  where identity.graph_version_id = requested_graph_version_id
  order by identity.entity_ref
), aliases as (
  select alias.alias_text, alias.entity_ref
  from scaler.alias_assertions alias cross join requested
  where alias.asserted_at <= requested.created_at
  order by alias.alias_text, alias.entity_ref
), resolution_history as (
  select decision.resolution_decision_id, version.created_at as decision_graph_created_at,
    decision.operation, decision.input_entity_refs, decision.output_entity_refs
  from scaler.merge_split_decisions decision
  join scaler.graph_versions version on version.graph_version_id = decision.graph_version_id
  cross join requested
  where version.created_at <= requested.created_at
)
select jsonb_build_object(
  'graph_version_id', requested.graph_version_id,
  'claims', coalesce((select jsonb_agg(to_jsonb(current_claims) order by claim_id) from current_claims), '[]'::jsonb),
  'relationships', coalesce((select jsonb_agg(to_jsonb(current_relationships) order by relationship_lineage_id) from current_relationships), '[]'::jsonb),
  'options', coalesce((select jsonb_agg(to_jsonb(current_options) order by stable_label) from current_options), '[]'::jsonb),
  'selection_history', coalesce((select jsonb_agg(to_jsonb(selection_history) order by decided_at) from selection_history), '[]'::jsonb),
  'identity_map', coalesce((select jsonb_agg(to_jsonb(identity_map) order by entity_ref) from identity_map), '[]'::jsonb),
  'aliases', coalesce((select jsonb_agg(to_jsonb(aliases) order by alias_text) from aliases), '[]'::jsonb),
  'resolution_history', coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'operation', operation,
        'input_entity_refs', input_entity_refs,
        'output_entity_refs', output_entity_refs
      )
      order by decision_graph_created_at, resolution_decision_id
    )
    from resolution_history
  ), '[]'::jsonb)
)
from requested;
$$;

create trigger claim_revisions_validate_temporal before insert on scaler.claim_revisions
for each row execute function scaler.validate_temporal_revision();
create trigger claim_revisions_validate_provenance before insert on scaler.claim_revisions
for each row execute function scaler.validate_provenance_arrays();
create trigger relationship_assertions_validate_temporal before insert on scaler.relationship_assertions
for each row execute function scaler.validate_temporal_revision();
create trigger relationship_assertions_validate_provenance before insert on scaler.relationship_assertions
for each row execute function scaler.validate_provenance_arrays();
create trigger plan_option_revisions_validate_temporal before insert on scaler.plan_option_revisions
for each row execute function scaler.validate_temporal_revision();
create trigger plan_option_revisions_validate_provenance before insert on scaler.plan_option_revisions
for each row execute function scaler.validate_provenance_arrays();
create trigger decision_selections_validate before insert on scaler.decision_selections
for each row execute function scaler.validate_decision_selection();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'claims', 'claim_revisions', 'relationship_assertions', 'decision_sets',
    'plan_options', 'plan_option_revisions', 'decision_selections', 'resolution_cases',
    'alias_assertions', 'merge_split_decisions', 'graph_entity_identities',
    'temporal_evolution_fixture_cases'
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

comment on view scaler.claim_revision_history is 'Half-open ClaimRevision history; valid_to is derived from the immutable successor rather than written into prior evidence.';
comment on view scaler.plan_option_revision_history is 'Half-open PlanOptionRevision history with exactly one derived null-valid_to current revision per option lineage.';
comment on table scaler.graph_entity_identities is 'Materialized identity map for each historical graph version; merge and split decisions remain reversible and queryable.';
