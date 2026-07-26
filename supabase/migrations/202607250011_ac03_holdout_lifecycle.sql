create type scaler.holdout_lifecycle_state as enum ('sealed', 'unsealed', 'completed');

create table scaler.agreement_threshold_freezes (
  agreement_threshold_freeze_id uuid primary key,
  evaluation_policy_version_id uuid not null
    references scaler.evaluation_policy_versions (evaluation_policy_version_id),
  holdout_scenario_set_version_id uuid not null
    references scaler.scenario_set_versions (scenario_set_version_id),
  raw_agreement_threshold numeric(4,3) not null
    check (raw_agreement_threshold between 0 and 1),
  fleiss_kappa_threshold numeric(4,3) not null
    check (fleiss_kappa_threshold between -1 and 1),
  approved_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  frozen_at timestamptz not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  unique (evaluation_policy_version_id, holdout_scenario_set_version_id)
);

create table scaler.holdout_lifecycle_events (
  holdout_lifecycle_event_id uuid primary key,
  holdout_scenario_set_version_id uuid not null
    references scaler.scenario_set_versions (scenario_set_version_id),
  previous_event_id uuid unique
    references scaler.holdout_lifecycle_events (holdout_lifecycle_event_id),
  from_state scaler.holdout_lifecycle_state,
  to_state scaler.holdout_lifecycle_state not null,
  agreement_threshold_freeze_id uuid
    references scaler.agreement_threshold_freezes (agreement_threshold_freeze_id),
  occurred_at timestamptz not null,
  requested_by_actor_id uuid not null references scaler.actors (actor_id),
  rationale text not null check (btrim(rationale) <> ''),
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  check (
    (previous_event_id is null and from_state is null and to_state = 'sealed'
      and agreement_threshold_freeze_id is null)
    or (previous_event_id is not null and from_state is not null
      and agreement_threshold_freeze_id is not null)
  )
);

create unique index holdout_lifecycle_events_one_root_per_holdout
  on scaler.holdout_lifecycle_events (holdout_scenario_set_version_id)
  where previous_event_id is null;

create function scaler.validate_agreement_threshold_freeze() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  policy scaler.evaluation_policy_versions%rowtype;
  holdout scaler.scenario_set_versions%rowtype;
begin
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = new.evaluation_policy_version_id;
  select * into strict holdout from scaler.scenario_set_versions
  where scenario_set_version_id = new.holdout_scenario_set_version_id;

  if policy.threshold_status <> 'frozen'
    or policy.effective_from > new.frozen_at
    or policy.u07_threshold_calculation_registration_id is null
    or policy.u07_resolution_metadata ->> 'unknown_slot_key' is distinct from 'U07'
    or (policy.u07_resolution_metadata ->> 'resolved_at')::timestamptz > new.frozen_at then
    raise exception 'agreement thresholds require an effective U07-resolved frozen EvaluationPolicyVersion';
  end if;
  if holdout.blueprint_version_id <> policy.blueprint_version_id
    or holdout.decision_taxonomy_version_id <> policy.decision_taxonomy_version_id
    or holdout.preregistered_at > new.frozen_at
    or holdout.purpose not like '%holdout%'
    or new.holdout_scenario_set_version_id = any(policy.scenario_set_version_refs)
    or exists (
      select 1 from scaler.evaluation_sessions evaluation
      where evaluation.scenario_set_version_id = new.holdout_scenario_set_version_id
    ) then
    raise exception 'agreement thresholds must bind a disjoint preregistered holdout';
  end if;

  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'AgreementThresholdFreeze:' || new.agreement_threshold_freeze_id::text,
    new.frozen_at
  );

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'agreement_threshold_freeze_id', new.agreement_threshold_freeze_id,
    'evaluation_policy_version_id', new.evaluation_policy_version_id,
    'holdout_scenario_set_version_id', new.holdout_scenario_set_version_id,
    'raw_agreement_threshold', new.raw_agreement_threshold,
    'fleiss_kappa_threshold', new.fleiss_kappa_threshold,
    'approved_transition_id', new.approved_transition_id,
    'frozen_at', new.frozen_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'AgreementThresholdFreeze content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_holdout_lifecycle_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  previous_event scaler.holdout_lifecycle_events%rowtype;
  threshold_freeze scaler.agreement_threshold_freezes%rowtype;
  threshold_policy scaler.evaluation_policy_versions%rowtype;
  holdout scaler.scenario_set_versions%rowtype;
begin
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.requested_by_actor_id
      and actor.actor_kind = 'human'
  ) then
    raise exception 'holdout lifecycle transitions require a human actor';
  end if;

  select * into strict holdout from scaler.scenario_set_versions
  where scenario_set_version_id = new.holdout_scenario_set_version_id;

  if new.previous_event_id is null then
    if holdout.purpose not like '%holdout%'
      or new.occurred_at < holdout.preregistered_at
      or new.occurred_at >= holdout.sealed_until then
      raise exception 'sealed holdout lifecycle requires a preregistered holdout inside its seal window';
    end if;
  else
    select * into strict previous_event from scaler.holdout_lifecycle_events
    where holdout_lifecycle_event_id = new.previous_event_id;

    if previous_event.holdout_scenario_set_version_id <> new.holdout_scenario_set_version_id
      or previous_event.to_state <> new.from_state
      or new.occurred_at <= previous_event.occurred_at
      or not (
        (new.from_state = 'sealed' and new.to_state = 'unsealed')
        or (new.from_state = 'unsealed' and new.to_state = 'completed')
      ) then
      raise exception 'invalid holdout lifecycle transition';
    end if;

    if new.agreement_threshold_freeze_id is null then
      raise exception 'holdout unsealing requires previously frozen raw-agreement and Fleiss-kappa thresholds';
    end if;

    select * into strict threshold_freeze from scaler.agreement_threshold_freezes
    where agreement_threshold_freeze_id = new.agreement_threshold_freeze_id;
    select * into strict threshold_policy from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = threshold_freeze.evaluation_policy_version_id;
    if threshold_freeze.holdout_scenario_set_version_id
         <> new.holdout_scenario_set_version_id
      or threshold_freeze.frozen_at > new.occurred_at
      or threshold_policy.u07_threshold_calculation_registration_id is null
      or threshold_policy.u07_resolution_metadata ->> 'unknown_slot_key' is distinct from 'U07'
      or (threshold_policy.u07_resolution_metadata ->> 'resolved_at')::timestamptz
           > threshold_freeze.frozen_at
      or (new.to_state = 'unsealed' and new.occurred_at < holdout.sealed_until)
      or (new.from_state = 'unsealed'
        and previous_event.agreement_threshold_freeze_id
          <> new.agreement_threshold_freeze_id) then
      raise exception 'holdout unsealing requires previously frozen raw-agreement and Fleiss-kappa thresholds';
    end if;
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'holdout_lifecycle_event_id', new.holdout_lifecycle_event_id,
    'holdout_scenario_set_version_id', new.holdout_scenario_set_version_id,
    'previous_event_id', new.previous_event_id,
    'from_state', new.from_state,
    'to_state', new.to_state,
    'agreement_threshold_freeze_id', new.agreement_threshold_freeze_id,
    'occurred_at', new.occurred_at,
    'requested_by_actor_id', new.requested_by_actor_id,
    'rationale', new.rationale
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'HoldoutLifecycleEvent content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create trigger agreement_threshold_freezes_validate
before insert on scaler.agreement_threshold_freezes
for each row execute function scaler.validate_agreement_threshold_freeze();

create trigger holdout_lifecycle_events_validate
before insert on scaler.holdout_lifecycle_events
for each row execute function scaler.validate_holdout_lifecycle_event();

create trigger agreement_threshold_freezes_reject_mutation
before update or delete on scaler.agreement_threshold_freezes
for each row execute function scaler.reject_mutation();

create trigger holdout_lifecycle_events_reject_mutation
before update or delete on scaler.holdout_lifecycle_events
for each row execute function scaler.reject_mutation();

alter table scaler.agreement_threshold_freezes enable row level security;
alter table scaler.holdout_lifecycle_events enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.agreement_threshold_freezes is
  'Immutable jointly approved raw-agreement and Fleiss-kappa gates bound to one disjoint holdout.';
comment on table scaler.holdout_lifecycle_events is
  'Append-only sealed-to-unsealed-to-completed state machine; unsealing pins a pre-existing threshold freeze.';
