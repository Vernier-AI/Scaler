set search_path = scaler, public, extensions;

begin;

insert into scaler.ac07_restore_fixture_cases values (
  'a7300000-0000-0000-0000-000000000001',
  1,
  'clean_schema_round_trip_and_rollback',
  'scaler_restore_ac07',
  1,
  true,
  true,
  true,
  true,
  true,
  'BLOCK_U02_U03'
);

commit;
