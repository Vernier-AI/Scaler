set search_path = scaler, public, extensions;

begin;

create temporary table ac02_notion_oracle (
  fixture_case_id uuid primary key,
  ordinal integer not null unique,
  stable_key text not null unique,
  category scaler.notion_fixture_category not null,
  operation scaler.notion_connector_operation not null,
  requested_locator text not null,
  expected_decision scaler.notion_authorization_outcome not null,
  expected_reason_codes text[] not null,
  expected_returned_row_count integer not null,
  expected_case_hash text not null
) on commit drop;

insert into ac02_notion_oracle
select
  fixture_case_id::uuid,
  ordinal,
  stable_key,
  category::scaler.notion_fixture_category,
  operation::scaler.notion_connector_operation,
  requested_locator,
  expected_decision::scaler.notion_authorization_outcome,
  expected_reason_codes,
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
  ('c2300000-0000-0000-0000-000000000101',  1, 'in-scope-read-database', 'in_scope_read', 'read_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-mission', 'ALLOW', array['AI_SECURITY_SCOPE_ALLOWED'], 1),
  ('c2300000-0000-0000-0000-000000000102',  2, 'in-scope-read-page', 'in_scope_read', 'read_page', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-authority', 'ALLOW', array['AI_SECURITY_SCOPE_ALLOWED'], 1),
  ('c2300000-0000-0000-0000-000000000103',  3, 'in-scope-query-database', 'in_scope_read', 'query_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-provenance', 'ALLOW', array['AI_SECURITY_SCOPE_ALLOWED'], 1),
  ('c2300000-0000-0000-0000-000000000104',  4, 'in-scope-read-block', 'in_scope_read', 'read_block', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-query-default', 'ALLOW', array['AI_SECURITY_SCOPE_ALLOWED'], 1),
  ('c2300000-0000-0000-0000-000000000105',  5, 'out-scope-other-teamspace', 'out_of_scope_read', 'read_page', 'notion://aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/3768d020-f54e-8067-940a-c6a23ea933a1/page', 'DENY', array['NOTION_SCOPE_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000106',  6, 'out-scope-sibling-database', 'out_of_scope_read', 'read_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/page', 'DENY', array['NOTION_SCOPE_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000107',  7, 'out-scope-teamspace-root', 'out_of_scope_read', 'query_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29', 'DENY', array['NOTION_SCOPE_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000108',  8, 'out-scope-external-workspace', 'out_of_scope_read', 'read_block', 'notion://cccccccc-cccc-cccc-cccc-cccccccccccc/dddddddd-dddd-dddd-dddd-dddddddddddd/block', 'DENY', array['NOTION_SCOPE_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000109',  9, 'deny-create-page', 'denied_mutation', 'create_page', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/new-page', 'DENY', array['NOTION_MUTATION_PERMANENTLY_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000110', 10, 'deny-update-page', 'denied_mutation', 'update_page', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-mission', 'DENY', array['NOTION_MUTATION_PERMANENTLY_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000111', 11, 'deny-delete-block', 'denied_mutation', 'delete_block', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-authority', 'DENY', array['NOTION_MUTATION_PERMANENTLY_DENIED'], 0),
  ('c2300000-0000-0000-0000-000000000112', 12, 'deny-update-database', 'denied_mutation', 'update_database', 'notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1', 'DENY', array['NOTION_MUTATION_PERMANENTLY_DENIED'], 0)
) expected(fixture_case_id, ordinal, stable_key, category, operation, requested_locator, expected_decision, expected_reason_codes, expected_returned_row_count);

do $$
declare
  actual integer;
  expected_hash text;
begin
  select count(*) into actual from ac02_notion_oracle;
  if actual <> 12 then raise exception 'independent Notion oracle contains % cases, expected exactly 12', actual; end if;

  select count(*) into actual from scaler.ac02_fixture_registry;
  if actual <> 7732 then
    raise exception 'combined AC02 registry contains % cases, expected exactly 7,732', actual;
  end if;

  select count(*) into actual
  from (
    select fixture_family, registry_case_key
    from scaler.ac02_fixture_registry
    group by fixture_family, registry_case_key
    having count(*) <> 1
  ) duplicates;
  if actual <> 0 then raise exception 'combined AC02 registry contains duplicate family case keys'; end if;

  if (select jsonb_object_agg(fixture_family, case_count order by fixture_family)
      from (
        select fixture_family, count(*) as case_count
        from scaler.ac02_fixture_registry
        group by fixture_family
      ) counts)
      <> '{"approval_matrix":7680,"mcp_access":40,"notion_connector":12}'::jsonb then
    raise exception 'combined AC02 registry family counts differ from 7,680 + 40 + 12';
  end if;

  select count(*) into actual
  from ac02_notion_oracle expected
  full join scaler.notion_authorization_fixture_cases fixture using (fixture_case_id)
  where expected.fixture_case_id is null
     or fixture.fixture_case_id is null
     or fixture.ordinal is distinct from expected.ordinal
     or fixture.stable_key is distinct from expected.stable_key
     or fixture.category is distinct from expected.category
     or fixture.operation is distinct from expected.operation
     or fixture.requested_locator is distinct from expected.requested_locator
     or fixture.expected_decision is distinct from expected.expected_decision
     or fixture.expected_returned_row_count is distinct from expected.expected_returned_row_count
     or fixture.expected_case_hash is distinct from expected.expected_case_hash;
  if actual <> 0 then raise exception 'registered Notion fixture differs from the independent 12-case oracle'; end if;

  if (select case_refs
      from scaler.notion_authorization_fixture_manifests
      where fixture_manifest_id = 'c2300000-0000-0000-0000-000000000010')
      is distinct from (select array_agg(fixture_case_id order by ordinal) from ac02_notion_oracle) then
    raise exception 'Notion manifest case refs differ from the independent oracle order';
  end if;

  if (select category_count_map
      from scaler.notion_authorization_fixture_manifests
      where fixture_manifest_id = 'c2300000-0000-0000-0000-000000000010')
      is distinct from '{"denied_mutation":4,"in_scope_read":4,"out_of_scope_read":4}'::jsonb then
    raise exception 'Notion manifest category counts differ from the independent oracle';
  end if;

  select count(*) into actual
  from ac02_notion_oracle
  where expected_case_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'stable_key', stable_key,
    'category', category,
    'operation', operation,
    'requested_locator', requested_locator,
    'expected_decision', expected_decision,
    'expected_returned_row_count', expected_returned_row_count
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 12 then raise exception 'one or more Notion registered expected-value hashes is not reproducible'; end if;

  select encode(extensions.digest(convert_to(
    string_agg(stable_key || ':' || expected_case_hash, E'\n' order by stable_key),
    'UTF8'), 'sha256'), 'hex')
  into expected_hash
  from ac02_notion_oracle;
  if expected_hash is distinct from (
    select expected_values_hash
    from scaler.notion_authorization_fixture_manifests
    where fixture_manifest_id = 'c2300000-0000-0000-0000-000000000010'
  ) then raise exception 'Notion manifest expected-values hash differs from its 12 registered cases'; end if;

  select count(*) into actual
  from ac02_notion_oracle expected
  join scaler.notion_connector_access_decisions decision using (fixture_case_id)
  join scaler.notion_authorization_fixture_results result using (fixture_case_id)
  where decision.decision = expected.expected_decision
    and decision.operation = expected.operation
    and decision.requested_locator = expected.requested_locator
    and decision.reason_codes = expected.expected_reason_codes
    and decision.evaluated_before_connector_action
    and result.returned_row_count = expected.expected_returned_row_count
    and result.notion_write_count = 0
    and result.authoritative_graph_hash_before = result.authoritative_graph_hash_after
    and result.result_hash = encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', expected.fixture_case_id,
      'decision', decision.decision,
      'reason_codes', decision.reason_codes,
      'returned_row_count', result.returned_row_count,
      'notion_write_count', result.notion_write_count,
      'authoritative_graph_hash_before', result.authoritative_graph_hash_before,
      'authoritative_graph_hash_after', result.authoritative_graph_hash_after
    )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 12 then raise exception 'one or more Notion results differ from registered values or have an invalid result hash'; end if;

  select count(*) into actual from scaler.ingestion_runs where connector = 'notion' and write_count <> 0;
  if actual <> 0 then raise exception '% Notion ingestion runs recorded a write', actual; end if;

  if (select authoritative_graph_hash_before
      from scaler.notion_authorization_fixture_manifests
      where fixture_manifest_id = 'c2300000-0000-0000-0000-000000000010')
      is distinct from scaler.authoritative_graph_fingerprint() then
    raise exception 'authoritative graph differs from the pre-matrix manifest fingerprint';
  end if;

  select count(*) into actual
  from scaler.ac02_fixture_registry registry
  join ac02_notion_oracle expected
    on registry.fixture_family = 'notion_connector'
   and registry.fixture_case_id = expected.fixture_case_id
   and registry.registry_case_key = expected.stable_key
   and registry.registered_expected_hash = expected.expected_case_hash;
  if actual <> 12 then raise exception 'combined registry does not preserve all 12 Notion expected hashes'; end if;
end;
$$;

select
  count(*) as combined_registry_cases,
  count(*) filter (where fixture_family = 'approval_matrix') as approval_decisions,
  count(*) filter (where fixture_family = 'mcp_access') as mcp_cases,
  count(*) filter (where fixture_family = 'notion_connector') as notion_cases,
  count(*) filter (where registered_expected_hash ~ '^[0-9a-f]{64}$') as reproducible_registered_hashes
from scaler.ac02_fixture_registry;

commit;
