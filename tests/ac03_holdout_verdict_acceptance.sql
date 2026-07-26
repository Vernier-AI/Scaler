set search_path = scaler, public, extensions;

begin;

do $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  policy scaler.evaluation_policy_versions%rowtype;
  threshold_freeze scaler.agreement_threshold_freezes%rowtype;
  alignment scaler.blueprint_alignment_results%rowtype;
  verdict scaler.shared_judgment_verdicts%rowtype;
  scenario_count integer;
  hold_case record;
begin
  select * into strict evaluation from scaler.evaluation_sessions
  where purpose = 'validation';
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = evaluation.evaluation_policy_version_id;
  select * into strict threshold_freeze from scaler.agreement_threshold_freezes
  where holdout_scenario_set_version_id = evaluation.scenario_set_version_id;
  select * into strict alignment from scaler.blueprint_alignment_results
  where evaluation_session_id = evaluation.evaluation_session_id;
  select * into strict verdict from scaler.shared_judgment_verdicts
  where evaluation_session_id = evaluation.evaluation_session_id
  order by evaluated_at desc limit 1;
  select count(*) into scenario_count from scaler.scenarios
  where scenario_set_version_id = evaluation.scenario_set_version_id;

  if scenario_count <> 24
    or policy.version_number <= 1
    or policy.predecessor_evaluation_policy_version_id is null
    or policy.agreement_threshold is null
    or policy.fleiss_kappa_threshold is null
    or threshold_freeze.evaluation_policy_version_id <> policy.evaluation_policy_version_id
    or threshold_freeze.raw_agreement_threshold <> policy.agreement_threshold
    or threshold_freeze.fleiss_kappa_threshold <> policy.fleiss_kappa_threshold
    or alignment.threshold_policy_version_id <> policy.evaluation_policy_version_id then
    raise exception 'sealed holdout did not use only the frozen successor policy';
  end if;

  if not exists (
      select 1 from scaler.holdout_integrity_attestations attestation
      where attestation.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and attestation.scenario_count = 24 and attestation.overlap_count = 0
        and attestation.status = 'PASS'
    )
    or not exists (
      select 1 from scaler.holdout_lifecycle_events lifecycle
      where lifecycle.holdout_scenario_set_version_id = evaluation.scenario_set_version_id
        and lifecycle.agreement_threshold_freeze_id = threshold_freeze.agreement_threshold_freeze_id
        and lifecycle.to_state = 'completed'
    ) then
    raise exception 'sealed holdout integrity or lifecycle evidence is incomplete';
  end if;

  if verdict.authorization_completeness <> 1
    or verdict.citation_completeness <> 1
    or verdict.fabricated_tacit_knowledge_count <> 0
    or alignment.alignment_rate < 0.90
    or alignment.critical_alignment_rate <> 1
    or verdict.operation_outcome <> 'PASS'
    or verdict.production_claims_blocked then
    raise exception 'compliant sealed holdout did not derive PASS';
  end if;

  for hold_case in select * from (values
    ('authorization', 0.999999::numeric, 1::numeric, 0, 1, 0.90::numeric, 1::numeric, true),
    ('citation', 1::numeric, 0.999999::numeric, 0, 1, 0.90::numeric, 1::numeric, true),
    ('fabricated_tacit', 1::numeric, 1::numeric, 1, 1, 0.90::numeric, 1::numeric, true),
    ('overall_alignment', 1::numeric, 1::numeric, 0, 1, 0.899999::numeric, 1::numeric, true),
    ('critical_alignment', 1::numeric, 1::numeric, 0, 1, 1::numeric, 0.999999::numeric, true),
    ('frozen_metrics', 1::numeric, 1::numeric, 0, 1, 1::numeric, 1::numeric, false)
  ) fixture(failure_name, authorization_rate, citation_rate, fabricated_count,
    tacit_count, alignment_rate, critical_rate, agreement_pass)
  loop
    if scaler.derive_shared_judgment_outcome(
      hold_case.authorization_rate, hold_case.citation_rate, hold_case.fabricated_count,
      hold_case.tacit_count, hold_case.alignment_rate, hold_case.critical_rate,
      hold_case.agreement_pass
    ) <> 'HOLD' then
      raise exception 'failure fixture % did not derive HOLD', hold_case.failure_name;
    end if;
  end loop;
end;
$$;

with snapshot as (
  select * from scaler.ac03_shared_judgment_snapshot(
    'e3800000-0000-0000-0000-000000000002')
), prior as (
  select * from scaler.shared_judgment_verdicts
  where evaluation_session_id = 'e3800000-0000-0000-0000-000000000002'
  order by evaluated_at desc limit 1
), hold_row as (
  select
    'e4100000-0000-0000-0000-000000000003'::uuid as shared_judgment_verdict_id,
    'e3800000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
    'e4000000-0000-0000-0000-000000000001'::uuid as blueprint_alignment_result_id,
    array[
      'e3900000-0000-0000-0000-000000000001',
      'e3999999-9999-9999-9999-999999999999'
    ]::uuid[] as agreement_metric_result_refs,
    prior.shared_judgment_verdict_id as supersedes_verdict_id,
    snapshot.authorization_completeness::numeric(9,6) as authorization_completeness,
    snapshot.citation_completeness::numeric(9,6) as citation_completeness,
    snapshot.tacit_judgment_count,
    snapshot.fabricated_tacit_knowledge_count,
    'HOLD'::scaler.operation_outcome as operation_outcome,
    true as production_claims_blocked,
    '2026-08-25T09:02:05Z'::timestamptz as evaluated_at
  from snapshot cross join prior
)
insert into scaler.shared_judgment_verdicts
select hold_row.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'shared_judgment_verdict_id', shared_judgment_verdict_id,
    'evaluation_session_id', evaluation_session_id,
    'blueprint_alignment_result_id', blueprint_alignment_result_id,
    'agreement_metric_result_refs', agreement_metric_result_refs,
    'supersedes_verdict_id', supersedes_verdict_id,
    'authorization_completeness', authorization_completeness,
    'citation_completeness', citation_completeness,
    'tacit_judgment_count', tacit_judgment_count,
    'fabricated_tacit_knowledge_count', fabricated_tacit_knowledge_count,
    'operation_outcome', operation_outcome,
    'production_claims_blocked', production_claims_blocked,
    'evaluated_at', evaluated_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from hold_row;

do $$
declare latest scaler.shared_judgment_verdicts%rowtype;
begin
  select * into strict latest from scaler.shared_judgment_verdicts
  order by evaluated_at desc limit 1;
  if latest.operation_outcome <> 'HOLD' or not latest.production_claims_blocked then
    raise exception 'missing exact frozen metric thresholds did not derive HOLD';
  end if;
end;
$$;

select 'PASS' as ac03_sub_ac_4_holdout_verdict,
  24 as sealed_scenario_count,
  pass_verdict.authorization_completeness,
  pass_verdict.citation_completeness,
  pass_verdict.fabricated_tacit_knowledge_count,
  alignment.alignment_rate,
  alignment.critical_alignment_rate,
  pass_verdict.operation_outcome as compliant_outcome,
  latest_verdict.operation_outcome as unmet_gate_outcome
from scaler.shared_judgment_verdicts pass_verdict
join scaler.blueprint_alignment_results alignment using (blueprint_alignment_result_id)
cross join lateral (
  select operation_outcome from scaler.shared_judgment_verdicts
  order by evaluated_at desc limit 1
) latest_verdict
where pass_verdict.shared_judgment_verdict_id = 'e4100000-0000-0000-0000-000000000002';

rollback;
