set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
  attestation scaler.holdout_integrity_attestations%rowtype;
  validation scaler.evaluation_sessions%rowtype;
  sealed_at timestamptz;
  unsealed_at timestamptz;
begin
  select * into strict attestation from scaler.holdout_integrity_attestations
  where holdout_scenario_set_version_id = 'e3600000-0000-0000-0000-000000000001';

  select occurred_at into sealed_at from scaler.holdout_lifecycle_events
  where holdout_scenario_set_version_id = attestation.holdout_scenario_set_version_id
    and to_state = 'sealed';
  select occurred_at into unsealed_at from scaler.holdout_lifecycle_events
  where holdout_scenario_set_version_id = attestation.holdout_scenario_set_version_id
    and to_state = 'unsealed';

  if attestation.scenario_count <> 24
    or attestation.overlap_count <> 0
    or attestation.status <> 'PASS'
    or cardinality(attestation.prior_scenario_set_version_refs) <> 2
    or attestation.evaluated_at < sealed_at
    or attestation.evaluated_at >= unsealed_at then
    raise exception 'holdout attestation did not prove exactly 24 sealed previously unseen scenarios';
  end if;

  select count(*) into actual
  from scaler.scenarios holdout_scenario
  where holdout_scenario.scenario_set_version_id = attestation.holdout_scenario_set_version_id
    and exists (
      select 1 from scaler.scenarios prior_scenario
      where prior_scenario.scenario_set_version_id = any(attestation.prior_scenario_set_version_refs)
        and (
          prior_scenario.stable_key = holdout_scenario.stable_key
          or scaler.normalized_scenario_fingerprint(prior_scenario.case_content)
             = scaler.normalized_scenario_fingerprint(holdout_scenario.case_content)
        )
    );
  if actual <> 0 then
    raise exception 'holdout scenarios overlap development or calibration content';
  end if;

  if attestation.content_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
    'holdout_integrity_attestation_id', attestation.holdout_integrity_attestation_id,
    'holdout_scenario_set_version_id', attestation.holdout_scenario_set_version_id,
    'prior_scenario_set_version_refs', attestation.prior_scenario_set_version_refs,
    'scenario_count', attestation.scenario_count,
    'overlap_count', attestation.overlap_count,
    'evaluated_at', attestation.evaluated_at,
    'status', attestation.status
  )::text, 'UTF8'), 'sha256'), 'hex') then
    raise exception 'HoldoutIntegrityAttestation hash is not reproducible';
  end if;

  select * into strict validation from scaler.evaluation_sessions
  where purpose = 'validation';
  if (select count(*) from scaler.evaluation_sessions) <> 3
    or (select count(*) from scaler.evaluation_sessions prior
        where prior.purpose = 'calibration'
          and prior.completed_at < validation.started_at) <> 2
    or validation.scenario_set_version_id <> attestation.holdout_scenario_set_version_id
    or validation.started_at <= (
      select frozen_at from scaler.agreement_threshold_freezes
      where holdout_scenario_set_version_id = validation.scenario_set_version_id
    )
    or validation.started_at < unsealed_at
    or validation.completed_at > (
      select occurred_at from scaler.holdout_lifecycle_events
      where holdout_scenario_set_version_id = attestation.holdout_scenario_set_version_id
        and to_state = 'completed'
    ) then
    raise exception 'holdout validation was not the third blinded session after threshold freezing and authorized unsealing';
  end if;

  select count(*) into actual from scaler.clean_sessions
  where evaluation_session_id = validation.evaluation_session_id;
  if actual <> 4 then raise exception 'holdout validation requires exactly four isolated clean sessions'; end if;

  select count(*) into actual from scaler.judgment_records
  where evaluation_session_id = validation.evaluation_session_id;
  if actual <> 96 then raise exception 'holdout validation requires exactly 96 independent judgments'; end if;

  select count(*) into actual
  from (
    select judgment.scenario_id, judgment.evaluator_actor_id
    from scaler.judgment_records judgment
    where judgment.evaluation_session_id = validation.evaluation_session_id
    group by judgment.scenario_id, judgment.evaluator_actor_id
    having count(*) = 1
  ) independent_pairs;
  if actual <> 96 then raise exception 'holdout judgments are not an independent 24 by 4 cross-product'; end if;

  select count(*) into actual
  from unnest(validation.participant_actor_ids) evaluator_actor_id
  cross join scaler.scenarios scenario
  where scenario.scenario_set_version_id = validation.scenario_set_version_id
    and not exists (
      select 1 from scaler.judgment_records judgment
      where judgment.evaluation_session_id = validation.evaluation_session_id
        and judgment.scenario_id = scenario.scenario_id
        and judgment.evaluator_actor_id = evaluator_actor_id
    );
  if actual <> 0 then raise exception 'holdout validation is missing required independent judgments'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  attempted scaler.evaluation_sessions%rowtype;
begin
  select * into strict attempted from scaler.evaluation_sessions where purpose = 'validation';
  attempted.evaluation_session_id := 'e3800000-0000-0000-0000-000000000091';
  attempted.scenario_set_version_id := 'e3000000-0000-0000-0000-000000000011';
  attempted.result_manifest_hash := repeat('9', 64);
  begin
    insert into scaler.evaluation_sessions select attempted.*;
  exception when others then
    if sqlerrm not like '%must be the third blinded session after threshold freezing%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a development or calibration set was accepted as holdout validation'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  attempted scaler.evaluation_sessions%rowtype;
begin
  select * into strict attempted from scaler.evaluation_sessions where purpose = 'validation';
  attempted.evaluation_session_id := 'e3800000-0000-0000-0000-000000000093';
  attempted.started_at := '2026-07-25T08:04:30Z';
  attempted.completed_at := '2026-08-25T08:58:00Z';
  attempted.result_artifact_id := 'f3800000-0000-0000-0000-000000000004';
  attempted.result_manifest_hash := repeat('7', 64);
  begin
    insert into scaler.evaluation_sessions select attempted.*;
  exception when others then
    if sqlerrm not like '%must be the third blinded session after threshold freezing%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'validation EvaluationSession started before threshold freezing'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  attempted scaler.holdout_integrity_attestations%rowtype;
begin
  select * into strict attempted from scaler.holdout_integrity_attestations;
  attempted.holdout_integrity_attestation_id := 'e3800000-0000-0000-0000-000000000092';
  attempted.holdout_scenario_set_version_id := 'e3000000-0000-0000-0000-000000000011';
  attempted.content_hash := repeat('8', 64);
  begin
    insert into scaler.holdout_integrity_attestations select attempted.*;
  exception when others then
    if sqlerrm not like '%exactly 24 sealed previously unseen scenarios disjoint%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'an unsealed or non-holdout set received a holdout integrity attestation'; end if;
end;
$$;

do $$
declare
  mutation_rejections integer := 0;
begin
  begin
    update scaler.holdout_integrity_attestations set overlap_count = 0;
  exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin
    delete from scaler.holdout_integrity_attestations;
  exception when others then mutation_rejections := mutation_rejections + 1; end;
  if mutation_rejections <> 2 then
    raise exception 'expected two immutable holdout-attestation mutation rejections, got %', mutation_rejections;
  end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_4_2,
  attestation.scenario_count,
  attestation.overlap_count,
  (select count(*) from scaler.evaluation_sessions) as blinded_session_count,
  (select count(*) from scaler.judgment_records judgment
   join scaler.evaluation_sessions evaluation using (evaluation_session_id)
   where evaluation.purpose = 'validation') as independent_judgment_count
from scaler.holdout_integrity_attestations attestation;

rollback;
