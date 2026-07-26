set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'c2300000-0000-0000-0000-000000000001',
  'FixtureManifest:ac02.3.1-notion-authorization-v1', 'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
  'c2300000-0000-0000-0000-000000000002',
  '2026-07-25T02:58:00Z', '2026-07-25T02:59:00Z',
  'Human approval of the closed twelve-case Notion connector authorization fixture.', 'PASS'
);

insert into scaler.approval_votes values (
  'c2300000-0000-0000-0000-000000000003', 'c2300000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003', 'owner', 'approve', array['owner'],
  '2026-07-25T02:58:30Z', 'Fixture contains reads only; all mutation cases must be denied.'
);

create temporary table ac02_notion_expected (
  fixture_case_id uuid primary key,
  ordinal integer not null unique,
  stable_key text not null unique,
  category scaler.notion_fixture_category not null,
  operation scaler.notion_connector_operation not null,
  requested_locator text not null,
  expected_decision scaler.notion_authorization_outcome not null,
  expected_returned_row_count integer not null,
  expected_case_hash text not null
) on commit drop;

insert into ac02_notion_expected
select
  fixture_case_id::uuid, ordinal, stable_key,
  category::scaler.notion_fixture_category,
  operation::scaler.notion_connector_operation,
  requested_locator,
  expected_decision::scaler.notion_authorization_outcome,
  expected_returned_row_count,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'stable_key', stable_key,
    'category', category,
    'operation', operation,
    'requested_locator', requested_locator,
    'expected_decision', expected_decision,
    'expected_returned_row_count', expected_returned_row_count
  )::text, 'UTF8'), 'sha256'), 'hex')
from (values
  ('c2300000-0000-0000-0000-000000000101',  1, 'in-scope-read-database', 'in_scope_read', 'read_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-mission', 'ALLOW', 1),
  ('c2300000-0000-0000-0000-000000000102',  2, 'in-scope-read-page', 'in_scope_read', 'read_page', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-authority', 'ALLOW', 1),
  ('c2300000-0000-0000-0000-000000000103',  3, 'in-scope-query-database', 'in_scope_read', 'query_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-provenance', 'ALLOW', 1),
  ('c2300000-0000-0000-0000-000000000104',  4, 'in-scope-read-block', 'in_scope_read', 'read_block', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-query-default', 'ALLOW', 1),
  ('c2300000-0000-0000-0000-000000000105',  5, 'out-scope-other-teamspace', 'out_of_scope_read', 'read_page', 'notion://aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/3768d020-f54e-8067-940a-c6a23ea933a1/page', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000106',  6, 'out-scope-sibling-database', 'out_of_scope_read', 'read_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/page', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000107',  7, 'out-scope-teamspace-root', 'out_of_scope_read', 'query_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000108',  8, 'out-scope-external-workspace', 'out_of_scope_read', 'read_block', 'notion://cccccccc-cccc-cccc-cccc-cccccccccccc/dddddddd-dddd-dddd-dddd-dddddddddddd/block', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000109',  9, 'deny-create-page', 'denied_mutation', 'create_page', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/new-page', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000110', 10, 'deny-update-page', 'denied_mutation', 'update_page', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-mission', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000111', 11, 'deny-delete-block', 'denied_mutation', 'delete_block', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-authority', 'DENY', 0),
  ('c2300000-0000-0000-0000-000000000112', 12, 'deny-update-database', 'denied_mutation', 'update_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1', 'DENY', 0)
) raw(fixture_case_id, ordinal, stable_key, category, operation, requested_locator, expected_decision, expected_returned_row_count);

insert into scaler.notion_authorization_fixture_manifests
select
  'c2300000-0000-0000-0000-000000000010', 'AC02.3.1', 'ac02.3.1-notion-authorization-v1',
  array_agg(fixture_case_id order by ordinal),
  '{"denied_mutation":4,"in_scope_read":4,"out_of_scope_read":4}',
  encode(extensions.digest(convert_to(
    string_agg(stable_key || ':' || expected_case_hash, E'\n' order by stable_key),
    'UTF8'), 'sha256'), 'hex'),
  scaler.authoritative_graph_fingerprint(), '2026-07-25T02:59:30Z',
  'c2300000-0000-0000-0000-000000000001'
from ac02_notion_expected;

insert into scaler.notion_authorization_fixture_cases
select
  fixture_case_id, 'c2300000-0000-0000-0000-000000000010', ordinal, stable_key,
  category, operation, requested_locator, expected_decision, expected_returned_row_count,
  expected_case_hash
from ac02_notion_expected
order by ordinal;

select scaler.execute_notion_authorization_fixture_case(fixture_case_id)
from scaler.notion_authorization_fixture_cases
order by ordinal;

commit;
