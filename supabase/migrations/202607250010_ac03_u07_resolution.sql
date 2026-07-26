alter table scaler.evaluation_policy_versions
  add column u07_threshold_calculation_registration_id uuid
    references scaler.threshold_calculation_registrations (threshold_calculation_registration_id),
  add column u07_resolution_metadata jsonb,
  add check (
    (u07_threshold_calculation_registration_id is null and u07_resolution_metadata is null)
    or (u07_threshold_calculation_registration_id is not null
      and jsonb_typeof(u07_resolution_metadata) = 'object')
  );

create or replace function scaler.validate_evaluation_policy_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  selection_rule scaler.threshold_selection_rule_versions%rowtype;
  predecessor scaler.evaluation_policy_versions%rowtype;
  registration scaler.threshold_calculation_registrations%rowtype;
  calculation scaler.u07_threshold_calculation;
  resolution_keys text[];
  registered_scenario_set_refs uuid[];
begin
  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'EvaluationPolicyVersion:' || new.evaluation_policy_version_id::text,
    new.effective_from
  );
  if exists (select 1 from unnest(new.participant_roles) value where btrim(value) = '') then
    raise exception 'EvaluationPolicyVersion participant roles must be non-empty';
  end if;

  select * into selection_rule
  from scaler.threshold_selection_rule_versions
  where threshold_selection_rule_version_id = new.threshold_selection_rule_version_id
    and effective_from <= new.effective_from;
  if not found then
    raise exception 'EvaluationPolicyVersion requires an effective threshold selection rule';
  end if;
  if new.blueprint_alignment_threshold
       not between (selection_rule.policy_range #>> '{blueprint_alignment,minimum}')::numeric
               and (selection_rule.policy_range #>> '{blueprint_alignment,maximum}')::numeric
    or new.critical_blueprint_alignment_threshold
       not between (selection_rule.policy_range #>> '{critical_blueprint_alignment,minimum}')::numeric
               and (selection_rule.policy_range #>> '{critical_blueprint_alignment,maximum}')::numeric
    or new.blueprint_alignment_threshold > new.critical_blueprint_alignment_threshold then
    raise exception 'EvaluationPolicyVersion thresholds are outside threshold_selection_rule_v1 policy_range';
  end if;

  if new.version_number > 1 then
    select * into predecessor
    from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = new.predecessor_evaluation_policy_version_id;
    if not found
      or new.version_number <> predecessor.version_number + 1
      or new.effective_from <= predecessor.effective_from
      or new.scenario_set_version_refs <> predecessor.scenario_set_version_refs
      or new.blueprint_version_id <> predecessor.blueprint_version_id
      or new.decision_taxonomy_version_id <> predecessor.decision_taxonomy_version_id
      or new.threshold_selection_rule_version_id <> predecessor.threshold_selection_rule_version_id then
      raise exception 'EvaluationPolicyVersion threshold changes require a chronological direct successor version';
    end if;
  elsif exists (
    select 1
    from scaler.evaluation_policy_versions existing_policy
    where existing_policy.version_number = 1
      and existing_policy.scenario_set_version_refs = new.scenario_set_version_refs
      and existing_policy.blueprint_version_id = new.blueprint_version_id
      and existing_policy.decision_taxonomy_version_id = new.decision_taxonomy_version_id
      and existing_policy.threshold_selection_rule_version_id = new.threshold_selection_rule_version_id
  ) then
    raise exception 'EvaluationPolicyVersion threshold changes require a chronological direct successor version';
  end if;

  if new.version_number = 1 and new.u07_threshold_calculation_registration_id is not null then
    raise exception 'U07 resolution must be recorded in a successor EvaluationPolicyVersion';
  end if;

  if new.version_number > 1
    and predecessor.u07_threshold_calculation_registration_id is null
    and new.u07_threshold_calculation_registration_id is null then
    raise exception 'first successor EvaluationPolicyVersion requires completed U07 resolution';
  end if;

  if new.version_number > 1 and (
    new.blueprint_alignment_threshold <> predecessor.blueprint_alignment_threshold
    or new.critical_blueprint_alignment_threshold <> predecessor.critical_blueprint_alignment_threshold
  ) and new.u07_threshold_calculation_registration_id is null then
    raise exception 'threshold changes require immutable U07 resolution metadata';
  end if;

  if new.u07_threshold_calculation_registration_id is not null then
    select * into strict registration
    from scaler.threshold_calculation_registrations
    where threshold_calculation_registration_id = new.u07_threshold_calculation_registration_id;
    select * into strict calculation
    from scaler.calculate_u07_threshold(new.u07_threshold_calculation_registration_id);
    select array_agg(distinct evaluation.scenario_set_version_id order by evaluation.scenario_set_version_id)
    into registered_scenario_set_refs
    from scaler.evaluation_sessions evaluation
    where evaluation.evaluation_session_id = any(registration.calibration_session_ids);
    select array_agg(key order by key) into resolution_keys
    from jsonb_object_keys(new.u07_resolution_metadata) key;

    if resolution_keys is distinct from array[
      'calculation_result_hash', 'judgment_set_hash', 'lower_confidence_bound',
      'observed_alignment_rate', 'resample_seed', 'resolution_rationale',
      'resolved_at', 'selected_blueprint_alignment_threshold', 'unknown_slot_key'
    ]::text[]
      or jsonb_typeof(new.u07_resolution_metadata -> 'unknown_slot_key') is distinct from 'string'
      or jsonb_typeof(new.u07_resolution_metadata -> 'resolution_rationale') is distinct from 'string'
      or jsonb_typeof(new.u07_resolution_metadata -> 'resolved_at') is distinct from 'string'
      or jsonb_typeof(new.u07_resolution_metadata -> 'calculation_result_hash') is distinct from 'string'
      or jsonb_typeof(new.u07_resolution_metadata -> 'judgment_set_hash') is distinct from 'string'
      or jsonb_typeof(new.u07_resolution_metadata -> 'resample_seed') is distinct from 'number'
      or jsonb_typeof(new.u07_resolution_metadata -> 'observed_alignment_rate') is distinct from 'number'
      or jsonb_typeof(new.u07_resolution_metadata -> 'lower_confidence_bound') is distinct from 'number'
      or jsonb_typeof(new.u07_resolution_metadata -> 'selected_blueprint_alignment_threshold') is distinct from 'number'
      or new.u07_resolution_metadata ->> 'unknown_slot_key' is distinct from 'U07'
      or nullif(btrim(new.u07_resolution_metadata ->> 'resolution_rationale'), '') is null
      or (new.u07_resolution_metadata ->> 'resolved_at')::timestamptz is distinct from new.effective_from
      or new.u07_resolution_metadata ->> 'calculation_result_hash' is distinct from calculation.result_hash
      or new.u07_resolution_metadata ->> 'judgment_set_hash' is distinct from registration.judgment_set_hash
      or (new.u07_resolution_metadata ->> 'resample_seed')::bigint is distinct from registration.resample_seed
      or registration.registered_at > new.effective_from
      or (new.u07_resolution_metadata ->> 'observed_alignment_rate')::numeric is distinct from calculation.observed_alignment_rate
      or (new.u07_resolution_metadata ->> 'lower_confidence_bound')::numeric is distinct from calculation.lower_confidence_bound
      or (new.u07_resolution_metadata ->> 'selected_blueprint_alignment_threshold')::numeric is distinct from calculation.selected_threshold
      or registration.threshold_selection_rule_version_id <> new.threshold_selection_rule_version_id
      or registered_scenario_set_refs <> new.scenario_set_version_refs
      or new.blueprint_alignment_threshold <> calculation.selected_threshold
      or new.critical_blueprint_alignment_threshold <> predecessor.critical_blueprint_alignment_threshold
      or new.threshold_status <> 'frozen' then
      raise exception 'U07 resolution metadata does not match the registered calculation and direct predecessor';
    end if;
  end if;

  expected_hash := encode(extensions.digest(convert_to((jsonb_build_object(
    'evaluation_policy_version_id', new.evaluation_policy_version_id,
    'version_number', new.version_number,
    'predecessor_evaluation_policy_version_id', new.predecessor_evaluation_policy_version_id,
    'scenario_set_version_refs', new.scenario_set_version_refs,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'participant_roles', new.participant_roles,
    'metrics', new.metrics,
    'threshold_selection_rule_version_id', new.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', new.blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', new.critical_blueprint_alignment_threshold,
    'threshold_status', new.threshold_status,
    'approved_transition_id', new.approved_transition_id,
    'effective_from', new.effective_from
  ) || case when new.u07_threshold_calculation_registration_id is null then '{}'::jsonb else jsonb_build_object(
    'u07_threshold_calculation_registration_id', new.u07_threshold_calculation_registration_id,
    'u07_resolution_metadata', new.u07_resolution_metadata
  ) end)::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'EvaluationPolicyVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.resolve_u07_threshold(
  p_successor_evaluation_policy_version_id uuid,
  p_predecessor_evaluation_policy_version_id uuid,
  p_threshold_calculation_registration_id uuid,
  p_approved_transition_id uuid,
  p_effective_from timestamptz,
  p_resolution_rationale text
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  predecessor scaler.evaluation_policy_versions%rowtype;
  registration scaler.threshold_calculation_registrations%rowtype;
  calculation scaler.u07_threshold_calculation;
  resolution_metadata jsonb;
  successor_hash text;
begin
  if btrim(p_resolution_rationale) = '' then
    raise exception 'U07 resolution rationale must be non-empty';
  end if;
  select * into strict predecessor from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = p_predecessor_evaluation_policy_version_id;
  select * into strict registration from scaler.threshold_calculation_registrations
  where threshold_calculation_registration_id = p_threshold_calculation_registration_id;
  select * into strict calculation
  from scaler.calculate_u07_threshold(p_threshold_calculation_registration_id);

  resolution_metadata := jsonb_build_object(
    'unknown_slot_key', 'U07',
    'judgment_set_hash', registration.judgment_set_hash,
    'resample_seed', registration.resample_seed,
    'observed_alignment_rate', calculation.observed_alignment_rate,
    'lower_confidence_bound', calculation.lower_confidence_bound,
    'selected_blueprint_alignment_threshold', calculation.selected_threshold,
    'calculation_result_hash', calculation.result_hash,
    'resolved_at', p_effective_from,
    'resolution_rationale', p_resolution_rationale
  );
  successor_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_policy_version_id', p_successor_evaluation_policy_version_id,
    'version_number', predecessor.version_number + 1,
    'predecessor_evaluation_policy_version_id', predecessor.evaluation_policy_version_id,
    'scenario_set_version_refs', predecessor.scenario_set_version_refs,
    'blueprint_version_id', predecessor.blueprint_version_id,
    'decision_taxonomy_version_id', predecessor.decision_taxonomy_version_id,
    'participant_roles', predecessor.participant_roles,
    'metrics', predecessor.metrics,
    'threshold_selection_rule_version_id', predecessor.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', calculation.selected_threshold,
    'critical_blueprint_alignment_threshold', predecessor.critical_blueprint_alignment_threshold,
    'threshold_status', 'frozen'::scaler.evaluation_threshold_status,
    'approved_transition_id', p_approved_transition_id,
    'effective_from', p_effective_from,
    'u07_threshold_calculation_registration_id', p_threshold_calculation_registration_id,
    'u07_resolution_metadata', resolution_metadata
  )::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.evaluation_policy_versions (
    evaluation_policy_version_id, version_number, predecessor_evaluation_policy_version_id,
    scenario_set_version_refs, blueprint_version_id, decision_taxonomy_version_id,
    participant_roles, metrics, threshold_selection_rule_version_id,
    blueprint_alignment_threshold, critical_blueprint_alignment_threshold, threshold_status,
    approved_transition_id, effective_from, content_hash,
    u07_threshold_calculation_registration_id, u07_resolution_metadata
  ) values (
    p_successor_evaluation_policy_version_id, predecessor.version_number + 1,
    predecessor.evaluation_policy_version_id, predecessor.scenario_set_version_refs,
    predecessor.blueprint_version_id, predecessor.decision_taxonomy_version_id,
    predecessor.participant_roles, predecessor.metrics,
    predecessor.threshold_selection_rule_version_id, calculation.selected_threshold,
    predecessor.critical_blueprint_alignment_threshold, 'frozen', p_approved_transition_id,
    p_effective_from, successor_hash, p_threshold_calculation_registration_id, resolution_metadata
  );
  return p_successor_evaluation_policy_version_id;
end;
$$;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on function scaler.resolve_u07_threshold(uuid, uuid, uuid, uuid, timestamptz, text) is
  'Appends the calculation-derived U07 successor only after its CEO and CTO approval transition is effective.';
comment on column scaler.evaluation_policy_versions.u07_resolution_metadata is
  'Closed, hash-bound U07 resolution evidence stored only on the approved successor policy.';
