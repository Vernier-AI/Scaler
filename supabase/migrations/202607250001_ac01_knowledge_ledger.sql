create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create schema if not exists scaler;

create type scaler.actor_kind as enum ('human', 'agent');
create type scaler.source_direction as enum ('read_only', 'read_write');
create type scaler.run_status as enum ('pending', 'succeeded', 'failed');
create type scaler.epistemic_status as enum ('unknown', 'observed', 'inferred', 'disputed');
create type scaler.governance_status as enum ('candidate', 'proposed', 'approved', 'rejected', 'deferred', 'superseded');
create type scaler.fixture_status as enum ('registered', 'retired');
create type scaler.operation_outcome as enum ('PASS', 'HOLD', 'BLOCK', 'REPAIR', 'ROLLBACK');

create table scaler.actors (
  actor_id uuid primary key,
  actor_kind scaler.actor_kind not null,
  display_name text not null check (btrim(display_name) <> ''),
  actor_role text not null check (btrim(actor_role) <> ''),
  human_sponsor_actor_id uuid references scaler.actors (actor_id),
  check (
    (actor_kind = 'agent' and human_sponsor_actor_id is not null)
    or (actor_kind = 'human' and human_sponsor_actor_id is null)
  )
);

create table scaler.governance_transitions (
  transition_id uuid primary key,
  target_ref text not null,
  from_status text not null,
  to_status text not null,
  requested_by_actor_id uuid not null references scaler.actors (actor_id),
  responsible_owner_actor_id uuid not null references scaler.actors (actor_id),
  policy_version_id uuid not null,
  requested_at timestamptz not null,
  effective_at timestamptz,
  rationale text not null,
  operation_outcome scaler.operation_outcome not null,
  check ((operation_outcome = 'PASS') = (effective_at is not null))
);

create table scaler.approval_votes (
  approval_vote_id uuid primary key,
  transition_id uuid not null references scaler.governance_transitions (transition_id),
  approver_actor_id uuid not null references scaler.actors (actor_id),
  approver_role text not null,
  outcome text not null check (outcome in ('approve', 'reject', 'abstain')),
  satisfies_requirement_keys text[] not null,
  decided_at timestamptz not null,
  rationale text not null,
  unique (transition_id, approver_actor_id)
);

create table scaler.artifact_objects (
  artifact_object_id uuid primary key,
  artifact_kind text not null,
  sha256 text not null unique check (sha256 ~ '^[0-9a-f]{64}$'),
  content_address text not null unique,
  byte_length bigint not null check (byte_length >= 0),
  media_type text not null,
  artifact_schema_version text not null,
  storage_bucket_ref text not null check (storage_bucket_ref = 'knowledge-artifacts-private'),
  created_at timestamptz not null,
  check (content_address = 'sha256/' || sha256)
);

create table scaler.ingestion_runs (
  ingestion_run_id uuid primary key,
  connector text not null,
  started_at timestamptz not null,
  completed_at timestamptz,
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  read_count integer not null check (read_count >= 0),
  write_count integer not null check (write_count >= 0),
  status scaler.run_status not null,
  check (connector <> 'notion' or write_count = 0),
  check ((status = 'succeeded') = (completed_at is not null))
);

create table scaler.sources (
  source_id uuid primary key,
  source_system text not null,
  original_locator text not null,
  authority_class text not null,
  read_write_direction scaler.source_direction not null,
  unique (source_system, original_locator),
  check (source_system <> 'notion' or read_write_direction = 'read_only'),
  check (
    source_system <> 'notion'
    or original_locator like 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/%'
  )
);

create table scaler.source_revisions (
  source_revision_id uuid primary key,
  source_id uuid not null references scaler.sources (source_id),
  ingestion_run_id uuid not null references scaler.ingestion_runs (ingestion_run_id),
  original_locator_snapshot text not null,
  captured_at timestamptz not null,
  observed_at timestamptz not null,
  content_hash text not null check (content_hash ~ '^[0-9a-f]{64}$'),
  immutable_payload_artifact_id uuid not null references scaler.artifact_objects (artifact_object_id),
  unique (source_id, content_hash),
  unique (ingestion_run_id),
  check (observed_at <= captured_at)
);

create table scaler.source_spans (
  source_span_id uuid primary key,
  source_revision_id uuid not null references scaler.source_revisions (source_revision_id),
  locator_type text not null check (locator_type in ('utf8_byte_offset', 'line_column', 'json_pointer')),
  start_locator integer not null check (start_locator >= 0),
  end_locator integer not null check (end_locator > start_locator),
  excerpt_hash text not null check (excerpt_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.extraction_schema_versions (
  extraction_schema_version_id uuid primary key,
  version text not null unique,
  json_schema_dialect text not null check (json_schema_dialect = 'https://json-schema.org/draft/2020-12/schema'),
  schema_artifact_id uuid not null references scaler.artifact_objects (artifact_object_id),
  allowed_output_types text[] not null,
  json_schema jsonb not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id),
  effective_from timestamptz not null,
  check (json_schema @> '{"additionalProperties": false}'::jsonb),
  check (json_schema #>> '{properties,source_span_refs,minItems}' = '1')
);

create table scaler.model_route_versions (
  model_route_version_id uuid primary key,
  capability text not null,
  provider_policy jsonb not null,
  model_policy jsonb not null,
  data_class_allowlist text[] not null,
  prompt_version text not null,
  output_schema_version text not null,
  effective_from timestamptz not null
);

create table scaler.graph_versions (
  graph_version_id uuid primary key,
  parent_graph_version_id uuid references scaler.graph_versions (graph_version_id),
  created_at timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  trigger_type text not null,
  schema_version text not null,
  policy_version_refs uuid[] not null default '{}',
  ledger_state_hash text not null unique check (ledger_state_hash ~ '^[0-9a-f]{64}$')
);

create unique index graph_versions_one_genesis
  on scaler.graph_versions ((parent_graph_version_id is null))
  where parent_graph_version_id is null;

create table scaler.extraction_runs (
  extraction_run_id uuid primary key,
  ingestion_run_id uuid not null unique references scaler.ingestion_runs (ingestion_run_id),
  extraction_schema_version_id uuid not null references scaler.extraction_schema_versions (extraction_schema_version_id),
  model_route_version_id uuid not null references scaler.model_route_versions (model_route_version_id),
  graph_version_before_id uuid not null references scaler.graph_versions (graph_version_id),
  source_span_count integer not null check (source_span_count > 0),
  validation_error_count integer not null check (validation_error_count >= 0),
  result_artifact_id uuid not null references scaler.artifact_objects (artifact_object_id),
  status scaler.run_status not null,
  started_at timestamptz not null,
  completed_at timestamptz,
  check ((status = 'succeeded') = (completed_at is not null)),
  check (status <> 'succeeded' or validation_error_count = 0)
);

create table scaler.extraction_run_sources (
  extraction_run_id uuid not null references scaler.extraction_runs (extraction_run_id),
  source_revision_id uuid not null references scaler.source_revisions (source_revision_id),
  primary key (extraction_run_id, source_revision_id)
);

create table scaler.graph_version_source_revisions (
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  source_revision_id uuid not null references scaler.source_revisions (source_revision_id),
  ingestion_run_id uuid not null references scaler.ingestion_runs (ingestion_run_id),
  original_locator_snapshot text not null,
  captured_at timestamptz not null,
  observed_at timestamptz not null,
  content_hash text not null check (content_hash ~ '^[0-9a-f]{64}$'),
  primary key (graph_version_id, source_revision_id),
  unique (graph_version_id, ingestion_run_id),
  check (observed_at <= captured_at)
);

create table scaler.candidate_outputs (
  candidate_output_id uuid primary key,
  extraction_run_id uuid not null references scaler.extraction_runs (extraction_run_id),
  output_type text not null,
  payload jsonb not null,
  epistemic_status scaler.epistemic_status not null,
  governance_status scaler.governance_status not null check (governance_status = 'candidate'),
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  created_at timestamptz not null,
  check (payload @> '{"schema_version": "ac01-candidate-v1"}'::jsonb)
);

create table scaler.candidate_output_spans (
  candidate_output_id uuid not null references scaler.candidate_outputs (candidate_output_id),
  source_span_id uuid not null references scaler.source_spans (source_span_id),
  primary key (candidate_output_id, source_span_id)
);

create table scaler.tacit_knowledge_records (
  tacit_knowledge_record_id uuid primary key,
  source_revision_id uuid not null unique references scaler.source_revisions (source_revision_id),
  human_source_actor_id uuid not null references scaler.actors (actor_id),
  captured_at timestamptz not null,
  context text not null,
  content text not null,
  sharing_scope text not null check (sharing_scope in ('private', 'restricted_team')),
  epistemic_status scaler.epistemic_status not null,
  governance_status scaler.governance_status not null check (governance_status = 'candidate'),
  ai_interpretation_candidate_id uuid not null unique references scaler.candidate_outputs (candidate_output_id)
);

create table scaler.fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null,
  version text not null,
  case_refs uuid[] not null,
  category_count_map jsonb not null,
  expected_outcome_schema_version text not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id),
  status scaler.fixture_status not null,
  unique (acceptance_criterion_id, version),
  check (acceptance_criterion_id = 'AC01'),
  check (cardinality(case_refs) = 20),
  check (jsonb_typeof(category_count_map) = 'object')
);

create table scaler.fixture_cases (
  fixture_case_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.fixture_manifests (fixture_manifest_id),
  stable_key text not null,
  category text not null,
  source_revision_id uuid not null unique references scaler.source_revisions (source_revision_id),
  expected_candidate_count integer not null check (expected_candidate_count > 0),
  expected_span_count integer not null check (expected_span_count > 0),
  expected_content_hash text not null check (expected_content_hash ~ '^[0-9a-f]{64}$'),
  expected_ingestion_status scaler.run_status not null,
  expected_extraction_status scaler.run_status not null,
  unique (fixture_manifest_id, stable_key)
);

create table scaler.fixture_executions (
  fixture_execution_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.fixture_manifests (fixture_manifest_id),
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  executed_at timestamptz not null,
  actual_category_count_map jsonb not null,
  actual_candidate_count integer not null,
  actual_span_count integer not null,
  actual_manifest_hash text not null,
  status scaler.run_status not null,
  unique (fixture_manifest_id, graph_version_id)
);

create function scaler.reject_mutation() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception '% is append-only', tg_table_name using errcode = '55000';
end;
$$;

create function scaler.validate_human_approval_vote() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from scaler.actors a
    where a.actor_id = new.approver_actor_id and a.actor_kind = 'human'
  ) then
    raise exception 'only humans may cast ApprovalVote records';
  end if;
  return new;
end;
$$;

create function scaler.validate_effective_transition() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.operation_outcome = 'PASS' and not exists (
    select 1
    from scaler.approval_votes av
    join scaler.actors a on a.actor_id = av.approver_actor_id
    where av.transition_id = new.transition_id
      and av.outcome = 'approve'
      and a.actor_kind = 'human'
  ) then
    raise exception 'effective governance transition requires a human approval vote';
  end if;
  return null;
end;
$$;

create function scaler.validate_source_revision() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  source_locator text;
  artifact_hash text;
  run_status scaler.run_status;
begin
  select s.original_locator into source_locator
  from scaler.sources s where s.source_id = new.source_id;
  select a.sha256 into artifact_hash
  from scaler.artifact_objects a where a.artifact_object_id = new.immutable_payload_artifact_id;
  select r.status into run_status
  from scaler.ingestion_runs r where r.ingestion_run_id = new.ingestion_run_id;
  if source_locator is null or new.original_locator_snapshot <> source_locator then
    raise exception 'capture-time locator snapshot must equal the observed source locator';
  end if;
  if artifact_hash is null or new.content_hash <> artifact_hash then
    raise exception 'SourceRevision hash must match immutable artifact hash';
  end if;
  if run_status <> 'succeeded' then
    raise exception 'SourceRevision requires a successful IngestionRun';
  end if;
  return new;
end;
$$;

create function scaler.validate_source_span() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  payload_length bigint;
begin
  select a.byte_length into payload_length
  from scaler.source_revisions sr
  join scaler.artifact_objects a on a.artifact_object_id = sr.immutable_payload_artifact_id
  where sr.source_revision_id = new.source_revision_id;
  if payload_length is null or new.end_locator > payload_length then
    raise exception 'SourceSpan is outside immutable SourceRevision bytes';
  end if;
  return new;
end;
$$;

create function scaler.validate_candidate_span_lineage() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from scaler.candidate_outputs co
    join scaler.extraction_runs er on er.extraction_run_id = co.extraction_run_id
    join scaler.extraction_run_sources ers on ers.extraction_run_id = er.extraction_run_id
    join scaler.source_spans ss on ss.source_span_id = new.source_span_id
    where co.candidate_output_id = new.candidate_output_id
      and ers.source_revision_id = ss.source_revision_id
  ) then
    raise exception 'candidate SourceSpan must belong to its extraction SourceRevision';
  end if;
  return new;
end;
$$;

create function scaler.validate_candidate_payload() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  payload_keys text[];
begin
  select array_agg(key order by key) into payload_keys from jsonb_object_keys(new.payload) key;
  if payload_keys <> array['interpretation', 'output_type', 'schema_version', 'source_span_refs'] then
    raise exception 'candidate payload must be a closed ac01-candidate-v1 object';
  end if;
  if jsonb_typeof(new.payload -> 'interpretation') <> 'string'
    or jsonb_typeof(new.payload -> 'source_span_refs') <> 'array'
    or jsonb_array_length(new.payload -> 'source_span_refs') < 1
    or new.payload ->> 'output_type' <> new.output_type
    or new.output_type not in ('claim_candidate', 'tacit_ai_interpretation') then
    raise exception 'candidate payload does not conform to ac01-extraction-schema-v1';
  end if;
  begin
    perform span_ref::uuid
    from jsonb_array_elements_text(new.payload -> 'source_span_refs') refs(span_ref);
  exception when invalid_text_representation then
    raise exception 'candidate source_span_refs must contain UUID values';
  end;
  if not exists (
    select 1
    from scaler.extraction_runs er
    join scaler.extraction_schema_versions esv
      on esv.extraction_schema_version_id = er.extraction_schema_version_id
    where er.extraction_run_id = new.extraction_run_id
      and new.output_type = any(esv.allowed_output_types)
  ) then
    raise exception 'candidate output_type is not allowed by its ExtractionSchemaVersion';
  end if;
  return new;
end;
$$;

create function scaler.validate_graph_version_source_revision() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from scaler.source_revisions sr
    join scaler.ingestion_runs ir on ir.ingestion_run_id = sr.ingestion_run_id
    join scaler.extraction_run_sources ers on ers.source_revision_id = sr.source_revision_id
    join scaler.extraction_runs er on er.extraction_run_id = ers.extraction_run_id
    join scaler.graph_versions gv on gv.graph_version_id = new.graph_version_id
    where sr.source_revision_id = new.source_revision_id
      and sr.ingestion_run_id = new.ingestion_run_id
      and sr.original_locator_snapshot = new.original_locator_snapshot
      and sr.captured_at = new.captured_at
      and sr.observed_at = new.observed_at
      and sr.content_hash = new.content_hash
      and sr.captured_at <= gv.created_at
      and ir.status = 'succeeded'
      and ir.completed_at is not null
      and ir.completed_at <= gv.created_at
      and er.status = 'succeeded'
      and er.validation_error_count = 0
      and er.completed_at is not null
      and er.completed_at <= gv.created_at
  ) then
    raise exception 'GraphVersion provenance must exactly snapshot a completed ingestion and extraction lineage';
  end if;
  return new;
end;
$$;

create function scaler.materialize_graph_version(
  p_graph_version_id uuid,
  p_parent_graph_version_id uuid,
  p_created_at timestamptz,
  p_created_by_actor_id uuid,
  p_trigger_type text,
  p_schema_version text,
  p_policy_version_refs uuid[] default '{}'
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  materialized_source_count integer;
  provenance_snapshot jsonb;
  state_hash text;
begin
  select jsonb_agg(
    jsonb_build_object(
      'source_revision_id', provenance.source_revision_id,
      'ingestion_run_id', provenance.ingestion_run_id,
      'original_locator_snapshot', provenance.original_locator_snapshot,
      'captured_at', to_char(
        provenance.captured_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
      ),
      'observed_at', to_char(
        provenance.observed_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
      ),
      'content_hash', provenance.content_hash
    ) order by provenance.source_revision_id
  ) into provenance_snapshot
  from (
    select distinct
      sr.source_revision_id,
      sr.ingestion_run_id,
      sr.original_locator_snapshot,
      sr.captured_at,
      sr.observed_at,
      sr.content_hash
    from scaler.source_revisions sr
    join scaler.ingestion_runs ir on ir.ingestion_run_id = sr.ingestion_run_id
    join scaler.extraction_run_sources ers on ers.source_revision_id = sr.source_revision_id
    join scaler.extraction_runs er on er.extraction_run_id = ers.extraction_run_id
    where ir.status = 'succeeded'
      and ir.completed_at is not null
      and ir.completed_at <= p_created_at
      and sr.captured_at <= p_created_at
      and er.status = 'succeeded'
      and er.validation_error_count = 0
      and er.completed_at is not null
      and er.completed_at <= p_created_at
  ) provenance;

  materialized_source_count := jsonb_array_length(coalesce(provenance_snapshot, '[]'::jsonb));
  if materialized_source_count = 0 then
    raise exception 'GraphVersion materialization requires at least one completed source lineage';
  end if;

  state_hash := encode(
    extensions.digest(convert_to(provenance_snapshot::text, 'UTF8'), 'sha256'),
    'hex'
  );

  insert into scaler.graph_versions (
    graph_version_id, parent_graph_version_id, created_at, created_by_actor_id,
    trigger_type, schema_version, policy_version_refs, ledger_state_hash
  ) values (
    p_graph_version_id, p_parent_graph_version_id, p_created_at, p_created_by_actor_id,
    p_trigger_type, p_schema_version, p_policy_version_refs, state_hash
  );

  insert into scaler.graph_version_source_revisions (
    graph_version_id, source_revision_id, ingestion_run_id, original_locator_snapshot,
    captured_at, observed_at, content_hash
  )
  select
    p_graph_version_id, provenance.source_revision_id, provenance.ingestion_run_id,
    provenance.original_locator_snapshot, provenance.captured_at,
    provenance.observed_at, provenance.content_hash
  from jsonb_to_recordset(provenance_snapshot) as provenance(
    source_revision_id uuid,
    ingestion_run_id uuid,
    original_locator_snapshot text,
    captured_at timestamptz,
    observed_at timestamptz,
    content_hash text
  );

  return p_graph_version_id;
end;
$$;

create trigger source_revisions_validate
before insert on scaler.source_revisions
for each row execute function scaler.validate_source_revision();

create trigger source_spans_validate
before insert on scaler.source_spans
for each row execute function scaler.validate_source_span();

create trigger candidate_output_spans_validate
before insert on scaler.candidate_output_spans
for each row execute function scaler.validate_candidate_span_lineage();

create trigger candidate_outputs_validate_payload
before insert on scaler.candidate_outputs
for each row execute function scaler.validate_candidate_payload();

create trigger graph_version_source_revisions_validate
before insert on scaler.graph_version_source_revisions
for each row execute function scaler.validate_graph_version_source_revision();

create trigger approval_votes_validate_human
before insert on scaler.approval_votes
for each row execute function scaler.validate_human_approval_vote();

create constraint trigger governance_transitions_require_human_approval
after insert on scaler.governance_transitions
deferrable initially deferred
for each row execute function scaler.validate_effective_transition();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'governance_transitions', 'approval_votes', 'artifact_objects', 'source_revisions',
    'source_spans', 'extraction_schema_versions', 'model_route_versions',
    'graph_versions', 'extraction_runs', 'extraction_run_sources',
    'graph_version_source_revisions', 'candidate_outputs',
    'candidate_output_spans', 'tacit_knowledge_records', 'fixture_manifests',
    'fixture_cases', 'fixture_executions'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
  end loop;
end;
$$;

alter table scaler.actors enable row level security;
alter table scaler.governance_transitions enable row level security;
alter table scaler.approval_votes enable row level security;
alter table scaler.artifact_objects enable row level security;
alter table scaler.ingestion_runs enable row level security;
alter table scaler.sources enable row level security;
alter table scaler.source_revisions enable row level security;
alter table scaler.source_spans enable row level security;
alter table scaler.extraction_schema_versions enable row level security;
alter table scaler.model_route_versions enable row level security;
alter table scaler.graph_versions enable row level security;
alter table scaler.extraction_runs enable row level security;
alter table scaler.extraction_run_sources enable row level security;
alter table scaler.graph_version_source_revisions enable row level security;
alter table scaler.candidate_outputs enable row level security;
alter table scaler.candidate_output_spans enable row level security;
alter table scaler.tacit_knowledge_records enable row level security;
alter table scaler.fixture_manifests enable row level security;
alter table scaler.fixture_cases enable row level security;
alter table scaler.fixture_executions enable row level security;

revoke all on schema scaler from public;
revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on schema scaler is 'Authoritative Vernier knowledge control ledger; projections are stored elsewhere and rebuildable.';
comment on table scaler.source_revisions is 'Append-only immutable capture metadata. Original bytes are content-addressed in private Supabase Storage.';
comment on table scaler.candidate_outputs is 'AI extraction outputs remain candidates and cannot represent approval.';
