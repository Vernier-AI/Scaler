create function scaler.assert_disjoint_calibration_scenario_sets(scenario_set_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  scenario_count integer;
begin
  if cardinality(scenario_set_ids) <> 2
    or (select count(distinct scenario_set_id)
        from unnest(scenario_set_ids) scenario_set(scenario_set_id)) <> 2 then
    raise exception 'calibration scenario sets overlap by stable key or normalized content';
  end if;

  select count(*) into scenario_count
  from scaler.scenarios scenario
  where scenario.scenario_set_version_id = any(scenario_set_ids);

  if scenario_count <> 48
    or exists (
      select 1
      from scaler.scenarios first_scenario
      join scaler.scenarios second_scenario
        on first_scenario.scenario_set_version_id < second_scenario.scenario_set_version_id
       and first_scenario.scenario_set_version_id = any(scenario_set_ids)
       and second_scenario.scenario_set_version_id = any(scenario_set_ids)
       and (
         first_scenario.stable_key = second_scenario.stable_key
         or lower(regexp_replace(btrim(first_scenario.case_content), '\s+', ' ', 'g'))
            = lower(regexp_replace(btrim(second_scenario.case_content), '\s+', ' ', 'g'))
       )
    ) then
    raise exception 'calibration scenario sets overlap by stable key or normalized content';
  end if;
end;
$$;

create function scaler.validate_calibration_collection_before_unblinding() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  calibration_scenario_set_ids uuid[];
  scenario_count integer;
  clean_session_count integer;
  judgment_count integer;
  distinct_evaluator_count integer;
begin
  select * into strict evaluation
  from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;

  select array_agg(scenario_set_version_id order by scenario_set_version_id)
  into calibration_scenario_set_ids
  from scaler.evaluation_sessions
  where purpose = 'calibration'
    and blinded
    and status = 'completed';

  perform scaler.assert_disjoint_calibration_scenario_sets(calibration_scenario_set_ids);

  select count(*) into scenario_count
  from scaler.scenarios scenario
  where scenario.scenario_set_version_id = evaluation.scenario_set_version_id;

  select count(*) into clean_session_count
  from scaler.clean_sessions clean
  where clean.evaluation_session_id = evaluation.evaluation_session_id;

  select count(*), count(distinct evaluator_actor_id)
  into judgment_count, distinct_evaluator_count
  from scaler.judgment_records judgment
  where judgment.evaluation_session_id = evaluation.evaluation_session_id;

  if scenario_count <> 24
    or clean_session_count <> 4
    or judgment_count <> 96
    or distinct_evaluator_count <> 4
    or evaluation.completed_at >= new.unblinded_at
    or exists (
      select 1
      from scaler.judgment_records judgment
      where judgment.evaluation_session_id = evaluation.evaluation_session_id
        and judgment.recorded_at >= new.unblinded_at
    )
    or exists (
      select 1
      from unnest(evaluation.participant_actor_ids) evaluator_actor_id
      cross join scaler.scenarios scenario
      where scenario.scenario_set_version_id = evaluation.scenario_set_version_id
        and not exists (
          select 1
          from scaler.judgment_records judgment
          where judgment.evaluation_session_id = evaluation.evaluation_session_id
            and judgment.scenario_id = scenario.scenario_id
            and judgment.evaluator_actor_id = evaluator_actor_id
        )
    ) then
    raise exception 'calibration unblinding requires exactly 96 independent judgments collected before unblinding';
  end if;

  return new;
end;
$$;

create trigger calibration_collection_before_unblinding
before insert on scaler.calibration_unblinding_events
for each row execute function scaler.validate_calibration_collection_before_unblinding();

revoke all on function scaler.assert_disjoint_calibration_scenario_sets(uuid[]) from public;
revoke all on function scaler.validate_calibration_collection_before_unblinding() from public;

comment on function scaler.assert_disjoint_calibration_scenario_sets(uuid[]) is
  'Rejects calibration collections unless exactly two complete 24-scenario sets are disjoint by stable key and normalized case content.';
comment on function scaler.validate_calibration_collection_before_unblinding() is
  'Fail-closed unblinding gate requiring the complete independent 24-by-4 judgment cross-product and disjoint calibration content.';
