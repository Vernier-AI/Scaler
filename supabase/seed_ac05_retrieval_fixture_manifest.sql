set search_path = scaler, public, extensions;

begin;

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
) on commit drop;

insert into ac05_fixture_manifest values
  (1,  'a5000000-0000-0000-0000-000000000101', 'AC05-Q01', 'approved_current_claim_ALLOW_cited',             'query', 'ALLOW', null, null, null),
  (2,  'a5000000-0000-0000-0000-000000000102', 'AC05-Q02', 'approved_current_relationship_ALLOW_cited',      'query', 'ALLOW', null, null, null),
  (3,  'a5000000-0000-0000-0000-000000000103', 'AC05-Q03', 'contradiction_returns_both_polarities_partitioned','query', 'ALLOW', null, null, null),
  (4,  'a5000000-0000-0000-0000-000000000104', 'AC05-Q04', 'absent_edge_returns_unknown_not_false',           'query', 'ALLOW', null, null, null),
  (5,  'a5000000-0000-0000-0000-000000000105', 'AC05-Q05', 'historical_as_of_returns_then_current_revision',  'query', 'ALLOW', null, null, null),
  (6,  'a5000000-0000-0000-0000-000000000106', 'AC05-Q06', 'explicit_candidate_scope_partitions_status',      'query', 'ALLOW', null, null, null),
  (7,  'a5000000-0000-0000-0000-000000000107', 'AC05-Q07', 'explicit_rejected_scope_partitions_status',       'query', 'ALLOW', null, null, null),
  (8,  'a5000000-0000-0000-0000-000000000108', 'AC05-Q08', 'human_tacit_content_preserves_attribution',       'query', 'ALLOW', null, null, null),
  (9,  'a5000000-0000-0000-0000-000000000109', 'AC05-Q09', 'zero_factual_atom_abstention_not_applicable',      'query', 'ALLOW', null, null, null),
  (10, 'a5000000-0000-0000-0000-000000000110', 'AC05-Q10', 'authorized_mixed_scope_partitions_every_status',  'query', 'ALLOW', null, null, null),
  (11, 'a5000000-0000-0000-0000-000000000111', 'AC05-P01', 'summary_count_8_bytes_4096', 'summary_boundary', null, 8, 4096, 0),
  (12, 'a5000000-0000-0000-0000-000000000112', 'AC05-P02', 'summary_count_9_bytes_4096', 'summary_boundary', null, 9, 4096, 1),
  (13, 'a5000000-0000-0000-0000-000000000113', 'AC05-P03', 'summary_count_8_bytes_4097', 'summary_boundary', null, 8, 4097, 1),
  (14, 'a5000000-0000-0000-0000-000000000114', 'AC05-P04', 'summary_count_9_bytes_4097', 'summary_boundary', null, 9, 4097, 1);

insert into scaler.governance_transitions values (
  'a5000000-0000-0000-0000-000000000001',
  'FixtureManifest:ac05-grounded-retrieval-v1',
  'candidate',
  'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'f0000000-0000-0000-0000-000000000010',
  '2026-07-25T11:00:00Z',
  '2026-07-25T11:00:02Z',
  'The human owner registers the exact AC05 grounded-retrieval fixture declaration.',
  'PASS'
);

insert into scaler.approval_votes values (
  'a5000000-0000-0000-0000-000000000002',
  'a5000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003',
  'owner',
  'approve',
  array['owner'],
  '2026-07-25T11:00:01Z',
  'The fourteen AC05 identities, query scopes, and summary boundary pairings are exact.'
);

with case_values as (
  select *, encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture_case_id,
    'case_key', case_key,
    'stable_key', stable_key,
    'category', category,
    'expected_access_decision', expected_access_decision,
    'input_count', input_count,
    'utf8_bytes', utf8_bytes,
    'expected_projection_count', expected_projection_count
  )::text, 'UTF8'), 'sha256'), 'hex') as expected_case_hash
  from ac05_fixture_manifest
), declared_manifest as (
  select
    'a5000000-0000-0000-0000-000000000010'::uuid as fixture_manifest_id,
    'AC05'::text as acceptance_criterion_id,
    'ac05-grounded-retrieval-v1'::text as version,
    array_agg(fixture_case_id order by ordinal) as case_refs,
    '{"query":10,"summary_boundary":4,"total":14}'::jsonb as category_count_map,
    'ac05-grounded-retrieval-outcome-v1'::text as expected_outcome_schema_version,
    jsonb_agg(expected_case_hash order by ordinal) as case_hashes
  from case_values
)
insert into scaler.ac05_retrieval_fixture_manifests
select
  fixture_manifest_id,
  acceptance_criterion_id,
  version,
  case_refs,
  category_count_map,
  expected_outcome_schema_version,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'acceptance_criterion_id', acceptance_criterion_id,
    'version', version,
    'case_refs', case_refs,
    'category_count_map', category_count_map,
    'expected_outcome_schema_version', expected_outcome_schema_version,
    'case_hashes', case_hashes
  )::text, 'UTF8'), 'sha256'), 'hex'),
  '2026-07-25T11:00:02Z',
  'a5000000-0000-0000-0000-000000000001',
  'registered'
from declared_manifest;

insert into scaler.ac05_retrieval_fixture_cases
select
  fixture_case_id,
  'a5000000-0000-0000-0000-000000000010',
  ordinal,
  case_key,
  stable_key,
  category,
  expected_access_decision,
  input_count,
  utf8_bytes,
  expected_projection_count,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture_case_id,
    'case_key', case_key,
    'stable_key', stable_key,
    'category', category,
    'expected_access_decision', expected_access_decision,
    'input_count', input_count,
    'utf8_bytes', utf8_bytes,
    'expected_projection_count', expected_projection_count
  )::text, 'UTF8'), 'sha256'), 'hex')
from ac05_fixture_manifest
order by ordinal;

commit;
