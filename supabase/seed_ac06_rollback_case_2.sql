set search_path = scaler, public, extensions;

begin;

select scaler.execute_ac06_rollback_case_2(
  'a6000000-0000-0000-0000-000000000124',
  '00000000-0000-0000-0000-000000000003',
  '2026-07-25T08:10:00Z'
);

commit;
