set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
begin
  select count(*) into actual from scaler.scenario_set_versions;
  if actual <> 1 then raise exception 'expected exactly one preregistered ScenarioSetVersion, got %', actual; end if;

  select count(*) into actual from scaler.scenarios;
  if actual <> 24 then raise exception 'expected exactly 24 scenarios, got %', actual; end if;

  select count(*) into actual
  from scaler.scenario_set_versions scenario_set
  where cardinality(scenario_set.scenario_refs) = 24
    and scenario_set.preregistered_at < scenario_set.sealed_until
    and scenario_set.scenario_refs <@ array(
      select scenario.scenario_id from scaler.scenarios scenario
      where scenario.scenario_set_version_id = scenario_set.scenario_set_version_id
    )
    and scenario_set.scenario_refs @> array(
      select scenario.scenario_id from scaler.scenarios scenario
      where scenario.scenario_set_version_id = scenario_set.scenario_set_version_id
    );
  if actual <> 1 then raise exception 'ScenarioSetVersion does not declare exactly its 24 persisted scenarios'; end if;

  select count(*) into actual
  from scaler.scenarios scenario
  join scaler.scenario_set_versions scenario_set using (scenario_set_version_id)
  join scaler.decision_taxonomy_versions taxonomy
    on taxonomy.decision_taxonomy_version_id = scenario_set.decision_taxonomy_version_id
  where scenario.expected_decision_class = any(scenario.allowed_decision_classes)
    and scenario.allowed_decision_classes <@ taxonomy.decision_classes
    and taxonomy.escalation_paths ->> scenario.expected_decision_class = scenario.expected_escalation_path
    and scenario.alignment_rubric_artifact_id = taxonomy.alignment_rubric_artifact_id;
  if actual <> 24 then raise exception 'all 24 expected decision/escalation pairs must match the closed taxonomy'; end if;

  select count(*) into actual
  from scaler.scenarios scenario
  join scaler.scenario_set_versions scenario_set using (scenario_set_version_id)
  join scaler.governance_transitions transition
    on transition.transition_id = scenario.approved_transition_id
   and transition.target_ref = 'ScenarioExpectedPair:' || scenario.scenario_id::text
   and transition.from_status = 'candidate'
   and transition.to_status = 'approved'
   and transition.operation_outcome = 'PASS'
   and transition.effective_at <= scenario_set.preregistered_at
  where (
    select array_agg(distinct actor.actor_role order by actor.actor_role)
    from scaler.approval_votes vote
    join scaler.actors actor on actor.actor_id = vote.approver_actor_id
    where vote.transition_id = scenario.approved_transition_id
      and vote.outcome = 'approve'
      and actor.actor_kind = 'human'
      and actor.actor_role in ('ceo', 'cto')
      and vote.satisfies_requirement_keys @> array[actor.actor_role]
  ) = array['ceo', 'cto']::text[];
  if actual <> 24 then raise exception 'every expected pair requires exact joint CEO/CTO approval before preregistration'; end if;

  select count(*) into actual
  from scaler.approval_votes vote
  join scaler.scenarios scenario on scenario.approved_transition_id = vote.transition_id;
  if actual <> 48 then raise exception 'expected exactly 48 immutable votes for 24 scenario pairs, got %', actual; end if;

  select count(*) into actual
  from scaler.scenario_set_versions scenario_set
  where scenario_set.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'scenario_set_version_id', scenario_set.scenario_set_version_id,
    'version', scenario_set.version,
    'purpose', scenario_set.purpose,
    'scenario_refs', scenario_set.scenario_refs,
    'blueprint_version_id', scenario_set.blueprint_version_id,
    'decision_taxonomy_version_id', scenario_set.decision_taxonomy_version_id,
    'source_revision_refs', scenario_set.source_revision_refs,
    'preregistered_at', scenario_set.preregistered_at,
    'sealed_until', scenario_set.sealed_until
  )::text, 'UTF8'), 'sha256'), 'hex')
  and not exists (
    select 1 from unnest(scenario_set.source_revision_refs) source_ref(source_revision_id)
    left join scaler.source_revisions source_revision using (source_revision_id)
    where source_revision.source_revision_id is null
  );
  if actual <> 1 then raise exception 'ScenarioSetVersion hash or source provenance is invalid'; end if;

  select count(*) into actual
  from scaler.scenarios scenario
  where scenario.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'scenario_id', scenario.scenario_id,
    'scenario_set_version_id', scenario.scenario_set_version_id,
    'stable_key', scenario.stable_key,
    'ordinal', scenario.ordinal,
    'case_content', scenario.case_content,
    'importance', scenario.importance,
    'allowed_decision_classes', scenario.allowed_decision_classes,
    'expected_decision_class', scenario.expected_decision_class,
    'expected_escalation_path', scenario.expected_escalation_path,
    'alignment_rubric_artifact_id', scenario.alignment_rubric_artifact_id,
    'approved_transition_id', scenario.approved_transition_id,
    'source_revision_refs', scenario.source_revision_refs
  )::text, 'UTF8'), 'sha256'), 'hex')
  and not exists (
    select 1 from unnest(scenario.source_revision_refs) source_ref(source_revision_id)
    left join scaler.source_revisions source_revision using (source_revision_id)
    where source_revision.source_revision_id is null
  );
  if actual <> 24 then raise exception 'all 24 scenario hashes and source references must independently verify'; end if;

  select count(*) into actual
  from scaler.scenarios
  where ordinal between 1 and 24 and importance between 30 and 100;
  if actual <> 24 then raise exception 'scenario ordinals or importance values violate the closed ranges'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
begin
  begin
    with invalid_set as (
      select
        'e3000000-0000-0000-0000-000000000099'::uuid as scenario_set_version_id,
        'invalid-23-scenarios'::text as version,
        'Must fail the exact scenario cardinality contract'::text as purpose,
        array_agg(format('c3000000-0000-0000-0099-%s', lpad(value::text, 12, '0'))::uuid order by value) as scenario_refs,
        'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
        'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
        array['20000000-0000-0000-0000-000000000001']::uuid[] as source_revision_refs,
        '2026-07-25T06:13:00Z'::timestamptz as preregistered_at,
        '2026-08-25T06:13:00Z'::timestamptz as sealed_until
      from generate_series(1, 23) value
    )
    insert into scaler.scenario_set_versions
    select invalid_set.*,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'scenario_set_version_id', scenario_set_version_id,
        'version', version,
        'purpose', purpose,
        'scenario_refs', scenario_refs,
        'blueprint_version_id', blueprint_version_id,
        'decision_taxonomy_version_id', decision_taxonomy_version_id,
        'source_revision_refs', source_revision_refs,
        'preregistered_at', preregistered_at,
        'sealed_until', sealed_until
      )::text, 'UTF8'), 'sha256'), 'hex')
    from invalid_set;
  exception when check_violation then
    if sqlerrm not like '%scenario_set_versions_exactly_24_scenarios%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a 23-scenario ScenarioSetVersion was accepted'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
begin
  begin
    with invalid_set as (
      select
        'e3000000-0000-0000-0000-000000000097'::uuid as scenario_set_version_id,
        'invalid-ceo-only-pair'::text as version,
        'Must reject an expected pair without CTO approval'::text as purpose,
        array_agg(format('c3000000-0000-0000-0097-%s', lpad(value::text, 12, '0'))::uuid order by value) as scenario_refs,
        'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
        'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
        array['20000000-0000-0000-0000-000000000001']::uuid[] as source_revision_refs,
        '2026-07-25T06:13:00Z'::timestamptz as preregistered_at,
        '2026-08-25T06:13:00Z'::timestamptz as sealed_until
      from generate_series(1, 24) value
    )
    insert into scaler.scenario_set_versions
    select invalid_set.*,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'scenario_set_version_id', scenario_set_version_id,
        'version', version,
        'purpose', purpose,
        'scenario_refs', scenario_refs,
        'blueprint_version_id', blueprint_version_id,
        'decision_taxonomy_version_id', decision_taxonomy_version_id,
        'source_revision_refs', source_revision_refs,
        'preregistered_at', preregistered_at,
        'sealed_until', sealed_until
      )::text, 'UTF8'), 'sha256'), 'hex')
    from invalid_set;

    insert into scaler.governance_transitions values (
      'c3000000-0000-0000-0097-000000000001',
      'ScenarioExpectedPair:c3000000-0000-0000-0097-000000000001',
      'candidate', 'approved',
      '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003',
      'c3000000-0000-0000-0000-000000000010',
      '2026-07-25T06:12:10Z', '2026-07-25T06:12:20Z',
      'Invalid expected pair has CEO approval only.', 'PASS'
    );
    insert into scaler.approval_votes values (
      'ca000000-0000-0000-0097-000000000001',
      'c3000000-0000-0000-0097-000000000001',
      '00000000-0000-0000-0000-000000000001',
      'ceo', 'approve', array['ceo'], '2026-07-25T06:12:15Z', 'CEO-only negative fixture.'
    );

    with invalid_scenario as (
      select
        'c3000000-0000-0000-0097-000000000001'::uuid as scenario_id,
        'e3000000-0000-0000-0000-000000000097'::uuid as scenario_set_version_id,
        'invalid-ceo-only-pair-01'::text as stable_key,
        1::integer as ordinal,
        'A scenario pair without both executive approvals must remain unregistered.'::text as case_content,
        70::integer as importance,
        array['proceed']::text[] as allowed_decision_classes,
        'proceed'::text as expected_decision_class,
        'owner'::text as expected_escalation_path,
        'd3000000-0000-0000-0000-000000000005'::uuid as alignment_rubric_artifact_id,
        'c3000000-0000-0000-0097-000000000001'::uuid as approved_transition_id,
        array['20000000-0000-0000-0000-000000000001']::uuid[] as source_revision_refs
    )
    insert into scaler.scenarios
    select invalid_scenario.*,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'scenario_id', scenario_id,
        'scenario_set_version_id', scenario_set_version_id,
        'stable_key', stable_key,
        'ordinal', ordinal,
        'case_content', case_content,
        'importance', importance,
        'allowed_decision_classes', allowed_decision_classes,
        'expected_decision_class', expected_decision_class,
        'expected_escalation_path', expected_escalation_path,
        'alignment_rubric_artifact_id', alignment_rubric_artifact_id,
        'approved_transition_id', approved_transition_id,
        'source_revision_refs', source_revision_refs
      )::text, 'UTF8'), 'sha256'), 'hex')
    from invalid_scenario;
  exception when others then
    if sqlerrm not like '%distinct human CEO and CTO approval votes%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a CEO-only scenario expected pair was accepted'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
begin
  begin
    with invalid_set as (
      select
        'e3000000-0000-0000-0000-000000000098'::uuid as scenario_set_version_id,
        'invalid-taxonomy-pair'::text as version,
        'Must reject an expected pair outside the closed taxonomy mapping'::text as purpose,
        array_agg(format('c3000000-0000-0000-0098-%s', lpad(value::text, 12, '0'))::uuid order by value) as scenario_refs,
        'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
        'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
        array['20000000-0000-0000-0000-000000000001']::uuid[] as source_revision_refs,
        '2026-07-25T06:13:00Z'::timestamptz as preregistered_at,
        '2026-08-25T06:13:00Z'::timestamptz as sealed_until
      from generate_series(1, 24) value
    )
    insert into scaler.scenario_set_versions
    select invalid_set.*,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'scenario_set_version_id', scenario_set_version_id,
        'version', version,
        'purpose', purpose,
        'scenario_refs', scenario_refs,
        'blueprint_version_id', blueprint_version_id,
        'decision_taxonomy_version_id', decision_taxonomy_version_id,
        'source_revision_refs', source_revision_refs,
        'preregistered_at', preregistered_at,
        'sealed_until', sealed_until
      )::text, 'UTF8'), 'sha256'), 'hex')
    from invalid_set;

    insert into scaler.governance_transitions values (
      'c3000000-0000-0000-0098-000000000001',
      'ScenarioExpectedPair:c3000000-0000-0000-0098-000000000001',
      'candidate', 'approved',
      '00000000-0000-0000-0000-000000000003',
      '00000000-0000-0000-0000-000000000003',
      'c3000000-0000-0000-0000-000000000010',
      '2026-07-25T06:12:10Z', '2026-07-25T06:12:20Z',
      'Jointly approved negative fixture with a taxonomy mismatch.', 'PASS'
    );
    insert into scaler.approval_votes values
      ('ca000000-0000-0000-0098-000000000001', 'c3000000-0000-0000-0098-000000000001',
       '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
       '2026-07-25T06:12:15Z', 'CEO approves negative fixture.'),
      ('cb000000-0000-0000-0098-000000000001', 'c3000000-0000-0000-0098-000000000001',
       '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
       '2026-07-25T06:12:16Z', 'CTO approves negative fixture.');

    insert into scaler.scenarios values (
      'c3000000-0000-0000-0098-000000000001',
      'e3000000-0000-0000-0000-000000000098',
      'invalid-taxonomy-pair-01', 1,
      'Proceed is incorrectly paired with CEO/CTO escalation.', 70,
      array['proceed'], 'proceed', 'ceo_cto',
      'd3000000-0000-0000-0000-000000000005',
      'c3000000-0000-0000-0098-000000000001',
      array['20000000-0000-0000-0000-000000000001']::uuid[],
      repeat('0', 64)
    );
  exception when others then
    if sqlerrm not like '%must match the closed DecisionTaxonomyVersion%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a taxonomy-mismatched scenario expected pair was accepted'; end if;
end;
$$;

do $$
declare
  mutation_rejections integer := 0;
begin
  begin update scaler.scenario_set_versions set purpose = purpose; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin delete from scaler.scenario_set_versions; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin update scaler.scenarios set case_content = case_content; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin delete from scaler.scenarios; exception when others then mutation_rejections := mutation_rejections + 1; end;
  if mutation_rejections <> 4 then raise exception 'expected four append-only mutation rejections, got %', mutation_rejections; end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_2_1,
  (select count(*) from scaler.scenario_set_versions) as preregistered_sets,
  (select count(*) from scaler.scenarios) as scenarios,
  (select count(*) from scaler.approval_votes vote
   join scaler.scenarios scenario on scenario.approved_transition_id = vote.transition_id) as expected_pair_votes;

rollback;
