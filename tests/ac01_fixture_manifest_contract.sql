\set ON_ERROR_STOP on

set search_path = scaler, public, extensions;

create temporary table ac01_corpus_manifest (
  ordinal integer primary key,
  stable_key text not null unique,
  category text not null,
  payload text not null,
  expected_candidate_count integer not null default 1,
  expected_span_count integer not null default 1,
  expected_content_hash text,
  expected_ingestion_status scaler.run_status not null default 'succeeded',
  expected_extraction_status scaler.run_status not null default 'succeeded'
) on commit preserve rows;

insert into ac01_corpus_manifest (ordinal, stable_key, category, payload) values
  (1,  'blueprint-mission',        'blueprint',    'Scaler keeps PostgreSQL metadata authoritative and treats every rendered view as a projection.'),
  (2,  'blueprint-authority',      'blueprint',    'Only an authorized human governance transition can make candidate knowledge official.'),
  (3,  'blueprint-provenance',     'blueprint',    'Every accepted assertion cites an immutable capture and one or more bounded source spans.'),
  (4,  'blueprint-query-default',  'blueprint',    'Knowledge queries default to approved and currently valid assertions.'),
  (5,  'blueprint-unknown-edge',   'blueprint',    'A missing relationship is unknown unless contradictory evidence establishes falsehood.'),
  (6,  'decision-storage',         'decision',     'Immutable source bytes use private content-addressed Supabase Storage.'),
  (7,  'decision-risk-axes',       'decision',     'Confidentiality legal risk and edit restriction are independent active risk records.'),
  (8,  'decision-mcp-audit',       'decision',     'Every MCP allow or deny is recorded before any retrieval begins.'),
  (9,  'decision-notion-scope',    'decision',     'Notion ingestion is read-only and limited to the AI security Database subtree.'),
  (10, 'alternative-plan-a',       'disagreement', 'Plan A favors a compact manually curated blueprint before broad ingestion.'),
  (11, 'alternative-plan-b',       'disagreement', 'Plan B favors evidence ingestion before selecting a final blueprint structure.'),
  (12, 'minority-rationale',       'disagreement', 'A minority view warns that premature merging can erase useful disagreement.'),
  (13, 'operation-ingestion',      'operational',  'Each captured item receives its own successful ingestion identity and immutable revision.'),
  (14, 'operation-extraction',     'operational',  'Extraction validates against a closed JSON Schema and emits candidate outputs only.'),
  (15, 'operation-span-bounds',    'operational',  'UTF-8 byte spans must remain inside the referenced immutable payload.'),
  (16, 'operation-history',        'operational',  'Corrections append new revisions without rewriting prior evidence or decisions.'),
  (17, 'operation-graph-version',  'operational',  'A graph version fixes the ledger state used by downstream projections.'),
  (18, 'operation-content-hash',   'operational',  'SHA-256 content addresses make source bytes independently verifiable.'),
  (19, 'tacit-escalation-signal',  'tacit',        'When a customer asks who personally owns a risky exception, escalate before promising delivery.'),
  (20, 'tacit-security-heuristic', 'tacit',        'When evidence and intuition conflict on a security boundary, preserve both and request a fresh test.');

update ac01_corpus_manifest
set expected_content_hash = encode(
  extensions.digest(convert_to(payload, 'UTF8'), 'sha256'),
  'hex'
);

alter table ac01_corpus_manifest
  alter column expected_content_hash set not null;

do $$
declare
  expected_case_refs uuid[];
  expected_category_count_map jsonb;
  expected_manifest_hash text;
  actual integer;
  manifest_update_blocked boolean := false;
  manifest_delete_blocked boolean := false;
  case_update_blocked boolean := false;
  case_delete_blocked boolean := false;
begin
  select array_agg(format('90000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid order by ordinal)
  into expected_case_refs
  from ac01_corpus_manifest;

  select jsonb_object_agg(category, item_count order by category)
  into expected_category_count_map
  from (
    select category, count(*) item_count
    from ac01_corpus_manifest
    group by category
  ) counts;

  if cardinality(expected_case_refs) <> 20 then
    raise exception 'ac01_corpus_manifest must declare exactly 20 fixture cases';
  end if;
  if expected_category_count_map <> '{"blueprint":5,"decision":4,"disagreement":3,"operational":6,"tacit":2}'::jsonb then
    raise exception 'ac01_corpus_manifest category totals differ from the AC01 contract';
  end if;

  select encode(extensions.digest(convert_to(
    jsonb_build_object(
      'acceptance_criterion_id', 'AC01',
      'version', 'ac01-corpus-v1',
      'case_refs', to_jsonb(expected_case_refs),
      'category_count_map', expected_category_count_map,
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
  ), 'sha256'), 'hex')
  into expected_manifest_hash;

  select count(*) into actual
  from scaler.fixture_manifests manifest
  where manifest.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    and manifest.acceptance_criterion_id = 'AC01'
    and manifest.version = 'ac01-corpus-v1'
    and manifest.case_refs = expected_case_refs
    and manifest.category_count_map = expected_category_count_map
    and manifest.expected_outcome_schema_version = 'ac01-outcome-v1'
    and manifest.content_hash = expected_manifest_hash
    and manifest.status = 'registered';
  if actual <> 1 then
    raise exception 'registered AC01 FixtureManifest differs from the canonical corpus declaration';
  end if;

  select count(*) into actual
  from ac01_corpus_manifest expected
  join scaler.fixture_cases fixture
    on fixture.fixture_case_id = format('90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0'))::uuid
   and fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
   and fixture.stable_key = expected.stable_key
   and fixture.category = expected.category
   and fixture.expected_candidate_count = expected.expected_candidate_count
   and fixture.expected_span_count = expected.expected_span_count
   and fixture.expected_content_hash = expected.expected_content_hash
   and fixture.expected_ingestion_status = expected.expected_ingestion_status
   and fixture.expected_extraction_status = expected.expected_extraction_status;
  if actual <> 20 then
    raise exception 'AC01 fixture cases lack complete expected category, candidate, span, hash, or status values';
  end if;

  if exists (
    select fixture_case_id
    from scaler.fixture_cases
    where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    except
    select unnest(expected_case_refs)
  ) or exists (
    select unnest(expected_case_refs)
    except
    select fixture_case_id
    from scaler.fixture_cases
    where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
  ) then
    raise exception 'AC01 FixtureManifest and registered fixture case identity sets differ';
  end if;

  begin
    update scaler.fixture_manifests
    set status = 'retired'
    where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    manifest_update_blocked := true;
  end;
  if not manifest_update_blocked then
    raise exception 'AC01 FixtureManifest update was not rejected';
  end if;

  begin
    delete from scaler.fixture_manifests
    where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    manifest_delete_blocked := true;
  end;
  if not manifest_delete_blocked then
    raise exception 'AC01 FixtureManifest delete was not rejected';
  end if;

  begin
    update scaler.fixture_cases
    set expected_candidate_count = 2
    where fixture_case_id = '90000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    case_update_blocked := true;
  end;
  if not case_update_blocked then
    raise exception 'AC01 fixture case update was not rejected';
  end if;

  begin
    delete from scaler.fixture_cases
    where fixture_case_id = '90000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    case_delete_blocked := true;
  end;
  if not case_delete_blocked then
    raise exception 'AC01 fixture case delete was not rejected';
  end if;
end;
$$;

select
  'PASS' as ac01_sub_ac_1,
  manifest.acceptance_criterion_id,
  cardinality(manifest.case_refs) as declared_items,
  manifest.category_count_map,
  count(fixture.fixture_case_id) as complete_expected_values,
  manifest.content_hash,
  manifest.status
from scaler.fixture_manifests manifest
join scaler.fixture_cases fixture using (fixture_manifest_id)
where manifest.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
group by manifest.acceptance_criterion_id, manifest.case_refs, manifest.category_count_map,
  manifest.content_hash, manifest.status;
