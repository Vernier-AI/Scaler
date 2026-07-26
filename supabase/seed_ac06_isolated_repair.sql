set search_path = scaler, public, extensions;

begin;

select scaler.execute_ac06_isolated_repair_case(
  fixture_case_id,
  '00000000-0000-0000-0000-000000000010',
  '2026-07-25T07:00:00Z'::timestamptz + ((ordinal - 15) * interval '1 minute')
)
from scaler.ac06_maintenance_fixture_cases
where category = 'isolated_repair'
order by ordinal;

commit;
