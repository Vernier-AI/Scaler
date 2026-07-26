set search_path = scaler, public, extensions;

begin;

do $$
declare
  first_result scaler.u07_threshold_calculation;
  second_result scaler.u07_threshold_calculation;
begin
  select * into strict first_result
  from scaler.calculate_u07_threshold('e3400000-0000-0000-0000-000000000001');
  select * into strict second_result
  from scaler.calculate_u07_threshold('e3400000-0000-0000-0000-000000000001');

  if first_result is distinct from second_result then
    raise exception 'identical registered inputs and seed produced different U07 results';
  end if;
  if first_result.resample_count <> 10000 then
    raise exception 'registered U07 calculation did not execute 10,000 resamples';
  end if;
  if first_result.observed_alignment_rate <> 0.958333
    or first_result.lower_confidence_bound <> 0.932292
    or first_result.selected_threshold <> 0.932 then
    raise exception 'U07 calculation does not match the independently derived seeded lower confidence bound';
  end if;
  if first_result.lower_confidence_bound > first_result.observed_alignment_rate
    or first_result.lower_confidence_bound < 0
    or first_result.selected_threshold < 0.900
    or first_result.selected_threshold > 1.000 then
    raise exception 'U07 lower confidence bound or selected threshold is outside the registered rule';
  end if;
end;
$$;

do $$
declare
  first_results scaler.u07_calibration_metric_calculation[];
  second_results scaler.u07_calibration_metric_calculation[];
  actual integer;
begin
  select array_agg(result order by result.evaluation_session_id, result.metric_name)
  into first_results
  from scaler.calculate_u07_calibration_metric_thresholds(
    'e3400000-0000-0000-0000-000000000001'
  ) result;
  select array_agg(result order by result.evaluation_session_id, result.metric_name)
  into second_results
  from scaler.calculate_u07_calibration_metric_thresholds(
    'e3400000-0000-0000-0000-000000000001'
  ) result;

  if first_results is distinct from second_results then
    raise exception 'both calibration sessions did not reproduce byte-identical agreement and Fleiss-kappa results';
  end if;
  if cardinality(first_results) <> 4 then
    raise exception 'U07 must return raw-agreement and Fleiss-kappa results for both calibration sessions';
  end if;

  select count(*) into actual
  from unnest(first_results) result
  where result.resample_count = 10000
    and result.observed_agreement = 0.916667
    and result.expected_agreement = 0.170139
    and (
      (result.metric_name = 'raw_agreement'
        and result.measured_value = 0.916667
        and result.lower_confidence_bound = 0.878472
        and result.selected_threshold = 0.878)
      or
      (result.metric_name = 'fleiss_kappa'
        and result.measured_value = 0.899582
        and result.lower_confidence_bound = 0.853556
        and result.selected_threshold = 0.850)
    );
  if actual <> 4 then
    raise exception 'registered U07 rule did not reproduce both sessions exact agreement and Fleiss-kappa thresholds';
  end if;

  select count(*) into actual
  from (
    select result.evaluation_session_id
    from unnest(first_results) result
    group by result.evaluation_session_id
    having array_agg(result.metric_name order by result.metric_name)
      = array['fleiss_kappa', 'raw_agreement']::text[]
  ) complete_sessions;
  if actual <> 2 then
    raise exception 'registered U07 rule was not independently applied to both calibration sessions';
  end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_3_1,
  result.resample_count,
  result.observed_alignment_rate,
  result.lower_confidence_bound,
  result.selected_threshold,
  result.result_hash
from scaler.calculate_u07_threshold('e3400000-0000-0000-0000-000000000001') result;

select
  'PASS' as ac03_sub_ac_3_3_1_calibration_metrics,
  result.*
from scaler.calculate_u07_calibration_metric_thresholds(
  'e3400000-0000-0000-0000-000000000001'
) result
order by result.evaluation_session_id, result.metric_name;

rollback;
