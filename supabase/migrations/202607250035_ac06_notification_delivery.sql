set search_path = scaler, public, extensions;

create type scaler.ac06_notification_attempt_outcome as enum (
  'not_required',
  'created',
  'deduplicated'
);

create table scaler.ac06_notification_deliveries (
  notification_delivery_id uuid primary key,
  critical_error_id uuid not null unique references scaler.critical_errors (critical_error_id),
  deduplication_key text not null unique check (btrim(deduplication_key) <> ''),
  severity scaler.critical_error_severity not null check (severity in ('danger', 'critical')),
  priority_order integer not null unique check (priority_order in (1, 2)),
  target_connector text not null check (target_connector = 'discord'),
  network_permitted boolean not null check (not network_permitted),
  external_contacted boolean not null check (not external_contacted),
  suppressed_reason text not null check (
    suppressed_reason = 'Discord connector is disconnected; audit-only non-network target'
  ),
  recorded_at timestamptz not null
);

create table scaler.ac06_notification_attempts (
  notification_attempt_id uuid primary key,
  fixture_case_id uuid not null references scaler.ac06_maintenance_fixture_cases (fixture_case_id),
  critical_error_id uuid not null references scaler.critical_errors (critical_error_id),
  attempt_number integer not null check (attempt_number in (1, 2)),
  attempt_outcome scaler.ac06_notification_attempt_outcome not null,
  notification_delivery_id uuid references scaler.ac06_notification_deliveries (notification_delivery_id),
  target_connector text not null check (target_connector = 'discord'),
  network_permitted boolean not null check (not network_permitted),
  external_contacted boolean not null check (not external_contacted),
  attempted_at timestamptz not null,
  unique (fixture_case_id, attempt_number),
  check (
    (attempt_outcome = 'not_required' and notification_delivery_id is null)
    or (attempt_outcome in ('created', 'deduplicated') and notification_delivery_id is not null)
  )
);

create table scaler.ac06_notification_evaluations (
  notification_evaluation_id uuid primary key,
  fixture_case_id uuid not null unique references scaler.ac06_maintenance_fixture_cases (fixture_case_id),
  critical_error_id uuid not null unique references scaler.critical_errors (critical_error_id),
  severity scaler.critical_error_severity not null,
  delivery_required boolean not null,
  delivery_priority_order integer,
  attempt_count integer not null check (attempt_count in (1, 2)),
  delivery_count integer not null check (delivery_count in (0, 1)),
  external_contact_count integer not null check (external_contact_count = 0),
  evaluated_at timestamptz not null,
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$'),
  check (
    (delivery_required and severity in ('danger', 'critical')
      and delivery_priority_order in (1, 2) and attempt_count = 2 and delivery_count = 1)
    or
    (not delivery_required and severity in ('safe', 'caution')
      and delivery_priority_order is null and attempt_count = 1 and delivery_count = 0)
  )
);

create function scaler.execute_ac06_notification_case(
  p_fixture_case_id uuid,
  p_reporter_actor_id uuid,
  p_evaluated_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  existing_evaluation_id uuid;
  evaluation_id uuid := extensions.gen_random_uuid();
  error_id uuid := extensions.gen_random_uuid();
  delivery_id uuid;
  derived_severity scaler.critical_error_severity;
  derived_delivery_required boolean;
  derived_priority_order integer;
  derived_attempt_count integer;
  derived_delivery_count integer;
  result_hash text;
begin
  select notification_evaluation_id into existing_evaluation_id
  from scaler.ac06_notification_evaluations
  where fixture_case_id = p_fixture_case_id;
  if existing_evaluation_id is not null then
    return existing_evaluation_id;
  end if;

  select * into strict fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = p_fixture_case_id
    and category = 'notification';

  if not exists (
    select 1 from scaler.actors where actor_id = p_reporter_actor_id
  ) then
    raise exception 'AC06 notification evaluation requires a registered reporter';
  end if;

  derived_severity := (fixture.context ->> 'severity')::scaler.critical_error_severity;
  derived_delivery_required := derived_severity in ('danger', 'critical');
  derived_priority_order := case when derived_delivery_required
    then (fixture.context ->> 'delivery_order')::integer
    else null
  end;
  derived_attempt_count := case when derived_delivery_required
    then (fixture.context ->> 'idempotency_attempts')::integer
    else 1
  end;
  derived_delivery_count := case when derived_delivery_required then 1 else 0 end;

  if fixture.expected_operation_outcome <> 'PASS'
     or (fixture.expected_audit_row_counts ->> 'critical_error')::integer <> 1
     or (fixture.expected_audit_row_counts ->> 'notification_delivery')::integer
        <> derived_delivery_count
     or (fixture.context ->> 'discord_contacted')::boolean is distinct from false
     or derived_attempt_count <> (case when derived_delivery_required then 2 else 1 end)
     or derived_priority_order is distinct from (case derived_severity
       when 'critical' then 1 when 'danger' then 2 else null end) then
    raise exception 'AC06 notification fixture diverges from the frozen severity policy';
  end if;

  insert into scaler.critical_errors (
    critical_error_id, affected_refs, severity, importance, urgency, blast_radius,
    detected_at, reporter_actor_id, responsible_owner_actor_id, status
  ) values (
    error_id, array['AC06FixtureCase:' || fixture.fixture_case_id::text],
    derived_severity, (fixture.context ->> 'importance')::integer,
    fixture.context ->> 'urgency', fixture.context ->> 'blast_radius',
    p_evaluated_at, p_reporter_actor_id,
    '00000000-0000-0000-0000-000000000002', 'active'
  );

  if derived_delivery_required then
    insert into scaler.ac06_notification_deliveries (
      notification_delivery_id, critical_error_id, deduplication_key, severity,
      priority_order, target_connector, network_permitted, external_contacted,
      suppressed_reason, recorded_at
    ) values (
      extensions.gen_random_uuid(), error_id,
      'ac06-notification:' || fixture.fixture_case_id::text,
      derived_severity, derived_priority_order, 'discord', false, false,
      'Discord connector is disconnected; audit-only non-network target', p_evaluated_at
    ) returning notification_delivery_id into delivery_id;

    insert into scaler.ac06_notification_attempts (
      notification_attempt_id, fixture_case_id, critical_error_id, attempt_number,
      attempt_outcome, notification_delivery_id, target_connector,
      network_permitted, external_contacted, attempted_at
    ) values
      (extensions.gen_random_uuid(), fixture.fixture_case_id, error_id, 1,
       'created', delivery_id, 'discord', false, false, p_evaluated_at),
      (extensions.gen_random_uuid(), fixture.fixture_case_id, error_id, 2,
       'deduplicated', delivery_id, 'discord', false, false,
       p_evaluated_at + interval '1 millisecond');
  else
    insert into scaler.ac06_notification_attempts (
      notification_attempt_id, fixture_case_id, critical_error_id, attempt_number,
      attempt_outcome, notification_delivery_id, target_connector,
      network_permitted, external_contacted, attempted_at
    ) values (
      extensions.gen_random_uuid(), fixture.fixture_case_id, error_id, 1,
      'not_required', null, 'discord', false, false, p_evaluated_at
    );
  end if;

  result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture.fixture_case_id,
    'severity', derived_severity,
    'delivery_required', derived_delivery_required,
    'delivery_priority_order', derived_priority_order,
    'attempt_count', derived_attempt_count,
    'delivery_count', derived_delivery_count,
    'external_contact_count', 0
  )::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.ac06_notification_evaluations (
    notification_evaluation_id, fixture_case_id, critical_error_id, severity,
    delivery_required, delivery_priority_order, attempt_count, delivery_count,
    external_contact_count, evaluated_at, result_hash
  ) values (
    evaluation_id, fixture.fixture_case_id, error_id, derived_severity,
    derived_delivery_required, derived_priority_order, derived_attempt_count,
    derived_delivery_count, 0, p_evaluated_at, result_hash
  );
  return evaluation_id;
end;
$$;

create trigger ac06_notification_deliveries_reject_mutation
before update or delete on scaler.ac06_notification_deliveries
for each row execute function scaler.reject_mutation();

create trigger ac06_notification_attempts_reject_mutation
before update or delete on scaler.ac06_notification_attempts
for each row execute function scaler.reject_mutation();

create trigger ac06_notification_evaluations_reject_mutation
before update or delete on scaler.ac06_notification_evaluations
for each row execute function scaler.reject_mutation();

alter table scaler.ac06_notification_deliveries enable row level security;
alter table scaler.ac06_notification_attempts enable row level security;
alter table scaler.ac06_notification_evaluations enable row level security;
revoke all on scaler.ac06_notification_deliveries from public;
revoke all on scaler.ac06_notification_attempts from public;
revoke all on scaler.ac06_notification_evaluations from public;
revoke all on function scaler.execute_ac06_notification_case(uuid, uuid, timestamptz)
  from public;

comment on function scaler.execute_ac06_notification_case is
  'Evaluates one frozen severity case against an audit-only Discord target. No network connector is present or permitted.';
