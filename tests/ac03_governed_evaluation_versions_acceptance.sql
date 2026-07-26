set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
  mutation_rejections integer := 0;
  table_name text;
  rejected boolean := false;
begin
  select count(*) into actual from scaler.blueprint_versions;
  if actual <> 1 then raise exception 'expected exactly one BlueprintVersion, got %', actual; end if;
  select count(*) into actual from scaler.decision_taxonomy_versions;
  if actual <> 1 then raise exception 'expected exactly one DecisionTaxonomyVersion, got %', actual; end if;
  select count(*) into actual from scaler.threshold_selection_rule_versions;
  if actual <> 1 then raise exception 'expected exactly one threshold_selection_rule_v1, got %', actual; end if;
  select count(*) into actual from scaler.evaluation_policy_versions;
  if actual <> 1 then raise exception 'expected exactly one EvaluationPolicyVersion, got %', actual; end if;

  select count(*) into actual
  from (
    select approved_transition_id,
      'BlueprintVersion:' || blueprint_version_id::text as expected_target_ref,
      effective_from
    from scaler.blueprint_versions
    union all
    select approved_transition_id,
      'DecisionTaxonomyVersion:' || decision_taxonomy_version_id::text,
      effective_from
    from scaler.decision_taxonomy_versions
    union all
    select approved_transition_id,
      'ThresholdSelectionRuleVersion:' || threshold_selection_rule_version_id::text,
      effective_from
    from scaler.threshold_selection_rule_versions
    union all
    select approved_transition_id,
      'EvaluationPolicyVersion:' || evaluation_policy_version_id::text,
      effective_from
    from scaler.evaluation_policy_versions
  ) version_record
  join scaler.governance_transitions transition on transition.transition_id = version_record.approved_transition_id
  where transition.target_ref = version_record.expected_target_ref
    and transition.from_status = 'candidate'
    and transition.to_status = 'approved'
    and transition.operation_outcome = 'PASS'
    and transition.effective_at is not null
    and transition.effective_at <= version_record.effective_from
    and (
      select count(distinct actor.actor_role)
      from scaler.approval_votes vote
      join scaler.actors actor on actor.actor_id = vote.approver_actor_id
      where vote.transition_id = transition.transition_id
        and vote.outcome = 'approve'
        and actor.actor_kind = 'human'
        and actor.actor_role in ('ceo', 'cto')
        and vote.satisfies_requirement_keys @> array[actor.actor_role]
    ) = 2;
  if actual <> 4 then raise exception 'all four lifecycle records require exact joint CEO/CTO approval'; end if;

  select count(*) into actual
  from scaler.blueprint_versions blueprint
  where blueprint.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'blueprint_version_id', blueprint.blueprint_version_id,
    'version', blueprint.version,
    'title', blueprint.title,
    'governing_claim_revision_refs', blueprint.governing_claim_revision_refs,
    'governing_relationship_assertion_refs', blueprint.governing_relationship_assertion_refs,
    'source_revision_refs', blueprint.source_revision_refs,
    'approved_transition_id', blueprint.approved_transition_id,
    'effective_from', blueprint.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
  and not exists (
    select 1 from unnest(blueprint.source_revision_refs) source_ref(source_revision_id)
    where not exists (
      select 1 from scaler.source_revisions source_revision
      where source_revision.source_revision_id = source_ref.source_revision_id
    )
  );
  if actual <> 1 then raise exception 'BlueprintVersion hash or source lineage is invalid'; end if;

  select count(*) into actual
  from scaler.decision_taxonomy_versions taxonomy
  where taxonomy.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'decision_taxonomy_version_id', taxonomy.decision_taxonomy_version_id,
    'version', taxonomy.version,
    'decision_classes', taxonomy.decision_classes,
    'escalation_paths', taxonomy.escalation_paths,
    'alignment_rubric_artifact_id', taxonomy.alignment_rubric_artifact_id,
    'approved_transition_id', taxonomy.approved_transition_id,
    'effective_from', taxonomy.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
  and cardinality(taxonomy.decision_classes) = 6
  and taxonomy.decision_classes @> array['unknown'];
  if actual <> 1 then raise exception 'DecisionTaxonomyVersion hash or closed values are invalid'; end if;

  select count(*) into actual
  from scaler.threshold_selection_rule_versions selection_rule
  where selection_rule.version = 'threshold_selection_rule_v1'
    and selection_rule.policy_range = '{"blueprint_alignment":{"minimum":0.900,"maximum":1.000},"critical_blueprint_alignment":{"minimum":1.000,"maximum":1.000},"raw_agreement":{"minimum":0.800,"maximum":0.950},"fleiss_kappa":{"minimum":0.600,"maximum":0.850},"relation":"blueprint_lte_critical"}'::jsonb
    and selection_rule.calculation_method = '{"statistic":"exact_structured_pair_alignment","resample_unit":"judgment","resample_count":10000,"confidence_level":0.95,"lower_quantile":0.05,"resample_algorithm":"sha256_counter_v1","rounding":"floor_0.001"}'::jsonb
    and selection_rule.calibration_session_count = 2
    and selection_rule.requires_disjoint_sealed_holdout
    and selection_rule.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
      'threshold_selection_rule_version_id', selection_rule.threshold_selection_rule_version_id,
      'version', selection_rule.version,
      'policy_range', selection_rule.policy_range,
      'calculation_method', selection_rule.calculation_method,
      'calibration_session_count', selection_rule.calibration_session_count,
      'requires_disjoint_sealed_holdout', selection_rule.requires_disjoint_sealed_holdout,
      'approved_transition_id', selection_rule.approved_transition_id,
      'effective_from', selection_rule.effective_from
    )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 1 then raise exception 'threshold_selection_rule_v1 registration or hash is invalid'; end if;

  select count(*) into actual
  from scaler.evaluation_policy_versions policy
  where policy.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_policy_version_id', policy.evaluation_policy_version_id,
    'version_number', policy.version_number,
    'predecessor_evaluation_policy_version_id', policy.predecessor_evaluation_policy_version_id,
    'scenario_set_version_refs', policy.scenario_set_version_refs,
    'blueprint_version_id', policy.blueprint_version_id,
    'decision_taxonomy_version_id', policy.decision_taxonomy_version_id,
    'participant_roles', policy.participant_roles,
    'metrics', policy.metrics,
    'threshold_selection_rule_version_id', policy.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', policy.blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', policy.critical_blueprint_alignment_threshold,
    'threshold_status', policy.threshold_status,
    'approved_transition_id', policy.approved_transition_id,
    'effective_from', policy.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
  and policy.blueprint_alignment_threshold = 0.900
  and policy.critical_blueprint_alignment_threshold = 1.000
  and policy.version_number = 1
  and policy.predecessor_evaluation_policy_version_id is null
  and policy.threshold_selection_rule_version_id = 'e3000000-0000-0000-0000-000000000021'
  and policy.threshold_status = 'frozen';
  if actual <> 1 then raise exception 'EvaluationPolicyVersion hash or frozen thresholds are invalid'; end if;

  select count(*) into actual
  from scaler.scenarios scenario
  join scaler.scenario_set_versions scenario_set using (scenario_set_version_id)
  join scaler.evaluation_policy_versions policy
    on scenario_set.scenario_set_version_id = any(policy.scenario_set_version_refs)
  join scaler.governance_transitions transition
    on transition.transition_id = scenario.approved_transition_id
   and transition.target_ref = 'ScenarioExpectedPair:' || scenario.scenario_id::text
   and transition.operation_outcome = 'PASS'
  where scenario_set.blueprint_version_id = policy.blueprint_version_id
    and scenario_set.decision_taxonomy_version_id = policy.decision_taxonomy_version_id;
  if actual <> 48 then
    raise exception 'all scenarios and expected pairs must share the policy blueprint and taxonomy versions';
  end if;

  begin
    insert into scaler.governance_transitions values (
      'b3000000-0000-0000-0000-000000000102', 'BlueprintVersion:b3000000-0000-0000-0000-000000000101',
      'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003', 'b3000000-0000-0000-0000-000000000110',
      '2026-07-25T07:00:00Z', '2026-07-25T07:01:00Z', 'Negative fixture with CEO only.', 'PASS'
    );
    insert into scaler.approval_votes values (
      'b3000000-0000-0000-0000-000000000103', 'b3000000-0000-0000-0000-000000000102',
      '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
      '2026-07-25T07:00:30Z', 'CEO-only negative fixture.'
    );
    insert into scaler.blueprint_versions values (
      'b3000000-0000-0000-0000-000000000101', 'invalid-ceo-only', 'Must be rejected',
      array['ClaimRevision:invalid'], array['RelationshipAssertion:invalid'],
      array['20000000-0000-0000-0000-000000000001']::uuid[],
      'b3000000-0000-0000-0000-000000000102', '2026-07-25T07:01:30Z', repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%distinct human CEO and CTO approval votes%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a CEO-only BlueprintVersion was accepted'; end if;

  rejected := false;
  begin
    insert into scaler.governance_transitions values (
      'd3000000-0000-0000-0000-000000000102', 'DecisionTaxonomyVersion:d3000000-0000-0000-0000-000000000101',
      'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000110',
      '2026-07-25T07:02:00Z', '2026-07-25T07:03:00Z', 'Negative fixture with wrong content hash.', 'PASS'
    );
    insert into scaler.approval_votes values
      ('d3000000-0000-0000-0000-000000000103', 'd3000000-0000-0000-0000-000000000102',
       '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
       '2026-07-25T07:02:30Z', 'CEO negative hash fixture.'),
      ('d3000000-0000-0000-0000-000000000104', 'd3000000-0000-0000-0000-000000000102',
       '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
       '2026-07-25T07:02:35Z', 'CTO negative hash fixture.');
    insert into scaler.decision_taxonomy_versions values (
      'd3000000-0000-0000-0000-000000000101', 'invalid-hash', array['unknown'], '{"unknown":"hold"}',
      'd3000000-0000-0000-0000-000000000005', 'd3000000-0000-0000-0000-000000000102',
      '2026-07-25T07:03:30Z', repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%content_hash is not reproducible%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a DecisionTaxonomyVersion with a false hash was accepted'; end if;

  rejected := false;
  begin
    insert into scaler.governance_transitions values (
      'e3000000-0000-0000-0000-000000000102', 'EvaluationPolicyVersion:e3000000-0000-0000-0000-000000000101',
      'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000110',
      '2026-07-25T07:04:00Z', '2026-07-25T07:05:00Z', 'Negative fixture below registered range.', 'PASS'
    );
    insert into scaler.approval_votes values
      ('e3000000-0000-0000-0000-000000000103', 'e3000000-0000-0000-0000-000000000102',
       '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
       '2026-07-25T07:04:30Z', 'CEO range fixture.'),
      ('e3000000-0000-0000-0000-000000000104', 'e3000000-0000-0000-0000-000000000102',
       '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
       '2026-07-25T07:04:35Z', 'CTO range fixture.');
    insert into scaler.evaluation_policy_versions values (
      'e3000000-0000-0000-0000-000000000101', 1, null,
      array['e3000000-0000-0000-0000-000000000111']::uuid[],
      'b3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
      array['ceo', 'cto'], '{"agreement":{"formula":"fleiss_kappa_v1"}}',
      'e3000000-0000-0000-0000-000000000021', 0.899, 1.000, 'frozen',
      'e3000000-0000-0000-0000-000000000102', '2026-07-25T07:05:30Z', repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%outside threshold_selection_rule_v1 policy_range%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'an EvaluationPolicyVersion outside the registered range was accepted'; end if;

  rejected := false;
  begin
    insert into scaler.governance_transitions values (
      'e3000000-0000-0000-0000-000000000112', 'EvaluationPolicyVersion:e3000000-0000-0000-0000-000000000111',
      'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000110',
      '2026-07-25T07:05:40Z', '2026-07-25T07:05:50Z', 'Negative fixture attempting a second root for a changed threshold.', 'PASS'
    );
    insert into scaler.approval_votes values
      ('e3000000-0000-0000-0000-000000000113', 'e3000000-0000-0000-0000-000000000112',
       '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
       '2026-07-25T07:05:42Z', 'CEO second-root fixture.'),
      ('e3000000-0000-0000-0000-000000000114', 'e3000000-0000-0000-0000-000000000112',
       '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
       '2026-07-25T07:05:44Z', 'CTO second-root fixture.');
    insert into scaler.evaluation_policy_versions values (
      'e3000000-0000-0000-0000-000000000111', 1, null,
      array[
        'e3000000-0000-0000-0000-000000000011',
        'e3000000-0000-0000-0000-000000000012'
      ]::uuid[],
      'b3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
      array['ceo', 'cto', 'security_lead', 'authorized_agent'],
      '{"agreement":{"formula":"fleiss_kappa_v1"},"blueprint_alignment":{"match":"exact_structured_pair"}}',
      'e3000000-0000-0000-0000-000000000021', 0.950, 1.000, 'frozen',
      'e3000000-0000-0000-0000-000000000112', '2026-07-25T07:05:55Z', repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%chronological direct successor version%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a changed threshold was accepted as a second root policy'; end if;

  rejected := false;
  begin
    insert into scaler.governance_transitions values (
      'e3000000-0000-0000-0000-000000000122', 'EvaluationPolicyVersion:e3000000-0000-0000-0000-000000000121',
      'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000120',
      '2026-07-25T07:06:00Z', '2026-07-25T07:07:00Z', 'Negative fixture skipping a successor version.', 'PASS'
    );
    insert into scaler.approval_votes values
      ('e3000000-0000-0000-0000-000000000123', 'e3000000-0000-0000-0000-000000000122',
       '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
       '2026-07-25T07:06:30Z', 'CEO skipped successor fixture.'),
      ('e3000000-0000-0000-0000-000000000124', 'e3000000-0000-0000-0000-000000000122',
       '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
       '2026-07-25T07:06:35Z', 'CTO skipped successor fixture.');
    insert into scaler.evaluation_policy_versions values (
      'e3000000-0000-0000-0000-000000000121', 3, 'e3000000-0000-0000-0000-000000000001',
      array[
        'e3000000-0000-0000-0000-000000000011',
        'e3000000-0000-0000-0000-000000000012'
      ]::uuid[],
      'b3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
      array['ceo', 'cto', 'security_lead', 'authorized_agent'],
      '{"agreement":{"formula":"fleiss_kappa_v1"},"blueprint_alignment":{"match":"exact_structured_pair"}}',
      'e3000000-0000-0000-0000-000000000021', 0.950, 1.000, 'frozen',
      'e3000000-0000-0000-0000-000000000122', '2026-07-25T07:07:30Z', repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%chronological direct successor version%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'an EvaluationPolicyVersion skipped its direct successor'; end if;

  insert into scaler.governance_transitions values (
    'e3000000-0000-0000-0000-000000000132', 'EvaluationPolicyVersion:e3000000-0000-0000-0000-000000000131',
    'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000130',
    '2026-07-25T07:08:00Z', '2026-07-25T07:09:00Z', 'Approved direct threshold successor fixture.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('e3000000-0000-0000-0000-000000000133', 'e3000000-0000-0000-0000-000000000132',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     '2026-07-25T07:08:30Z', 'CEO approves direct threshold successor.'),
    ('e3000000-0000-0000-0000-000000000134', 'e3000000-0000-0000-0000-000000000132',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     '2026-07-25T07:08:35Z', 'CTO approves direct threshold successor.');
  with successor as (
    select
      'e3000000-0000-0000-0000-000000000131'::uuid as evaluation_policy_version_id,
      2::integer as version_number,
      'e3000000-0000-0000-0000-000000000001'::uuid as predecessor_evaluation_policy_version_id,
      array[
        'e3000000-0000-0000-0000-000000000011',
        'e3000000-0000-0000-0000-000000000012'
      ]::uuid[] as scenario_set_version_refs,
      'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
      'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
      array['ceo', 'cto', 'security_lead', 'authorized_agent']::text[] as participant_roles,
      '{"agreement":{"formula":"fleiss_kappa_v1"},"blueprint_alignment":{"match":"exact_structured_pair"}}'::jsonb as metrics,
      'e3000000-0000-0000-0000-000000000021'::uuid as threshold_selection_rule_version_id,
      0.950::numeric(4,3) as blueprint_alignment_threshold,
      1.000::numeric(4,3) as critical_blueprint_alignment_threshold,
      'frozen'::scaler.evaluation_threshold_status as threshold_status,
      'e3000000-0000-0000-0000-000000000132'::uuid as approved_transition_id,
      '2026-07-25T07:09:30Z'::timestamptz as effective_from
  )
  insert into scaler.evaluation_policy_versions
  select successor.*,
    encode(extensions.digest(convert_to(jsonb_build_object(
      'evaluation_policy_version_id', evaluation_policy_version_id,
      'version_number', version_number,
      'predecessor_evaluation_policy_version_id', predecessor_evaluation_policy_version_id,
      'scenario_set_version_refs', scenario_set_version_refs,
      'blueprint_version_id', blueprint_version_id,
      'decision_taxonomy_version_id', decision_taxonomy_version_id,
      'participant_roles', participant_roles,
      'metrics', metrics,
      'threshold_selection_rule_version_id', threshold_selection_rule_version_id,
      'blueprint_alignment_threshold', blueprint_alignment_threshold,
      'critical_blueprint_alignment_threshold', critical_blueprint_alignment_threshold,
      'threshold_status', threshold_status,
      'approved_transition_id', approved_transition_id,
      'effective_from', effective_from
    )::text, 'UTF8'), 'sha256'), 'hex')
  from successor;

  if not exists (
    select 1 from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = 'e3000000-0000-0000-0000-000000000131'
      and version_number = 2
      and predecessor_evaluation_policy_version_id = 'e3000000-0000-0000-0000-000000000001'
      and blueprint_alignment_threshold = 0.950
  ) then raise exception 'approved direct threshold successor was not recorded'; end if;

  foreach table_name in array array[
    'blueprint_versions', 'decision_taxonomy_versions',
    'threshold_selection_rule_versions', 'evaluation_policy_versions'
  ] loop
    begin
      execute format('update scaler.%I set content_hash = content_hash', table_name);
    exception when sqlstate '55000' then
      mutation_rejections := mutation_rejections + 1;
    end;
    begin
      execute format('delete from scaler.%I', table_name);
    exception when sqlstate '55000' then
      mutation_rejections := mutation_rejections + 1;
    end;
  end loop;
  if mutation_rejections <> 8 then
    raise exception 'expected eight append-only mutation rejections, got %', mutation_rejections;
  end if;

  if exists (
    select 1 from scaler.blueprint_versions where version = 'invalid-ceo-only'
  ) or exists (
    select 1 from scaler.decision_taxonomy_versions where version = 'invalid-hash'
  ) then raise exception 'a rejected lifecycle record changed authoritative state'; end if;
end;
$$;

select
  (select count(*) from scaler.blueprint_versions) as blueprint_versions,
  (select count(*) from scaler.decision_taxonomy_versions) as decision_taxonomy_versions,
  (select count(*) from scaler.threshold_selection_rule_versions) as threshold_selection_rule_versions,
  (select count(*) from scaler.evaluation_policy_versions) as evaluation_policy_versions,
  (select count(*) from scaler.approval_votes vote
   where vote.transition_id in (
     'b3000000-0000-0000-0000-000000000002',
     'd3000000-0000-0000-0000-000000000002',
     'e3000000-0000-0000-0000-000000000022',
     'e3000000-0000-0000-0000-000000000002'
   )) as executive_votes,
  'PASS' as ac03_sub_ac_3_1;

rollback;
