set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'a7000000-0000-0000-0000-000000000003',
  'ExportSchemaVersion:1', 'candidate', 'approved',
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000002',
  'a7000000-0000-0000-0000-000000000004',
  '2026-07-25T17:59:00Z', '2026-07-25T18:00:00Z',
  'CEO and CTO approve the immutable RFC 8785 export schema boundary.', 'PASS'
);

insert into scaler.approval_votes values
  ('a7100000-0000-0000-0000-000000000001', 'a7000000-0000-0000-0000-000000000003',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T17:59:30Z', 'Canonical scope excludes projections and runtime metadata.'),
  ('a7100000-0000-0000-0000-000000000002', 'a7000000-0000-0000-0000-000000000003',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T17:59:45Z', 'RFC 8785, NFC, UTC timestamps, lowercase UUIDs, and SHA-256 are enforceable.');

with schema_payload(canonical_json) as (values (
  '{"canonicalization_spec":"RFC 8785","hash_algorithm":"SHA-256","ledger_hash_scope":{"exclude":["projections","storage_locators","export_runtime_metadata","ledger_state_hash","package_manifest_hash"],"include":"all_authoritative_logical_records_and_relationships"},"package_manifest_scope":{"exclude":["package_manifest_hash"],"include":"sorted_file_manifest"},"text_encoding":"UTF-8 NFC","timestamp_format":"UTC RFC 3339 microseconds","uuid_format":"lowercase","version":1}'
))
insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select 'a7000000-0000-0000-0000-000000000001', 'export_json_schema',
  scaler.canonical_export_sha256(canonical_json),
  'sha256/' || scaler.canonical_export_sha256(canonical_json),
  octet_length(canonical_json), 'application/schema+json', 'export-schema-v1',
  'knowledge-artifacts-private', '2026-07-25T18:00:00Z'
from schema_payload;

insert into scaler.export_schema_versions (
  export_schema_version_id, version, canonicalization_spec, text_encoding,
  timestamp_format, uuid_format, hash_algorithm, ledger_hash_scope,
  package_manifest_scope, schema_artifact_id, approved_transition_id, effective_from
) values (
  'a7000000-0000-0000-0000-000000000002', 1, 'RFC 8785', 'UTF-8 NFC',
  'UTC RFC 3339 microseconds', 'lowercase', 'SHA-256',
  '{"exclude":["projections","storage_locators","export_runtime_metadata","ledger_state_hash","package_manifest_hash"],"include":"all_authoritative_logical_records_and_relationships"}',
  '{"exclude":["package_manifest_hash"],"include":"sorted_file_manifest"}',
  'a7000000-0000-0000-0000-000000000001',
  'a7000000-0000-0000-0000-000000000003', '2026-07-25T18:00:00Z'
);

insert into scaler.ac07_canonical_export_fixture_cases values
  ('a7000000-0000-0000-0000-000000000101', 1, 'rfc8785_core_vector',
   '{"string":"€$\u000f\nA''B\"\\\\\"/","numbers":[333333333.33333329,1E30,4.50,2e-3,0.000000000000000000000000001],"literals":[null,true,false]}',
   'value',
   '{"literals":[null,true,false],"numbers":[333333333.3333333,1e+30,4.5,0.002,1e-27],"string":"€$\u000f\nA''B\"\\\\\"/"}',
   '2d5e01a318d0f0879ab568c4be289c8b1f64ef8921a53c6277d5e069978baacb'),
  ('a7000000-0000-0000-0000-000000000102', 2, 'nfc_uuid_timestamp_vector',
   jsonb_build_object('label', U&'Cafe\0301', 'record_id', 'A7000000-0000-0000-0000-000000000102',
     'recorded_at', '2026-07-26T03:04:05.12+09:00'),
   'value',
   '{"label":"Café","record_id":"a7000000-0000-0000-0000-000000000102","recorded_at":"2026-07-25T18:04:05.120000Z"}',
   'c2a5eaa0bb3aaa3c2676bdb82500c09bfb492800337c37ba5eebbe339eccf254'),
  ('a7000000-0000-0000-0000-000000000103', 3, 'set_type_stable_id_order',
   '[{"type":"SourceRevision","stable_id":"b7000000-0000-0000-0000-000000000002"},{"type":"Actor","stable_id":"A7000000-0000-0000-0000-000000000002"},{"type":"Actor","stable_id":"a7000000-0000-0000-0000-000000000001"}]',
   'set',
   '[{"stable_id":"a7000000-0000-0000-0000-000000000001","type":"Actor"},{"stable_id":"a7000000-0000-0000-0000-000000000002","type":"Actor"},{"stable_id":"b7000000-0000-0000-0000-000000000002","type":"SourceRevision"}]',
   '2dbc9ddece08ffe4eb725370575f266d558a19a67cafbfc2913a705864ad6dd8');

commit;
