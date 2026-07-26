set search_path = scaler, public, extensions;

begin;

do $$
declare
  successor scaler.evaluation_policy_versions%rowtype;
  calculation scaler.u07_threshold_calculation;
  expected_hash text;
  rejected boolean;
  immutable_rejections integer := 0;
begin
  select * into strict successor from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = 'e3500000-0000-0000-0000-000000000001';
  select * into strict calculation
  from scaler.calculate_u07_threshold('e3400000-0000-0000-0000-000000000001');

  if successor.version_number <> 2
    or successor.predecessor_evaluation_policy_version_id
       <> 'e3000000-0000-0000-0000-000000000001'
    or successor.blueprint_alignment_threshold <> calculation.selected_threshold
    or successor.critical_blueprint_alignment_threshold <> 1.000
    or successor.threshold_status <> 'frozen'
    or successor.u07_threshold_calculation_registration_id
       <> 'e3400000-0000-0000-0000-000000000001'
    or successor.u07_resolution_metadata ->> 'unknown_slot_key' <> 'U07'
    or (successor.u07_resolution_metadata ->> 'lower_confidence_bound')::numeric
       <> calculation.lower_confidence_bound
    or successor.u07_resolution_metadata ->> 'calculation_result_hash' <> calculation.result_hash then
    raise exception 'approved U07 successor did not freeze the registered calculation and resolution metadata';
  end if;

  if (select count(distinct actor.actor_role)
      from scaler.approval_votes vote
      join scaler.actors actor on actor.actor_id = vote.approver_actor_id
      where vote.transition_id = successor.approved_transition_id
        and vote.outcome = 'approve'
        and actor.actor_kind = 'human'
        and actor.actor_role in ('ceo', 'cto')
        and vote.satisfies_requirement_keys @> array[actor.actor_role]) <> 2 then
    raise exception 'U07 successor lacks distinct human CEO and CTO approval';
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_policy_version_id', successor.evaluation_policy_version_id,
    'version_number', successor.version_number,
    'predecessor_evaluation_policy_version_id', successor.predecessor_evaluation_policy_version_id,
    'scenario_set_version_refs', successor.scenario_set_version_refs,
    'blueprint_version_id', successor.blueprint_version_id,
    'decision_taxonomy_version_id', successor.decision_taxonomy_version_id,
    'participant_roles', successor.participant_roles,
    'metrics', successor.metrics,
    'threshold_selection_rule_version_id', successor.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', successor.blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', successor.critical_blueprint_alignment_threshold,
    'threshold_status', successor.threshold_status,
    'approved_transition_id', successor.approved_transition_id,
    'effective_from', successor.effective_from,
    'u07_threshold_calculation_registration_id', successor.u07_threshold_calculation_registration_id,
    'u07_resolution_metadata', successor.u07_resolution_metadata
  )::text, 'UTF8'), 'sha256'), 'hex');
  if successor.content_hash <> expected_hash then
    raise exception 'U07 successor content hash does not bind its threshold and resolution metadata';
  end if;

  if not exists (
    select 1 from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = 'e3000000-0000-0000-0000-000000000001'
      and version_number = 1
      and predecessor_evaluation_policy_version_id is null
      and blueprint_alignment_threshold = 0.900
      and u07_threshold_calculation_registration_id is null
      and u07_resolution_metadata is null
  ) then
    raise exception 'U07 resolution rewrote the predecessor policy';
  end if;

  insert into scaler.governance_transitions values (
    'e3500000-0000-0000-0000-000000000012',
    'EvaluationPolicyVersion:e3500000-0000-0000-0000-000000000011',
    'candidate', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'e3500000-0000-0000-0000-000000000010',
    '2026-07-25T06:43:00Z', '2026-07-25T06:44:00Z',
    'Negative fixture with CEO approval only.', 'PASS'
  );
  insert into scaler.approval_votes values (
    'e3500000-0000-0000-0000-000000000013',
    'e3500000-0000-0000-0000-000000000012',
    '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
    '2026-07-25T06:43:30Z', 'CEO-only negative U07 fixture.'
  );
  rejected := false;
  begin
    perform scaler.resolve_u07_threshold(
      'e3500000-0000-0000-0000-000000000011',
      'e3500000-0000-0000-0000-000000000001',
      'e3400000-0000-0000-0000-000000000001',
      'e3500000-0000-0000-0000-000000000012',
      '2026-07-25T06:44:30Z',
      'This must not resolve without CTO approval.'
    );
  exception when others then
    if sqlerrm not like '%distinct human CEO and CTO approval votes%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'CEO-only U07 resolution was accepted'; end if;
  if exists (
    select 1 from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = 'e3500000-0000-0000-0000-000000000011'
  ) then raise exception 'denied U07 resolution changed authoritative policy state'; end if;

  insert into scaler.governance_transitions values (
    'e3500000-0000-0000-0000-000000000022',
    'EvaluationPolicyVersion:e3500000-0000-0000-0000-000000000021',
    'candidate', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'e3500000-0000-0000-0000-000000000010',
    '2026-07-25T06:45:00Z', '2026-07-25T06:46:00Z',
    'Negative fixture with mismatched resolution metadata.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('e3500000-0000-0000-0000-000000000023', 'e3500000-0000-0000-0000-000000000022',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     '2026-07-25T06:45:30Z', 'CEO approves the negative metadata fixture.'),
    ('e3500000-0000-0000-0000-000000000024', 'e3500000-0000-0000-0000-000000000022',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     '2026-07-25T06:45:35Z', 'CTO approves the negative metadata fixture.');
  rejected := false;
  begin
    insert into scaler.evaluation_policy_versions (
      evaluation_policy_version_id, version_number, predecessor_evaluation_policy_version_id,
      scenario_set_version_refs, blueprint_version_id, decision_taxonomy_version_id,
      participant_roles, metrics, threshold_selection_rule_version_id,
      blueprint_alignment_threshold, critical_blueprint_alignment_threshold, threshold_status,
      approved_transition_id, effective_from, content_hash,
      u07_threshold_calculation_registration_id, u07_resolution_metadata
    ) values (
      'e3500000-0000-0000-0000-000000000021', 2,
      'e3000000-0000-0000-0000-000000000001', successor.scenario_set_version_refs,
      successor.blueprint_version_id, successor.decision_taxonomy_version_id,
      successor.participant_roles, successor.metrics, successor.threshold_selection_rule_version_id,
      0.931, 1.000, 'frozen', 'e3500000-0000-0000-0000-000000000022',
      '2026-07-25T06:46:30Z', repeat('0', 64),
      'e3400000-0000-0000-0000-000000000001',
      jsonb_build_object(
        'unknown_slot_key', 'U07',
        'judgment_set_hash', successor.u07_resolution_metadata ->> 'judgment_set_hash',
        'resample_seed', (successor.u07_resolution_metadata ->> 'resample_seed')::bigint,
        'observed_alignment_rate', calculation.observed_alignment_rate,
        'lower_confidence_bound', calculation.lower_confidence_bound,
        'selected_blueprint_alignment_threshold', 0.931,
        'calculation_result_hash', calculation.result_hash,
        'resolved_at', '2026-07-25T06:46:30Z'::timestamptz,
        'resolution_rationale', 'Mismatched threshold must fail despite joint approval.'
      )
    );
  exception when others then
    if sqlerrm not like '%U07 resolution metadata does not match%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'joint approval accepted U07 metadata that mismatched the calculation'; end if;

  rejected := false;
  begin
    insert into scaler.evaluation_policy_versions (
      evaluation_policy_version_id, version_number, predecessor_evaluation_policy_version_id,
      scenario_set_version_refs, blueprint_version_id, decision_taxonomy_version_id,
      participant_roles, metrics, threshold_selection_rule_version_id,
      blueprint_alignment_threshold, critical_blueprint_alignment_threshold, threshold_status,
      approved_transition_id, effective_from, content_hash
    ) values (
      'e3500000-0000-0000-0000-000000000021', 2,
      'e3000000-0000-0000-0000-000000000001', successor.scenario_set_version_refs,
      successor.blueprint_version_id, successor.decision_taxonomy_version_id,
      successor.participant_roles, successor.metrics, successor.threshold_selection_rule_version_id,
      0.900, 1.000, 'frozen', 'e3500000-0000-0000-0000-000000000022',
      '2026-07-25T06:46:30Z', repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%first successor EvaluationPolicyVersion requires completed U07 resolution%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'unresolved first successor EvaluationPolicyVersion was accepted'; end if;

  insert into scaler.governance_transitions values (
    'e3500000-0000-0000-0000-000000000032',
    'EvaluationPolicyVersion:e3500000-0000-0000-0000-000000000031',
    'candidate', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'e3500000-0000-0000-0000-000000000010',
    '2026-07-25T06:38:00Z', '2026-07-25T06:39:00Z',
    'Negative fixture attempting resolution before calculation registration.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('e3500000-0000-0000-0000-000000000033', 'e3500000-0000-0000-0000-000000000032',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     '2026-07-25T06:38:30Z', 'CEO negative ordering fixture.'),
    ('e3500000-0000-0000-0000-000000000034', 'e3500000-0000-0000-0000-000000000032',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     '2026-07-25T06:38:35Z', 'CTO negative ordering fixture.');
  rejected := false;
  begin
    perform scaler.resolve_u07_threshold(
      'e3500000-0000-0000-0000-000000000031',
      'e3000000-0000-0000-0000-000000000001',
      'e3400000-0000-0000-0000-000000000001',
      'e3500000-0000-0000-0000-000000000032',
      '2026-07-25T06:39:30Z',
      'This must not resolve before the calculation registration exists.'
    );
  exception when others then
    if sqlerrm not like '%U07 resolution metadata does not match%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'U07 policy was created before calculation registration'; end if;
  if exists (
    select 1 from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = 'e3500000-0000-0000-0000-000000000031'
  ) then raise exception 'premature U07 resolution changed authoritative policy state'; end if;

  begin
    update scaler.evaluation_policy_versions
    set u07_resolution_metadata = u07_resolution_metadata || '{"resolution_rationale":"rewritten"}'::jsonb
    where evaluation_policy_version_id = successor.evaluation_policy_version_id;
  exception when sqlstate '55000' then
    immutable_rejections := immutable_rejections + 1;
  end;
  begin
    delete from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = successor.evaluation_policy_version_id;
  exception when sqlstate '55000' then
    immutable_rejections := immutable_rejections + 1;
  end;
  if immutable_rejections <> 2 then
    raise exception 'approved U07 successor threshold or resolution metadata was mutable';
  end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_3_2,
  policy.version_number,
  policy.blueprint_alignment_threshold,
  policy.critical_blueprint_alignment_threshold,
  policy.u07_resolution_metadata ->> 'unknown_slot_key' as resolved_unknown_slot,
  policy.content_hash
from scaler.evaluation_policy_versions policy
where policy.evaluation_policy_version_id = 'e3500000-0000-0000-0000-000000000001';

rollback;
