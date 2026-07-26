create type scaler.calibration_policy_calculation as (
  resample_count integer,
  scenario_count integer,
  raters_per_scenario integer,
  deterministic_seed text,
  observed_raw_agreement numeric(9,6),
  observed_fleiss_kappa numeric(9,6),
  raw_agreement_lower_bound numeric(9,6),
  fleiss_kappa_lower_bound numeric(9,6),
  raw_agreement_threshold numeric(4,3),
  fleiss_kappa_threshold numeric(4,3),
  distributions_hash text,
  result_hash text
);

alter table scaler.evaluation_policy_versions
  add column agreement_threshold numeric(4,3),
  add column fleiss_kappa_threshold numeric(4,3),
  add column calibration_threshold_metadata jsonb,
  add check (
    (agreement_threshold is null and fleiss_kappa_threshold is null
      and calibration_threshold_metadata is null)
    or (agreement_threshold is not null and fleiss_kappa_threshold is not null
      and jsonb_typeof(calibration_threshold_metadata) = 'object')
  );

create function scaler.calculate_calibration_policy_thresholds(registration_id uuid)
returns setof scaler.calibration_policy_calculation
language sql
stable
security definer
set search_path = ''
as $$
  with registration as (
    select registration.*, rule.policy_range,
      (rule.calculation_method ->> 'resample_count')::integer as resample_count
    from scaler.threshold_calculation_registrations registration
    join scaler.threshold_selection_rule_versions rule using (threshold_selection_rule_version_id)
    where registration.threshold_calculation_registration_id = registration_id
      and (rule.calculation_method ->> 'resample_count')::integer = 10000
  ),
  sessions as (
    select evaluation.*
    from registration
    join scaler.evaluation_sessions evaluation
      on evaluation.evaluation_session_id = any(registration.calibration_session_ids)
    where evaluation.purpose = 'calibration'
      and evaluation.blinded
      and evaluation.status = 'completed'
  ),
  seed as (
    select encode(extensions.digest(convert_to(
      string_agg(scenario_set.content_hash, '' order by scenario_set.content_hash),
      'UTF8'
    ), 'sha256'), 'hex') as deterministic_seed
    from sessions
    join scaler.scenario_set_versions scenario_set
      on scenario_set.scenario_set_version_id = sessions.scenario_set_version_id
  ),
  categories as (
    select category
    from sessions
    join scaler.decision_taxonomy_versions taxonomy using (decision_taxonomy_version_id)
    cross join lateral unnest(taxonomy.decision_classes) category
    group by category
  ),
  scenario_category_counts as (
    select scenario.scenario_id, scenario.scenario_set_version_id, scenario.ordinal,
      category.category, count(judgment.judgment_record_id)::integer as category_count
    from sessions
    join scaler.scenarios scenario using (scenario_set_version_id)
    cross join categories category
    left join scaler.judgment_records judgment
      on judgment.evaluation_session_id = sessions.evaluation_session_id
     and judgment.scenario_id = scenario.scenario_id
     and judgment.decision_class = category.category
    group by scenario.scenario_id, scenario.scenario_set_version_id,
      scenario.ordinal, category.category
  ),
  scenario_statistics as (
    select row_number() over (order by scenario_set_version_id, ordinal)::integer as sample_index,
      scenario_id,
      sum(category_count * (category_count - 1))::numeric / 12::numeric as agreement,
      jsonb_object_agg(category, category_count order by category) as category_counts,
      sum(category_count) as rater_count
    from scenario_category_counts
    group by scenario_id, scenario_set_version_id, ordinal
  ),
  input_validation as (
    select count(*)::integer as scenario_count,
      min(rater_count)::integer as minimum_raters,
      max(rater_count)::integer as maximum_raters
    from scenario_statistics
    having count(*) = 48 and min(rater_count) = 4 and max(rater_count) = 4
  ),
  observed_category_counts as (
    select category.category,
      sum((statistics.category_counts ->> category.category)::numeric) as category_count
    from scenario_statistics statistics
    cross join categories category
    group by category.category
  ),
  observed as (
    select avg(statistics.agreement) as raw_agreement,
      (select sum(power(category_count / 192::numeric, 2))
       from observed_category_counts) as expected_agreement
    from scenario_statistics statistics
  ),
  draws as (
    select resample_ordinal, draw_ordinal,
      1 + mod(
        (('x' || substr(encode(extensions.digest(convert_to(
          seed.deterministic_seed || ':' || resample_ordinal::text || ':' || draw_ordinal::text,
          'UTF8'
        ), 'sha256'), 'hex'), 1, 8))::bit(32)::bigint),
        48
      )::integer as sample_index
    from registration
    cross join seed
    cross join generate_series(1, registration.resample_count) resample_ordinal
    cross join generate_series(1, 48) draw_ordinal
  ),
  resampled_by_category as (
    select draws.resample_ordinal, category.category,
      avg(statistics.agreement) as raw_agreement,
      sum((statistics.category_counts ->> category.category)::numeric) as category_count
    from draws
    join scenario_statistics statistics using (sample_index)
    cross join categories category
    group by draws.resample_ordinal, category.category
  ),
  resampled as (
    select resample_ordinal, max(raw_agreement) as raw_agreement,
      sum(power(category_count / 192::numeric, 2)) as expected_agreement
    from resampled_by_category
    group by resample_ordinal
  ),
  distributions as (
    select resample_ordinal, raw_agreement,
      (raw_agreement - expected_agreement) / nullif(1 - expected_agreement, 0) as fleiss_kappa
    from resampled
  ),
  bounds as (
    select percentile_disc(0.025) within group (order by raw_agreement) as raw_lower_bound,
      percentile_disc(0.025) within group (order by fleiss_kappa) as kappa_lower_bound,
      encode(extensions.digest(convert_to(jsonb_agg(jsonb_build_array(
        round(raw_agreement, 6), round(fleiss_kappa, 6)
      ) order by resample_ordinal)::text, 'UTF8'), 'sha256'), 'hex') as distributions_hash
    from distributions
    where fleiss_kappa is not null
  ),
  result as (
    select registration.resample_count, input_validation.scenario_count,
      4::integer as raters_per_scenario, seed.deterministic_seed,
      round(observed.raw_agreement, 6) as observed_raw_agreement,
      round((observed.raw_agreement - observed.expected_agreement)
        / nullif(1 - observed.expected_agreement, 0), 6) as observed_fleiss_kappa,
      round(bounds.raw_lower_bound, 6) as raw_agreement_lower_bound,
      round(bounds.kappa_lower_bound, 6) as fleiss_kappa_lower_bound,
      greatest((registration.policy_range #>> '{raw_agreement,minimum}')::numeric,
        least((registration.policy_range #>> '{raw_agreement,maximum}')::numeric,
          round(bounds.raw_lower_bound, 3)))::numeric(4,3) as raw_agreement_threshold,
      greatest((registration.policy_range #>> '{fleiss_kappa,minimum}')::numeric,
        least((registration.policy_range #>> '{fleiss_kappa,maximum}')::numeric,
          round(bounds.kappa_lower_bound, 3)))::numeric(4,3) as fleiss_kappa_threshold,
      bounds.distributions_hash
    from registration cross join seed cross join input_validation
    cross join observed cross join bounds
    where observed.expected_agreement <> 1
  )
  select result.*,
    encode(extensions.digest(convert_to(jsonb_build_object(
      'threshold_calculation_registration_id', registration_id,
      'resample_count', result.resample_count,
      'scenario_count', result.scenario_count,
      'raters_per_scenario', result.raters_per_scenario,
      'deterministic_seed', result.deterministic_seed,
      'observed_raw_agreement', result.observed_raw_agreement,
      'observed_fleiss_kappa', result.observed_fleiss_kappa,
      'raw_agreement_lower_bound', result.raw_agreement_lower_bound,
      'fleiss_kappa_lower_bound', result.fleiss_kappa_lower_bound,
      'raw_agreement_threshold', result.raw_agreement_threshold,
      'fleiss_kappa_threshold', result.fleiss_kappa_threshold,
      'distributions_hash', result.distributions_hash
    )::text, 'UTF8'), 'sha256'), 'hex') as result_hash
  from result
$$;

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
  alignment_calculation scaler.u07_threshold_calculation;
  calibration_calculation scaler.calibration_policy_calculation;
  resolution_keys text[];
  calibration_keys text[];
  registered_scenario_set_refs uuid[];
begin
  perform scaler.require_joint_executive_approval(new.approved_transition_id,
    'EvaluationPolicyVersion:' || new.evaluation_policy_version_id::text, new.effective_from);
  if exists (select 1 from unnest(new.participant_roles) value where btrim(value) = '') then
    raise exception 'EvaluationPolicyVersion participant roles must be non-empty';
  end if;

  select * into selection_rule from scaler.threshold_selection_rule_versions
  where threshold_selection_rule_version_id = new.threshold_selection_rule_version_id
    and effective_from <= new.effective_from;
  if not found then raise exception 'EvaluationPolicyVersion requires an effective threshold selection rule'; end if;
  if new.blueprint_alignment_threshold not between
       (selection_rule.policy_range #>> '{blueprint_alignment,minimum}')::numeric and
       (selection_rule.policy_range #>> '{blueprint_alignment,maximum}')::numeric
    or new.critical_blueprint_alignment_threshold not between
       (selection_rule.policy_range #>> '{critical_blueprint_alignment,minimum}')::numeric and
       (selection_rule.policy_range #>> '{critical_blueprint_alignment,maximum}')::numeric
    or new.blueprint_alignment_threshold > new.critical_blueprint_alignment_threshold then
    raise exception 'EvaluationPolicyVersion thresholds are outside threshold_selection_rule_v1 policy_range';
  end if;

  if new.version_number > 1 then
    select * into predecessor from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = new.predecessor_evaluation_policy_version_id;
    if not found or new.version_number <> predecessor.version_number + 1
      or new.effective_from <= predecessor.effective_from
      or new.scenario_set_version_refs <> predecessor.scenario_set_version_refs
      or new.blueprint_version_id <> predecessor.blueprint_version_id
      or new.decision_taxonomy_version_id <> predecessor.decision_taxonomy_version_id
      or new.threshold_selection_rule_version_id <> predecessor.threshold_selection_rule_version_id then
      raise exception 'EvaluationPolicyVersion threshold changes require a chronological direct successor version';
    end if;
  elsif exists (select 1 from scaler.evaluation_policy_versions existing_policy
    where existing_policy.version_number = 1
      and existing_policy.scenario_set_version_refs = new.scenario_set_version_refs
      and existing_policy.blueprint_version_id = new.blueprint_version_id
      and existing_policy.decision_taxonomy_version_id = new.decision_taxonomy_version_id
      and existing_policy.threshold_selection_rule_version_id = new.threshold_selection_rule_version_id) then
    raise exception 'EvaluationPolicyVersion threshold changes require a chronological direct successor version';
  end if;

  if new.version_number = 1 and new.u07_threshold_calculation_registration_id is not null then
    raise exception 'U07 resolution must be recorded in a successor EvaluationPolicyVersion';
  end if;
  if new.version_number > 1 and predecessor.u07_threshold_calculation_registration_id is null
    and new.u07_threshold_calculation_registration_id is null then
    raise exception 'first successor EvaluationPolicyVersion requires completed U07 resolution';
  end if;
  if new.version_number > 1 and (new.blueprint_alignment_threshold <> predecessor.blueprint_alignment_threshold
    or new.critical_blueprint_alignment_threshold <> predecessor.critical_blueprint_alignment_threshold)
    and new.u07_threshold_calculation_registration_id is null then
    raise exception 'threshold changes require immutable U07 resolution metadata';
  end if;

  if new.u07_threshold_calculation_registration_id is not null then
    select * into strict registration from scaler.threshold_calculation_registrations
    where threshold_calculation_registration_id = new.u07_threshold_calculation_registration_id;
    select * into strict alignment_calculation
    from scaler.calculate_u07_threshold(new.u07_threshold_calculation_registration_id);
    select array_agg(distinct evaluation.scenario_set_version_id order by evaluation.scenario_set_version_id)
    into registered_scenario_set_refs from scaler.evaluation_sessions evaluation
    where evaluation.evaluation_session_id = any(registration.calibration_session_ids);
    select array_agg(key order by key) into resolution_keys
    from jsonb_object_keys(new.u07_resolution_metadata) key;
    if resolution_keys is distinct from array[
      'calculation_result_hash', 'judgment_set_hash', 'lower_confidence_bound',
      'observed_alignment_rate', 'resample_seed', 'resolution_rationale', 'resolved_at',
      'selected_blueprint_alignment_threshold', 'unknown_slot_key']::text[]
      or new.u07_resolution_metadata ->> 'unknown_slot_key' is distinct from 'U07'
      or nullif(btrim(new.u07_resolution_metadata ->> 'resolution_rationale'), '') is null
      or new.u07_resolution_metadata ->> 'calculation_result_hash' is distinct from alignment_calculation.result_hash
      or new.u07_resolution_metadata ->> 'judgment_set_hash' is distinct from registration.judgment_set_hash
      or (new.u07_resolution_metadata ->> 'resample_seed')::bigint is distinct from registration.resample_seed
      or registration.registered_at > new.effective_from
      or (new.u07_resolution_metadata ->> 'observed_alignment_rate')::numeric is distinct from alignment_calculation.observed_alignment_rate
      or (new.u07_resolution_metadata ->> 'lower_confidence_bound')::numeric is distinct from alignment_calculation.lower_confidence_bound
      or (new.u07_resolution_metadata ->> 'selected_blueprint_alignment_threshold')::numeric is distinct from alignment_calculation.selected_threshold
      or registration.threshold_selection_rule_version_id <> new.threshold_selection_rule_version_id
      or registered_scenario_set_refs <> new.scenario_set_version_refs
      or new.blueprint_alignment_threshold <> alignment_calculation.selected_threshold
      or new.threshold_status <> 'frozen' then
      raise exception 'U07 resolution metadata does not match the registered calculation and direct predecessor';
    end if;
    if predecessor.evaluation_policy_version_id is null
      or predecessor.u07_threshold_calculation_registration_id is null then
      if (new.u07_resolution_metadata ->> 'resolved_at')::timestamptz is distinct from new.effective_from then
        raise exception 'U07 resolution metadata does not match the registered calculation and direct predecessor';
      end if;
    elsif new.u07_threshold_calculation_registration_id <> predecessor.u07_threshold_calculation_registration_id
      or new.u07_resolution_metadata <> predecessor.u07_resolution_metadata then
      raise exception 'successor EvaluationPolicyVersion must preserve immutable U07 resolution metadata';
    end if;
  end if;

  if new.version_number > 1 and predecessor.u07_threshold_calculation_registration_id is not null
    and predecessor.agreement_threshold is null and new.agreement_threshold is null then
    raise exception 'post-calibration successor EvaluationPolicyVersion must freeze derived agreement thresholds';
  end if;
  if new.agreement_threshold is not null then
    select * into strict calibration_calculation
    from scaler.calculate_calibration_policy_thresholds(new.u07_threshold_calculation_registration_id);
    select array_agg(key order by key) into calibration_keys
    from jsonb_object_keys(new.calibration_threshold_metadata) key;
    if calibration_keys is distinct from array[
      'deterministic_seed', 'distributions_hash', 'fleiss_kappa_lower_bound',
      'frozen_at', 'raters_per_scenario', 'raw_agreement_lower_bound',
      'resample_count', 'result_hash', 'scenario_count']::text[]
      or calibration_calculation.resample_count <> 10000
      or calibration_calculation.scenario_count <> 48
      or calibration_calculation.raters_per_scenario <> 4
      or new.agreement_threshold <> calibration_calculation.raw_agreement_threshold
      or new.fleiss_kappa_threshold <> calibration_calculation.fleiss_kappa_threshold
      or new.agreement_threshold not between 0.800 and 0.950
      or new.fleiss_kappa_threshold not between 0.600 and 0.850
      or new.calibration_threshold_metadata ->> 'deterministic_seed' is distinct from calibration_calculation.deterministic_seed
      or new.calibration_threshold_metadata ->> 'distributions_hash' is distinct from calibration_calculation.distributions_hash
      or new.calibration_threshold_metadata ->> 'result_hash' is distinct from calibration_calculation.result_hash
      or (new.calibration_threshold_metadata ->> 'resample_count')::integer <> 10000
      or (new.calibration_threshold_metadata ->> 'scenario_count')::integer <> 48
      or (new.calibration_threshold_metadata ->> 'raters_per_scenario')::integer <> 4
      or (new.calibration_threshold_metadata ->> 'raw_agreement_lower_bound')::numeric
         <> calibration_calculation.raw_agreement_lower_bound
      or (new.calibration_threshold_metadata ->> 'fleiss_kappa_lower_bound')::numeric
         <> calibration_calculation.fleiss_kappa_lower_bound
      or (new.calibration_threshold_metadata ->> 'frozen_at')::timestamptz is distinct from new.effective_from then
      raise exception 'calibration thresholds must equal the deterministic 10,000-resample bounded calculation';
    end if;
  end if;

  expected_hash := encode(extensions.digest(convert_to((jsonb_build_object(
    'evaluation_policy_version_id', new.evaluation_policy_version_id,
    'version_number', new.version_number,
    'predecessor_evaluation_policy_version_id', new.predecessor_evaluation_policy_version_id,
    'scenario_set_version_refs', new.scenario_set_version_refs,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'participant_roles', new.participant_roles, 'metrics', new.metrics,
    'threshold_selection_rule_version_id', new.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', new.blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', new.critical_blueprint_alignment_threshold,
    'threshold_status', new.threshold_status, 'approved_transition_id', new.approved_transition_id,
    'effective_from', new.effective_from
  ) || case when new.u07_threshold_calculation_registration_id is null then '{}'::jsonb else jsonb_build_object(
    'u07_threshold_calculation_registration_id', new.u07_threshold_calculation_registration_id,
    'u07_resolution_metadata', new.u07_resolution_metadata) end
    || case when new.agreement_threshold is null then '{}'::jsonb else jsonb_build_object(
    'agreement_threshold', new.agreement_threshold,
    'fleiss_kappa_threshold', new.fleiss_kappa_threshold,
    'calibration_threshold_metadata', new.calibration_threshold_metadata) end)::text,
    'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'EvaluationPolicyVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.freeze_calibration_policy_thresholds(
  p_successor_evaluation_policy_version_id uuid,
  p_predecessor_evaluation_policy_version_id uuid,
  p_approved_transition_id uuid,
  p_effective_from timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  predecessor scaler.evaluation_policy_versions%rowtype;
  calculation scaler.calibration_policy_calculation;
  metadata jsonb;
  successor_hash text;
begin
  select * into strict predecessor from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = p_predecessor_evaluation_policy_version_id;
  if predecessor.u07_threshold_calculation_registration_id is null then
    raise exception 'calibration policy freeze requires the U07-resolved predecessor';
  end if;
  if exists (select 1 from scaler.holdout_lifecycle_events where to_state in ('unsealed', 'completed')) then
    raise exception 'calibration thresholds must be frozen before holdout unsealing';
  end if;
  select * into strict calculation from scaler.calculate_calibration_policy_thresholds(
    predecessor.u07_threshold_calculation_registration_id);
  metadata := jsonb_build_object(
    'resample_count', calculation.resample_count,
    'scenario_count', calculation.scenario_count,
    'raters_per_scenario', calculation.raters_per_scenario,
    'deterministic_seed', calculation.deterministic_seed,
    'raw_agreement_lower_bound', calculation.raw_agreement_lower_bound,
    'fleiss_kappa_lower_bound', calculation.fleiss_kappa_lower_bound,
    'distributions_hash', calculation.distributions_hash,
    'result_hash', calculation.result_hash,
    'frozen_at', p_effective_from
  );
  successor_hash := encode(extensions.digest(convert_to((jsonb_build_object(
    'evaluation_policy_version_id', p_successor_evaluation_policy_version_id,
    'version_number', predecessor.version_number + 1,
    'predecessor_evaluation_policy_version_id', predecessor.evaluation_policy_version_id,
    'scenario_set_version_refs', predecessor.scenario_set_version_refs,
    'blueprint_version_id', predecessor.blueprint_version_id,
    'decision_taxonomy_version_id', predecessor.decision_taxonomy_version_id,
    'participant_roles', predecessor.participant_roles, 'metrics', predecessor.metrics,
    'threshold_selection_rule_version_id', predecessor.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', predecessor.blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', predecessor.critical_blueprint_alignment_threshold,
    'threshold_status', 'frozen'::scaler.evaluation_threshold_status,
    'approved_transition_id', p_approved_transition_id, 'effective_from', p_effective_from,
    'u07_threshold_calculation_registration_id', predecessor.u07_threshold_calculation_registration_id,
    'u07_resolution_metadata', predecessor.u07_resolution_metadata,
    'agreement_threshold', calculation.raw_agreement_threshold,
    'fleiss_kappa_threshold', calculation.fleiss_kappa_threshold,
    'calibration_threshold_metadata', metadata
  ))::text, 'UTF8'), 'sha256'), 'hex');
  insert into scaler.evaluation_policy_versions (
    evaluation_policy_version_id, version_number, predecessor_evaluation_policy_version_id,
    scenario_set_version_refs, blueprint_version_id, decision_taxonomy_version_id,
    participant_roles, metrics, threshold_selection_rule_version_id,
    blueprint_alignment_threshold, critical_blueprint_alignment_threshold, threshold_status,
    approved_transition_id, effective_from, content_hash,
    u07_threshold_calculation_registration_id, u07_resolution_metadata,
    agreement_threshold, fleiss_kappa_threshold, calibration_threshold_metadata
  ) values (
    p_successor_evaluation_policy_version_id, predecessor.version_number + 1,
    predecessor.evaluation_policy_version_id, predecessor.scenario_set_version_refs,
    predecessor.blueprint_version_id, predecessor.decision_taxonomy_version_id,
    predecessor.participant_roles, predecessor.metrics, predecessor.threshold_selection_rule_version_id,
    predecessor.blueprint_alignment_threshold, predecessor.critical_blueprint_alignment_threshold,
    'frozen', p_approved_transition_id, p_effective_from, successor_hash,
    predecessor.u07_threshold_calculation_registration_id, predecessor.u07_resolution_metadata,
    calculation.raw_agreement_threshold, calculation.fleiss_kappa_threshold, metadata
  );
  return p_successor_evaluation_policy_version_id;
end;
$$;

create function scaler.require_calibration_policy_threshold_freeze() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  policy scaler.evaluation_policy_versions%rowtype;
begin
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = new.evaluation_policy_version_id;
  if policy.agreement_threshold is null
    or policy.fleiss_kappa_threshold is null
    or policy.calibration_threshold_metadata is null
    or new.raw_agreement_threshold <> policy.agreement_threshold
    or new.fleiss_kappa_threshold <> policy.fleiss_kappa_threshold then
    raise exception 'agreement thresholds require an effective U07-resolved frozen EvaluationPolicyVersion with deterministic calibration thresholds';
  end if;
  return new;
end;
$$;

create trigger agreement_threshold_freezes_calibration_policy_validate
before insert on scaler.agreement_threshold_freezes
for each row execute function scaler.require_calibration_policy_threshold_freeze();

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on function scaler.calculate_calibration_policy_thresholds(uuid) is
  'Deterministically executes 10,000 scenario-level resamples over both completed calibration sets and derives bounded raw-agreement and Fleiss-kappa thresholds.';
comment on function scaler.freeze_calibration_policy_thresholds(uuid, uuid, uuid, timestamptz) is
  'Appends the jointly approved immutable successor EvaluationPolicyVersion before any holdout unsealing.';
