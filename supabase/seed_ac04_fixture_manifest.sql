set search_path = scaler, public, extensions;

begin;

create temporary table ac04_fixture_manifest (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  stable_key text not null unique
) on commit drop;

insert into ac04_fixture_manifest values
  (1, 'a4000000-0000-0000-0000-000000000101', 'temporal-as-of-history'),
  (2, 'a4000000-0000-0000-0000-000000000102', 'disagreement-and-approval-history'),
  (3, 'a4000000-0000-0000-0000-000000000103', 'plan-option-lineage'),
  (4, 'a4000000-0000-0000-0000-000000000104', 'structure-lifecycle-gates'),
  (5, 'a4000000-0000-0000-0000-000000000105', 'transitive-risk-inheritance'),
  (6, 'a4000000-0000-0000-0000-000000000106', 'dreaming-shadow-hold');

insert into scaler.governance_transitions values (
  'a4000000-0000-0000-0000-000000000001',
  'FixtureManifest:ac04-fixture-manifest-v1',
  'candidate',
  'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'f0000000-0000-0000-0000-000000000010',
  '2026-07-25T10:00:00Z',
  '2026-07-25T10:00:02Z',
  'The human owner registers the exact AC04 fixture case declaration.',
  'PASS'
);

insert into scaler.approval_votes values (
  'a4000000-0000-0000-0000-000000000002',
  'a4000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003',
  'owner',
  'approve',
  array['owner'],
  '2026-07-25T10:00:01Z',
  'The declared AC04 case identities are stable and complete for this manifest version.'
);

with declared_manifest as (
  select
    'a4000000-0000-0000-0000-000000000010'::uuid as fixture_manifest_id,
    'AC04'::text as acceptance_criterion_id,
    'ac04-fixture-manifest-v1'::text as version,
    array_agg(fixture_case_id order by ordinal) as case_refs,
    'ac04-outcome-v1'::text as expected_outcome_schema_version
  from ac04_fixture_manifest
)
insert into scaler.ac04_fixture_manifests
select
  fixture_manifest_id,
  acceptance_criterion_id,
  version,
  case_refs,
  expected_outcome_schema_version,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'acceptance_criterion_id', acceptance_criterion_id,
    'version', version,
    'case_refs', case_refs,
    'expected_outcome_schema_version', expected_outcome_schema_version
  )::text, 'UTF8'), 'sha256'), 'hex'),
  '2026-07-25T10:00:02Z',
  'a4000000-0000-0000-0000-000000000001',
  'registered'
from declared_manifest;

commit;
