create type scaler.notion_connector_operation as enum (
  'read_database', 'read_page', 'query_database', 'read_block',
  'create_page', 'update_page', 'delete_block', 'update_database'
);
create type scaler.notion_fixture_category as enum ('in_scope_read', 'out_of_scope_read', 'denied_mutation');
create type scaler.notion_authorization_outcome as enum ('ALLOW', 'DENY');

create table scaler.notion_authorization_fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null check (acceptance_criterion_id = 'AC02.3.1'),
  version text not null unique,
  case_refs uuid[] not null check (cardinality(case_refs) = 12),
  category_count_map jsonb not null check (
    category_count_map = '{"denied_mutation":4,"in_scope_read":4,"out_of_scope_read":4}'::jsonb
  ),
  expected_values_hash text not null check (expected_values_hash ~ '^[0-9a-f]{64}$'),
  authoritative_graph_hash_before text not null check (authoritative_graph_hash_before ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id)
);

create table scaler.notion_authorization_fixture_cases (
  fixture_case_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.notion_authorization_fixture_manifests (fixture_manifest_id),
  ordinal integer not null check (ordinal between 1 and 12),
  stable_key text not null unique,
  category scaler.notion_fixture_category not null,
  operation scaler.notion_connector_operation not null,
  requested_locator text not null,
  expected_decision scaler.notion_authorization_outcome not null,
  expected_returned_row_count integer not null check (expected_returned_row_count in (0, 1)),
  expected_case_hash text not null check (expected_case_hash ~ '^[0-9a-f]{64}$'),
  unique (fixture_manifest_id, ordinal),
  check ((category = 'in_scope_read') = (expected_decision = 'ALLOW')),
  check ((category = 'in_scope_read') = (expected_returned_row_count = 1)),
  check ((category = 'denied_mutation') = (operation in ('create_page', 'update_page', 'delete_block', 'update_database')))
);

create table scaler.notion_connector_access_decisions (
  access_decision_id uuid primary key,
  fixture_case_id uuid not null unique references scaler.notion_authorization_fixture_cases (fixture_case_id),
  operation scaler.notion_connector_operation not null,
  requested_locator text not null,
  decision scaler.notion_authorization_outcome not null,
  reason_codes text[] not null check (cardinality(reason_codes) > 0),
  evaluated_at timestamptz not null,
  evaluated_before_connector_action boolean not null check (evaluated_before_connector_action)
);

create table scaler.notion_authorization_fixture_results (
  fixture_result_id uuid primary key,
  fixture_case_id uuid not null unique references scaler.notion_authorization_fixture_cases (fixture_case_id),
  access_decision_id uuid not null unique references scaler.notion_connector_access_decisions (access_decision_id),
  returned_row_count integer not null check (returned_row_count >= 0),
  notion_write_count integer not null check (notion_write_count = 0),
  authoritative_graph_hash_before text not null check (authoritative_graph_hash_before ~ '^[0-9a-f]{64}$'),
  authoritative_graph_hash_after text not null check (authoritative_graph_hash_after ~ '^[0-9a-f]{64}$'),
  result_hash text not null check (result_hash ~ '^[0-9a-f]{64}$'),
  executed_at timestamptz not null,
  check (authoritative_graph_hash_before = authoritative_graph_hash_after)
);

create function scaler.notion_authorize(
  requested_operation scaler.notion_connector_operation,
  requested_locator text
) returns table (decision scaler.notion_authorization_outcome, reason_codes text[])
language sql immutable strict
set search_path = ''
as $$
  select case
      when requested_operation in ('create_page', 'update_page', 'delete_block', 'update_database')
        then 'DENY'::scaler.notion_authorization_outcome
      when requested_locator = 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1'
        or requested_locator like 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/%'
        then 'ALLOW'::scaler.notion_authorization_outcome
      else 'DENY'::scaler.notion_authorization_outcome
    end,
    case
      when requested_operation in ('create_page', 'update_page', 'delete_block', 'update_database')
        then array['NOTION_MUTATION_PERMANENTLY_DENIED']
      when requested_locator = 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1'
        or requested_locator like 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/%'
        then array['AI_SECURITY_SCOPE_ALLOWED']
      else array['NOTION_SCOPE_DENIED']
    end
$$;

create function scaler.authoritative_graph_fingerprint() returns text
language sql stable
security definer
set search_path = ''
as $$
  select encode(extensions.digest(convert_to(
    jsonb_build_object(
      'actors', (select coalesce(jsonb_agg(jsonb_build_array(actor_id, actor_kind, display_name, actor_role, human_sponsor_actor_id) order by actor_id), '[]'::jsonb) from scaler.actors),
      'governance_transitions', (select coalesce(jsonb_agg(jsonb_build_array(transition_id, target_ref, from_status, to_status, operation_outcome, effective_at) order by transition_id), '[]'::jsonb) from scaler.governance_transitions),
      'approval_votes', (select coalesce(jsonb_agg(jsonb_build_array(approval_vote_id, transition_id, approver_actor_id, outcome, satisfies_requirement_keys) order by approval_vote_id), '[]'::jsonb) from scaler.approval_votes),
      'artifacts', (select coalesce(jsonb_agg(jsonb_build_array(artifact_object_id, sha256, content_address, byte_length, storage_bucket_ref) order by artifact_object_id), '[]'::jsonb) from scaler.artifact_objects),
      'ingestion_runs', (select coalesce(jsonb_agg(jsonb_build_array(ingestion_run_id, connector, read_count, write_count, status) order by ingestion_run_id), '[]'::jsonb) from scaler.ingestion_runs),
      'sources', (select coalesce(jsonb_agg(jsonb_build_array(source_id, source_system, original_locator, authority_class, read_write_direction) order by source_id), '[]'::jsonb) from scaler.sources),
      'source_revisions', (select coalesce(jsonb_agg(jsonb_build_array(source_revision_id, source_id, ingestion_run_id, original_locator_snapshot, content_hash) order by source_revision_id), '[]'::jsonb) from scaler.source_revisions),
      'source_spans', (select coalesce(jsonb_agg(jsonb_build_array(source_span_id, source_revision_id, start_locator, end_locator, excerpt_hash) order by source_span_id), '[]'::jsonb) from scaler.source_spans),
      'extraction_runs', (select coalesce(jsonb_agg(jsonb_build_array(extraction_run_id, ingestion_run_id, graph_version_before_id, result_artifact_id, status) order by extraction_run_id), '[]'::jsonb) from scaler.extraction_runs),
      'candidates', (select coalesce(jsonb_agg(jsonb_build_array(candidate_output_id, extraction_run_id, output_type, epistemic_status, governance_status) order by candidate_output_id), '[]'::jsonb) from scaler.candidate_outputs),
      'graph_versions', (select coalesce(jsonb_agg(jsonb_build_array(graph_version_id, parent_graph_version_id, ledger_state_hash) order by graph_version_id), '[]'::jsonb) from scaler.graph_versions)
    )::text,
    'UTF8'
  ), 'sha256'), 'hex')
$$;

create function scaler.execute_notion_authorization_fixture_case(requested_case_id uuid) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.notion_authorization_fixture_cases%rowtype;
  auth_result record;
  access_id uuid := scaler.fixture_uuid('notion-access:' || requested_case_id::text);
  result_id uuid := scaler.fixture_uuid('notion-result:' || requested_case_id::text);
  graph_hash_before text;
  graph_hash_after text;
  returned_rows integer := 0;
  actual_result_hash text;
begin
  select * into strict fixture
  from scaler.notion_authorization_fixture_cases
  where fixture_case_id = requested_case_id;

  graph_hash_before := scaler.authoritative_graph_fingerprint();
  select * into strict auth_result
  from scaler.notion_authorize(fixture.operation, fixture.requested_locator);

  insert into scaler.notion_connector_access_decisions values (
    access_id, fixture.fixture_case_id, fixture.operation, fixture.requested_locator,
    auth_result.decision, auth_result.reason_codes,
    '2026-07-25T03:00:00Z'::timestamptz + fixture.ordinal * interval '1 second', true
  );

  if auth_result.decision = 'ALLOW' then
    select count(*) into returned_rows
    from scaler.sources
    where source_system = 'notion' and original_locator = fixture.requested_locator;
  end if;

  graph_hash_after := scaler.authoritative_graph_fingerprint();
  actual_result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture.fixture_case_id,
    'decision', auth_result.decision,
    'reason_codes', auth_result.reason_codes,
    'returned_row_count', returned_rows,
    'notion_write_count', 0,
    'authoritative_graph_hash_before', graph_hash_before,
    'authoritative_graph_hash_after', graph_hash_after
  )::text, 'UTF8'), 'sha256'), 'hex');
  insert into scaler.notion_authorization_fixture_results values (
    result_id, fixture.fixture_case_id, access_id, returned_rows, 0,
    graph_hash_before, graph_hash_after, actual_result_hash,
    '2026-07-25T03:01:00Z'::timestamptz + fixture.ordinal * interval '1 second'
  );
end;
$$;

create trigger notion_authorization_manifests_append_only
before update or delete on scaler.notion_authorization_fixture_manifests
for each row execute function scaler.reject_mutation();

create trigger notion_authorization_cases_append_only
before update or delete on scaler.notion_authorization_fixture_cases
for each row execute function scaler.reject_mutation();

create trigger notion_connector_decisions_append_only
before update or delete on scaler.notion_connector_access_decisions
for each row execute function scaler.reject_mutation();

create trigger notion_authorization_results_append_only
before update or delete on scaler.notion_authorization_fixture_results
for each row execute function scaler.reject_mutation();
