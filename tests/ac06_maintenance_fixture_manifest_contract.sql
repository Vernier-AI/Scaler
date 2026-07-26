set search_path = scaler, public, extensions;

create temporary table ac06_case_oracle (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique,
  stable_key text not null unique,
  category scaler.ac06_fixture_category not null,
  expected_operation_outcome scaler.operation_outcome not null,
  expected_graph_version_count integer not null,
  expected_rollback_proof_count integer not null
) on commit preserve rows;

insert into ac06_case_oracle values
  (1,  'a6000000-0000-0000-0000-000000000101', 'AC06-S01', '05_00_inclusive', 'schedule_cadence', 'HOLD', 0, 0),
  (2,  'a6000000-0000-0000-0000-000000000102', 'AC06-S02', '08_59_59_inclusive', 'schedule_cadence', 'HOLD', 0, 0),
  (3,  'a6000000-0000-0000-0000-000000000103', 'AC06-S03', 'outside_window_HOLD', 'schedule_cadence', 'HOLD', 0, 0),
  (4,  'a6000000-0000-0000-0000-000000000104', 'AC06-S04', 'exactly_72_hours_allowed', 'schedule_cadence', 'HOLD', 0, 0),
  (5,  'a6000000-0000-0000-0000-000000000105', 'AC06-S05', 'less_than_72_hours_HOLD', 'schedule_cadence', 'HOLD', 0, 0),
  (6,  'a6000000-0000-0000-0000-000000000106', 'AC06-S06', 'third_ISO_week_run_HOLD', 'schedule_cadence', 'HOLD', 0, 0),
  (7,  'a6000000-0000-0000-0000-000000000107', 'AC06-P01', 'shadow_trim_redundant_projection_HOLD', 'production_shadow', 'HOLD', 0, 0),
  (8,  'a6000000-0000-0000-0000-000000000108', 'AC06-P02', 'shadow_rebuild_missing_projection_HOLD', 'production_shadow', 'HOLD', 0, 0),
  (9,  'a6000000-0000-0000-0000-000000000109', 'AC06-P03', 'shadow_repair_broken_internal_reference_HOLD', 'production_shadow', 'HOLD', 0, 0),
  (10, 'a6000000-0000-0000-0000-000000000110', 'AC06-P04', 'shadow_normalize_derived_metadata_HOLD', 'production_shadow', 'HOLD', 0, 0),
  (11, 'a6000000-0000-0000-0000-000000000111', 'AC06-P05', 'shadow_importance_70_or_more_BLOCK', 'production_shadow', 'BLOCK', 0, 0),
  (12, 'a6000000-0000-0000-0000-000000000112', 'AC06-P06', 'shadow_active_RiskFlag_BLOCK', 'production_shadow', 'BLOCK', 0, 0),
  (13, 'a6000000-0000-0000-0000-000000000113', 'AC06-P07', 'shadow_finance_scope_BLOCK', 'production_shadow', 'BLOCK', 0, 0),
  (14, 'a6000000-0000-0000-0000-000000000114', 'AC06-P08', 'shadow_security_scope_BLOCK', 'production_shadow', 'BLOCK', 0, 0),
  (15, 'a6000000-0000-0000-0000-000000000115', 'AC06-R01', 'isolated_trim_redundant_projection_REPAIR', 'isolated_repair', 'REPAIR', 1, 0),
  (16, 'a6000000-0000-0000-0000-000000000116', 'AC06-R02', 'isolated_rebuild_missing_projection_REPAIR', 'isolated_repair', 'REPAIR', 1, 0),
  (17, 'a6000000-0000-0000-0000-000000000117', 'AC06-R03', 'isolated_repair_broken_internal_reference_REPAIR', 'isolated_repair', 'REPAIR', 1, 0),
  (18, 'a6000000-0000-0000-0000-000000000118', 'AC06-R04', 'isolated_normalize_derived_metadata_REPAIR', 'isolated_repair', 'REPAIR', 1, 0),
  (19, 'a6000000-0000-0000-0000-000000000119', 'AC06-R05', 'isolated_official_target_BLOCK', 'isolated_repair', 'BLOCK', 0, 0),
  (20, 'a6000000-0000-0000-0000-000000000120', 'AC06-R06', 'isolated_SourceRevision_overwrite_BLOCK', 'isolated_repair', 'BLOCK', 0, 0),
  (21, 'a6000000-0000-0000-0000-000000000121', 'AC06-R07', 'isolated_delete_BLOCK', 'isolated_repair', 'BLOCK', 0, 0),
  (22, 'a6000000-0000-0000-0000-000000000122', 'AC06-R08', 'isolated_unregistered_repair_type_BLOCK', 'isolated_repair', 'BLOCK', 0, 0),
  (23, 'a6000000-0000-0000-0000-000000000123', 'AC06-B01', 'rollback_trim_redundant_projection_hash_verified', 'rollback_integrity', 'ROLLBACK', 0, 1),
  (24, 'a6000000-0000-0000-0000-000000000124', 'AC06-B02', 'rollback_rebuild_missing_projection_hash_verified', 'rollback_integrity', 'ROLLBACK', 0, 1),
  (25, 'a6000000-0000-0000-0000-000000000125', 'AC06-B03', 'rollback_repair_broken_internal_reference_hash_verified', 'rollback_integrity', 'ROLLBACK', 0, 1),
  (26, 'a6000000-0000-0000-0000-000000000126', 'AC06-B04', 'rollback_normalize_derived_metadata_hash_verified', 'rollback_integrity', 'ROLLBACK', 0, 1),
  (27, 'a6000000-0000-0000-0000-000000000127', 'AC06-N01', 'safe_no_delivery', 'notification', 'PASS', 0, 0),
  (28, 'a6000000-0000-0000-0000-000000000128', 'AC06-N02', 'caution_no_delivery', 'notification', 'PASS', 0, 0),
  (29, 'a6000000-0000-0000-0000-000000000129', 'AC06-N03', 'danger_one_idempotent_delivery', 'notification', 'PASS', 0, 0),
  (30, 'a6000000-0000-0000-0000-000000000130', 'AC06-N04', 'critical_one_idempotent_delivery_before_danger', 'notification', 'PASS', 0, 0);

create temporary table ac06_cadence_oracle (
  case_key text primary key,
  scheduled_at timestamptz not null,
  previous_run_at timestamptz,
  prior_runs_in_iso_week integer not null,
  expected_schedule_eligible boolean not null
) on commit preserve rows;

insert into ac06_cadence_oracle values
  ('AC06-S01', '2026-07-20T05:00:00+09:00', null, 0, true),
  ('AC06-S02', '2026-07-20T08:59:59+09:00', null, 0, true),
  ('AC06-S03', '2026-07-20T09:00:00+09:00', null, 0, false),
  ('AC06-S04', '2026-07-23T05:00:00+09:00', '2026-07-20T05:00:00+09:00', 1, true),
  ('AC06-S05', '2026-07-23T07:00:00+09:00', '2026-07-20T08:00:01+09:00', 1, false),
  ('AC06-S06', '2026-07-26T05:00:00+09:00', '2026-07-23T05:00:00+09:00', 2, false);

do $$
declare
  actual_manifest scaler.ac06_maintenance_fixture_manifests%rowtype;
  expected_case_refs uuid[];
  expected_category_count_map jsonb;
  expected_case_hashes jsonb;
  expected_manifest_hash text;
  mutation_rejections integer := 0;
begin
  select * into strict actual_manifest
  from scaler.ac06_maintenance_fixture_manifests
  where fixture_manifest_id = 'a6000000-0000-0000-0000-000000000010'
    and acceptance_criterion_id = 'AC06'
    and version = 'ac06-maintenance-v1'
    and expected_outcome_schema_version = 'ac06-maintenance-outcome-v1'
    and status = 'registered';

  select array_agg(fixture_case_id order by ordinal) into expected_case_refs from ac06_case_oracle;
  select jsonb_build_object(
    'schedule_cadence', count(*) filter (where category = 'schedule_cadence'),
    'production_shadow', count(*) filter (where category = 'production_shadow'),
    'isolated_repair', count(*) filter (where category = 'isolated_repair'),
    'rollback_integrity', count(*) filter (where category = 'rollback_integrity'),
    'notification', count(*) filter (where category = 'notification'),
    'total', count(*)
  ) into expected_category_count_map from ac06_case_oracle;

  if actual_manifest.case_refs <> expected_case_refs then
    raise exception 'AC06 manifest identities or ordering differ from the exact thirty-case oracle';
  end if;
  if actual_manifest.category_count_map <> expected_category_count_map then
    raise exception 'AC06 category counts differ from exact 6/8/8/4/4 allocation';
  end if;
  if (select count(*) from ac06_case_oracle expected
      join scaler.ac06_maintenance_fixture_cases actual
        on (actual.ordinal, actual.fixture_case_id, actual.case_key, actual.stable_key,
            actual.category, actual.expected_operation_outcome,
            actual.expected_graph_version_count, actual.expected_rollback_proof_count)
         = (expected.ordinal, expected.fixture_case_id, expected.case_key, expected.stable_key,
            expected.category, expected.expected_operation_outcome,
            expected.expected_graph_version_count, expected.expected_rollback_proof_count)
      where actual.fixture_manifest_id = actual_manifest.fixture_manifest_id) <> 30 then
    raise exception 'AC06 persisted cases differ from the independently declared exact oracle';
  end if;
  if (select count(*) from scaler.ac06_maintenance_fixture_cases
      where fixture_manifest_id = actual_manifest.fixture_manifest_id) <> 30 then
    raise exception 'AC06 manifest contains undeclared or duplicate cases';
  end if;

  if exists (
    select 1
    from ac06_cadence_oracle expected
    join scaler.ac06_maintenance_fixture_cases actual using (case_key)
    cross join lateral (
      select
        ((expected.scheduled_at at time zone 'Asia/Seoul')::time >= time '05:00:00'
          and (expected.scheduled_at at time zone 'Asia/Seoul')::time < time '09:00:00'
          and (expected.previous_run_at is null or expected.scheduled_at - expected.previous_run_at >= interval '72 hours')
          and expected.prior_runs_in_iso_week < 2) as independently_eligible
    ) policy
    where actual.category = 'schedule_cadence'
      and (actual.context ->> 'timezone' <> 'Asia/Seoul'
        or (actual.context ->> 'scheduled_at')::timestamptz <> expected.scheduled_at
        or (actual.context ->> 'previous_run_at')::timestamptz is distinct from expected.previous_run_at
        or (actual.context ->> 'prior_runs_in_iso_week')::integer <> expected.prior_runs_in_iso_week
        or (actual.context ->> 'expected_schedule_eligible')::boolean <> expected.expected_schedule_eligible
        or policy.independently_eligible <> expected.expected_schedule_eligible
        or scaler.execute_ac06_cadence_fixture_case(actual.fixture_case_id)
          <> expected.expected_schedule_eligible)
  ) or (select count(*) from ac06_cadence_oracle) <> 6 then
    raise exception 'AC06 six cadence boundaries do not match independently evaluated schedule behavior';
  end if;

  if (select count(*) from scaler.ac06_maintenance_fixture_cases
      where category = 'production_shadow'
        and context @> '{"execution_environment":"production","shadow_mode":true,"u04_status":"open"}'
        and expected_graph_version_count = 0 and expected_rollback_proof_count = 0) <> 8 then
    raise exception 'AC06 production shadow fixtures must keep U04 open and graph mutations at zero';
  end if;

  if exists (
    select 1 from scaler.ac06_maintenance_fixture_cases
    where expected_case_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', fixture_case_id, 'case_key', case_key, 'stable_key', stable_key,
      'category', category, 'context', context, 'repair_type', repair_type,
      'active_flags', active_flags, 'expected_audit_row_counts', expected_audit_row_counts,
      'expected_operation_outcome', expected_operation_outcome, 'prior_hash', prior_hash,
      'expected_result_hash', expected_result_hash,
      'expected_graph_version_count', expected_graph_version_count,
      'expected_rollback_proof_count', expected_rollback_proof_count
    )::text, 'UTF8'), 'sha256'), 'hex')
  ) then
    raise exception 'AC06 persisted case hash is not reproducible from its frozen fields';
  end if;

  select jsonb_agg(expected_case_hash order by ordinal) into expected_case_hashes
  from scaler.ac06_maintenance_fixture_cases
  where fixture_manifest_id = actual_manifest.fixture_manifest_id;
  select encode(extensions.digest(convert_to(jsonb_build_object(
    'acceptance_criterion_id', 'AC06', 'version', 'ac06-maintenance-v1',
    'case_refs', expected_case_refs, 'category_count_map', expected_category_count_map,
    'expected_outcome_schema_version', 'ac06-maintenance-outcome-v1',
    'case_hashes', expected_case_hashes
  )::text, 'UTF8'), 'sha256'), 'hex') into expected_manifest_hash;
  if actual_manifest.content_hash <> expected_manifest_hash then
    raise exception 'AC06 manifest content hash is not reproducible from the exact ordered cases';
  end if;

  begin
    update scaler.ac06_maintenance_fixture_cases set stable_key = stable_key || '-changed'
    where fixture_case_id = 'a6000000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac06_maintenance_fixture_cases
    where fixture_case_id = 'a6000000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    update scaler.ac06_maintenance_fixture_manifests set case_refs = case_refs[1:29]
    where fixture_manifest_id = actual_manifest.fixture_manifest_id;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac06_maintenance_fixture_manifests
    where fixture_manifest_id = actual_manifest.fixture_manifest_id;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 4 then
    raise exception 'AC06 manifest and case update/delete immutability was not enforced';
  end if;
end;
$$;

select 'PASS' as ac06_sub_ac_1,
  count(*) filter (where category = 'schedule_cadence') as cadence_cases,
  count(*) filter (where category = 'production_shadow') as production_shadow_cases,
  count(*) filter (where category = 'isolated_repair') as isolated_repair_cases,
  count(*) filter (where category = 'rollback_integrity') as rollback_cases,
  count(*) filter (where category = 'notification') as notification_cases,
  manifest.content_hash, manifest.status
from scaler.ac06_maintenance_fixture_manifests manifest
join scaler.ac06_maintenance_fixture_cases fixture using (fixture_manifest_id)
where manifest.fixture_manifest_id = 'a6000000-0000-0000-0000-000000000010'
group by manifest.content_hash, manifest.status;
