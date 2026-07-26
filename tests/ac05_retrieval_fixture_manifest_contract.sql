set search_path = scaler, public, extensions;

create temporary table ac05_fixture_manifest (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique,
  stable_key text not null unique,
  category scaler.ac05_fixture_category not null,
  expected_access_decision scaler.access_decision_outcome,
  input_count integer,
  utf8_bytes integer,
  expected_projection_count integer
) on commit preserve rows;

insert into ac05_fixture_manifest values
  (1,  'a5000000-0000-0000-0000-000000000101', 'AC05-Q01', 'approved_current_claim_ALLOW_cited',              'query', 'ALLOW', null, null, null),
  (2,  'a5000000-0000-0000-0000-000000000102', 'AC05-Q02', 'approved_current_relationship_ALLOW_cited',       'query', 'ALLOW', null, null, null),
  (3,  'a5000000-0000-0000-0000-000000000103', 'AC05-Q03', 'contradiction_returns_both_polarities_partitioned','query', 'ALLOW', null, null, null),
  (4,  'a5000000-0000-0000-0000-000000000104', 'AC05-Q04', 'absent_edge_returns_unknown_not_false',            'query', 'ALLOW', null, null, null),
  (5,  'a5000000-0000-0000-0000-000000000105', 'AC05-Q05', 'historical_as_of_returns_then_current_revision',   'query', 'ALLOW', null, null, null),
  (6,  'a5000000-0000-0000-0000-000000000106', 'AC05-Q06', 'explicit_candidate_scope_partitions_status',       'query', 'ALLOW', null, null, null),
  (7,  'a5000000-0000-0000-0000-000000000107', 'AC05-Q07', 'explicit_rejected_scope_partitions_status',        'query', 'ALLOW', null, null, null),
  (8,  'a5000000-0000-0000-0000-000000000108', 'AC05-Q08', 'human_tacit_content_preserves_attribution',        'query', 'ALLOW', null, null, null),
  (9,  'a5000000-0000-0000-0000-000000000109', 'AC05-Q09', 'zero_factual_atom_abstention_not_applicable',       'query', 'ALLOW', null, null, null),
  (10, 'a5000000-0000-0000-0000-000000000110', 'AC05-Q10', 'authorized_mixed_scope_partitions_every_status',   'query', 'ALLOW', null, null, null),
  (11, 'a5000000-0000-0000-0000-000000000111', 'AC05-P01', 'summary_count_8_bytes_4096', 'summary_boundary', null, 8, 4096, 0),
  (12, 'a5000000-0000-0000-0000-000000000112', 'AC05-P02', 'summary_count_9_bytes_4096', 'summary_boundary', null, 9, 4096, 1),
  (13, 'a5000000-0000-0000-0000-000000000113', 'AC05-P03', 'summary_count_8_bytes_4097', 'summary_boundary', null, 8, 4097, 1),
  (14, 'a5000000-0000-0000-0000-000000000114', 'AC05-P04', 'summary_count_9_bytes_4097', 'summary_boundary', null, 9, 4097, 1);

do $$
declare
  actual_manifest scaler.ac05_retrieval_fixture_manifests%rowtype;
  expected_case_refs uuid[];
  expected_case_hashes jsonb;
  expected_category_count_map jsonb;
  expected_manifest_hash text;
  matched_cases integer;
  mutation_rejections integer := 0;
begin
  select * into strict actual_manifest
  from scaler.ac05_retrieval_fixture_manifests
  where fixture_manifest_id = 'a5000000-0000-0000-0000-000000000010'
    and acceptance_criterion_id = 'AC05'
    and version = 'ac05-grounded-retrieval-v1'
    and expected_outcome_schema_version = 'ac05-grounded-retrieval-outcome-v1'
    and status = 'registered';

  select array_agg(fixture_case_id order by ordinal)
  into expected_case_refs
  from ac05_fixture_manifest;

  select jsonb_build_object(
    'query', count(*) filter (where category = 'query'),
    'summary_boundary', count(*) filter (where category = 'summary_boundary'),
    'total', count(*)
  ) into expected_category_count_map
  from ac05_fixture_manifest;

  if actual_manifest.case_refs <> expected_case_refs then
    raise exception 'AC05 manifest case identities or declared ordering differ from ac05_fixture_manifest';
  end if;
  if actual_manifest.category_count_map <> expected_category_count_map then
    raise exception 'AC05 manifest category counts differ from the exact 10 query plus 4 summary contract';
  end if;

  select count(*) into matched_cases
  from ac05_fixture_manifest expected
  join scaler.ac05_retrieval_fixture_cases actual
    on actual.fixture_manifest_id = actual_manifest.fixture_manifest_id
   and actual.fixture_case_id = expected.fixture_case_id
   and actual.ordinal = expected.ordinal
   and actual.case_key = expected.case_key
   and actual.stable_key = expected.stable_key
   and actual.category = expected.category
   and actual.expected_access_decision is not distinct from expected.expected_access_decision
   and actual.input_count is not distinct from expected.input_count
   and actual.utf8_bytes is not distinct from expected.utf8_bytes
   and actual.expected_projection_count is not distinct from expected.expected_projection_count
   and actual.expected_case_hash = encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', expected.fixture_case_id,
      'case_key', expected.case_key,
      'stable_key', expected.stable_key,
      'category', expected.category,
      'expected_access_decision', expected.expected_access_decision,
      'input_count', expected.input_count,
      'utf8_bytes', expected.utf8_bytes,
      'expected_projection_count', expected.expected_projection_count
    )::text, 'UTF8'), 'sha256'), 'hex');

  if matched_cases <> 14 then
    raise exception 'AC05 exact independently declared case rows or hashes differ: matched %', matched_cases;
  end if;
  if (select count(*) from scaler.ac05_retrieval_fixture_cases
      where fixture_manifest_id = actual_manifest.fixture_manifest_id) <> 14 then
    raise exception 'AC05 manifest contains undeclared case rows';
  end if;
  if (select count(*) from scaler.ac05_retrieval_fixture_cases
      where fixture_manifest_id = actual_manifest.fixture_manifest_id
        and category = 'query' and expected_access_decision = 'ALLOW') <> 10 then
    raise exception 'AC05 must contain exactly ten ALLOW query fixtures';
  end if;
  if exists (
    select input_count, utf8_bytes, expected_projection_count from ac05_fixture_manifest where category = 'summary_boundary'
    except
    values (8, 4096, 0), (9, 4096, 1), (8, 4097, 1), (9, 4097, 1)
  ) or exists (
    values (8, 4096, 0), (9, 4096, 1), (8, 4097, 1), (9, 4097, 1)
    except
    select input_count, utf8_bytes, expected_projection_count from ac05_fixture_manifest where category = 'summary_boundary'
  ) then
    raise exception 'AC05 summary boundary input pairings differ at counts 8/9 or UTF-8 bytes 4096/4097';
  end if;

  if exists (
    select 1
    from ac05_fixture_manifest expected
    where expected.category = 'summary_boundary'
      and scaler.execute_ac05_summary_fixture_case(expected.fixture_case_id)
        <> expected.expected_projection_count
  ) then
    raise exception 'AC05 runtime summary projection policy differs from the independent four-case boundary oracle';
  end if;

  select jsonb_agg(expected_case_hash order by ordinal)
  into expected_case_hashes
  from scaler.ac05_retrieval_fixture_cases
  where fixture_manifest_id = actual_manifest.fixture_manifest_id;

  select encode(extensions.digest(convert_to(jsonb_build_object(
    'acceptance_criterion_id', 'AC05',
    'version', 'ac05-grounded-retrieval-v1',
    'case_refs', expected_case_refs,
    'category_count_map', expected_category_count_map,
    'expected_outcome_schema_version', 'ac05-grounded-retrieval-outcome-v1',
    'case_hashes', expected_case_hashes
  )::text, 'UTF8'), 'sha256'), 'hex') into expected_manifest_hash;

  if actual_manifest.content_hash <> expected_manifest_hash then
    raise exception 'AC05 manifest content hash is not reproducible from the fourteen exact cases';
  end if;

  begin
    update scaler.ac05_retrieval_fixture_cases set stable_key = stable_key || '-changed'
    where fixture_case_id = 'a5000000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac05_retrieval_fixture_cases
    where fixture_case_id = 'a5000000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    update scaler.ac05_retrieval_fixture_manifests set case_refs = case_refs[1:13]
    where fixture_manifest_id = actual_manifest.fixture_manifest_id;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac05_retrieval_fixture_manifests
    where fixture_manifest_id = actual_manifest.fixture_manifest_id;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;

  if mutation_rejections <> 4 then
    raise exception 'expected update and delete of AC05 manifest and case rows to be rejected';
  end if;
end;
$$;

select
  'PASS' as ac05_sub_ac_1,
  count(*) filter (where category = 'query') as allow_query_cases,
  count(*) filter (where category = 'summary_boundary') as summary_boundary_cases,
  manifest.content_hash,
  manifest.status
from scaler.ac05_retrieval_fixture_manifests manifest
join scaler.ac05_retrieval_fixture_cases fixture using (fixture_manifest_id)
where manifest.fixture_manifest_id = 'a5000000-0000-0000-0000-000000000010'
group by manifest.content_hash, manifest.status;
