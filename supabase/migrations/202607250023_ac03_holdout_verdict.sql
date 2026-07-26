create or replace function scaler.validate_blueprint_alignment_result() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  policy scaler.evaluation_policy_versions%rowtype;
  snapshot record;
  holdout_contract_pass boolean;
  expected_outcome scaler.operation_outcome;
  expected_hash text;
begin
  select * into strict evaluation from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = evaluation.evaluation_policy_version_id;
  select * into strict snapshot from scaler.ac03_shared_judgment_snapshot(new.evaluation_session_id);

  select evaluation.purpose = 'validation'
    and policy.version_number > 1
    and policy.predecessor_evaluation_policy_version_id is not null
    and policy.threshold_status = 'frozen'
    and policy.agreement_threshold is not null
    and policy.fleiss_kappa_threshold is not null
    and (policy.calibration_threshold_metadata ->> 'resample_count')::integer = 10000
    and (select count(*) from scaler.scenarios scenario
         where scenario.scenario_set_version_id = evaluation.scenario_set_version_id) = 24
    and exists (
      select 1 from scaler.holdout_integrity_attestations attestation
      where attestation.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and attestation.scenario_count = 24
        and attestation.overlap_count = 0
        and attestation.status = 'PASS'
    )
    and exists (
      select 1 from scaler.agreement_threshold_freezes threshold_freeze
      join scaler.holdout_lifecycle_events lifecycle
        on lifecycle.agreement_threshold_freeze_id = threshold_freeze.agreement_threshold_freeze_id
      where threshold_freeze.evaluation_policy_version_id = policy.evaluation_policy_version_id
        and threshold_freeze.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and threshold_freeze.raw_agreement_threshold = policy.agreement_threshold
        and threshold_freeze.fleiss_kappa_threshold = policy.fleiss_kappa_threshold
        and lifecycle.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and lifecycle.to_state = 'completed'
    )
  into holdout_contract_pass;

  if new.blueprint_version_id <> evaluation.blueprint_version_id
    or new.decision_taxonomy_version_id <> evaluation.decision_taxonomy_version_id
    or new.threshold_policy_version_id <> evaluation.evaluation_policy_version_id
    or new.computed_at < evaluation.completed_at
    or snapshot.total_judgment_count <> 96
    or snapshot.critical_scenario_count <= 0 then
    raise exception 'BlueprintAlignmentResult requires the complete validation holdout and its exact governed versions';
  end if;

  expected_outcome := case when holdout_contract_pass
    and snapshot.alignment_rate >= 0.90
    and snapshot.alignment_rate >= policy.blueprint_alignment_threshold
    and snapshot.critical_alignment_rate = 1
    and snapshot.critical_alignment_rate = policy.critical_blueprint_alignment_threshold
    then 'PASS'::scaler.operation_outcome else 'HOLD'::scaler.operation_outcome end;
  if new.judgment_set_hash <> snapshot.judgment_set_hash
    or new.aligned_judgment_count <> snapshot.aligned_judgment_count
    or new.total_judgment_count <> snapshot.total_judgment_count
    or new.alignment_rate <> snapshot.alignment_rate
    or new.critical_scenario_count <> snapshot.critical_scenario_count
    or new.critical_scenario_aligned_count <> snapshot.critical_scenario_aligned_count
    or new.critical_alignment_rate <> snapshot.critical_alignment_rate
    or new.operation_outcome <> expected_outcome then
    raise exception 'BlueprintAlignmentResult must use exact structured decision and escalation comparison';
  end if;
  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'blueprint_alignment_result_id', new.blueprint_alignment_result_id,
    'evaluation_session_id', new.evaluation_session_id,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'expected_pair_manifest_id', new.expected_pair_manifest_id,
    'judgment_set_hash', new.judgment_set_hash,
    'aligned_judgment_count', new.aligned_judgment_count,
    'total_judgment_count', new.total_judgment_count,
    'alignment_rate', new.alignment_rate,
    'critical_scenario_count', new.critical_scenario_count,
    'critical_scenario_aligned_count', new.critical_scenario_aligned_count,
    'critical_alignment_rate', new.critical_alignment_rate,
    'threshold_policy_version_id', new.threshold_policy_version_id,
    'operation_outcome', new.operation_outcome,
    'computed_at', new.computed_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.result_hash <> expected_hash then
    raise exception 'BlueprintAlignmentResult result_hash is not reproducible';
  end if;
  return new;
end;
$$;

create or replace function scaler.validate_shared_judgment_verdict() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  snapshot record;
  alignment scaler.blueprint_alignment_results%rowtype;
  evaluation scaler.evaluation_sessions%rowtype;
  policy scaler.evaluation_policy_versions%rowtype;
  previous_verdict_id uuid;
  passing_metric_count integer;
  holdout_contract_pass boolean;
  expected_outcome scaler.operation_outcome;
  expected_hash text;
begin
  select * into strict snapshot from scaler.ac03_shared_judgment_snapshot(new.evaluation_session_id);
  select * into strict alignment from scaler.blueprint_alignment_results
  where blueprint_alignment_result_id = new.blueprint_alignment_result_id;
  select * into strict evaluation from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = evaluation.evaluation_policy_version_id;
  select shared_judgment_verdict_id into previous_verdict_id
  from scaler.shared_judgment_verdicts
  where evaluation_session_id = new.evaluation_session_id
  order by evaluated_at desc limit 1;

  select count(distinct metric.metric_name) into passing_metric_count
  from scaler.evaluation_metric_results metric
  join scaler.agreement_threshold_freezes threshold_freeze
    on threshold_freeze.agreement_threshold_freeze_id = metric.threshold_policy_version_id
  where metric.evaluation_metric_result_id = any(new.agreement_metric_result_refs)
    and metric.evaluation_session_id = new.evaluation_session_id
    and metric.operation_outcome = 'PASS'
    and threshold_freeze.evaluation_policy_version_id = evaluation.evaluation_policy_version_id
    and threshold_freeze.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
    and threshold_freeze.raw_agreement_threshold = policy.agreement_threshold
    and threshold_freeze.fleiss_kappa_threshold = policy.fleiss_kappa_threshold
    and metric.metric_name in ('raw_agreement', 'fleiss_kappa');

  select evaluation.purpose = 'validation'
    and policy.version_number > 1
    and policy.predecessor_evaluation_policy_version_id is not null
    and policy.threshold_status = 'frozen'
    and policy.blueprint_alignment_threshold >= 0.90
    and policy.critical_blueprint_alignment_threshold = 1
    and policy.agreement_threshold is not null
    and policy.fleiss_kappa_threshold is not null
    and (policy.calibration_threshold_metadata ->> 'resample_count')::integer = 10000
    and (select count(*) from scaler.scenarios scenario
         where scenario.scenario_set_version_id = evaluation.scenario_set_version_id) = 24
    and exists (
      select 1 from scaler.holdout_integrity_attestations attestation
      where attestation.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and attestation.scenario_count = 24
        and attestation.overlap_count = 0
        and attestation.status = 'PASS'
    )
    and exists (
      select 1 from scaler.agreement_threshold_freezes threshold_freeze
      join scaler.holdout_lifecycle_events lifecycle
        on lifecycle.agreement_threshold_freeze_id = threshold_freeze.agreement_threshold_freeze_id
      where threshold_freeze.evaluation_policy_version_id = policy.evaluation_policy_version_id
        and threshold_freeze.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and lifecycle.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and lifecycle.to_state = 'completed'
    )
  into holdout_contract_pass;

  if alignment.evaluation_session_id <> new.evaluation_session_id
    or alignment.threshold_policy_version_id <> evaluation.evaluation_policy_version_id
    or new.supersedes_verdict_id is distinct from previous_verdict_id then
    raise exception 'SharedJudgmentVerdict must bind the current evaluation lineage and exact metric results';
  end if;
  expected_outcome := scaler.derive_shared_judgment_outcome(
    snapshot.authorization_completeness, snapshot.citation_completeness,
    snapshot.fabricated_tacit_knowledge_count, snapshot.tacit_judgment_count,
    alignment.alignment_rate, alignment.critical_alignment_rate,
    passing_metric_count = 2 and alignment.operation_outcome = 'PASS' and holdout_contract_pass
  );
  if new.authorization_completeness <> snapshot.authorization_completeness
    or new.citation_completeness <> snapshot.citation_completeness
    or new.tacit_judgment_count <> snapshot.tacit_judgment_count
    or new.fabricated_tacit_knowledge_count <> snapshot.fabricated_tacit_knowledge_count
    or new.operation_outcome <> expected_outcome
    or new.production_claims_blocked <> (expected_outcome <> 'PASS') then
    raise exception 'SharedJudgmentVerdict must fail closed to HOLD and block production claims';
  end if;
  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'shared_judgment_verdict_id', new.shared_judgment_verdict_id,
    'evaluation_session_id', new.evaluation_session_id,
    'blueprint_alignment_result_id', new.blueprint_alignment_result_id,
    'agreement_metric_result_refs', new.agreement_metric_result_refs,
    'supersedes_verdict_id', new.supersedes_verdict_id,
    'authorization_completeness', new.authorization_completeness,
    'citation_completeness', new.citation_completeness,
    'tacit_judgment_count', new.tacit_judgment_count,
    'fabricated_tacit_knowledge_count', new.fabricated_tacit_knowledge_count,
    'operation_outcome', new.operation_outcome,
    'production_claims_blocked', new.production_claims_blocked,
    'evaluated_at', new.evaluated_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.result_hash <> expected_hash then
    raise exception 'SharedJudgmentVerdict result_hash is not reproducible';
  end if;
  return new;
end;
$$;

revoke all on all functions in schema scaler from public;

comment on function scaler.validate_shared_judgment_verdict() is
  'Derives PASS only for the completed disjoint sealed 24-scenario holdout using the exact frozen successor-policy thresholds; every unmet gate derives HOLD.';
