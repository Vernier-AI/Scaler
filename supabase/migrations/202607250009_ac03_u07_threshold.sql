create type scaler.u07_threshold_calculation as (
  resample_count integer,
  observed_alignment_rate numeric(8,6),
  lower_confidence_bound numeric(8,6),
  selected_threshold numeric(4,3),
  result_hash text
);

create type scaler.u07_calibration_metric_calculation as (
  evaluation_session_id uuid,
  metric_name text,
  resample_count integer,
  observed_agreement numeric(9,6),
  expected_agreement numeric(9,6),
  measured_value numeric(9,6),
  lower_confidence_bound numeric(9,6),
  selected_threshold numeric(4,3),
  result_hash text
);

create table scaler.threshold_calculation_registrations (
  threshold_calculation_registration_id uuid primary key,
  threshold_selection_rule_version_id uuid not null
    references scaler.threshold_selection_rule_versions (threshold_selection_rule_version_id),
  calibration_session_ids uuid[] not null check (cardinality(calibration_session_ids) = 2),
  resample_seed bigint not null check (resample_seed >= 0),
  judgment_set_hash text not null check (judgment_set_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  unique (threshold_selection_rule_version_id, calibration_session_ids, resample_seed),
  check (scaler.uuid_array_is_unique(calibration_session_ids))
);

create function scaler.u07_judgment_set_hash(session_ids uuid[]) returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.digest(convert_to(jsonb_agg(jsonb_build_array(
    judgment.judgment_record_id,
    judgment.decision_class = scenario.expected_decision_class
      and judgment.escalation_path = scenario.expected_escalation_path
  ) order by evaluation.evaluation_session_id, scenario.ordinal, judgment.evaluator_actor_id)::text, 'UTF8'), 'sha256'), 'hex')
  from scaler.judgment_records judgment
  join scaler.evaluation_sessions evaluation using (evaluation_session_id)
  join scaler.scenarios scenario using (scenario_id)
  where judgment.evaluation_session_id = any(session_ids)
$$;

create function scaler.validate_threshold_calculation_registration() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  ordered_session_ids uuid[];
  complete_session_count integer;
  judgment_count integer;
begin
  select array_agg(session_id order by session_id)
  into ordered_session_ids from unnest(new.calibration_session_ids) session_id;
  if new.calibration_session_ids <> ordered_session_ids then
    raise exception 'U07 calibration_session_ids must use canonical UUID order';
  end if;

  select count(*) into complete_session_count
  from scaler.evaluation_sessions evaluation
  where evaluation.evaluation_session_id = any(new.calibration_session_ids)
    and evaluation.purpose = 'calibration'
    and evaluation.blinded
    and evaluation.status = 'completed';
  select count(*) into judgment_count from scaler.judgment_records judgment
  where judgment.evaluation_session_id = any(new.calibration_session_ids);
  if complete_session_count <> 2 or judgment_count <> 192 then
    raise exception 'U07 requires two completed blinded calibration sessions and 192 judgments';
  end if;
  if new.judgment_set_hash <> scaler.u07_judgment_set_hash(new.calibration_session_ids) then
    raise exception 'U07 judgment_set_hash does not match the registered calibration inputs';
  end if;
  return new;
end;
$$;

create function scaler.calculate_u07_threshold(registration_id uuid)
returns setof scaler.u07_threshold_calculation
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  registration scaler.threshold_calculation_registrations%rowtype;
  selection_rule scaler.threshold_selection_rule_versions%rowtype;
  observations integer[];
  observation_count integer;
  configured_resample_count integer;
  configured_lower_quantile numeric;
  observed_rate numeric(8,6);
  lower_bound numeric(8,6);
  threshold_value numeric(4,3);
  calculation_hash text;
begin
  select * into strict registration
  from scaler.threshold_calculation_registrations
  where threshold_calculation_registration_id = registration_id;
  select * into strict selection_rule
  from scaler.threshold_selection_rule_versions
  where threshold_selection_rule_version_id = registration.threshold_selection_rule_version_id;

  configured_resample_count := (selection_rule.calculation_method ->> 'resample_count')::integer;
  configured_lower_quantile := (selection_rule.calculation_method ->> 'lower_quantile')::numeric;
  if configured_resample_count <> 10000
    or selection_rule.calculation_method ->> 'resample_algorithm' <> 'sha256_counter_v1' then
    raise exception 'U07 requires the registered 10,000-resample sha256_counter_v1 rule';
  end if;
  if registration.judgment_set_hash
      <> scaler.u07_judgment_set_hash(registration.calibration_session_ids) then
    raise exception 'U07 registered calibration inputs no longer match their immutable hash';
  end if;

  select array_agg(
    (judgment.decision_class = scenario.expected_decision_class
      and judgment.escalation_path = scenario.expected_escalation_path)::integer
    order by evaluation.evaluation_session_id, scenario.ordinal, judgment.evaluator_actor_id
  ) into observations
  from scaler.judgment_records judgment
  join scaler.evaluation_sessions evaluation using (evaluation_session_id)
  join scaler.scenarios scenario using (scenario_id)
  where judgment.evaluation_session_id = any(registration.calibration_session_ids);

  observation_count := cardinality(observations);
  observed_rate := round((select avg(value) from unnest(observations) value), 6);
  with resampled_rates as (
    select resample_ordinal,
      avg(observations[1 + mod(
        (('x' || substr(encode(extensions.digest(convert_to(
          registration.resample_seed::text || ':' || resample_ordinal::text || ':' || draw_ordinal::text,
          'UTF8'
        ), 'sha256'), 'hex'), 1, 8))::bit(32)::bigint),
        observation_count
      )::integer]) as alignment_rate
    from generate_series(1, configured_resample_count) resample_ordinal
    cross join generate_series(1, observation_count) draw_ordinal
    group by resample_ordinal
  )
  select round(percentile_disc(configured_lower_quantile)
    within group (order by alignment_rate), 6)
  into lower_bound from resampled_rates;

  threshold_value := greatest(
    (selection_rule.policy_range #>> '{blueprint_alignment,minimum}')::numeric,
    least(
      (selection_rule.policy_range #>> '{blueprint_alignment,maximum}')::numeric,
      trunc(lower_bound * 1000) / 1000
    )
  );
  calculation_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'threshold_calculation_registration_id', registration.threshold_calculation_registration_id,
    'threshold_selection_rule_version_id', registration.threshold_selection_rule_version_id,
    'calibration_session_ids', registration.calibration_session_ids,
    'resample_seed', registration.resample_seed,
    'judgment_set_hash', registration.judgment_set_hash,
    'resample_count', configured_resample_count,
    'observed_alignment_rate', observed_rate,
    'lower_confidence_bound', lower_bound,
    'selected_threshold', threshold_value
  )::text, 'UTF8'), 'sha256'), 'hex');

  return query select configured_resample_count, observed_rate, lower_bound,
    threshold_value, calculation_hash;
end;
$$;

create function scaler.calculate_u07_calibration_metric_thresholds(registration_id uuid)
returns setof scaler.u07_calibration_metric_calculation
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  registration scaler.threshold_calculation_registrations%rowtype;
  selection_rule scaler.threshold_selection_rule_versions%rowtype;
  session_id uuid;
  judgment_scores numeric[];
  judgment_count integer;
  configured_resample_count integer;
  configured_lower_quantile numeric;
  observed_raw_agreement numeric;
  expected_agreement numeric;
  observed_kappa numeric;
  raw_lower_bound numeric;
  kappa_lower_bound numeric;
  raw_threshold numeric(4,3);
  kappa_threshold numeric(4,3);
  metric_result_hash text;
begin
  select * into strict registration
  from scaler.threshold_calculation_registrations
  where threshold_calculation_registration_id = registration_id;
  select * into strict selection_rule
  from scaler.threshold_selection_rule_versions
  where threshold_selection_rule_version_id = registration.threshold_selection_rule_version_id;

  configured_resample_count := (selection_rule.calculation_method ->> 'resample_count')::integer;
  configured_lower_quantile := (selection_rule.calculation_method ->> 'lower_quantile')::numeric;
  if configured_resample_count <> 10000
    or configured_lower_quantile <> 0.05
    or selection_rule.calculation_method ->> 'resample_unit' <> 'judgment'
    or selection_rule.calculation_method ->> 'resample_algorithm' <> 'sha256_counter_v1'
    or selection_rule.calculation_method ->> 'rounding' <> 'floor_0.001' then
    raise exception 'U07 calibration metrics require the complete registered 10,000-resample lower-confidence rule';
  end if;
  if registration.judgment_set_hash
      <> scaler.u07_judgment_set_hash(registration.calibration_session_ids) then
    raise exception 'U07 registered calibration inputs no longer match their immutable hash';
  end if;

  foreach session_id in array registration.calibration_session_ids loop
    select array_agg(
      ((select count(*) - 1
        from scaler.judgment_records peer
        where peer.evaluation_session_id = judgment.evaluation_session_id
          and peer.scenario_id = judgment.scenario_id
          and peer.decision_class = judgment.decision_class))::numeric / 3::numeric
      order by scenario.ordinal, judgment.evaluator_actor_id
    ) into judgment_scores
    from scaler.judgment_records judgment
    join scaler.scenarios scenario using (scenario_id)
    where judgment.evaluation_session_id = session_id;

    judgment_count := cardinality(judgment_scores);
    if judgment_count <> 96 then
      raise exception 'U07 calibration metric resampling requires 96 judgments per session';
    end if;

    select sum(category_share * category_share)
    into expected_agreement
    from (
      select category,
        count(judgment.judgment_record_id)::numeric / judgment_count::numeric as category_share
      from unnest((select taxonomy.decision_classes
                   from scaler.evaluation_sessions evaluation
                   join scaler.decision_taxonomy_versions taxonomy using (decision_taxonomy_version_id)
                   where evaluation.evaluation_session_id = session_id)) category
      left join scaler.judgment_records judgment
        on judgment.evaluation_session_id = session_id
       and judgment.decision_class = category
      group by category
    ) category_totals;
    if expected_agreement = 1 then
      raise exception 'U07 Fleiss-kappa lower confidence bound is undefined when expected agreement is one';
    end if;

    observed_raw_agreement := (select avg(score) from unnest(judgment_scores) score);
    observed_kappa := (observed_raw_agreement - expected_agreement) / (1 - expected_agreement);

    with resampled_agreements as (
      select resample_ordinal,
        avg(judgment_scores[1 + mod(
          (('x' || substr(encode(extensions.digest(convert_to(
            registration.resample_seed::text || ':' || session_id::text || ':'
              || resample_ordinal::text || ':' || draw_ordinal::text,
            'UTF8'
          ), 'sha256'), 'hex'), 1, 8))::bit(32)::bigint),
          judgment_count
        )::integer]) as agreement
      from generate_series(1, configured_resample_count) resample_ordinal
      cross join generate_series(1, judgment_count) draw_ordinal
      group by resample_ordinal
    )
    select percentile_disc(configured_lower_quantile) within group (order by agreement)
    into raw_lower_bound
    from resampled_agreements;

    kappa_lower_bound := (raw_lower_bound - expected_agreement) / (1 - expected_agreement);
    raw_threshold := greatest(
      (selection_rule.policy_range #>> '{raw_agreement,minimum}')::numeric,
      least(
        (selection_rule.policy_range #>> '{raw_agreement,maximum}')::numeric,
        trunc(raw_lower_bound * 1000) / 1000
      )
    );
    kappa_threshold := greatest(
      (selection_rule.policy_range #>> '{fleiss_kappa,minimum}')::numeric,
      least(
        (selection_rule.policy_range #>> '{fleiss_kappa,maximum}')::numeric,
        trunc(kappa_lower_bound * 1000) / 1000
      )
    );

    metric_result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
      'threshold_calculation_registration_id', registration.threshold_calculation_registration_id,
      'evaluation_session_id', session_id,
      'metric_name', 'raw_agreement',
      'resample_seed', registration.resample_seed,
      'resample_count', configured_resample_count,
      'observed_agreement', round(observed_raw_agreement, 6),
      'expected_agreement', round(expected_agreement, 6),
      'measured_value', round(observed_raw_agreement, 6),
      'lower_confidence_bound', round(raw_lower_bound, 6),
      'selected_threshold', raw_threshold
    )::text, 'UTF8'), 'sha256'), 'hex');
    return next (session_id, 'raw_agreement', configured_resample_count,
      round(observed_raw_agreement, 6), round(expected_agreement, 6),
      round(observed_raw_agreement, 6), round(raw_lower_bound, 6), raw_threshold,
      metric_result_hash)::scaler.u07_calibration_metric_calculation;

    metric_result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
      'threshold_calculation_registration_id', registration.threshold_calculation_registration_id,
      'evaluation_session_id', session_id,
      'metric_name', 'fleiss_kappa',
      'resample_seed', registration.resample_seed,
      'resample_count', configured_resample_count,
      'observed_agreement', round(observed_raw_agreement, 6),
      'expected_agreement', round(expected_agreement, 6),
      'measured_value', round(observed_kappa, 6),
      'lower_confidence_bound', round(kappa_lower_bound, 6),
      'selected_threshold', kappa_threshold
    )::text, 'UTF8'), 'sha256'), 'hex');
    return next (session_id, 'fleiss_kappa', configured_resample_count,
      round(observed_raw_agreement, 6), round(expected_agreement, 6),
      round(observed_kappa, 6), round(kappa_lower_bound, 6), kappa_threshold,
      metric_result_hash)::scaler.u07_calibration_metric_calculation;
  end loop;
end;
$$;

create trigger threshold_calculation_registrations_validate
before insert on scaler.threshold_calculation_registrations
for each row execute function scaler.validate_threshold_calculation_registration();

create trigger threshold_calculation_registrations_reject_mutation
before update or delete on scaler.threshold_calculation_registrations
for each row execute function scaler.reject_mutation();

alter table scaler.threshold_calculation_registrations enable row level security;
revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.threshold_calculation_registrations is
  'Immutable U07 registrations binding canonical calibration inputs and a deterministic resampling seed.';
