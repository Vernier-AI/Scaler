set search_path = scaler, public, extensions;

begin;

insert into scaler.threshold_calculation_registrations (
  threshold_calculation_registration_id,
  threshold_selection_rule_version_id,
  calibration_session_ids,
  resample_seed,
  judgment_set_hash,
  registered_at
) values (
  'e3400000-0000-0000-0000-000000000001',
  'e3000000-0000-0000-0000-000000000021',
  array[
    'e3100000-0000-0000-0000-000000000001',
    'e3100000-0000-0000-0000-000000000002'
  ]::uuid[],
  20260725,
  scaler.u07_judgment_set_hash(array[
    'e3100000-0000-0000-0000-000000000001',
    'e3100000-0000-0000-0000-000000000002'
  ]::uuid[]),
  '2026-07-25T06:40:00Z'
);

commit;
