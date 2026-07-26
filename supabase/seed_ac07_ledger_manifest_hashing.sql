set search_path = scaler, public, extensions;

begin;

insert into scaler.ac07_ledger_hash_fixture_cases values
  ('a7200000-0000-0000-0000-000000000001', 1, 'authoritative_record_coverage',
   'coverage', 'actors', 'changes_hash'),
  ('a7200000-0000-0000-0000-000000000002', 2, 'authoritative_relationship_coverage',
   'coverage', 'actors.human_sponsor_actor_id', 'changes_hash'),
  ('a7200000-0000-0000-0000-000000000003', 3, 'projection_exclusion',
   'exclusion', 'ledger_hash_projection_cache', 'same_hash'),
  ('a7200000-0000-0000-0000-000000000004', 4, 'runtime_metadata_exclusion',
   'exclusion', 'export_run_metadata', 'same_hash'),
  ('a7200000-0000-0000-0000-000000000005', 5, 'storage_locator_exclusion',
   'exclusion', 'artifact_objects.content_address,artifact_objects.storage_bucket_ref', 'same_hash'),
  ('a7200000-0000-0000-0000-000000000006', 6, 'manifest_reproducibility',
   'reproducibility', 'canonical_ledger_manifest', 'same_hash');

insert into scaler.ledger_hash_projection_cache values (
  'acceptance-baseline',
  '{"note":"rebuildable projection; never authoritative"}',
  '2026-07-25T18:10:00Z'
);

insert into scaler.export_run_metadata values (
  'a7200000-0000-0000-0000-000000000101',
  '2026-07-25T18:11:00Z',
  '2026-07-25T18:11:01Z',
  'isolated-acceptance-worker',
  repeat('0', 64),
  repeat('1', 64)
);

commit;
