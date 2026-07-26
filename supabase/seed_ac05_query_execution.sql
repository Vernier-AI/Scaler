set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'a5100000-0000-0000-0000-000000000001',
  'PolicyVersion:ac05-query-execution-v1',
  'candidate',
  'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'a5100000-0000-0000-0000-000000000002',
  '2026-07-25T04:52:00Z',
  '2026-07-25T04:53:00Z',
  'CEO and CTO authorize the exact AC05 manifest scope against one immutable graph snapshot.',
  'PASS'
);

insert into scaler.approval_votes values
  (
    'a5100000-0000-0000-0000-000000000003',
    'a5100000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000001',
    'ceo',
    'approve',
    array['ceo'],
    '2026-07-25T04:52:30Z',
    'The ten manifest-driven query executions preserve governed retrieval scope.'
  ),
  (
    'a5100000-0000-0000-0000-000000000004',
    'a5100000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000002',
    'cto',
    'approve',
    array['cto'],
    '2026-07-25T04:52:40Z',
    'The authorization decision is persisted before the graph-version query starts.'
  );

insert into scaler.capability_grants values (
  'a5100000-0000-0000-0000-000000000005',
  '00000000-0000-0000-0000-000000000003',
  'query',
  jsonb_build_object(
    'fixture_manifest_id', 'a5000000-0000-0000-0000-000000000010',
    'graph_version_id', 'a0000000-0000-0000-0000-000000000007'
  ),
  'ac05_manifest_query',
  '2026-07-25T05:00:00Z',
  '2026-07-25T06:00:00Z',
  'a5100000-0000-0000-0000-000000000001',
  'a5100000-0000-0000-0000-000000000001',
  'active'
);

select scaler.execute_ac05_query_fixture_case(fixture_case_id)
from scaler.ac05_retrieval_fixture_cases
where category = 'query'
order by ordinal;

commit;
