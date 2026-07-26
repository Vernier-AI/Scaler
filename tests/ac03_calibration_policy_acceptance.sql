set search_path = scaler, public, extensions;

begin;

do $$
declare
  first_calculation scaler.calibration_policy_calculation;
  second_calculation scaler.calibration_policy_calculation;
  successor scaler.evaluation_policy_versions%rowtype;
  expected_seed text;
  rejected boolean;
  mutation_rejections integer := 0;
begin
  select * into strict first_calculation
  from scaler.calculate_calibration_policy_thresholds('e3400000-0000-0000-0000-000000000001');
  select * into strict second_calculation
  from scaler.calculate_calibration_policy_thresholds('e3400000-0000-0000-0000-000000000001');
  if first_calculation is distinct from second_calculation then
    raise exception 'deterministic calibration calculation changed across identical executions';
  end if;
  if first_calculation.resample_count <> 10000
    or first_calculation.scenario_count <> 48
    or first_calculation.raters_per_scenario <> 4
    or first_calculation.raw_agreement_threshold not between 0.800 and 0.950
    or first_calculation.fleiss_kappa_threshold not between 0.600 and 0.850 then
    raise exception '10,000-resample calibration calculation did not produce bounded agreement thresholds';
  end if;
  select encode(extensions.digest(convert_to(string_agg(content_hash, '' order by content_hash), 'UTF8'), 'sha256'), 'hex')
  into expected_seed
  from scaler.scenario_set_versions
  where scenario_set_version_id in (
    'e3000000-0000-0000-0000-000000000011',
    'e3000000-0000-0000-0000-000000000012'
  );
  if first_calculation.deterministic_seed <> expected_seed then
    raise exception 'calibration seed was not derived from the ordered calibration ScenarioSetVersion hashes';
  end if;

  select * into strict successor from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = 'e3800000-0000-0000-0000-000000000001';
  if successor.version_number <> 3
    or successor.predecessor_evaluation_policy_version_id <> 'e3500000-0000-0000-0000-000000000001'
    or successor.agreement_threshold <> first_calculation.raw_agreement_threshold
    or successor.fleiss_kappa_threshold <> first_calculation.fleiss_kappa_threshold
    or successor.calibration_threshold_metadata ->> 'result_hash' <> first_calculation.result_hash
    or (successor.calibration_threshold_metadata ->> 'resample_count')::integer <> 10000 then
    raise exception 'successor policy did not freeze both bounded calibration thresholds';
  end if;
  if successor.effective_from >= (select min(occurred_at) from scaler.holdout_lifecycle_events where to_state = 'unsealed') then
    raise exception 'calibration policy was not frozen before holdout unsealing';
  end if;
  if not exists (
    select 1 from scaler.agreement_threshold_freezes threshold_freeze
    where threshold_freeze.evaluation_policy_version_id = successor.evaluation_policy_version_id
      and threshold_freeze.raw_agreement_threshold = successor.agreement_threshold
      and threshold_freeze.fleiss_kappa_threshold = successor.fleiss_kappa_threshold
  ) then
    raise exception 'holdout lifecycle did not pin the derived successor policy thresholds';
  end if;

  insert into scaler.governance_transitions values (
    'e3800000-0000-0000-0000-000000000012',
    'EvaluationPolicyVersion:e3800000-0000-0000-0000-000000000011',
    'candidate', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'e3500000-0000-0000-0000-000000000010',
    '2026-07-25T07:01:00Z', '2026-07-25T07:02:00Z',
    'Negative fixture with CEO approval only.', 'PASS'
  );
  insert into scaler.approval_votes values (
    'e3800000-0000-0000-0000-000000000013',
    'e3800000-0000-0000-0000-000000000012',
    '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
    '2026-07-25T07:01:30Z', 'CEO-only negative calibration-policy fixture.'
  );
  rejected := false;
  begin
    insert into scaler.evaluation_policy_versions (
      evaluation_policy_version_id, version_number, predecessor_evaluation_policy_version_id,
      scenario_set_version_refs, blueprint_version_id, decision_taxonomy_version_id,
      participant_roles, metrics, threshold_selection_rule_version_id,
      blueprint_alignment_threshold, critical_blueprint_alignment_threshold, threshold_status,
      approved_transition_id, effective_from, content_hash,
      u07_threshold_calculation_registration_id, u07_resolution_metadata,
      agreement_threshold, fleiss_kappa_threshold, calibration_threshold_metadata
    ) select
      'e3800000-0000-0000-0000-000000000011', 4, candidate_policy.evaluation_policy_version_id,
      candidate_policy.scenario_set_version_refs, candidate_policy.blueprint_version_id,
      candidate_policy.decision_taxonomy_version_id, candidate_policy.participant_roles, candidate_policy.metrics,
      candidate_policy.threshold_selection_rule_version_id, candidate_policy.blueprint_alignment_threshold,
      candidate_policy.critical_blueprint_alignment_threshold, candidate_policy.threshold_status,
      'e3800000-0000-0000-0000-000000000012', '2026-07-25T07:02:30Z', repeat('0', 64),
      candidate_policy.u07_threshold_calculation_registration_id, candidate_policy.u07_resolution_metadata,
      candidate_policy.agreement_threshold, candidate_policy.fleiss_kappa_threshold,
      candidate_policy.calibration_threshold_metadata
    from scaler.evaluation_policy_versions candidate_policy
    where candidate_policy.evaluation_policy_version_id = 'e3800000-0000-0000-0000-000000000001';
  exception when others then
    if sqlerrm not like '%distinct human CEO and CTO approval votes%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'CEO-only calibration policy freeze was accepted'; end if;

  insert into scaler.governance_transitions values (
    'e3800000-0000-0000-0000-000000000022',
    'EvaluationPolicyVersion:e3800000-0000-0000-0000-000000000021',
    'candidate', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'e3500000-0000-0000-0000-000000000010',
    '2026-07-25T07:03:00Z', '2026-07-25T07:04:00Z',
    'Negative fixture with joint approval but an out-of-range threshold.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('e3800000-0000-0000-0000-000000000023', 'e3800000-0000-0000-0000-000000000022',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     '2026-07-25T07:03:30Z', 'CEO approves the negative range fixture.'),
    ('e3800000-0000-0000-0000-000000000024', 'e3800000-0000-0000-0000-000000000022',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     '2026-07-25T07:03:35Z', 'CTO approves the negative range fixture.');

  rejected := false;
  begin
    insert into scaler.evaluation_policy_versions (
      evaluation_policy_version_id, version_number, predecessor_evaluation_policy_version_id,
      scenario_set_version_refs, blueprint_version_id, decision_taxonomy_version_id,
      participant_roles, metrics, threshold_selection_rule_version_id,
      blueprint_alignment_threshold, critical_blueprint_alignment_threshold, threshold_status,
      approved_transition_id, effective_from, content_hash,
      u07_threshold_calculation_registration_id, u07_resolution_metadata,
      agreement_threshold, fleiss_kappa_threshold, calibration_threshold_metadata
    ) select
      'e3800000-0000-0000-0000-000000000021', 4, candidate_policy.evaluation_policy_version_id,
      candidate_policy.scenario_set_version_refs, candidate_policy.blueprint_version_id,
      candidate_policy.decision_taxonomy_version_id, candidate_policy.participant_roles, candidate_policy.metrics,
      candidate_policy.threshold_selection_rule_version_id, candidate_policy.blueprint_alignment_threshold,
      candidate_policy.critical_blueprint_alignment_threshold, candidate_policy.threshold_status,
      'e3800000-0000-0000-0000-000000000022', '2026-07-25T07:04:30Z', repeat('0', 64),
      candidate_policy.u07_threshold_calculation_registration_id, candidate_policy.u07_resolution_metadata,
      0.951, candidate_policy.fleiss_kappa_threshold, candidate_policy.calibration_threshold_metadata
    from scaler.evaluation_policy_versions candidate_policy
    where candidate_policy.evaluation_policy_version_id = 'e3800000-0000-0000-0000-000000000001';
  exception when others then
    rejected := true;
  end;
  if not rejected then raise exception 'out-of-range calibration thresholds were accepted'; end if;

  rejected := false;
  begin
    perform scaler.freeze_calibration_policy_thresholds(
      'e3800000-0000-0000-0000-000000000021',
      'e3500000-0000-0000-0000-000000000001',
      'e3800000-0000-0000-0000-000000000022',
      '2026-07-25T07:04:30Z'
    );
  exception when others then
    if sqlerrm not like '%calibration thresholds must be frozen before holdout unsealing%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'calibration policy was created after holdout unsealing'; end if;

  begin
    update scaler.evaluation_policy_versions set agreement_threshold = 0.800
    where evaluation_policy_version_id = successor.evaluation_policy_version_id;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1; end;
  begin
    delete from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = successor.evaluation_policy_version_id;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1; end;
  if mutation_rejections <> 2 then
    raise exception 'approved calibration policy thresholds were mutable';
  end if;
end;
$$;

select 'PASS' as ac03_sub_ac_3_calibration_policy,
  policy.version_number, policy.agreement_threshold, policy.fleiss_kappa_threshold,
  policy.calibration_threshold_metadata ->> 'deterministic_seed' as deterministic_seed,
  policy.content_hash
from scaler.evaluation_policy_versions policy
where policy.evaluation_policy_version_id = 'e3800000-0000-0000-0000-000000000001';

rollback;
