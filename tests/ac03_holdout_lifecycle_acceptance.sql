set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
  threshold_freeze scaler.agreement_threshold_freezes%rowtype;
  lifecycle_states scaler.holdout_lifecycle_state[];
begin
  select * into strict threshold_freeze from scaler.agreement_threshold_freezes
  where agreement_threshold_freeze_id = 'e3700000-0000-0000-0000-000000000001';

  if threshold_freeze.raw_agreement_threshold <> (
      select agreement_threshold from scaler.evaluation_policy_versions
      where evaluation_policy_version_id = threshold_freeze.evaluation_policy_version_id
    )
    or threshold_freeze.fleiss_kappa_threshold <> (
      select fleiss_kappa_threshold from scaler.evaluation_policy_versions
      where evaluation_policy_version_id = threshold_freeze.evaluation_policy_version_id
    )
    or threshold_freeze.frozen_at >= (
      select occurred_at from scaler.holdout_lifecycle_events where to_state = 'unsealed'
    ) then
    raise exception 'raw-agreement and Fleiss-kappa thresholds were not frozen before unsealing';
  end if;

  select count(*) into actual
  from scaler.holdout_lifecycle_events lifecycle
  where lifecycle.holdout_scenario_set_version_id = threshold_freeze.holdout_scenario_set_version_id;
  if actual <> 3 then raise exception 'expected exactly three holdout lifecycle events, got %', actual; end if;

  select array_agg(lifecycle.to_state order by lifecycle.occurred_at)
  into lifecycle_states
  from scaler.holdout_lifecycle_events lifecycle
  where lifecycle.holdout_scenario_set_version_id = threshold_freeze.holdout_scenario_set_version_id;
  if lifecycle_states is distinct from array['sealed', 'unsealed', 'completed']::scaler.holdout_lifecycle_state[] then
    raise exception 'holdout lifecycle did not follow sealed to unsealed to completed';
  end if;

  select count(*) into actual
  from scaler.holdout_lifecycle_events lifecycle
  where lifecycle.holdout_scenario_set_version_id = threshold_freeze.holdout_scenario_set_version_id
    and lifecycle.to_state in ('unsealed', 'completed')
    and lifecycle.agreement_threshold_freeze_id = threshold_freeze.agreement_threshold_freeze_id;
  if actual <> 2 then
    raise exception 'unsealed and completed states did not pin the same frozen thresholds';
  end if;

  select count(*) into actual
  from scaler.evaluation_sessions evaluation
  where evaluation.scenario_set_version_id = threshold_freeze.holdout_scenario_set_version_id;
  if actual <> 0 then raise exception 'holdout reused a calibration EvaluationSession'; end if;

  select count(*) into actual
  from scaler.evaluation_policy_versions policy
  where threshold_freeze.holdout_scenario_set_version_id = any(policy.scenario_set_version_refs);
  if actual <> 0 then raise exception 'holdout scenario set was not disjoint from calibration policy inputs'; end if;

  if threshold_freeze.content_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
    'agreement_threshold_freeze_id', threshold_freeze.agreement_threshold_freeze_id,
    'evaluation_policy_version_id', threshold_freeze.evaluation_policy_version_id,
    'holdout_scenario_set_version_id', threshold_freeze.holdout_scenario_set_version_id,
    'raw_agreement_threshold', threshold_freeze.raw_agreement_threshold,
    'fleiss_kappa_threshold', threshold_freeze.fleiss_kappa_threshold,
    'approved_transition_id', threshold_freeze.approved_transition_id,
    'frozen_at', threshold_freeze.frozen_at
  )::text, 'UTF8'), 'sha256'), 'hex') then
    raise exception 'AgreementThresholdFreeze hash does not bind both thresholds';
  end if;

  select count(*) into actual
  from scaler.holdout_lifecycle_events lifecycle
  where lifecycle.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'holdout_lifecycle_event_id', lifecycle.holdout_lifecycle_event_id,
    'holdout_scenario_set_version_id', lifecycle.holdout_scenario_set_version_id,
    'previous_event_id', lifecycle.previous_event_id,
    'from_state', lifecycle.from_state,
    'to_state', lifecycle.to_state,
    'agreement_threshold_freeze_id', lifecycle.agreement_threshold_freeze_id,
    'occurred_at', lifecycle.occurred_at,
    'requested_by_actor_id', lifecycle.requested_by_actor_id,
    'rationale', lifecycle.rationale
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 3 then raise exception 'holdout lifecycle event hashes are not reproducible'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
begin
  insert into scaler.governance_transitions values (
    'e3700000-0000-0000-0000-000000000082',
    'AgreementThresholdFreeze:e3700000-0000-0000-0000-000000000081',
    'candidate', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'e3500000-0000-0000-0000-000000000010',
    '2026-07-25T08:03:00Z', '2026-07-25T08:04:00Z',
    'Negative fixture must not let unresolved U07 authorize holdout use.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('e3700000-0000-0000-0000-000000000083', 'e3700000-0000-0000-0000-000000000082',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     '2026-07-25T08:03:20Z', 'CEO negative unresolved-U07 fixture.'),
    ('e3700000-0000-0000-0000-000000000084', 'e3700000-0000-0000-0000-000000000082',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     '2026-07-25T08:03:30Z', 'CTO negative unresolved-U07 fixture.');
  begin
    insert into scaler.agreement_threshold_freezes (
      agreement_threshold_freeze_id, evaluation_policy_version_id,
      holdout_scenario_set_version_id, raw_agreement_threshold,
      fleiss_kappa_threshold, approved_transition_id, frozen_at, content_hash
    ) values (
      'e3700000-0000-0000-0000-000000000091',
      'e3000000-0000-0000-0000-000000000001',
      'e3600000-0000-0000-0000-000000000001',
      0.800, 0.600, 'e3700000-0000-0000-0000-000000000082',
      '2026-07-25T08:05:30Z', repeat('6', 64)
    );
  exception when others then
    if sqlerrm not like '%effective U07-resolved frozen EvaluationPolicyVersion%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'unresolved U07 policy authorized holdout threshold freezing'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  attempted scaler.holdout_lifecycle_events%rowtype;
begin
  select * into strict attempted from scaler.holdout_lifecycle_events where to_state = 'unsealed';
  attempted.holdout_lifecycle_event_id := 'e3710000-0000-0000-0000-000000000091';
  attempted.agreement_threshold_freeze_id := null;
  attempted.content_hash := repeat('9', 64);
  begin
    insert into scaler.holdout_lifecycle_events select attempted.*;
  exception when others then
    if sqlerrm not like '%requires previously frozen raw-agreement and Fleiss-kappa thresholds%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'holdout unsealed without frozen agreement thresholds'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  attempted scaler.holdout_lifecycle_events%rowtype;
begin
  select * into strict attempted from scaler.holdout_lifecycle_events where to_state = 'unsealed';
  attempted.holdout_lifecycle_event_id := 'e3710000-0000-0000-0000-000000000092';
  attempted.occurred_at := '2026-07-25T08:04:30Z';
  attempted.content_hash := repeat('8', 64);
  begin
    insert into scaler.holdout_lifecycle_events select attempted.*;
  exception when others then
    if sqlerrm not like '%requires previously frozen raw-agreement and Fleiss-kappa thresholds%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'holdout unsealed before the threshold freeze and sealed-until boundary'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  attempted scaler.holdout_lifecycle_events%rowtype;
begin
  select * into strict attempted from scaler.holdout_lifecycle_events where to_state = 'completed';
  attempted.holdout_lifecycle_event_id := 'e3710000-0000-0000-0000-000000000093';
  attempted.previous_event_id := 'e3710000-0000-0000-0000-000000000001';
  attempted.from_state := 'sealed';
  attempted.content_hash := repeat('7', 64);
  begin
    insert into scaler.holdout_lifecycle_events select attempted.*;
  exception when others then
    if sqlerrm not like '%invalid holdout lifecycle transition%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'holdout skipped directly from sealed to completed'; end if;
end;
$$;

do $$
declare
  mutation_rejections integer := 0;
begin
  begin
    update scaler.agreement_threshold_freezes
    set raw_agreement_threshold = 0.850;
  exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin
    update scaler.agreement_threshold_freezes
    set fleiss_kappa_threshold = 0.650;
  exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin
    delete from scaler.agreement_threshold_freezes;
  exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin
    update scaler.holdout_lifecycle_events
    set agreement_threshold_freeze_id = agreement_threshold_freeze_id;
  exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin
    delete from scaler.holdout_lifecycle_events;
  exception when others then mutation_rejections := mutation_rejections + 1; end;

  if mutation_rejections <> 5 then
    raise exception 'expected five frozen-threshold/lifecycle mutation rejections, got %', mutation_rejections;
  end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_4_1,
  threshold_freeze.raw_agreement_threshold,
  threshold_freeze.fleiss_kappa_threshold,
  threshold_freeze.frozen_at,
  (select max(occurred_at) from scaler.holdout_lifecycle_events where to_state = 'unsealed') as unsealed_at,
  (select count(*) from scaler.holdout_lifecycle_events) as lifecycle_event_count
from scaler.agreement_threshold_freezes threshold_freeze;

rollback;
