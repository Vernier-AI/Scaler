set search_path = scaler, public, extensions;

begin;

insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select
  'f3900000-0000-0000-0000-000000000001', 'evaluation_result',
  encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  'sha256/' || encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  octet_length(payload), 'application/json', 'ac03-nij-matrix-v1',
  'knowledge-artifacts-private', '2026-08-25T09:00:30Z'
from (values ('{"matrix":"holdout-nij","scenarios":24,"raters":4,"categories":6}')) artifact(payload);

with judgment_digest as (
  select encode(extensions.digest(convert_to(jsonb_agg(jsonb_build_object(
    'judgment_record_id', judgment.judgment_record_id,
    'scenario_id', judgment.scenario_id,
    'evaluator_actor_id', judgment.evaluator_actor_id,
    'decision_class', judgment.decision_class
  ) order by scenario.ordinal, judgment.evaluator_actor_id)::text, 'UTF8'), 'sha256'), 'hex') as judgment_set_hash
  from scaler.judgment_records judgment
  join scaler.scenarios scenario on scenario.scenario_id = judgment.scenario_id
  where judgment.evaluation_session_id = 'e3800000-0000-0000-0000-000000000002'
), metric_rows as (
  select * from (values
    ('e3900000-0000-0000-0000-000000000001'::uuid,
     'raw_agreement'::scaler.evaluation_metric_name, 'raw_agreement_v1'::text,
     1.000000::numeric(9,6), 0.166667::numeric(9,6), 1.000000::numeric(9,6),
     '2026-08-25T09:01:00Z'::timestamptz),
    ('e3900000-0000-0000-0000-000000000002'::uuid,
     'fleiss_kappa'::scaler.evaluation_metric_name, 'fleiss_kappa_v1'::text,
     1.000000::numeric(9,6), 0.166667::numeric(9,6), 1.000000::numeric(9,6),
     '2026-08-25T09:01:01Z'::timestamptz)
  ) metric(
    evaluation_metric_result_id, metric_name, formula_version,
    observed_agreement, expected_agreement, measured_value,
    computed_at
  )
), result_rows as (
  select
    metric.evaluation_metric_result_id,
    'e3800000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
    metric.metric_name, metric.formula_version, digest.judgment_set_hash,
    array['proceed', 'revise', 'hold', 'reject', 'escalate', 'unknown']::text[] as category_order,
    'f3900000-0000-0000-0000-000000000001'::uuid as nij_matrix_artifact_id,
    24::integer as scenario_count, 4::integer as raters_per_scenario,
    metric.observed_agreement, metric.expected_agreement, metric.measured_value,
    'e3700000-0000-0000-0000-000000000001'::uuid as threshold_policy_version_id,
    case metric.metric_name
      when 'raw_agreement' then threshold_freeze.raw_agreement_threshold
      else threshold_freeze.fleiss_kappa_threshold
    end as evaluated_threshold,
    scaler.derive_evaluation_metric_outcome(
      metric.metric_name,
      metric.measured_value,
      metric.expected_agreement,
      case metric.metric_name
        when 'raw_agreement' then threshold_freeze.raw_agreement_threshold
        else threshold_freeze.fleiss_kappa_threshold
      end
    ) as operation_outcome,
    metric.computed_at
  from metric_rows metric
  cross join judgment_digest digest
  join scaler.agreement_threshold_freezes threshold_freeze
    on threshold_freeze.agreement_threshold_freeze_id = 'e3700000-0000-0000-0000-000000000001'
)
insert into scaler.evaluation_metric_results
select result_rows.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_metric_result_id', evaluation_metric_result_id,
    'evaluation_session_id', evaluation_session_id,
    'metric_name', metric_name,
    'formula_version', formula_version,
    'judgment_set_hash', judgment_set_hash,
    'category_order', category_order,
    'nij_matrix_artifact_id', nij_matrix_artifact_id,
    'scenario_count', scenario_count,
    'raters_per_scenario', raters_per_scenario,
    'observed_agreement', observed_agreement,
    'expected_agreement', expected_agreement,
    'measured_value', measured_value,
    'threshold_policy_version_id', threshold_policy_version_id,
    'evaluated_threshold', evaluated_threshold,
    'operation_outcome', operation_outcome,
    'computed_at', computed_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from result_rows;

commit;
