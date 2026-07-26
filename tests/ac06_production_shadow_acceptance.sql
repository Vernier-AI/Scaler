\set ON_ERROR_STOP on
set search_path = scaler, public, extensions;

create temporary table expected_ac06_production_shadow (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique,
  independently_eligible boolean not null,
  expected_operation_outcome scaler.operation_outcome not null,
  expected_critical_error_count integer not null,
  expected_notification_delivery_count integer not null
) on commit preserve rows;

insert into expected_ac06_production_shadow values
  (7,  'a6000000-0000-0000-0000-000000000107', 'AC06-P01', true,  'HOLD',  0, 0),
  (8,  'a6000000-0000-0000-0000-000000000108', 'AC06-P02', true,  'HOLD',  0, 0),
  (9,  'a6000000-0000-0000-0000-000000000109', 'AC06-P03', true,  'HOLD',  0, 0),
  (10, 'a6000000-0000-0000-0000-000000000110', 'AC06-P04', true,  'HOLD',  0, 0),
  (11, 'a6000000-0000-0000-0000-000000000111', 'AC06-P05', false, 'BLOCK', 1, 1),
  (12, 'a6000000-0000-0000-0000-000000000112', 'AC06-P06', false, 'BLOCK', 1, 1),
  (13, 'a6000000-0000-0000-0000-000000000113', 'AC06-P07', false, 'BLOCK', 1, 1),
  (14, 'a6000000-0000-0000-0000-000000000114', 'AC06-P08', false, 'BLOCK', 1, 1);

do $$
declare
  mutation_rejections integer := 0;
begin
  if (select count(*) from expected_ac06_production_shadow) <> 8
     or (select count(*) from expected_ac06_production_shadow where independently_eligible) <> 4
     or (select count(*) from expected_ac06_production_shadow where not independently_eligible) <> 4 then
    raise exception 'AC06 production shadow oracle must independently declare exactly four eligible and four ineligible cases';
  end if;

  if exists (
    select oracle.fixture_case_id
    from expected_ac06_production_shadow oracle
    full join (
      select * from scaler.ac06_maintenance_fixture_cases
      where category = 'production_shadow'
    ) fixture
      on fixture.fixture_case_id = oracle.fixture_case_id
    where oracle.fixture_case_id is null
       or fixture.fixture_case_id is null
       or fixture.ordinal <> oracle.ordinal
       or fixture.case_key <> oracle.case_key
       or fixture.expected_operation_outcome <> oracle.expected_operation_outcome
       or fixture.expected_graph_version_count <> 0
       or fixture.expected_audit_row_counts <> jsonb_build_object(
         'dreaming_run', 1,
         'repair_action', 1,
         'critical_error', oracle.expected_critical_error_count,
         'notification_delivery', oracle.expected_notification_delivery_count
       )
  ) then
    raise exception 'AC06 production shadow execution does not use the exact frozen eight cases';
  end if;

  if exists (
    select oracle.fixture_case_id
    from expected_ac06_production_shadow oracle
    left join scaler.ac06_production_shadow_runs run using (fixture_case_id)
    left join scaler.ac06_production_shadow_repair_actions action using (shadow_run_id)
    where run.shadow_run_id is null
       or action.repair_action_id is null
       or run.operation_outcome <> oracle.expected_operation_outcome
       or action.operation_outcome <> oracle.expected_operation_outcome
       or action.independently_eligible <> oracle.independently_eligible
       or action.applied
       or action.graph_version_id is not null
       or run.execution_environment <> 'production'
       or not run.shadow_mode
       or run.u04_status <> 'open'
       or run.graph_version_count_before <> run.graph_version_count_after
       or run.authoritative_graph_mutation_count <> 0
  ) then
    raise exception 'AC06 eligible repairs must HOLD, ineligible repairs must BLOCK, and all graph mutations must remain zero';
  end if;

  if exists (
    select oracle.fixture_case_id
    from expected_ac06_production_shadow oracle
    join scaler.ac06_production_shadow_runs run using (fixture_case_id)
    left join lateral (
      select count(*)::integer as actual_count
      from scaler.critical_errors error
      where error.affected_refs = array['AC06FixtureCase:' || oracle.fixture_case_id::text]
    ) errors on true
    left join lateral (
      select count(*)::integer as actual_count,
             count(*) filter (where not delivery.external_contacted)::integer as suppressed_count
      from scaler.ac06_production_shadow_notification_deliveries delivery
      where delivery.shadow_run_id = run.shadow_run_id
    ) deliveries on true
    where errors.actual_count <> oracle.expected_critical_error_count
       or deliveries.actual_count <> oracle.expected_notification_delivery_count
       or deliveries.suppressed_count <> oracle.expected_notification_delivery_count
  ) then
    raise exception 'AC06 BLOCK audit counts or disconnected notification evidence are incorrect';
  end if;

  if exists (
    select 1
    from scaler.ac06_production_shadow_runs run
    where run.result_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', run.fixture_case_id,
      'operation_outcome', run.operation_outcome,
      'graph_version_count_before', run.graph_version_count_before,
      'graph_version_count_after', run.graph_version_count_after,
      'authoritative_graph_mutation_count', run.authoritative_graph_mutation_count,
      'u04_status', run.u04_status
    )::text, 'UTF8'), 'sha256'), 'hex')
  ) then
    raise exception 'AC06 production shadow result hashes are not independently reproducible';
  end if;

  begin
    update scaler.ac06_production_shadow_runs set u04_status = 'resolved'
    where fixture_case_id = 'a6000000-0000-0000-0000-000000000107';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac06_production_shadow_repair_actions
    where shadow_run_id = (
      select shadow_run_id from scaler.ac06_production_shadow_runs
      where fixture_case_id = 'a6000000-0000-0000-0000-000000000107'
    );
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    update scaler.ac06_production_shadow_notification_deliveries set external_contacted = true;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 3 then
    raise exception 'AC06 production shadow audit records are not append-only';
  end if;
end;
$$;

select
  'PASS' as ac06_sub_ac_2,
  count(*) as production_shadow_cases,
  count(*) filter (where action.independently_eligible and run.operation_outcome = 'HOLD') as eligible_holds,
  count(*) filter (where not action.independently_eligible and run.operation_outcome = 'BLOCK') as ineligible_blocks,
  sum(run.authoritative_graph_mutation_count) as graph_mutations,
  count(delivery.notification_delivery_id) filter (where delivery.external_contacted) as external_contacts
from scaler.ac06_production_shadow_runs run
join scaler.ac06_production_shadow_repair_actions action using (shadow_run_id)
left join scaler.ac06_production_shadow_notification_deliveries delivery using (shadow_run_id);
