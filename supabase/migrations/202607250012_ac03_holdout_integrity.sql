create type scaler.holdout_integrity_status as enum ('PASS', 'FAIL');

create table scaler.holdout_integrity_attestations (
  holdout_integrity_attestation_id uuid primary key,
  holdout_scenario_set_version_id uuid not null unique
    references scaler.scenario_set_versions (scenario_set_version_id),
  prior_scenario_set_version_refs uuid[] not null,
  scenario_count integer not null check (scenario_count = 24),
  overlap_count integer not null check (overlap_count = 0),
  evaluated_at timestamptz not null,
  status scaler.holdout_integrity_status not null check (status = 'PASS'),
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  check (cardinality(prior_scenario_set_version_refs) > 0),
  check (scaler.uuid_array_is_unique(prior_scenario_set_version_refs))
);

create function scaler.normalized_scenario_fingerprint(case_content text) returns text
language sql
immutable
strict
set search_path = ''
as $$
  select encode(extensions.digest(
    convert_to(lower(regexp_replace(btrim(case_content), '\s+', ' ', 'g')), 'UTF8'),
    'sha256'
  ), 'hex');
$$;

create function scaler.validate_holdout_integrity_attestation() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  holdout scaler.scenario_set_versions%rowtype;
  expected_prior_refs uuid[];
  actual_scenario_count integer;
  actual_overlap_count integer;
  sealed_at timestamptz;
  unsealed_at timestamptz;
begin
  select * into strict holdout from scaler.scenario_set_versions
  where scenario_set_version_id = new.holdout_scenario_set_version_id;

  select coalesce(array_agg(prior.scenario_set_version_id order by prior.scenario_set_version_id), '{}')
  into expected_prior_refs
  from scaler.scenario_set_versions prior
  where prior.scenario_set_version_id <> holdout.scenario_set_version_id
    and prior.preregistered_at < holdout.preregistered_at
    and prior.purpose not like '%holdout%';

  select count(*) into actual_scenario_count
  from scaler.scenarios scenario
  where scenario.scenario_set_version_id = holdout.scenario_set_version_id;

  select count(*) into actual_overlap_count
  from scaler.scenarios holdout_scenario
  where holdout_scenario.scenario_set_version_id = holdout.scenario_set_version_id
    and exists (
      select 1
      from scaler.scenarios prior_scenario
      where prior_scenario.scenario_set_version_id = any(expected_prior_refs)
        and (
          prior_scenario.stable_key = holdout_scenario.stable_key
          or scaler.normalized_scenario_fingerprint(prior_scenario.case_content)
             = scaler.normalized_scenario_fingerprint(holdout_scenario.case_content)
        )
    );

  select lifecycle.occurred_at into sealed_at
  from scaler.holdout_lifecycle_events lifecycle
  where lifecycle.holdout_scenario_set_version_id = holdout.scenario_set_version_id
    and lifecycle.to_state = 'sealed';
  select lifecycle.occurred_at into unsealed_at
  from scaler.holdout_lifecycle_events lifecycle
  where lifecycle.holdout_scenario_set_version_id = holdout.scenario_set_version_id
    and lifecycle.to_state = 'unsealed';

  if holdout.purpose not like '%holdout%'
    or expected_prior_refs = '{}'
    or new.prior_scenario_set_version_refs <> expected_prior_refs
    or actual_scenario_count <> 24
    or new.scenario_count <> actual_scenario_count
    or actual_overlap_count <> 0
    or new.overlap_count <> actual_overlap_count
    or sealed_at is null
    or unsealed_at is null
    or new.evaluated_at < sealed_at
    or new.evaluated_at >= unsealed_at then
    raise exception 'holdout integrity requires exactly 24 sealed previously unseen scenarios disjoint from all development and calibration sets';
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'holdout_integrity_attestation_id', new.holdout_integrity_attestation_id,
    'holdout_scenario_set_version_id', new.holdout_scenario_set_version_id,
    'prior_scenario_set_version_refs', new.prior_scenario_set_version_refs,
    'scenario_count', new.scenario_count,
    'overlap_count', new.overlap_count,
    'evaluated_at', new.evaluated_at,
    'status', new.status
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'HoldoutIntegrityAttestation content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create trigger holdout_integrity_attestations_validate
before insert on scaler.holdout_integrity_attestations
for each row execute function scaler.validate_holdout_integrity_attestation();

create trigger holdout_integrity_attestations_reject_mutation
before update or delete on scaler.holdout_integrity_attestations
for each row execute function scaler.reject_mutation();

alter table scaler.evaluation_sessions
  drop constraint evaluation_sessions_purpose_check;
alter table scaler.evaluation_sessions
  add constraint evaluation_sessions_purpose_check
  check (purpose in ('calibration', 'validation'));

create or replace function scaler.validate_evaluation_session() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  policy scaler.evaluation_policy_versions%rowtype;
  scenario_set scaler.scenario_set_versions%rowtype;
  required_actor_count integer;
  unsealed_at timestamptz;
  holdout_completed_at timestamptz;
  threshold_frozen_at timestamptz;
  prior_calibration_session_count integer;
  prior_validation_session_count integer;
begin
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = new.evaluation_policy_version_id;
  select * into strict scenario_set from scaler.scenario_set_versions
  where scenario_set_version_id = new.scenario_set_version_id;

  if new.blueprint_version_id <> policy.blueprint_version_id
    or new.blueprint_version_id <> scenario_set.blueprint_version_id
    or new.decision_taxonomy_version_id <> policy.decision_taxonomy_version_id
    or new.decision_taxonomy_version_id <> scenario_set.decision_taxonomy_version_id
    or policy.effective_from > new.started_at
    or scenario_set.preregistered_at > new.started_at then
    raise exception 'EvaluationSession versions are not a valid preregistered blinded evaluation bundle';
  end if;

  if new.purpose = 'calibration' then
    if not new.scenario_set_version_id = any(policy.scenario_set_version_refs)
      or scenario_set.sealed_until <= new.completed_at then
      raise exception 'EvaluationSession versions are not a valid preregistered blinded evaluation bundle';
    end if;
  else
    select threshold_freeze.frozen_at into threshold_frozen_at
    from scaler.agreement_threshold_freezes threshold_freeze
    where threshold_freeze.evaluation_policy_version_id = new.evaluation_policy_version_id
      and threshold_freeze.holdout_scenario_set_version_id = new.scenario_set_version_id;
    select lifecycle.occurred_at into unsealed_at
    from scaler.holdout_lifecycle_events lifecycle
    where lifecycle.holdout_scenario_set_version_id = new.scenario_set_version_id
      and lifecycle.to_state = 'unsealed';
    select lifecycle.occurred_at into holdout_completed_at
    from scaler.holdout_lifecycle_events lifecycle
    where lifecycle.holdout_scenario_set_version_id = new.scenario_set_version_id
      and lifecycle.to_state = 'completed';

    select count(*) into prior_calibration_session_count
    from scaler.evaluation_sessions evaluation
    where evaluation.purpose = 'calibration'
      and evaluation.blinded
      and evaluation.status = 'completed'
      and evaluation.scenario_set_version_id = any(policy.scenario_set_version_refs)
      and evaluation.completed_at < new.started_at;
    select count(*) into prior_validation_session_count
    from scaler.evaluation_sessions evaluation
    where evaluation.purpose = 'validation'
      and evaluation.blueprint_version_id = new.blueprint_version_id
      and evaluation.decision_taxonomy_version_id = new.decision_taxonomy_version_id
      and evaluation.started_at < new.started_at;

    if scenario_set.purpose not like '%holdout%'
      or new.scenario_set_version_id = any(policy.scenario_set_version_refs)
      or threshold_frozen_at is null
      or threshold_frozen_at >= new.started_at
      or prior_calibration_session_count <> 2
      or prior_validation_session_count <> 0
      or not exists (
        select 1 from scaler.holdout_integrity_attestations attestation
        where attestation.holdout_scenario_set_version_id = new.scenario_set_version_id
          and attestation.status = 'PASS'
          and attestation.scenario_count = 24
          and attestation.overlap_count = 0
          and attestation.evaluated_at < unsealed_at
      )
      or unsealed_at is null
      or holdout_completed_at is null
      or new.started_at < unsealed_at
      or new.completed_at > holdout_completed_at then
      raise exception 'validation EvaluationSession must be the third blinded session after threshold freezing on an attested unseen disjoint holdout';
    end if;
  end if;

  select count(distinct required_role) into required_actor_count
  from (
    select case
      when actor.actor_kind = 'human' and actor.actor_role in ('ceo', 'cto', 'security_lead')
        then actor.actor_role
      when actor.actor_kind = 'agent' and actor.human_sponsor_actor_id is not null
        then 'authorized_agent'
    end required_role
    from scaler.actors actor
    where actor.actor_id = any(new.participant_actor_ids)
  ) participant_roles
  where required_role is not null;
  if required_actor_count <> 4
    or not policy.participant_roles @> array['ceo', 'cto', 'security_lead', 'authorized_agent']::text[] then
    raise exception 'EvaluationSession requires the four required actors: CEO, CTO, security lead, and authorized agent';
  end if;
  return new;
end;
$$;

alter table scaler.holdout_integrity_attestations enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.holdout_integrity_attestations is
  'Immutable sealed-time proof that one holdout contains exactly 24 scenarios with no stable-key or normalized-content overlap against every prior development and calibration set.';
