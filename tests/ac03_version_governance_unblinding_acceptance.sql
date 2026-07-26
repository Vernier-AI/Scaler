set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
  rejected boolean := false;
  mutation_rejections integer := 0;
begin
  select count(*) into actual
  from scaler.calibration_unblinding_events unblinding
  join scaler.evaluation_sessions evaluation
    on evaluation.evaluation_session_id = unblinding.evaluation_session_id
  join scaler.blueprint_versions blueprint
    on blueprint.blueprint_version_id = unblinding.blueprint_version_id
   and evaluation.blueprint_version_id = blueprint.blueprint_version_id
  join scaler.decision_taxonomy_versions taxonomy
    on taxonomy.decision_taxonomy_version_id = unblinding.decision_taxonomy_version_id
   and evaluation.decision_taxonomy_version_id = taxonomy.decision_taxonomy_version_id
  join scaler.evaluation_policy_versions policy
    on policy.evaluation_policy_version_id = unblinding.evaluation_policy_version_id
   and evaluation.evaluation_policy_version_id = policy.evaluation_policy_version_id
  where evaluation.blinded
    and evaluation.status = 'completed'
    and unblinding.unblinded_at > evaluation.completed_at
    and policy.blueprint_version_id = blueprint.blueprint_version_id
    and policy.decision_taxonomy_version_id = taxonomy.decision_taxonomy_version_id
    and unblinding.content_hash = encode(extensions.digest(convert_to(jsonb_build_object(
      'calibration_unblinding_event_id', unblinding.calibration_unblinding_event_id,
      'evaluation_session_id', unblinding.evaluation_session_id,
      'blueprint_version_id', unblinding.blueprint_version_id,
      'decision_taxonomy_version_id', unblinding.decision_taxonomy_version_id,
      'evaluation_policy_version_id', unblinding.evaluation_policy_version_id,
      'requested_by_actor_id', unblinding.requested_by_actor_id,
      'unblinded_at', unblinding.unblinded_at
    )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 1 then
    raise exception 'expected one reproducible approved calibration unblinding event, got %', actual;
  end if;

  begin
    with premature as (
      select
        'e3400000-0000-0000-0000-000000000002'::uuid as calibration_unblinding_event_id,
        'e3100000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
        'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
        'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
        'e3000000-0000-0000-0000-000000000001'::uuid as evaluation_policy_version_id,
        '00000000-0000-0000-0000-000000000002'::uuid as requested_by_actor_id,
        '2026-07-25T06:04:30Z'::timestamptz as unblinded_at
    )
    insert into scaler.calibration_unblinding_events
    select premature.*,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'calibration_unblinding_event_id', calibration_unblinding_event_id,
        'evaluation_session_id', evaluation_session_id,
        'blueprint_version_id', blueprint_version_id,
        'decision_taxonomy_version_id', decision_taxonomy_version_id,
        'evaluation_policy_version_id', evaluation_policy_version_id,
        'requested_by_actor_id', requested_by_actor_id,
        'unblinded_at', unblinded_at
      )::text, 'UTF8'), 'sha256'), 'hex')
    from premature;
  exception when others then
    if sqlerrm not like '%blocked until every required governed version approval is valid%' then
      raise;
    end if;
    rejected := true;
  end;
  if not rejected then
    raise exception 'calibration unblinding before every required approval was accepted';
  end if;

  with valid_unblinding as (
    select
      'e3400000-0000-0000-0000-000000000002'::uuid as calibration_unblinding_event_id,
      'e3100000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
      'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
      'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
      'e3000000-0000-0000-0000-000000000001'::uuid as evaluation_policy_version_id,
      '00000000-0000-0000-0000-000000000002'::uuid as requested_by_actor_id,
      '2026-07-25T07:51:00Z'::timestamptz as unblinded_at
  )
  insert into scaler.calibration_unblinding_events
  select valid_unblinding.*,
    encode(extensions.digest(convert_to(jsonb_build_object(
      'calibration_unblinding_event_id', calibration_unblinding_event_id,
      'evaluation_session_id', evaluation_session_id,
      'blueprint_version_id', blueprint_version_id,
      'decision_taxonomy_version_id', decision_taxonomy_version_id,
      'evaluation_policy_version_id', evaluation_policy_version_id,
      'requested_by_actor_id', requested_by_actor_id,
      'unblinded_at', unblinded_at
    )::text, 'UTF8'), 'sha256'), 'hex')
  from valid_unblinding;

  select count(*) into actual
  from scaler.evaluation_session_unblinding
  where unblinded_at is not null;
  if actual <> 2 then
    raise exception 'both governed calibration sessions must project an unblinded_at timestamp';
  end if;

  begin
    update scaler.calibration_unblinding_events set unblinded_at = unblinded_at;
  exception when others then
    mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.calibration_unblinding_events;
  exception when others then
    mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 2 then
    raise exception 'expected two append-only unblinding mutation rejections, got %', mutation_rejections;
  end if;
end;
$$;

select
  'PASS' as ac03_version_governance_unblinding,
  (select count(*) from scaler.calibration_unblinding_events) as governed_unblinding_events,
  (select count(*) from scaler.evaluation_session_unblinding where unblinded_at is not null)
    as projected_unblinded_sessions;

rollback;
