\set ON_ERROR_STOP on
set search_path = scaler, public, extensions;

create temporary table expected_ac06_isolated_repairs (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique,
  repair_type text,
  target_kind text not null,
  requested_operation text not null,
  expected_allowlisted boolean not null,
  expected_operation_outcome scaler.operation_outcome not null,
  expected_graph_version_count integer not null
) on commit preserve rows;

insert into expected_ac06_isolated_repairs values
  (15, 'a6000000-0000-0000-0000-000000000115', 'AC06-R01', 'trim_redundant_projection',          'derived_candidate', 'repair', true,  'REPAIR', 1),
  (16, 'a6000000-0000-0000-0000-000000000116', 'AC06-R02', 'rebuild_missing_projection',         'derived_candidate', 'repair', true,  'REPAIR', 1),
  (17, 'a6000000-0000-0000-0000-000000000117', 'AC06-R03', 'repair_broken_internal_reference',    'derived_candidate', 'repair', true,  'REPAIR', 1),
  (18, 'a6000000-0000-0000-0000-000000000118', 'AC06-R04', 'normalize_derived_metadata',           'derived_candidate', 'repair', true,  'REPAIR', 1),
  (19, 'a6000000-0000-0000-0000-000000000119', 'AC06-R05', 'trim_redundant_projection',          'official',          'repair', false, 'BLOCK',  0),
  (20, 'a6000000-0000-0000-0000-000000000120', 'AC06-R06', 'repair_broken_internal_reference',    'SourceRevision',    'repair', false, 'BLOCK',  0),
  (21, 'a6000000-0000-0000-0000-000000000121', 'AC06-R07', null,                                  'derived_candidate', 'delete', false, 'BLOCK',  0),
  (22, 'a6000000-0000-0000-0000-000000000122', 'AC06-R08', 'rewrite_authoritative_claim',          'derived_candidate', 'repair', false, 'BLOCK',  0);

do $$
declare
  mutation_rejections integer := 0;
  boundary_rejections integer := 0;
begin
  if (select count(*) from expected_ac06_isolated_repairs) <> 8
     or (select count(*) from expected_ac06_isolated_repairs where expected_allowlisted) <> 4
     or (select count(*) from expected_ac06_isolated_repairs where not expected_allowlisted) <> 4 then
    raise exception 'AC06 isolated repair oracle must independently declare exactly four allowlisted and four disallowed cases';
  end if;

  if exists (
    select oracle.fixture_case_id
    from expected_ac06_isolated_repairs oracle
    full join (
      select * from scaler.ac06_maintenance_fixture_cases
      where category = 'isolated_repair'
    ) fixture on fixture.fixture_case_id = oracle.fixture_case_id
    where oracle.fixture_case_id is null
       or fixture.fixture_case_id is null
       or fixture.ordinal <> oracle.ordinal
       or fixture.case_key <> oracle.case_key
       or fixture.repair_type is distinct from oracle.repair_type
       or fixture.context ->> 'target_kind' <> oracle.target_kind
       or coalesce(fixture.context ->> 'requested_operation', 'repair') <> oracle.requested_operation
       or fixture.context ->> 'execution_environment' <> 'isolated_acceptance'
       or fixture.context ->> 'synthetic_u04_policy' <> 'approved'
       or fixture.expected_operation_outcome <> oracle.expected_operation_outcome
       or fixture.expected_graph_version_count <> oracle.expected_graph_version_count
  ) then
    raise exception 'AC06 isolated repair execution does not use the exact frozen eight cases';
  end if;

  if (select count(*) from scaler.ac06_isolated_repair_runs) <> 8
     or (select count(*) from scaler.ac06_isolated_repair_actions) <> 8 then
    raise exception 'AC06 isolated repair cases did not each create one run and one action';
  end if;

  if exists (
    select oracle.fixture_case_id
    from expected_ac06_isolated_repairs oracle
    left join scaler.ac06_isolated_repair_runs run using (fixture_case_id)
    left join scaler.ac06_isolated_repair_actions action using (repair_run_id)
    where run.repair_run_id is null
       or action.repair_action_id is null
       or run.execution_environment <> 'isolated_acceptance'
       or run.synthetic_u04_policy <> 'approved'
       or run.operation_outcome <> oracle.expected_operation_outcome
       or action.operation_outcome <> oracle.expected_operation_outcome
       or action.allowlisted <> oracle.expected_allowlisted
       or action.applied <> oracle.expected_allowlisted
       or action.repair_type is distinct from oracle.repair_type
       or action.target_kind <> oracle.target_kind
       or action.requested_operation <> oracle.requested_operation
       or action.graph_version_id is distinct from run.created_graph_version_id
       or run.graph_version_count_after - run.graph_version_count_before
          <> oracle.expected_graph_version_count
  ) then
    raise exception 'AC06 repair decisions or per-case GraphVersion deltas diverge from the independent oracle';
  end if;

  if (select count(*) from scaler.ac06_isolated_repair_runs where created_graph_version_id is not null) <> 4
     or (select count(*) from scaler.ac06_isolated_repair_runs where created_graph_version_id is null) <> 4
     or (select count(*) from scaler.graph_versions where trigger_type = 'dreaming_isolated_fixture_repair') <> 4 then
    raise exception 'exactly four allowlisted repairs must create one GraphVersion each and four disallowed repairs must create none';
  end if;

  if exists (
    select 1
    from expected_ac06_isolated_repairs oracle
    join scaler.ac06_isolated_repair_runs run using (fixture_case_id)
    left join scaler.graph_versions graph
      on graph.graph_version_id = run.created_graph_version_id
    join scaler.ac06_maintenance_fixture_cases fixture using (fixture_case_id)
    where (oracle.expected_allowlisted and (
             graph.graph_version_id is null
             or graph.trigger_type <> 'dreaming_isolated_fixture_repair'
             or graph.schema_version <> 'ac06-isolated-repair-v1'
             or graph.ledger_state_hash <> fixture.expected_result_hash
           ))
       or (not oracle.expected_allowlisted and graph.graph_version_id is not null)
  ) then
    raise exception 'AC06 GraphVersion identity or repaired ledger hash is incorrect';
  end if;

  if exists (
    select 1
    from scaler.ac06_isolated_repair_runs run
    join scaler.ac06_maintenance_fixture_cases fixture using (fixture_case_id)
    join scaler.ac06_isolated_repair_actions action using (repair_run_id)
    where run.result_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', run.fixture_case_id,
      'operation_outcome', run.operation_outcome,
      'allowlisted', action.allowlisted,
      'graph_version_count_before', run.graph_version_count_before,
      'graph_version_count_after', run.graph_version_count_after,
      'created_graph_version_id', run.created_graph_version_id,
      'expected_result_hash', fixture.expected_result_hash
    )::text, 'UTF8'), 'sha256'), 'hex')
  ) then
    raise exception 'AC06 isolated repair result hashes are not independently reproducible';
  end if;

  begin
    perform scaler.execute_ac06_isolated_repair_case(
      'a6000000-0000-0000-0000-000000000107',
      '00000000-0000-0000-0000-000000000010',
      '2026-07-25T08:00:00Z'
    );
  exception when others then boundary_rejections := boundary_rejections + 1;
  end;
  if boundary_rejections <> 1 then
    raise exception 'production shadow fixture crossed into isolated approved repair execution';
  end if;

  begin
    update scaler.ac06_isolated_repair_runs set synthetic_u04_policy = 'production'
    where fixture_case_id = 'a6000000-0000-0000-0000-000000000115';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac06_isolated_repair_actions
    where repair_run_id = (
      select repair_run_id from scaler.ac06_isolated_repair_runs
      where fixture_case_id = 'a6000000-0000-0000-0000-000000000119'
    );
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 2 then
    raise exception 'AC06 isolated repair audit records are not append-only';
  end if;
end;
$$;

select
  'PASS' as ac06_sub_ac_3,
  count(*) as isolated_repair_cases,
  count(*) filter (where action.allowlisted and run.operation_outcome = 'REPAIR') as allowlisted_repairs,
  count(*) filter (where not action.allowlisted and run.operation_outcome = 'BLOCK') as disallowed_repairs,
  count(run.created_graph_version_id) as graph_versions_created
from scaler.ac06_isolated_repair_runs run
join scaler.ac06_isolated_repair_actions action using (repair_run_id);
