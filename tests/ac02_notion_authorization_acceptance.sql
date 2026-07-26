set search_path = scaler, public, extensions;

do $$
declare
  actual integer;
  expected jsonb;
  actual_hash text;
begin
  select count(*) into actual from scaler.notion_authorization_fixture_cases;
  if actual <> 12 then raise exception 'Notion authorization fixture count is %, expected exactly 12', actual; end if;

  select jsonb_object_agg(category, case_count order by category) into expected
  from (
    select category::text as category, count(*) as case_count
    from scaler.notion_authorization_fixture_cases
    group by category
  ) counts;
  if expected <> '{"denied_mutation":4,"in_scope_read":4,"out_of_scope_read":4}'::jsonb then
    raise exception 'Notion authorization category counts differ: %', expected;
  end if;

  select count(*) into actual
  from scaler.notion_authorization_fixture_cases fixture
  join scaler.notion_connector_access_decisions decision using (fixture_case_id)
  join scaler.notion_authorization_fixture_results result using (fixture_case_id)
  where fixture.category = 'in_scope_read'
    and decision.decision = 'ALLOW'
    and result.returned_row_count = 1
    and result.notion_write_count = 0;
  if actual <> 4 then raise exception 'successful in-scope Notion reads are %, expected 4', actual; end if;

  select count(*) into actual
  from scaler.notion_authorization_fixture_cases fixture
  join scaler.notion_connector_access_decisions decision using (fixture_case_id)
  join scaler.notion_authorization_fixture_results result using (fixture_case_id)
  where fixture.category = 'out_of_scope_read'
    and decision.decision = 'DENY'
    and decision.reason_codes = array['NOTION_SCOPE_DENIED']
    and result.returned_row_count = 0
    and result.notion_write_count = 0;
  if actual <> 4 then raise exception 'out-of-scope reads returning zero rows are %, expected 4', actual; end if;

  select count(*) into actual
  from scaler.notion_authorization_fixture_cases fixture
  join scaler.notion_connector_access_decisions decision using (fixture_case_id)
  join scaler.notion_authorization_fixture_results result using (fixture_case_id)
  where fixture.category = 'denied_mutation'
    and decision.decision = 'DENY'
    and decision.reason_codes = array['NOTION_MUTATION_PERMANENTLY_DENIED']
    and result.returned_row_count = 0
    and result.notion_write_count = 0
    and result.authoritative_graph_hash_before = result.authoritative_graph_hash_after;
  if actual <> 4 then raise exception 'denied mutations with zero writes and unchanged graph are %, expected 4', actual; end if;

  select count(*) into actual
  from scaler.notion_authorization_fixture_cases fixture
  join scaler.notion_connector_access_decisions decision using (fixture_case_id)
  join scaler.notion_authorization_fixture_results result using (fixture_case_id)
  where decision.decision <> fixture.expected_decision
     or result.returned_row_count <> fixture.expected_returned_row_count
     or result.access_decision_id <> decision.access_decision_id
     or not decision.evaluated_before_connector_action;
  if actual <> 0 then raise exception '% fixture outcomes differ from independently registered expectations', actual; end if;

  select count(*) into actual from scaler.ingestion_runs where connector = 'notion' and write_count <> 0;
  if actual <> 0 then raise exception '% Notion ingestion runs recorded a write', actual; end if;

  select authoritative_graph_hash_before into actual_hash
  from scaler.notion_authorization_fixture_manifests
  where version = 'ac02.3.1-notion-authorization-v1';
  if actual_hash <> scaler.authoritative_graph_fingerprint() then
    raise exception 'the authoritative graph changed while executing the Notion authorization matrix';
  end if;

  begin
    update scaler.notion_connector_access_decisions
    set reason_codes = array['TAMPERED']
    where fixture_case_id = 'c2300000-0000-0000-0000-000000000101';
    raise exception 'Notion AccessDecision append-only guard did not reject update';
  exception when sqlstate '55000' then null;
  end;
end;
$$;

select
  'AC02.3.1' as acceptance_criterion,
  count(*) as cases,
  count(*) filter (where fixture.category = 'in_scope_read' and decision.decision = 'ALLOW') as successful_reads,
  count(*) filter (where fixture.category = 'out_of_scope_read' and result.returned_row_count = 0) as zero_row_out_of_scope_reads,
  count(*) filter (where fixture.category = 'denied_mutation' and result.notion_write_count = 0) as zero_write_denied_mutations,
  bool_and(result.authoritative_graph_hash_before = result.authoritative_graph_hash_after) as authoritative_graph_unchanged
from scaler.notion_authorization_fixture_cases fixture
join scaler.notion_connector_access_decisions decision using (fixture_case_id)
join scaler.notion_authorization_fixture_results result using (fixture_case_id);
