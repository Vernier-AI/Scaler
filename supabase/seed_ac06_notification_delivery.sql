set search_path = scaler, public, extensions;

begin;

select scaler.execute_ac06_notification_case(
  fixture_case_id,
  '00000000-0000-0000-0000-000000000010',
  '2026-07-25T16:00:00Z'::timestamptz
    + coalesce((context ->> 'delivery_order')::integer, 10 + ordinal) * interval '1 second'
)
from scaler.ac06_maintenance_fixture_cases
where category = 'notification'
order by coalesce((context ->> 'delivery_order')::integer, 10 + ordinal), ordinal;

commit;
