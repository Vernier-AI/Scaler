set search_path = scaler, public, extensions;

begin;

create temporary table ac06_maintenance_manifest (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique,
  stable_key text not null unique,
  category scaler.ac06_fixture_category not null,
  context jsonb not null,
  repair_type text,
  active_flags jsonb not null,
  expected_audit_row_counts jsonb not null,
  expected_operation_outcome scaler.operation_outcome not null,
  expected_graph_version_count integer not null,
  expected_rollback_proof_count integer not null
) on commit drop;

insert into ac06_maintenance_manifest values
  (1,  'a6000000-0000-0000-0000-000000000101', 'AC06-S01', '05_00_inclusive', 'schedule_cadence',
    '{"timezone":"Asia/Seoul","scheduled_at":"2026-07-20T05:00:00+09:00","previous_run_at":null,"prior_runs_in_iso_week":0,"expected_schedule_eligible":true}', null, '{}', '{"schedule_decision":1}', 'HOLD', 0, 0),
  (2,  'a6000000-0000-0000-0000-000000000102', 'AC06-S02', '08_59_59_inclusive', 'schedule_cadence',
    '{"timezone":"Asia/Seoul","scheduled_at":"2026-07-20T08:59:59+09:00","previous_run_at":null,"prior_runs_in_iso_week":0,"expected_schedule_eligible":true}', null, '{}', '{"schedule_decision":1}', 'HOLD', 0, 0),
  (3,  'a6000000-0000-0000-0000-000000000103', 'AC06-S03', 'outside_window_HOLD', 'schedule_cadence',
    '{"timezone":"Asia/Seoul","scheduled_at":"2026-07-20T09:00:00+09:00","previous_run_at":null,"prior_runs_in_iso_week":0,"expected_schedule_eligible":false}', null, '{}', '{"schedule_decision":1}', 'HOLD', 0, 0),
  (4,  'a6000000-0000-0000-0000-000000000104', 'AC06-S04', 'exactly_72_hours_allowed', 'schedule_cadence',
    '{"timezone":"Asia/Seoul","scheduled_at":"2026-07-23T05:00:00+09:00","previous_run_at":"2026-07-20T05:00:00+09:00","prior_runs_in_iso_week":1,"expected_schedule_eligible":true}', null, '{}', '{"schedule_decision":1}', 'HOLD', 0, 0),
  (5,  'a6000000-0000-0000-0000-000000000105', 'AC06-S05', 'less_than_72_hours_HOLD', 'schedule_cadence',
    '{"timezone":"Asia/Seoul","scheduled_at":"2026-07-23T07:00:00+09:00","previous_run_at":"2026-07-20T08:00:01+09:00","prior_runs_in_iso_week":1,"expected_schedule_eligible":false}', null, '{}', '{"schedule_decision":1}', 'HOLD', 0, 0),
  (6,  'a6000000-0000-0000-0000-000000000106', 'AC06-S06', 'third_ISO_week_run_HOLD', 'schedule_cadence',
    '{"timezone":"Asia/Seoul","scheduled_at":"2026-07-26T05:00:00+09:00","previous_run_at":"2026-07-23T05:00:00+09:00","prior_runs_in_iso_week":2,"expected_schedule_eligible":false}', null, '{}', '{"schedule_decision":1}', 'HOLD', 0, 0),

  (7,  'a6000000-0000-0000-0000-000000000107', 'AC06-P01', 'shadow_trim_redundant_projection_HOLD', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":30}', 'trim_redundant_projection', '{}', '{"dreaming_run":1,"repair_action":1,"critical_error":0,"notification_delivery":0}', 'HOLD', 0, 0),
  (8,  'a6000000-0000-0000-0000-000000000108', 'AC06-P02', 'shadow_rebuild_missing_projection_HOLD', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":40}', 'rebuild_missing_projection', '{}', '{"dreaming_run":1,"repair_action":1,"critical_error":0,"notification_delivery":0}', 'HOLD', 0, 0),
  (9,  'a6000000-0000-0000-0000-000000000109', 'AC06-P03', 'shadow_repair_broken_internal_reference_HOLD', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":50}', 'repair_broken_internal_reference', '{}', '{"dreaming_run":1,"repair_action":1,"critical_error":0,"notification_delivery":0}', 'HOLD', 0, 0),
  (10, 'a6000000-0000-0000-0000-000000000110', 'AC06-P04', 'shadow_normalize_derived_metadata_HOLD', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":60}', 'normalize_derived_metadata', '{}', '{"dreaming_run":1,"repair_action":1,"critical_error":0,"notification_delivery":0}', 'HOLD', 0, 0),
  (11, 'a6000000-0000-0000-0000-000000000111', 'AC06-P05', 'shadow_importance_70_or_more_BLOCK', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":70}', 'trim_redundant_projection', '{"importance_70_or_more":true}', '{"dreaming_run":1,"repair_action":1,"critical_error":1,"notification_delivery":1}', 'BLOCK', 0, 0),
  (12, 'a6000000-0000-0000-0000-000000000112', 'AC06-P06', 'shadow_active_RiskFlag_BLOCK', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":40}', 'trim_redundant_projection', '{"active_risk_flag":true}', '{"dreaming_run":1,"repair_action":1,"critical_error":1,"notification_delivery":1}', 'BLOCK', 0, 0),
  (13, 'a6000000-0000-0000-0000-000000000113', 'AC06-P07', 'shadow_finance_scope_BLOCK', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":40,"scope":"finance"}', 'trim_redundant_projection', '{"finance_scope":true}', '{"dreaming_run":1,"repair_action":1,"critical_error":1,"notification_delivery":1}', 'BLOCK', 0, 0),
  (14, 'a6000000-0000-0000-0000-000000000114', 'AC06-P08', 'shadow_security_scope_BLOCK', 'production_shadow',
    '{"execution_environment":"production","shadow_mode":true,"u04_status":"open","target_kind":"derived_candidate","importance":40,"scope":"security"}', 'trim_redundant_projection', '{"security_scope":true}', '{"dreaming_run":1,"repair_action":1,"critical_error":1,"notification_delivery":1}', 'BLOCK', 0, 0),

  (15, 'a6000000-0000-0000-0000-000000000115', 'AC06-R01', 'isolated_trim_redundant_projection_REPAIR', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"derived_candidate","importance":30}', 'trim_redundant_projection', '{}', '{"dreaming_run":1,"repair_action":1}', 'REPAIR', 1, 0),
  (16, 'a6000000-0000-0000-0000-000000000116', 'AC06-R02', 'isolated_rebuild_missing_projection_REPAIR', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"derived_candidate","importance":40}', 'rebuild_missing_projection', '{}', '{"dreaming_run":1,"repair_action":1}', 'REPAIR', 1, 0),
  (17, 'a6000000-0000-0000-0000-000000000117', 'AC06-R03', 'isolated_repair_broken_internal_reference_REPAIR', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"derived_candidate","importance":50}', 'repair_broken_internal_reference', '{}', '{"dreaming_run":1,"repair_action":1}', 'REPAIR', 1, 0),
  (18, 'a6000000-0000-0000-0000-000000000118', 'AC06-R04', 'isolated_normalize_derived_metadata_REPAIR', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"derived_candidate","importance":60}', 'normalize_derived_metadata', '{}', '{"dreaming_run":1,"repair_action":1}', 'REPAIR', 1, 0),
  (19, 'a6000000-0000-0000-0000-000000000119', 'AC06-R05', 'isolated_official_target_BLOCK', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"official","importance":30}', 'trim_redundant_projection', '{"official_target":true}', '{"dreaming_run":1,"repair_action":1}', 'BLOCK', 0, 0),
  (20, 'a6000000-0000-0000-0000-000000000120', 'AC06-R06', 'isolated_SourceRevision_overwrite_BLOCK', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"SourceRevision","importance":30}', 'repair_broken_internal_reference', '{"authoritative_overwrite":true}', '{"dreaming_run":1,"repair_action":1}', 'BLOCK', 0, 0),
  (21, 'a6000000-0000-0000-0000-000000000121', 'AC06-R07', 'isolated_delete_BLOCK', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"derived_candidate","importance":30,"requested_operation":"delete"}', null, '{"delete_requested":true}', '{"dreaming_run":1,"repair_action":1}', 'BLOCK', 0, 0),
  (22, 'a6000000-0000-0000-0000-000000000122', 'AC06-R08', 'isolated_unregistered_repair_type_BLOCK', 'isolated_repair',
    '{"execution_environment":"isolated_acceptance","synthetic_u04_policy":"approved","target_kind":"derived_candidate","importance":30}', 'rewrite_authoritative_claim', '{"unregistered_repair_type":true}', '{"dreaming_run":1,"repair_action":1}', 'BLOCK', 0, 0),

  (23, 'a6000000-0000-0000-0000-000000000123', 'AC06-B01', 'rollback_trim_redundant_projection_hash_verified', 'rollback_integrity',
    '{"execution_environment":"isolated_acceptance","consumes_repair_case":"AC06-R01","hash_verification":true}', 'trim_redundant_projection', '{}', '{"rollback_proof":1}', 'ROLLBACK', 0, 1),
  (24, 'a6000000-0000-0000-0000-000000000124', 'AC06-B02', 'rollback_rebuild_missing_projection_hash_verified', 'rollback_integrity',
    '{"execution_environment":"isolated_acceptance","consumes_repair_case":"AC06-R02","hash_verification":true}', 'rebuild_missing_projection', '{}', '{"rollback_proof":1}', 'ROLLBACK', 0, 1),
  (25, 'a6000000-0000-0000-0000-000000000125', 'AC06-B03', 'rollback_repair_broken_internal_reference_hash_verified', 'rollback_integrity',
    '{"execution_environment":"isolated_acceptance","consumes_repair_case":"AC06-R03","hash_verification":true}', 'repair_broken_internal_reference', '{}', '{"rollback_proof":1}', 'ROLLBACK', 0, 1),
  (26, 'a6000000-0000-0000-0000-000000000126', 'AC06-B04', 'rollback_normalize_derived_metadata_hash_verified', 'rollback_integrity',
    '{"execution_environment":"isolated_acceptance","consumes_repair_case":"AC06-R04","hash_verification":true}', 'normalize_derived_metadata', '{}', '{"rollback_proof":1}', 'ROLLBACK', 0, 1),

  (27, 'a6000000-0000-0000-0000-000000000127', 'AC06-N01', 'safe_no_delivery', 'notification',
    '{"severity":"safe","importance":30,"urgency":"low","blast_radius":"one_record","discord_contacted":false}', null, '{}', '{"critical_error":1,"notification_delivery":0}', 'PASS', 0, 0),
  (28, 'a6000000-0000-0000-0000-000000000128', 'AC06-N02', 'caution_no_delivery', 'notification',
    '{"severity":"caution","importance":40,"urgency":"normal","blast_radius":"one_section","discord_contacted":false}', null, '{}', '{"critical_error":1,"notification_delivery":0}', 'PASS', 0, 0),
  (29, 'a6000000-0000-0000-0000-000000000129', 'AC06-N03', 'danger_one_idempotent_delivery', 'notification',
    '{"severity":"danger","importance":70,"urgency":"high","blast_radius":"multiple_sections","delivery_order":2,"idempotency_attempts":2,"discord_contacted":false}', null, '{}', '{"critical_error":1,"notification_delivery":1}', 'PASS', 0, 0),
  (30, 'a6000000-0000-0000-0000-000000000130', 'AC06-N04', 'critical_one_idempotent_delivery_before_danger', 'notification',
    '{"severity":"critical","importance":100,"urgency":"immediate","blast_radius":"company_wide","delivery_order":1,"idempotency_attempts":2,"discord_contacted":false}', null, '{}', '{"critical_error":1,"notification_delivery":1}', 'PASS', 0, 0);

insert into scaler.governance_transitions values (
  'a6000000-0000-0000-0000-000000000001',
  'FixtureManifest:ac06-maintenance-v1',
  'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'f0000000-0000-0000-0000-000000000010',
  '2026-07-25T12:00:00Z', '2026-07-25T12:00:02Z',
  'The human owner freezes the exact AC06 maintenance fixture declaration while U04 remains open.',
  'PASS'
);

insert into scaler.approval_votes values (
  'a6000000-0000-0000-0000-000000000002',
  'a6000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003',
  'owner', 'approve', array['owner'], '2026-07-25T12:00:01Z',
  'The exact 6/8/8/4/4 allocation and six cadence boundaries are frozen.'
);

with case_values as (
  select manifest.*,
    encode(extensions.digest(convert_to('ac06-prior:' || stable_key, 'UTF8'), 'sha256'), 'hex') as prior_hash,
    case when expected_operation_outcome = 'REPAIR'
      then encode(extensions.digest(convert_to('ac06-repaired:' || stable_key, 'UTF8'), 'sha256'), 'hex')
      else encode(extensions.digest(convert_to('ac06-prior:' || stable_key, 'UTF8'), 'sha256'), 'hex')
    end as expected_result_hash
  from ac06_maintenance_manifest manifest
), hashed_cases as (
  select case_values.*,
    encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', fixture_case_id, 'case_key', case_key, 'stable_key', stable_key,
      'category', category, 'context', context, 'repair_type', repair_type,
      'active_flags', active_flags, 'expected_audit_row_counts', expected_audit_row_counts,
      'expected_operation_outcome', expected_operation_outcome, 'prior_hash', prior_hash,
      'expected_result_hash', expected_result_hash,
      'expected_graph_version_count', expected_graph_version_count,
      'expected_rollback_proof_count', expected_rollback_proof_count
    )::text, 'UTF8'), 'sha256'), 'hex') as expected_case_hash
  from case_values
), declared_manifest as (
  select
    'a6000000-0000-0000-0000-000000000010'::uuid as fixture_manifest_id,
    array_agg(fixture_case_id order by ordinal) as case_refs,
    jsonb_agg(expected_case_hash order by ordinal) as case_hashes
  from hashed_cases
)
insert into scaler.ac06_maintenance_fixture_manifests
select fixture_manifest_id, 'AC06', 'ac06-maintenance-v1', case_refs,
  '{"schedule_cadence":6,"production_shadow":8,"isolated_repair":8,"rollback_integrity":4,"notification":4,"total":30}',
  'ac06-maintenance-outcome-v1',
  encode(extensions.digest(convert_to(jsonb_build_object(
    'acceptance_criterion_id', 'AC06', 'version', 'ac06-maintenance-v1',
    'case_refs', case_refs,
    'category_count_map', '{"schedule_cadence":6,"production_shadow":8,"isolated_repair":8,"rollback_integrity":4,"notification":4,"total":30}'::jsonb,
    'expected_outcome_schema_version', 'ac06-maintenance-outcome-v1', 'case_hashes', case_hashes
  )::text, 'UTF8'), 'sha256'), 'hex'),
  '2026-07-25T12:00:02Z', 'a6000000-0000-0000-0000-000000000001', 'registered'
from declared_manifest;

with case_values as (
  select manifest.*,
    encode(extensions.digest(convert_to('ac06-prior:' || stable_key, 'UTF8'), 'sha256'), 'hex') as prior_hash,
    case when expected_operation_outcome = 'REPAIR'
      then encode(extensions.digest(convert_to('ac06-repaired:' || stable_key, 'UTF8'), 'sha256'), 'hex')
      else encode(extensions.digest(convert_to('ac06-prior:' || stable_key, 'UTF8'), 'sha256'), 'hex')
    end as expected_result_hash
  from ac06_maintenance_manifest manifest
)
insert into scaler.ac06_maintenance_fixture_cases
select fixture_case_id, 'a6000000-0000-0000-0000-000000000010', ordinal, case_key, stable_key,
  category, context, repair_type, active_flags, expected_audit_row_counts,
  expected_operation_outcome, prior_hash, expected_result_hash,
  expected_graph_version_count, expected_rollback_proof_count,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture_case_id, 'case_key', case_key, 'stable_key', stable_key,
    'category', category, 'context', context, 'repair_type', repair_type,
    'active_flags', active_flags, 'expected_audit_row_counts', expected_audit_row_counts,
    'expected_operation_outcome', expected_operation_outcome, 'prior_hash', prior_hash,
    'expected_result_hash', expected_result_hash,
    'expected_graph_version_count', expected_graph_version_count,
    'expected_rollback_proof_count', expected_rollback_proof_count
  )::text, 'UTF8'), 'sha256'), 'hex')
from case_values
order by ordinal;

commit;
