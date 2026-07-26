set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
  result scaler.evaluation_metric_results%rowtype;
  frozen_threshold scaler.agreement_threshold_freezes%rowtype;
  unsealed_at timestamptz;
begin
  select count(*) into actual from scaler.evaluation_metric_results;
  if actual <> 2 then raise exception 'expected exactly two holdout agreement metric results'; end if;

  select occurred_at into strict unsealed_at from scaler.holdout_lifecycle_events
  where holdout_scenario_set_version_id = 'e3600000-0000-0000-0000-000000000001'
    and to_state = 'unsealed';
  select * into strict frozen_threshold from scaler.agreement_threshold_freezes
  where agreement_threshold_freeze_id = 'e3700000-0000-0000-0000-000000000001';

  for result in select * from scaler.evaluation_metric_results loop
    if result.scenario_count <> 24
      or result.raters_per_scenario <> 4
      or result.observed_agreement <> 1.000000
      or result.expected_agreement <> 0.166667
      or result.measured_value <> 1.000000
      or result.operation_outcome <> 'PASS'
      or result.threshold_policy_version_id <> 'e3700000-0000-0000-0000-000000000001' then
      raise exception 'holdout metric result was not recomputed from the complete judgment matrix';
    end if;
    if result.metric_name = 'raw_agreement'
      and result.evaluated_threshold <> frozen_threshold.raw_agreement_threshold then
      raise exception 'raw agreement was not evaluated against its pre-frozen threshold';
    elsif result.metric_name = 'fleiss_kappa'
      and result.evaluated_threshold <> frozen_threshold.fleiss_kappa_threshold then
      raise exception 'Fleiss kappa was not evaluated against its pre-frozen threshold';
    end if;
    if (select frozen_at from scaler.agreement_threshold_freezes
        where agreement_threshold_freeze_id = result.threshold_policy_version_id) >= unsealed_at then
      raise exception 'holdout metric used a threshold that was not frozen before unsealing';
    end if;
    if result.result_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
      'evaluation_metric_result_id', result.evaluation_metric_result_id,
      'evaluation_session_id', result.evaluation_session_id,
      'metric_name', result.metric_name,
      'formula_version', result.formula_version,
      'judgment_set_hash', result.judgment_set_hash,
      'category_order', result.category_order,
      'nij_matrix_artifact_id', result.nij_matrix_artifact_id,
      'scenario_count', result.scenario_count,
      'raters_per_scenario', result.raters_per_scenario,
      'observed_agreement', result.observed_agreement,
      'expected_agreement', result.expected_agreement,
      'measured_value', result.measured_value,
      'threshold_policy_version_id', result.threshold_policy_version_id,
      'evaluated_threshold', result.evaluated_threshold,
      'operation_outcome', result.operation_outcome,
      'computed_at', result.computed_at
    )::text, 'UTF8'), 'sha256'), 'hex') then
      raise exception 'EvaluationMetricResult result hash is not reproducible';
    end if;
  end loop;
end;
$$;

do $$
begin
  if scaler.derive_evaluation_metric_outcome(
       'raw_agreement', 0.799999, 0.500000, 0.800
     ) <> 'HOLD' then
    raise exception 'raw-agreement threshold miss did not return HOLD';
  end if;
  if scaler.derive_evaluation_metric_outcome(
       'fleiss_kappa', 0.599999, 0.500000, 0.600
     ) <> 'HOLD' then
    raise exception 'Fleiss-kappa threshold miss did not return HOLD';
  end if;
  if scaler.derive_evaluation_metric_outcome(
       'fleiss_kappa', 1.000000, 1.000000, 0.600
     ) <> 'HOLD' then
    raise exception 'degenerate Fleiss-kappa denominator did not return HOLD';
  end if;
  if scaler.derive_evaluation_metric_outcome(
       'raw_agreement', 0.800000, 0.500000, 0.800
     ) <> 'PASS' then
    raise exception 'raw-agreement threshold equality did not return PASS';
  end if;
end;
$$;

do $$
declare
  rejected integer := 0;
  attempted scaler.evaluation_metric_results%rowtype;
begin
  select * into strict attempted from scaler.evaluation_metric_results
  where metric_name = 'raw_agreement';

  attempted.evaluation_metric_result_id := 'e3900000-0000-0000-0000-000000000091';
  attempted.threshold_policy_version_id := null;
  begin
    insert into scaler.evaluation_metric_results select attempted.*;
  exception when others then
    if sqlerrm not like '%requires the exact pre-frozen holdout threshold identity%' then raise; end if;
    rejected := rejected + 1;
  end;

  attempted.evaluation_metric_result_id := 'e3900000-0000-0000-0000-000000000092';
  attempted.threshold_policy_version_id := 'e3990000-0000-0000-0000-000000000099';
  begin
    insert into scaler.evaluation_metric_results select attempted.*;
  exception when others then
    if sqlerrm not like '%requires the exact pre-frozen holdout threshold identity%' then raise; end if;
    rejected := rejected + 1;
  end;

  select * into strict attempted from scaler.evaluation_metric_results
  where metric_name = 'raw_agreement';
  attempted.evaluation_metric_result_id := 'e3900000-0000-0000-0000-000000000093';
  attempted.evaluated_threshold := attempted.evaluated_threshold - 0.001;
  begin
    insert into scaler.evaluation_metric_results select attempted.*;
  exception when others then
    if sqlerrm not like '%must use only the exact pre-frozen threshold and derived outcome%' then raise; end if;
    rejected := rejected + 1;
  end;

  select * into strict attempted from scaler.evaluation_metric_results
  where metric_name = 'raw_agreement';
  attempted.evaluation_metric_result_id := 'e3900000-0000-0000-0000-000000000094';
  attempted.operation_outcome := 'HOLD';
  begin
    insert into scaler.evaluation_metric_results select attempted.*;
  exception when others then
    if sqlerrm not like '%must use only the exact pre-frozen threshold and derived outcome%' then raise; end if;
    rejected := rejected + 1;
  end;

  if rejected <> 4 then
    raise exception 'expected four missing, mismatched, modified-threshold, and derived-outcome rejections';
  end if;
end;
$$;

do $$
declare
  mutation_rejections integer := 0;
begin
  begin
    update scaler.evaluation_metric_results set evaluated_threshold = 0.700;
  exception when others then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.evaluation_metric_results;
  exception when others then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    update scaler.agreement_threshold_freezes set raw_agreement_threshold = 0.700;
  exception when others then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 3 then
    raise exception 'expected immutable result and holdout-threshold mutation rejections';
  end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_4_3,
  count(*) filter (where operation_outcome = 'PASS') as passing_metric_count,
  min(evaluated_threshold) filter (where metric_name = 'fleiss_kappa') as fleiss_kappa_threshold,
  min(evaluated_threshold) filter (where metric_name = 'raw_agreement') as raw_agreement_threshold
from scaler.evaluation_metric_results;

rollback;
