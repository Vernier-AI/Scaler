create type scaler.evaluation_metric_name as enum ('raw_agreement', 'fleiss_kappa');

create function scaler.derive_evaluation_metric_outcome(
  metric_name scaler.evaluation_metric_name,
  measured_value numeric,
  expected_agreement numeric,
  evaluated_threshold numeric
) returns scaler.operation_outcome
language sql
immutable
strict
set search_path = ''
as $$
  select case
    when metric_name = 'fleiss_kappa' and expected_agreement = 1 then 'HOLD'
    when measured_value >= evaluated_threshold then 'PASS'
    else 'HOLD'
  end::scaler.operation_outcome
$$;

create table scaler.evaluation_metric_results (
  evaluation_metric_result_id uuid primary key,
  evaluation_session_id uuid not null
    references scaler.evaluation_sessions (evaluation_session_id),
  metric_name scaler.evaluation_metric_name not null,
  formula_version text not null,
  judgment_set_hash text not null check (judgment_set_hash ~ '^[0-9a-f]{64}$'),
  category_order text[] not null check (cardinality(category_order) > 1),
  nij_matrix_artifact_id uuid not null
    references scaler.artifact_objects (artifact_object_id),
  scenario_count integer not null check (scenario_count > 0),
  raters_per_scenario integer not null check (raters_per_scenario > 1),
  observed_agreement numeric(9,6) not null check (observed_agreement between 0 and 1),
  expected_agreement numeric(9,6) not null check (expected_agreement between 0 and 1),
  measured_value numeric(9,6) not null check (measured_value between -1 and 1),
  threshold_policy_version_id uuid not null
    references scaler.agreement_threshold_freezes (agreement_threshold_freeze_id),
  evaluated_threshold numeric(4,3) not null check (evaluated_threshold between -1 and 1),
  operation_outcome scaler.operation_outcome not null,
  computed_at timestamptz not null,
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$'),
  unique (evaluation_session_id, metric_name),
  check (scaler.text_array_is_unique(category_order)),
  check (
    (metric_name = 'raw_agreement' and formula_version = 'raw_agreement_v1')
    or (metric_name = 'fleiss_kappa' and formula_version = 'fleiss_kappa_v1')
  )
);

create function scaler.validate_evaluation_metric_result() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  taxonomy scaler.decision_taxonomy_versions%rowtype;
  threshold_freeze scaler.agreement_threshold_freezes%rowtype;
  unsealed_at timestamptz;
  holdout_completed_at timestamptz;
  actual_scenario_count integer;
  minimum_raters integer;
  maximum_raters integer;
  actual_observed numeric;
  actual_expected numeric;
  actual_measured numeric;
  expected_is_degenerate boolean;
  required_threshold numeric;
  required_outcome scaler.operation_outcome;
  actual_judgment_set_hash text;
  expected_result_hash text;
begin
  select * into strict evaluation from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select * into strict taxonomy from scaler.decision_taxonomy_versions
  where decision_taxonomy_version_id = evaluation.decision_taxonomy_version_id;

  select * into threshold_freeze from scaler.agreement_threshold_freezes
  where agreement_threshold_freeze_id = new.threshold_policy_version_id;
  if not found then
    raise exception 'EvaluationMetricResult requires the exact pre-frozen holdout threshold identity';
  end if;

  select occurred_at into unsealed_at
  from scaler.holdout_lifecycle_events
  where holdout_scenario_set_version_id = evaluation.scenario_set_version_id
    and to_state = 'unsealed';
  select occurred_at into holdout_completed_at
  from scaler.holdout_lifecycle_events
  where holdout_scenario_set_version_id = evaluation.scenario_set_version_id
    and to_state = 'completed';

  if evaluation.purpose <> 'validation'
    or threshold_freeze.evaluation_policy_version_id <> evaluation.evaluation_policy_version_id
    or threshold_freeze.holdout_scenario_set_version_id <> evaluation.scenario_set_version_id
    or threshold_freeze.frozen_at >= unsealed_at
    or not exists (
      select 1 from scaler.holdout_lifecycle_events lifecycle
      where lifecycle.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and lifecycle.to_state = 'unsealed'
        and lifecycle.agreement_threshold_freeze_id = threshold_freeze.agreement_threshold_freeze_id
    )
    or not exists (
      select 1 from scaler.holdout_lifecycle_events lifecycle
      where lifecycle.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and lifecycle.to_state = 'completed'
        and lifecycle.agreement_threshold_freeze_id = threshold_freeze.agreement_threshold_freeze_id
    ) then
    raise exception 'EvaluationMetricResult threshold identity does not match the completed holdout lifecycle';
  end if;

  if new.computed_at < evaluation.completed_at
    or new.computed_at < holdout_completed_at then
    raise exception 'EvaluationMetricResult may be computed only after holdout completion';
  end if;

  with per_scenario as (
    select judgment.scenario_id, count(*)::integer as rater_count
    from scaler.judgment_records judgment
    where judgment.evaluation_session_id = evaluation.evaluation_session_id
    group by judgment.scenario_id
  )
  select count(*), min(rater_count), max(rater_count)
  into actual_scenario_count, minimum_raters, maximum_raters
  from per_scenario;

  if actual_scenario_count <> 24
    or minimum_raters <> 4
    or maximum_raters <> 4 then
    raise exception 'EvaluationMetricResult requires the complete 24 by 4 holdout judgment matrix';
  end if;

  with nij as (
    select judgment.scenario_id, judgment.decision_class, count(*)::numeric as count_ij
    from scaler.judgment_records judgment
    where judgment.evaluation_session_id = evaluation.evaluation_session_id
    group by judgment.scenario_id, judgment.decision_class
  ), per_scenario as (
    select scenario_id,
      sum(count_ij * (count_ij - 1)) / (4::numeric * 3::numeric) as agreement_i
    from nij
    group by scenario_id
  ), category_totals as (
    select category,
      count(judgment.judgment_record_id)::numeric / (24::numeric * 4::numeric) as category_share
    from unnest(taxonomy.decision_classes) category
    left join scaler.judgment_records judgment
      on judgment.evaluation_session_id = evaluation.evaluation_session_id
     and judgment.decision_class = category
    group by category
  )
  select
    (select avg(agreement_i) from per_scenario),
    (select sum(category_share * category_share) from category_totals)
  into actual_observed, actual_expected;

  expected_is_degenerate := actual_expected = 1;
  if new.metric_name = 'raw_agreement' then
    actual_measured := actual_observed;
    required_threshold := threshold_freeze.raw_agreement_threshold;
  elsif expected_is_degenerate then
    actual_measured := 0;
    required_threshold := threshold_freeze.fleiss_kappa_threshold;
  else
    actual_measured := (actual_observed - actual_expected) / (1 - actual_expected);
    required_threshold := threshold_freeze.fleiss_kappa_threshold;
  end if;

  actual_observed := round(actual_observed, 6);
  actual_expected := round(actual_expected, 6);
  actual_measured := round(actual_measured, 6);

  required_outcome := scaler.derive_evaluation_metric_outcome(
    new.metric_name, actual_measured, actual_expected, required_threshold
  );

  if new.category_order <> taxonomy.decision_classes
    or new.scenario_count <> actual_scenario_count
    or new.raters_per_scenario <> minimum_raters
    or new.observed_agreement <> actual_observed
    or new.expected_agreement <> actual_expected
    or new.measured_value <> actual_measured then
    raise exception 'EvaluationMetricResult values must be recomputed from the immutable holdout judgments';
  end if;

  if new.evaluated_threshold <> required_threshold
    or new.operation_outcome <> required_outcome then
    raise exception 'EvaluationMetricResult must use only the exact pre-frozen threshold and derived outcome';
  end if;

  select encode(extensions.digest(convert_to(jsonb_agg(jsonb_build_object(
    'judgment_record_id', judgment.judgment_record_id,
    'scenario_id', judgment.scenario_id,
    'evaluator_actor_id', judgment.evaluator_actor_id,
    'decision_class', judgment.decision_class
  ) order by scenario.ordinal, judgment.evaluator_actor_id)::text, 'UTF8'), 'sha256'), 'hex')
  into actual_judgment_set_hash
  from scaler.judgment_records judgment
  join scaler.scenarios scenario on scenario.scenario_id = judgment.scenario_id
  where judgment.evaluation_session_id = evaluation.evaluation_session_id;

  if new.judgment_set_hash <> actual_judgment_set_hash then
    raise exception 'EvaluationMetricResult judgment_set_hash does not match the holdout judgments';
  end if;

  expected_result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_metric_result_id', new.evaluation_metric_result_id,
    'evaluation_session_id', new.evaluation_session_id,
    'metric_name', new.metric_name,
    'formula_version', new.formula_version,
    'judgment_set_hash', new.judgment_set_hash,
    'category_order', new.category_order,
    'nij_matrix_artifact_id', new.nij_matrix_artifact_id,
    'scenario_count', new.scenario_count,
    'raters_per_scenario', new.raters_per_scenario,
    'observed_agreement', new.observed_agreement,
    'expected_agreement', new.expected_agreement,
    'measured_value', new.measured_value,
    'threshold_policy_version_id', new.threshold_policy_version_id,
    'evaluated_threshold', new.evaluated_threshold,
    'operation_outcome', new.operation_outcome,
    'computed_at', new.computed_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.result_hash <> expected_result_hash then
    raise exception 'EvaluationMetricResult result_hash is not reproducible';
  end if;
  return new;
end;
$$;

create trigger evaluation_metric_results_validate
before insert on scaler.evaluation_metric_results
for each row execute function scaler.validate_evaluation_metric_result();

create trigger evaluation_metric_results_reject_mutation
before update or delete on scaler.evaluation_metric_results
for each row execute function scaler.reject_mutation();

alter table scaler.evaluation_metric_results enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.evaluation_metric_results is
  'Immutable holdout raw-agreement and Fleiss-kappa results recomputed from judgments and evaluated only against the exact jointly approved pre-unseal threshold freeze.';
