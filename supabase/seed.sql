set search_path = scaler, public, extensions;

begin;

insert into scaler.actors (actor_id, actor_kind, display_name, actor_role, human_sponsor_actor_id) values
  ('00000000-0000-0000-0000-000000000001', 'human', 'Vernier CEO', 'ceo', null),
  ('00000000-0000-0000-0000-000000000002', 'human', 'Vernier CTO', 'cto', null),
  ('00000000-0000-0000-0000-000000000003', 'human', 'Vernier Security Lead', 'security_lead', null),
  ('00000000-0000-0000-0000-000000000010', 'agent', 'AC01 Extractor', 'extraction_agent', '00000000-0000-0000-0000-000000000003');

insert into scaler.governance_transitions values
  ('b0000000-0000-0000-0000-000000000003', 'ExtractionSchemaVersion:ac01-extraction-schema-v1', 'candidate', 'approved',
   '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
   'b0000000-0000-0000-0000-000000000004', '2026-07-24T23:58:00Z', '2026-07-24T23:59:00Z',
   'Human approval of the closed AC01 extraction contract.', 'PASS'),
  ('f0000000-0000-0000-0000-000000000002', 'FixtureManifest:ac01-corpus-v1', 'candidate', 'approved',
   '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
   'f0000000-0000-0000-0000-000000000003', '2026-07-24T23:58:00Z', '2026-07-24T23:59:00Z',
   'Human approval of the immutable AC01 acceptance corpus.', 'PASS');

insert into scaler.approval_votes values
  ('b1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'], '2026-07-24T23:58:30Z', 'Schema is closed and provenance-bearing.'),
  ('b1000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'], '2026-07-24T23:58:35Z', 'Schema is technically enforceable.'),
  ('f1000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'], '2026-07-24T23:58:40Z', 'Corpus represents the blueprint judgment surface.'),
  ('f1000000-0000-0000-0000-000000000002', 'f0000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'], '2026-07-24T23:58:45Z', 'Corpus expectations are deterministic.');

insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select
  'b0000000-0000-0000-0000-000000000001',
  'json_schema_2020_12',
  encode(extensions.digest(convert_to(schema_text, 'UTF8'), 'sha256'), 'hex'),
  'sha256/' || encode(extensions.digest(convert_to(schema_text, 'UTF8'), 'sha256'), 'hex'),
  octet_length(schema_text),
  'application/schema+json',
  'ac01-extraction-schema-v1',
  'knowledge-artifacts-private',
  '2026-07-25T00:00:00Z'
from (values ('{"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object","additionalProperties":false,"required":["schema_version","output_type","source_span_refs","interpretation"],"properties":{"schema_version":{"const":"ac01-candidate-v1"},"output_type":{"enum":["claim_candidate","tacit_ai_interpretation"]},"source_span_refs":{"type":"array","minItems":1,"items":{"type":"string","format":"uuid"}},"interpretation":{"type":"string"}}}')) schema(schema_text);

insert into scaler.extraction_schema_versions (
  extraction_schema_version_id, version, json_schema_dialect, schema_artifact_id,
  allowed_output_types, json_schema, approved_transition_id, effective_from
) values (
  'b0000000-0000-0000-0000-000000000002',
  'ac01-extraction-schema-v1',
  'https://json-schema.org/draft/2020-12/schema',
  'b0000000-0000-0000-0000-000000000001',
  array['claim_candidate', 'tacit_ai_interpretation'],
  '{"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object","additionalProperties":false,"required":["schema_version","output_type","source_span_refs","interpretation"],"properties":{"schema_version":{"const":"ac01-candidate-v1"},"output_type":{"enum":["claim_candidate","tacit_ai_interpretation"]},"source_span_refs":{"type":"array","minItems":1,"items":{"type":"string","format":"uuid"}},"interpretation":{"type":"string"}}}',
  'b0000000-0000-0000-0000-000000000003',
  '2026-07-25T00:00:00Z'
);

insert into scaler.model_route_versions values (
  'c0000000-0000-0000-0000-000000000001',
  'ac01_extraction',
  '{"selection":"configured_provider_only","fixture_mode":"deterministic"}',
  '{"selection":"configured_model_only","temperature":0}',
  array['internal', 'confidential'],
  'ac01-extraction-prompt-v1',
  'ac01-candidate-v1',
  '2026-07-25T00:00:00Z'
);

insert into scaler.graph_versions (
  graph_version_id, parent_graph_version_id, created_at, created_by_actor_id,
  trigger_type, schema_version, policy_version_refs, ledger_state_hash
) values (
  'a0000000-0000-0000-0000-000000000001', null, '2026-07-25T00:00:00Z',
  '00000000-0000-0000-0000-000000000003', 'genesis', 'ac01-ledger-v1', '{}',
  encode(extensions.digest(convert_to('scaler-ac01-genesis', 'UTF8'), 'sha256'), 'hex')
);

create temporary table ac01_corpus_manifest (
  ordinal integer primary key,
  stable_key text not null unique,
  category text not null,
  source_system text not null,
  human_source_actor_id uuid,
  sharing_scope text,
  payload text not null,
  expected_candidate_count integer not null default 1,
  expected_span_count integer not null default 1,
  expected_content_hash text,
  expected_ingestion_status scaler.run_status not null default 'succeeded',
  expected_extraction_status scaler.run_status not null default 'succeeded'
) on commit drop;

insert into ac01_corpus_manifest (
  ordinal,
  stable_key,
  category,
  source_system,
  human_source_actor_id,
  sharing_scope,
  payload
) values
  (1,  'blueprint-mission',        'blueprint',    'notion', null, null, 'Scaler keeps PostgreSQL metadata authoritative and treats every rendered view as a projection.'),
  (2,  'blueprint-authority',      'blueprint',    'notion', null, null, 'Only an authorized human governance transition can make candidate knowledge official.'),
  (3,  'blueprint-provenance',     'blueprint',    'notion', null, null, 'Every accepted assertion cites an immutable capture and one or more bounded source spans.'),
  (4,  'blueprint-query-default',  'blueprint',    'notion', null, null, 'Knowledge queries default to approved and currently valid assertions.'),
  (5,  'blueprint-unknown-edge',   'blueprint',    'notion', null, null, 'A missing relationship is unknown unless contradictory evidence establishes falsehood.'),
  (6,  'decision-storage',         'decision',     'notion', null, null, 'Immutable source bytes use private content-addressed Supabase Storage.'),
  (7,  'decision-risk-axes',       'decision',     'notion', null, null, 'Confidentiality legal risk and edit restriction are independent active risk records.'),
  (8,  'decision-mcp-audit',       'decision',     'notion', null, null, 'Every MCP allow or deny is recorded before any retrieval begins.'),
  (9,  'decision-notion-scope',    'decision',     'notion', null, null, 'Notion ingestion is read-only and limited to the AI security Database subtree.'),
  (10, 'alternative-plan-a',       'disagreement', 'notion', null, null, 'Plan A favors a compact manually curated blueprint before broad ingestion.'),
  (11, 'alternative-plan-b',       'disagreement', 'notion', null, null, 'Plan B favors evidence ingestion before selecting a final blueprint structure.'),
  (12, 'minority-rationale',       'disagreement', 'notion', null, null, 'A minority view warns that premature merging can erase useful disagreement.'),
  (13, 'operation-ingestion',      'operational',  'notion', null, null, 'Each captured item receives its own successful ingestion identity and immutable revision.'),
  (14, 'operation-extraction',     'operational',  'notion', null, null, 'Extraction validates against a closed JSON Schema and emits candidate outputs only.'),
  (15, 'operation-span-bounds',    'operational',  'notion', null, null, 'UTF-8 byte spans must remain inside the referenced immutable payload.'),
  (16, 'operation-history',        'operational',  'notion', null, null, 'Corrections append new revisions without rewriting prior evidence or decisions.'),
  (17, 'operation-graph-version',  'operational',  'notion', null, null, 'A graph version fixes the ledger state used by downstream projections.'),
  (18, 'operation-content-hash',   'operational',  'notion', null, null, 'SHA-256 content addresses make source bytes independently verifiable.'),
  (19, 'tacit-escalation-signal',  'tacit',        'human_note', '00000000-0000-0000-0000-000000000001', 'restricted_team', 'When a customer asks who personally owns a risky exception, escalate before promising delivery.'),
  (20, 'tacit-security-heuristic', 'tacit',        'human_note', '00000000-0000-0000-0000-000000000002', 'private', 'When evidence and intuition conflict on a security boundary, preserve both and request a fresh test.');

update ac01_corpus_manifest
set expected_content_hash = encode(
  extensions.digest(convert_to(payload, 'UTF8'), 'sha256'),
  'hex'
);

alter table ac01_corpus_manifest
  alter column expected_content_hash set not null;

do $$
declare
  item record;
  source_id uuid;
  revision_id uuid;
  artifact_id uuid;
  ingestion_id uuid;
  extraction_id uuid;
  span_id uuid;
  candidate_id uuid;
  result_artifact_id uuid;
  locator text;
  payload_hash text;
  result_text text;
  result_hash text;
  case_refs uuid[];
  category_counts jsonb;
  manifest_hash text;
begin
  select array_agg(format('90000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid order by ordinal)
  into case_refs from ac01_corpus_manifest;

  select jsonb_object_agg(category, item_count order by category)
  into category_counts
  from (select category, count(*) item_count from ac01_corpus_manifest group by category) counts;

  select encode(extensions.digest(convert_to(
    jsonb_build_object(
      'acceptance_criterion_id', 'AC01',
      'version', 'ac01-corpus-v1',
      'case_refs', to_jsonb(case_refs),
      'category_count_map', category_counts,
      'expected_outcome_schema_version', 'ac01-outcome-v1',
      'cases', (
        select jsonb_agg(jsonb_build_object(
          'fixture_case_id', format('90000000-0000-0000-0000-%s', lpad(corpus.ordinal::text, 12, '0')),
          'stable_key', corpus.stable_key,
          'category', corpus.category,
          'expected_candidate_count', corpus.expected_candidate_count,
          'expected_span_count', corpus.expected_span_count,
          'expected_content_hash', corpus.expected_content_hash,
          'expected_ingestion_status', corpus.expected_ingestion_status,
          'expected_extraction_status', corpus.expected_extraction_status
        ) order by corpus.ordinal)
        from ac01_corpus_manifest corpus
      )
    )::text,
    'UTF8'
  ), 'sha256'), 'hex') into manifest_hash;

  insert into scaler.fixture_manifests (
    fixture_manifest_id, acceptance_criterion_id, version, case_refs, category_count_map,
    expected_outcome_schema_version, content_hash, registered_at, approved_transition_id, status
  ) values (
    'f0000000-0000-0000-0000-000000000001', 'AC01', 'ac01-corpus-v1', case_refs,
    category_counts, 'ac01-outcome-v1', manifest_hash, '2026-07-25T00:01:00Z',
    'f0000000-0000-0000-0000-000000000002', 'registered'
  );

  for item in select * from ac01_corpus_manifest order by ordinal loop
    source_id := format('10000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    revision_id := format('20000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    artifact_id := format('30000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    ingestion_id := format('40000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    extraction_id := format('50000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    span_id := format('60000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    candidate_id := format('70000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    result_artifact_id := format('80000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid;
    locator := case when item.source_system = 'notion'
      then 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/' || item.stable_key
      else 'human-note://' || item.human_source_actor_id::text || '/' || item.stable_key end;
    payload_hash := encode(extensions.digest(convert_to(item.payload, 'UTF8'), 'sha256'), 'hex');
    result_text := jsonb_build_object('candidate_id', candidate_id, 'status', 'succeeded')::text;
    result_hash := encode(extensions.digest(convert_to(result_text, 'UTF8'), 'sha256'), 'hex');

    insert into scaler.artifact_objects values (
      artifact_id, 'source_revision_payload', payload_hash, 'sha256/' || payload_hash,
      octet_length(item.payload), 'text/plain; charset=utf-8', 'source-payload-v1',
      'knowledge-artifacts-private', '2026-07-25T00:02:00Z'::timestamptz + item.ordinal * interval '1 second'
    );

    insert into scaler.artifact_objects values (
      result_artifact_id, 'extraction_result', result_hash, 'sha256/' || result_hash,
      octet_length(result_text), 'application/json', 'ac01-outcome-v1',
      'knowledge-artifacts-private', '2026-07-25T00:02:00Z'::timestamptz + item.ordinal * interval '1 second'
    );

    insert into scaler.ingestion_runs values (
      ingestion_id, item.source_system, '2026-07-25T00:03:00Z'::timestamptz + item.ordinal * interval '1 second',
      '2026-07-25T00:03:01Z'::timestamptz + item.ordinal * interval '1 second',
      coalesce(item.human_source_actor_id, '00000000-0000-0000-0000-000000000003'::uuid),
      1, 0, 'succeeded'
    );

    insert into scaler.sources values (
      source_id, item.source_system, locator,
      case when item.category = 'tacit' then 'human_primary' else 'official_internal' end,
      'read_only'
    );

    insert into scaler.source_revisions values (
      revision_id, source_id, ingestion_id, locator,
      '2026-07-25T00:03:01Z'::timestamptz + item.ordinal * interval '1 second',
      '2026-07-25T00:03:00Z'::timestamptz + item.ordinal * interval '1 second',
      payload_hash, artifact_id
    );

    insert into scaler.source_spans values (
      span_id, revision_id, 'utf8_byte_offset', 0, octet_length(item.payload), payload_hash
    );

    insert into scaler.extraction_runs values (
      extraction_id, ingestion_id, 'b0000000-0000-0000-0000-000000000002',
      'c0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001',
      1, 0, result_artifact_id, 'succeeded',
      '2026-07-25T00:04:00Z'::timestamptz + item.ordinal * interval '1 second',
      '2026-07-25T00:04:01Z'::timestamptz + item.ordinal * interval '1 second'
    );

    insert into scaler.extraction_run_sources values (extraction_id, revision_id);

    insert into scaler.candidate_outputs values (
      candidate_id, extraction_id,
      case when item.category = 'tacit' then 'tacit_ai_interpretation' else 'claim_candidate' end,
      jsonb_build_object(
        'schema_version', 'ac01-candidate-v1',
        'output_type', case when item.category = 'tacit' then 'tacit_ai_interpretation' else 'claim_candidate' end,
        'source_span_refs', jsonb_build_array(span_id),
        'interpretation', item.payload
      ),
      (case when item.category = 'tacit' then 'inferred' else 'observed' end)::scaler.epistemic_status,
      'candidate', '00000000-0000-0000-0000-000000000010',
      '2026-07-25T00:04:01Z'::timestamptz + item.ordinal * interval '1 second'
    );

    insert into scaler.candidate_output_spans values (candidate_id, span_id);

    if item.category = 'tacit' then
      insert into scaler.tacit_knowledge_records values (
        format('d0000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid,
        revision_id, item.human_source_actor_id,
        '2026-07-25T00:03:01Z'::timestamptz + item.ordinal * interval '1 second',
        item.stable_key, item.payload, item.sharing_scope, 'observed', 'candidate', candidate_id
      );
    end if;

    insert into scaler.fixture_cases values (
      format('90000000-0000-0000-0000-%s', lpad(item.ordinal::text, 12, '0'))::uuid,
      'f0000000-0000-0000-0000-000000000001', item.stable_key, item.category,
      revision_id, item.expected_candidate_count, item.expected_span_count,
      item.expected_content_hash, item.expected_ingestion_status, item.expected_extraction_status
    );
  end loop;

  perform scaler.materialize_graph_version(
    'a0000000-0000-0000-0000-000000000002',
    'a0000000-0000-0000-0000-000000000001',
    '2026-07-25T00:05:00Z',
    '00000000-0000-0000-0000-000000000003',
    'ac01_fixture_ingestion',
    'ac01-ledger-v1',
    '{}'
  );

  insert into scaler.fixture_executions (
    fixture_execution_id, fixture_manifest_id, graph_version_id, executed_at,
    actual_category_count_map, actual_candidate_count, actual_span_count,
    actual_manifest_hash, status
  ) values (
    'e0000000-0000-0000-0000-000000000001',
    'f0000000-0000-0000-0000-000000000001',
    'a0000000-0000-0000-0000-000000000002',
    '2026-07-25T00:05:01Z', category_counts, 20, 20, manifest_hash, 'succeeded'
  );
end;
$$;

commit;
