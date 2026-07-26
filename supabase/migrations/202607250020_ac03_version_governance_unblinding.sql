create table scaler.calibration_unblinding_events (
  calibration_unblinding_event_id uuid primary key,
  evaluation_session_id uuid not null unique
    references scaler.evaluation_sessions (evaluation_session_id),
  blueprint_version_id uuid not null references scaler.blueprint_versions (blueprint_version_id),
  decision_taxonomy_version_id uuid not null
    references scaler.decision_taxonomy_versions (decision_taxonomy_version_id),
  evaluation_policy_version_id uuid not null
    references scaler.evaluation_policy_versions (evaluation_policy_version_id),
  requested_by_actor_id uuid not null references scaler.actors (actor_id),
  unblinded_at timestamptz not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$')
);

create function scaler.validate_calibration_unblinding_event() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  blueprint scaler.blueprint_versions%rowtype;
  taxonomy scaler.decision_taxonomy_versions%rowtype;
  policy scaler.evaluation_policy_versions%rowtype;
  requester scaler.actors%rowtype;
  expected_hash text;
begin
  select * into strict evaluation
  from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select * into strict blueprint
  from scaler.blueprint_versions
  where blueprint_version_id = new.blueprint_version_id;
  select * into strict taxonomy
  from scaler.decision_taxonomy_versions
  where decision_taxonomy_version_id = new.decision_taxonomy_version_id;
  select * into strict policy
  from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = new.evaluation_policy_version_id;
  select * into strict requester
  from scaler.actors
  where actor_id = new.requested_by_actor_id;

  if evaluation.blueprint_version_id <> new.blueprint_version_id
    or evaluation.decision_taxonomy_version_id <> new.decision_taxonomy_version_id
    or evaluation.evaluation_policy_version_id <> new.evaluation_policy_version_id
    or policy.blueprint_version_id <> new.blueprint_version_id
    or policy.decision_taxonomy_version_id <> new.decision_taxonomy_version_id then
    raise exception 'calibration unblinding versions must match the EvaluationSession and EvaluationPolicyVersion';
  end if;

  if requester.actor_kind <> 'human'
    or requester.actor_role not in ('ceo', 'cto') then
    raise exception 'calibration unblinding must be requested by a human CEO or CTO';
  end if;

  if blueprint.effective_from > new.unblinded_at
    or taxonomy.effective_from > new.unblinded_at
    or policy.effective_from > new.unblinded_at then
    raise exception 'calibration unblinding is blocked until every required governed version approval is valid';
  end if;

  if evaluation.purpose <> 'calibration'
    or not evaluation.blinded
    or evaluation.status <> 'completed'
    or new.unblinded_at <= evaluation.completed_at then
    raise exception 'calibration unblinding requires a completed blinded calibration session';
  end if;

  perform scaler.require_joint_executive_approval(
    blueprint.approved_transition_id,
    'BlueprintVersion:' || blueprint.blueprint_version_id::text,
    blueprint.effective_from
  );
  perform scaler.require_joint_executive_approval(
    taxonomy.approved_transition_id,
    'DecisionTaxonomyVersion:' || taxonomy.decision_taxonomy_version_id::text,
    taxonomy.effective_from
  );
  perform scaler.require_joint_executive_approval(
    policy.approved_transition_id,
    'EvaluationPolicyVersion:' || policy.evaluation_policy_version_id::text,
    policy.effective_from
  );

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'calibration_unblinding_event_id', new.calibration_unblinding_event_id,
    'evaluation_session_id', new.evaluation_session_id,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'evaluation_policy_version_id', new.evaluation_policy_version_id,
    'requested_by_actor_id', new.requested_by_actor_id,
    'unblinded_at', new.unblinded_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'CalibrationUnblindingEvent content_hash is not reproducible';
  end if;

  return new;
end;
$$;

create trigger calibration_unblinding_events_validate
before insert on scaler.calibration_unblinding_events
for each row execute function scaler.validate_calibration_unblinding_event();

create trigger calibration_unblinding_events_reject_mutation
before update or delete on scaler.calibration_unblinding_events
for each row execute function scaler.reject_mutation();

create view scaler.evaluation_session_unblinding as
select
  evaluation.evaluation_session_id,
  evaluation.blinded,
  unblinding.unblinded_at,
  unblinding.calibration_unblinding_event_id,
  unblinding.content_hash
from scaler.evaluation_sessions evaluation
left join scaler.calibration_unblinding_events unblinding using (evaluation_session_id);

alter table scaler.calibration_unblinding_events enable row level security;
revoke all on scaler.calibration_unblinding_events from public;
revoke all on scaler.evaluation_session_unblinding from public;
revoke all on function scaler.validate_calibration_unblinding_event() from public;

comment on table scaler.calibration_unblinding_events is
  'Immutable unblinding timestamps admitted only after the bound BlueprintVersion, DecisionTaxonomyVersion, and EvaluationPolicyVersion have valid distinct human CEO and CTO approvals.';
comment on view scaler.evaluation_session_unblinding is
  'Rebuildable projection of the canonical optional EvaluationSession unblinded_at field from append-only events.';
