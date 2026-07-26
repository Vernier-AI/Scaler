set search_path = scaler, public, extensions;

begin;

select scaler.execute_ac06_rollback_case_4(
  'a6000000-0000-0000-0000-000000000126',
  '00000000-0000-0000-0000-000000000003',
  '2026-07-25T08:30:00Z'
);

commit;
