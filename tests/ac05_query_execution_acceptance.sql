\set ON_ERROR_STOP on
set search_path = scaler, public, extensions;

create temporary table ac05_query_execution_oracle (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique
) on commit preserve rows;

insert into ac05_query_execution_oracle values
  (1,  'a5000000-0000-0000-0000-000000000101', 'AC05-Q01'),
  (2,  'a5000000-0000-0000-0000-000000000102', 'AC05-Q02'),
  (3,  'a5000000-0000-0000-0000-000000000103', 'AC05-Q03'),
  (4,  'a5000000-0000-0000-0000-000000000104', 'AC05-Q04'),
  (5,  'a5000000-0000-0000-0000-000000000105', 'AC05-Q05'),
  (6,  'a5000000-0000-0000-0000-000000000106', 'AC05-Q06'),
  (7,  'a5000000-0000-0000-0000-000000000107', 'AC05-Q07'),
  (8,  'a5000000-0000-0000-0000-000000000108', 'AC05-Q08'),
  (9,  'a5000000-0000-0000-0000-000000000109', 'AC05-Q09'),
  (10, 'a5000000-0000-0000-0000-000000000110', 'AC05-Q10');

do $$
declare
  actual integer;
  pre_retrieval_rejected boolean := false;
  graph_version_mutation_rejected boolean := false;
  execution_mutation_rejected boolean := false;
  decision_mutation_rejected boolean := false;
  result_mutation_rejected boolean := false;
begin
  select count(*) into actual
  from ac05_query_execution_oracle oracle
  join scaler.ac05_retrieval_fixture_cases fixture
    on fixture.fixture_case_id = oracle.fixture_case_id
   and fixture.case_key = oracle.case_key
   and fixture.ordinal = oracle.ordinal
   and fixture.fixture_manifest_id = 'a5000000-0000-0000-0000-000000000010'
   and fixture.category = 'query'
   and fixture.expected_access_decision = 'ALLOW'
  join scaler.ac05_query_fixture_results result
    on result.fixture_case_id = oracle.fixture_case_id
  join scaler.access_decisions decision
    on decision.access_decision_id = result.access_decision_id
  join scaler.query_executions execution
    on execution.query_execution_id = result.query_execution_id
   and execution.access_decision_id = decision.access_decision_id
  join scaler.graph_versions graph
    on graph.graph_version_id = result.graph_version_id
   and graph.graph_version_id = execution.graph_version_id;
  if actual <> 10 then
    raise exception 'manifest-driven query cases do not have exactly one execution chain: %', actual;
  end if;

  if (select count(*) from scaler.ac05_query_fixture_results) <> 10
    or (select count(*) from scaler.query_executions execution
        join scaler.ac05_query_fixture_results result
          on result.query_execution_id = execution.query_execution_id) <> 10
  then
    raise exception 'AC05 execution ledger contains missing or unbound fixture results';
  end if;

  select count(*) into actual
  from scaler.ac05_query_fixture_results result
  join scaler.query_executions execution
    on execution.query_execution_id = result.query_execution_id
  join scaler.graph_versions graph
    on graph.graph_version_id = result.graph_version_id
   and graph.graph_version_id = execution.graph_version_id
  cross join lateral (
    select count(*)::integer as expected_row_count
    from scaler.ac05_resolve_query_atoms(result.fixture_case_id, result.graph_version_id)
  ) resolved
  where execution.graph_version_id = result.graph_version_id
    and graph.ledger_state_hash = result.graph_version_ledger_state_hash
    and graph.schema_version = 'ac05-grounded-projection-v1'
    and execution.returned_row_count = resolved.expected_row_count;
  if actual <> 10 then
    raise exception 'QueryExecution does not use its result''s immutable GraphVersion and runtime resolver row count';
  end if;

  if (select sum(execution.returned_row_count)
      from scaler.query_executions execution
      join scaler.ac05_query_fixture_results result
        on result.query_execution_id = execution.query_execution_id) <> 13
    or (select execution.returned_row_count
        from scaler.query_executions execution
        join scaler.ac05_query_fixture_results result
          on result.query_execution_id = execution.query_execution_id
        join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
        where fixture.case_key = 'AC05-Q09') <> 0
  then
    raise exception 'runtime query resolver must return thirteen total atoms and zero for AC05-Q09';
  end if;

  select count(*) into actual
  from scaler.ac05_query_fixture_results result
  where result.result_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', result.fixture_case_id,
    'access_decision_id', result.access_decision_id,
    'query_execution_id', result.query_execution_id,
    'graph_version_id', result.graph_version_id,
    'graph_version_ledger_state_hash', result.graph_version_ledger_state_hash
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 10 then
    raise exception 'AC05 query result hashes are not reproducible from their immutable bindings';
  end if;

  select count(*) into actual
  from scaler.ac05_query_fixture_results result
  join scaler.query_executions execution
    on execution.query_execution_id = result.query_execution_id
  join scaler.access_decisions decision
    on decision.access_decision_id = result.access_decision_id
   and decision.access_decision_id = execution.access_decision_id
  where decision.request_id = execution.request_id
    and decision.decision = 'ALLOW'
    and decision.mcp_capability = 'query'
    and decision.evaluated_before_retrieval
    and decision.evaluated_at < execution.started_at
    and decision.resource_scope = jsonb_build_object(
      'fixture_manifest_id', 'a5000000-0000-0000-0000-000000000010',
      'graph_version_id', result.graph_version_id
    );
  if actual <> 10 then
    raise exception 'AccessDecision was not ALLOW before retrieval';
  end if;

  begin
    insert into scaler.query_executions values (
      'a5200000-0000-0000-0000-000000000099',
      (select request_id from scaler.access_decisions
       where access_decision_id = 'a5200000-0000-0000-0000-000000000201'),
      'a5200000-0000-0000-0000-000000000201',
      'ac05-pre-retrieval-negative-control',
      'a0000000-0000-0000-0000-000000000007',
      (select evaluated_at from scaler.access_decisions
       where access_decision_id = 'a5200000-0000-0000-0000-000000000201'),
      (select evaluated_at + interval '1 millisecond' from scaler.access_decisions
       where access_decision_id = 'a5200000-0000-0000-0000-000000000201'),
      1
    );
  exception when others then
    pre_retrieval_rejected := true;
  end;
  if not pre_retrieval_rejected then
    raise exception 'pre-retrieval enforcement did not reject a non-prior AccessDecision';
  end if;

  begin
    update scaler.graph_versions set trigger_type = 'changed'
    where graph_version_id = 'a0000000-0000-0000-0000-000000000007';
  exception when sqlstate '55000' then graph_version_mutation_rejected := true;
  end;
  begin
    update scaler.query_executions set requested_scope = 'changed'
    where query_execution_id = 'a5200000-0000-0000-0000-000000000301';
  exception when sqlstate '55000' then execution_mutation_rejected := true;
  end;
  begin
    update scaler.access_decisions set reason_codes = array['changed']
    where access_decision_id = 'a5200000-0000-0000-0000-000000000201';
  exception when sqlstate '55000' then decision_mutation_rejected := true;
  end;
  begin
    update scaler.ac05_query_fixture_results set graph_version_ledger_state_hash = repeat('0', 64)
    where fixture_case_id = 'a5000000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then result_mutation_rejected := true;
  end;

  if not (graph_version_mutation_rejected and execution_mutation_rejected
      and decision_mutation_rejected and result_mutation_rejected) then
    raise exception 'one or more immutable AC05 execution records accepted mutation';
  end if;
end;
$$;

select
  'PASS' as ac05_sub_ac_2,
  count(*) as authorized_query_executions,
  count(distinct result.graph_version_id) as immutable_graph_versions,
  count(*) filter (where decision.decision = 'ALLOW'
    and decision.evaluated_before_retrieval
    and decision.evaluated_at < execution.started_at) as prior_allow_decisions
from scaler.ac05_query_fixture_results result
join scaler.access_decisions decision
  on decision.access_decision_id = result.access_decision_id
join scaler.query_executions execution
  on execution.query_execution_id = result.query_execution_id
 and execution.access_decision_id = decision.access_decision_id;
