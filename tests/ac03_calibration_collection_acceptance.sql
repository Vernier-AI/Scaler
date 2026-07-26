set search_path = scaler, public, extensions;

begin;

do $$
declare
  valid_set_count integer;
begin
  select count(*) into valid_set_count
  from (
    select
      evaluation.evaluation_session_id
    from scaler.evaluation_sessions evaluation
    join scaler.scenarios scenario using (scenario_set_version_id)
    join scaler.judgment_records judgment
      using (evaluation_session_id, scenario_id)
    where evaluation.purpose = 'calibration'
      and evaluation.blinded
      and evaluation.status = 'completed'
    group by evaluation.evaluation_session_id
    having count(distinct scenario.scenario_id) = 24
      and count(judgment.judgment_record_id) = 96
      and count(distinct judgment.evaluator_actor_id) = 4
  ) valid_sets;

  if valid_set_count <> 2 then
    raise exception 'each calibration set must contain exactly 24 scenarios and 96 independent judgments';
  end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  first_set_id uuid;
begin
  select scenario_set_version_id into strict first_set_id
  from scaler.evaluation_sessions
  order by evaluation_session_id
  limit 1;

  begin
    perform scaler.assert_disjoint_calibration_scenario_sets(
      array[first_set_id, first_set_id]
    );
  exception when others then
    if sqlerrm not like '%calibration scenario sets overlap%' then raise; end if;
    rejected := true;
  end;

  if not rejected then
    raise exception 'overlapping calibration scenario sets were accepted';
  end if;
end;
$$;

do $$
declare
  rejected boolean := false;
begin
  begin
    with event as (
      select
        'e3400000-0000-0000-0000-000000000098'::uuid
          as calibration_unblinding_event_id,
        evaluation.evaluation_session_id,
        evaluation.blueprint_version_id,
        evaluation.decision_taxonomy_version_id,
        evaluation.evaluation_policy_version_id,
        '00000000-0000-0000-0000-000000000001'::uuid as requested_by_actor_id,
        evaluation.completed_at - interval '1 second' as unblinded_at
      from scaler.evaluation_sessions evaluation
      where evaluation.evaluation_session_id = 'e3100000-0000-0000-0000-000000000002'
    )
    insert into scaler.calibration_unblinding_events
    select event.*,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'calibration_unblinding_event_id', calibration_unblinding_event_id,
        'evaluation_session_id', evaluation_session_id,
        'blueprint_version_id', blueprint_version_id,
        'decision_taxonomy_version_id', decision_taxonomy_version_id,
        'evaluation_policy_version_id', evaluation_policy_version_id,
        'requested_by_actor_id', requested_by_actor_id,
        'unblinded_at', unblinded_at
      )::text, 'UTF8'), 'sha256'), 'hex')
    from event;
  exception when others then
    if sqlerrm not like '%calibration unblinding requires exactly 96 independent judgments%' then raise; end if;
    rejected := true;
  end;

  if not rejected then
    raise exception 'premature calibration unblinding was accepted';
  end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  duplicate scaler.judgment_records%rowtype;
begin
  select * into strict duplicate
  from scaler.judgment_records
  order by judgment_record_id
  limit 1;
  duplicate.judgment_record_id := 'e3300000-0000-0000-0000-000000000997';

  begin
    insert into scaler.judgment_records select duplicate.*;
  exception when unique_violation then
    rejected := true;
  end;

  if not rejected then
    raise exception 'a non-independent duplicate judgment submission was accepted';
  end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_2_calibration_collection,
  (select count(*) from scaler.evaluation_sessions) as blinded_calibration_sets,
  (select count(*) from scaler.judgment_records) as independent_judgments;

rollback;
