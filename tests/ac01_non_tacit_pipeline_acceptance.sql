\set ON_ERROR_STOP on

set search_path = scaler, public, extensions;

create temporary table ac01_non_tacit_corpus (
  ordinal integer primary key,
  stable_key text not null unique,
  category text not null check (category <> 'tacit'),
  payload text not null,
  expected_content_hash text,
  expected_ingestion_status scaler.run_status not null default 'succeeded',
  expected_extraction_status scaler.run_status not null default 'succeeded'
) on commit preserve rows;

insert into ac01_non_tacit_corpus (ordinal, stable_key, category, payload) values
  (1,  'blueprint-mission',       'blueprint',    'Scaler keeps PostgreSQL metadata authoritative and treats every rendered view as a projection.'),
  (2,  'blueprint-authority',     'blueprint',    'Only an authorized human governance transition can make candidate knowledge official.'),
  (3,  'blueprint-provenance',    'blueprint',    'Every accepted assertion cites an immutable capture and one or more bounded source spans.'),
  (4,  'blueprint-query-default', 'blueprint',    'Knowledge queries default to approved and currently valid assertions.'),
  (5,  'blueprint-unknown-edge',  'blueprint',    'A missing relationship is unknown unless contradictory evidence establishes falsehood.'),
  (6,  'decision-storage',        'decision',     'Immutable source bytes use private content-addressed Supabase Storage.'),
  (7,  'decision-risk-axes',      'decision',     'Confidentiality legal risk and edit restriction are independent active risk records.'),
  (8,  'decision-mcp-audit',      'decision',     'Every MCP allow or deny is recorded before any retrieval begins.'),
  (9,  'decision-notion-scope',   'decision',     'Notion ingestion is read-only and limited to the AI security Database subtree.'),
  (10, 'alternative-plan-a',      'disagreement', 'Plan A favors a compact manually curated blueprint before broad ingestion.'),
  (11, 'alternative-plan-b',      'disagreement', 'Plan B favors evidence ingestion before selecting a final blueprint structure.'),
  (12, 'minority-rationale',      'disagreement', 'A minority view warns that premature merging can erase useful disagreement.'),
  (13, 'operation-ingestion',     'operational',  'Each captured item receives its own successful ingestion identity and immutable revision.'),
  (14, 'operation-extraction',    'operational',  'Extraction validates against a closed JSON Schema and emits candidate outputs only.'),
  (15, 'operation-span-bounds',   'operational',  'UTF-8 byte spans must remain inside the referenced immutable payload.'),
  (16, 'operation-history',       'operational',  'Corrections append new revisions without rewriting prior evidence or decisions.'),
  (17, 'operation-graph-version', 'operational',  'A graph version fixes the ledger state used by downstream projections.'),
  (18, 'operation-content-hash',  'operational',  'SHA-256 content addresses make source bytes independently verifiable.');

update ac01_non_tacit_corpus
set expected_content_hash = encode(
  extensions.digest(convert_to(payload, 'UTF8'), 'sha256'),
  'hex'
);

alter table ac01_non_tacit_corpus
  alter column expected_content_hash set not null;

do $$
declare
  actual integer;
  immutable_revision_blocked boolean := false;
begin
  if (select count(*) from ac01_non_tacit_corpus) <> 18 then
    raise exception 'explicit AC01 non-tacit corpus must contain exactly 18 items';
  end if;

  if (select jsonb_object_agg(category, item_count order by category)
      from (select category, count(*) item_count from ac01_non_tacit_corpus group by category) counts)
     <> '{"blueprint":5,"decision":4,"disagreement":3,"operational":6}'::jsonb then
    raise exception 'explicit AC01 non-tacit corpus category totals differ';
  end if;

  if exists (
    select stable_key, category from ac01_non_tacit_corpus
    except
    select stable_key, category
    from scaler.fixture_cases
    where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
      and category <> 'tacit'
  ) or exists (
    select stable_key, category
    from scaler.fixture_cases
    where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
      and category <> 'tacit'
    except
    select stable_key, category from ac01_non_tacit_corpus
  ) then
    raise exception 'registered non-tacit fixture identity set differs from the explicit corpus';
  end if;

  select count(*) into actual
  from ac01_non_tacit_corpus expected
  join scaler.fixture_cases fixture
    on fixture.fixture_case_id = format(
      '90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
   and fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
   and fixture.stable_key = expected.stable_key
   and fixture.category = expected.category
   and fixture.expected_candidate_count = 1
   and fixture.expected_span_count = 1
   and fixture.expected_content_hash = expected.expected_content_hash
   and fixture.expected_ingestion_status = expected.expected_ingestion_status
   and fixture.expected_extraction_status = expected.expected_extraction_status
  join scaler.source_revisions revision
    on revision.source_revision_id = fixture.source_revision_id
   and revision.source_revision_id = format(
     '20000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
   )::uuid
   and revision.content_hash = expected.expected_content_hash
  join scaler.sources source
    on source.source_id = revision.source_id
   and source.source_system = 'notion'
   and source.read_write_direction = 'read_only'
   and revision.original_locator_snapshot = source.original_locator
  join scaler.artifact_objects payload_artifact
    on payload_artifact.artifact_object_id = revision.immutable_payload_artifact_id
   and payload_artifact.sha256 = expected.expected_content_hash
   and payload_artifact.content_address = 'sha256/' || expected.expected_content_hash
   and payload_artifact.byte_length = octet_length(expected.payload)
   and payload_artifact.storage_bucket_ref = 'knowledge-artifacts-private'
  where (
    select count(*) from scaler.ingestion_runs ingestion
    where ingestion.ingestion_run_id = revision.ingestion_run_id
      and ingestion.ingestion_run_id = format(
        '40000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
      )::uuid
      and ingestion.status = expected.expected_ingestion_status
      and ingestion.status = 'succeeded'
      and ingestion.read_count = 1
      and ingestion.write_count = 0
      and ingestion.completed_at is not null
  ) = 1
    and (
      select count(*)
      from scaler.extraction_runs extraction
      join scaler.extraction_schema_versions schema_version
        on schema_version.extraction_schema_version_id = extraction.extraction_schema_version_id
      join scaler.extraction_run_sources extraction_source
        on extraction_source.extraction_run_id = extraction.extraction_run_id
       and extraction_source.source_revision_id = revision.source_revision_id
      where extraction.ingestion_run_id = revision.ingestion_run_id
        and extraction.extraction_run_id = format(
          '50000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
        )::uuid
        and extraction.status = expected.expected_extraction_status
        and extraction.status = 'succeeded'
        and extraction.validation_error_count = 0
        and extraction.source_span_count = 1
        and extraction.completed_at is not null
        and schema_version.version = 'ac01-extraction-schema-v1'
        and schema_version.json_schema_dialect = 'https://json-schema.org/draft/2020-12/schema'
    ) = 1
    and (
      select count(*)
      from scaler.source_spans span
      where span.source_revision_id = revision.source_revision_id
        and span.source_span_id = format(
          '60000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
        )::uuid
        and span.locator_type = 'utf8_byte_offset'
        and span.start_locator = 0
        and span.end_locator = octet_length(expected.payload)
        and span.end_locator <= payload_artifact.byte_length
        and span.excerpt_hash = expected.expected_content_hash
    ) = 1
    and (
      select count(*)
      from scaler.extraction_runs extraction
      join scaler.candidate_outputs candidate
        on candidate.extraction_run_id = extraction.extraction_run_id
      join scaler.candidate_output_spans candidate_span
        on candidate_span.candidate_output_id = candidate.candidate_output_id
      join scaler.source_spans span
        on span.source_span_id = candidate_span.source_span_id
       and span.source_revision_id = revision.source_revision_id
      where extraction.ingestion_run_id = revision.ingestion_run_id
        and candidate.candidate_output_id = format(
          '70000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
        )::uuid
        and candidate.output_type = 'claim_candidate'
        and candidate.epistemic_status = 'observed'
        and candidate.governance_status = 'candidate'
        and candidate.payload = jsonb_build_object(
          'schema_version', 'ac01-candidate-v1',
          'output_type', 'claim_candidate',
          'source_span_refs', jsonb_build_array(span.source_span_id),
          'interpretation', expected.payload
        )
    ) = 1;

  if actual <> 18 then
    raise exception 'one or more non-tacit fixtures lack exact ingestion, revision, extraction, hash, status, or typed bounded span results: % of 18 matched', actual;
  end if;

  begin
    update scaler.source_revisions
    set content_hash = repeat('0', 64)
    where source_revision_id = '20000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    immutable_revision_blocked := true;
  end;
  if not immutable_revision_blocked then
    raise exception 'non-tacit SourceRevision mutation was not rejected';
  end if;
end;
$$;

select
  'PASS' as ac01_sub_ac_2,
  count(distinct revision.source_revision_id) as immutable_source_revisions,
  count(distinct ingestion.ingestion_run_id) as successful_ingestion_runs,
  count(distinct extraction.extraction_run_id) as schema_valid_extraction_runs,
  count(distinct span.source_span_id) as typed_bounded_source_spans,
  count(distinct candidate.candidate_output_id) as candidate_outputs,
  bool_and(revision.content_hash = expected.expected_content_hash) as hashes_match,
  bool_and(ingestion.status = expected.expected_ingestion_status
    and extraction.status = expected.expected_extraction_status) as statuses_match
from ac01_non_tacit_corpus expected
join scaler.fixture_cases fixture
  on fixture.fixture_case_id = format(
    '90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
  )::uuid
join scaler.source_revisions revision on revision.source_revision_id = fixture.source_revision_id
join scaler.ingestion_runs ingestion on ingestion.ingestion_run_id = revision.ingestion_run_id
join scaler.extraction_runs extraction on extraction.ingestion_run_id = ingestion.ingestion_run_id
join scaler.extraction_run_sources extraction_source
  on extraction_source.extraction_run_id = extraction.extraction_run_id
 and extraction_source.source_revision_id = revision.source_revision_id
join scaler.source_spans span on span.source_revision_id = revision.source_revision_id
join scaler.candidate_output_spans candidate_span on candidate_span.source_span_id = span.source_span_id
join scaler.candidate_outputs candidate
  on candidate.candidate_output_id = candidate_span.candidate_output_id
 and candidate.extraction_run_id = extraction.extraction_run_id;
