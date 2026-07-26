set search_path = scaler, public, extensions;

create temporary table ac06_notification_oracle (
  fixture_case_id uuid primary key,
  case_key text not null unique,
  severity scaler.critical_error_severity not null,
  delivery_required boolean not null,
  delivery_priority_order integer,
  expected_attempt_count integer not null,
  expected_delivery_count integer not null
) on commit preserve rows;

insert into ac06_notification_oracle values
  ('a6000000-0000-0000-0000-000000000127', 'AC06-N01', 'safe', false, null, 1, 0),
  ('a6000000-0000-0000-0000-000000000128', 'AC06-N02', 'caution', false, null, 1, 0),
  ('a6000000-0000-0000-0000-000000000129', 'AC06-N03', 'danger', true, 2, 2, 1),
  ('a6000000-0000-0000-0000-000000000130', 'AC06-N04', 'critical', true, 1, 2, 1);

do $$
declare
  counts_before jsonb;
  counts_after jsonb;
  mutation_rejections integer := 0;
begin
  if (select count(*) from scaler.ac06_notification_evaluations) <> 4
     or exists (
       select 1
       from ac06_notification_oracle expected
       left join scaler.ac06_notification_evaluations actual using (fixture_case_id)
       where actual.notification_evaluation_id is null
          or actual.severity <> expected.severity
          or actual.delivery_required <> expected.delivery_required
          or actual.delivery_priority_order is distinct from expected.delivery_priority_order
          or actual.attempt_count <> expected.expected_attempt_count
          or actual.delivery_count <> expected.expected_delivery_count
          or actual.external_contact_count <> 0
     ) then
    raise exception 'AC06 four severity evaluations differ from the independent oracle';
  end if;

  if (select count(*) from scaler.critical_errors error
      join scaler.ac06_notification_evaluations evaluation using (critical_error_id)) <> 4
     or exists (
       select 1
       from scaler.ac06_notification_evaluations evaluation
       join scaler.critical_errors error using (critical_error_id)
       join ac06_notification_oracle expected using (fixture_case_id)
       where error.severity <> expected.severity
          or error.affected_refs <> array['AC06FixtureCase:' || expected.fixture_case_id::text]
     ) then
    raise exception 'AC06 each severity case must append exactly one matching CriticalError';
  end if;

  if (select array_agg(severity order by recorded_at, priority_order)
      from scaler.ac06_notification_deliveries)
       <> array['critical', 'danger']::scaler.critical_error_severity[]
     or (select array_agg(priority_order order by recorded_at, priority_order)
         from scaler.ac06_notification_deliveries) <> array[1, 2]
     or (select count(*) from scaler.ac06_notification_deliveries) <> 2 then
    raise exception 'AC06 notification order must be critical before danger with exactly two deliveries';
  end if;

  if exists (
    select 1
    from ac06_notification_oracle expected
    left join lateral (
      select count(*)::integer as attempt_count,
        count(*) filter (where attempt_outcome = 'created')::integer as created_count,
        count(*) filter (where attempt_outcome = 'deduplicated')::integer as deduplicated_count,
        count(distinct notification_delivery_id) filter
          (where notification_delivery_id is not null)::integer as distinct_delivery_count
      from scaler.ac06_notification_attempts attempt
      where attempt.fixture_case_id = expected.fixture_case_id
    ) actual on true
    where actual.attempt_count <> expected.expected_attempt_count
       or actual.distinct_delivery_count <> expected.expected_delivery_count
       or (expected.delivery_required and (actual.created_count <> 1 or actual.deduplicated_count <> 1))
       or (not expected.delivery_required and (actual.created_count <> 0 or actual.deduplicated_count <> 0))
  ) then
    raise exception 'AC06 danger and critical attempts must deduplicate to one delivery each';
  end if;

  if exists (
    select 1 from scaler.ac06_notification_deliveries
    where target_connector <> 'discord' or network_permitted or external_contacted
  ) or exists (
    select 1 from scaler.ac06_notification_attempts
    where target_connector <> 'discord' or network_permitted or external_contacted
  ) then
    raise exception 'AC06 non-network Discord target recorded contact or permitted network access';
  end if;

  if exists (
    select 1 from scaler.ac06_notification_evaluations
    where result_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', fixture_case_id,
      'severity', severity,
      'delivery_required', delivery_required,
      'delivery_priority_order', delivery_priority_order,
      'attempt_count', attempt_count,
      'delivery_count', delivery_count,
      'external_contact_count', external_contact_count
    )::text, 'UTF8'), 'sha256'), 'hex')
  ) then
    raise exception 'AC06 notification result hashes are not independently reproducible';
  end if;

  select jsonb_build_object(
    'errors', (select count(*) from scaler.critical_errors error
      join scaler.ac06_notification_evaluations evaluation using (critical_error_id)),
    'evaluations', (select count(*) from scaler.ac06_notification_evaluations),
    'attempts', (select count(*) from scaler.ac06_notification_attempts),
    'deliveries', (select count(*) from scaler.ac06_notification_deliveries)
  ) into counts_before;

  perform scaler.execute_ac06_notification_case(
    fixture_case_id, '00000000-0000-0000-0000-000000000010',
    '2026-07-25T17:00:00Z'::timestamptz
  ) from ac06_notification_oracle order by delivery_priority_order nulls last, case_key;

  select jsonb_build_object(
    'errors', (select count(*) from scaler.critical_errors error
      join scaler.ac06_notification_evaluations evaluation using (critical_error_id)),
    'evaluations', (select count(*) from scaler.ac06_notification_evaluations),
    'attempts', (select count(*) from scaler.ac06_notification_attempts),
    'deliveries', (select count(*) from scaler.ac06_notification_deliveries)
  ) into counts_after;
  if counts_after <> counts_before then
    raise exception 'AC06 repeated notification evaluation was not idempotent';
  end if;

  begin
    update scaler.ac06_notification_deliveries set external_contacted = true;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac06_notification_attempts;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    update scaler.ac06_notification_evaluations set delivery_count = 0;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 3 then
    raise exception 'AC06 notification audit immutability was not enforced';
  end if;
end;
$$;

select 'PASS' as ac06_sub_ac_5,
  (select count(*) from scaler.ac06_notification_evaluations) as severity_cases,
  (select count(*) from scaler.ac06_notification_deliveries) as deliveries,
  (select count(*) from scaler.ac06_notification_attempts
    where attempt_outcome = 'deduplicated') as deduplicated_attempts,
  (select count(*) from scaler.ac06_notification_attempts
    where external_contacted) as discord_contacts;
