set search_path = scaler, public, extensions;

do $$
declare
  baseline_ledger_hash text;
  baseline_manifest text;
  baseline_manifest_hash text;
  changed_ledger_hash text;
  changed_manifest_hash text;
  excluded_ledger_hash text;
  excluded_manifest_hash text;
  authoritative_count integer;
  projection_count integer;
  runtime_count integer;
  fixture_count integer;
begin
  perform scaler.validate_export_relation_registry();

  select count(*) filter (where relation_scope = 'authoritative'),
    count(*) filter (where relation_scope = 'projection'),
    count(*) filter (where relation_scope = 'runtime_metadata'),
    count(*) filter (where relation_scope = 'acceptance_fixture')
  into authoritative_count, projection_count, runtime_count, fixture_count
  from scaler.export_relation_registry;

  if authoritative_count = 0 or projection_count = 0
     or runtime_count = 0 or fixture_count = 0
     or (select count(*) from scaler.ac07_ledger_hash_fixture_cases) <> 6 then
    raise exception 'ledger scope registry or exact six-case fixture is incomplete';
  end if;

  baseline_ledger_hash := scaler.canonical_ledger_hash();
  baseline_manifest := scaler.canonical_ledger_manifest();
  baseline_manifest_hash := scaler.canonical_manifest_hash();

  if baseline_ledger_hash !~ '^[0-9a-f]{64}$'
     or baseline_manifest_hash !~ '^[0-9a-f]{64}$'
     or baseline_manifest_hash <> scaler.canonical_export_sha256(baseline_manifest)
     or baseline_ledger_hash <> (baseline_manifest::jsonb ->> 'ledger_hash')
     or baseline_ledger_hash <> scaler.canonical_ledger_hash()
     or baseline_manifest <> scaler.canonical_ledger_manifest()
     or baseline_manifest_hash <> scaler.canonical_manifest_hash() then
    raise exception 'ledger or manifest hashing is not reproducible';
  end if;

  if exists (
    select 1
    from scaler.canonical_ledger_records() record
    join scaler.export_relation_registry registry
      on registry.relation_name = record.relation_name
    where registry.relation_scope <> 'authoritative'
  ) then
    raise exception 'projection, runtime metadata, or acceptance fixtures entered the ledger hash';
  end if;

  if exists (
    select 1
    from scaler.export_relation_registry registry
    where registry.relation_scope = 'authoritative'
      and not exists (
        select 1
        from jsonb_array_elements(baseline_manifest::jsonb -> 'relations') relation(value)
        where relation.value ->> 'type' = registry.relation_name
      )
  ) then
    raise exception 'an authoritative relation is absent from the manifest, including empty relations';
  end if;

  begin
    insert into scaler.actors values (
      'a7200000-0000-0000-0000-000000000201',
      'human', 'Hash coverage human', 'acceptance_observer', null
    );
    changed_ledger_hash := scaler.canonical_ledger_hash();
    changed_manifest_hash := scaler.canonical_manifest_hash();
    if changed_ledger_hash = baseline_ledger_hash
       or changed_manifest_hash = baseline_manifest_hash then
      raise exception 'authoritative logical record did not change both hashes';
    end if;
    raise exception 'rollback-authoritative-record' using errcode = 'A7201';
  exception when sqlstate 'A7201' then null;
  end;

  begin
    insert into scaler.actors values
      ('a7200000-0000-0000-0000-000000000202',
       'human', 'Hash relationship sponsor', 'acceptance_sponsor', null),
      ('a7200000-0000-0000-0000-000000000203',
       'agent', 'Hash relationship agent', 'acceptance_agent',
       'a7200000-0000-0000-0000-000000000202');
    changed_ledger_hash := scaler.canonical_ledger_hash();
    if changed_ledger_hash = baseline_ledger_hash
       or not exists (
         select 1 from scaler.canonical_ledger_records() record
         where record.relation_name = 'actors'
           and record.canonical_record like '%a7200000-0000-0000-0000-000000000202%'
           and record.canonical_record like '%a7200000-0000-0000-0000-000000000203%'
       ) then
      raise exception 'authoritative relationship did not contribute to the ledger hash';
    end if;
    raise exception 'rollback-authoritative-relationship' using errcode = 'A7202';
  exception when sqlstate 'A7202' then null;
  end;

  insert into scaler.ledger_hash_projection_cache values (
    'acceptance-mutated', '{"ignored":true}', '2026-07-25T18:12:00Z'
  );
  insert into scaler.export_run_metadata values (
    'a7200000-0000-0000-0000-000000000102',
    '2026-07-25T18:12:00Z', '2026-07-25T18:12:01Z',
    'second-isolated-worker', repeat('2', 64), repeat('3', 64)
  );
  insert into scaler.ac07_ledger_hash_fixture_cases values (
    'a7200000-0000-0000-0000-000000000007', 7,
    'deliberate-excluded-fixture', 'exclusion', 'acceptance-only', 'same_hash'
  );

  excluded_ledger_hash := scaler.canonical_ledger_hash();
  excluded_manifest_hash := scaler.canonical_manifest_hash();
  if excluded_ledger_hash <> baseline_ledger_hash
     or excluded_manifest_hash <> baseline_manifest_hash then
    raise exception 'excluded projection, runtime metadata, or fixture changed a hash';
  end if;

  if scaler.authoritative_export_payload('artifact_objects', jsonb_build_object(
       'artifact_object_id', 'a7200000-0000-0000-0000-000000000301',
       'sha256', repeat('4', 64),
       'content_address', 'sha256/old-location',
       'storage_bucket_ref', 'old-bucket'
     ))
     <> scaler.authoritative_export_payload('artifact_objects', jsonb_build_object(
       'artifact_object_id', 'a7200000-0000-0000-0000-000000000301',
       'sha256', repeat('4', 64),
       'content_address', 'sha256/new-location',
       'storage_bucket_ref', 'new-bucket'
     )) then
    raise exception 'storage locators contributed to authoritative payload hashing';
  end if;

  if scaler.authoritative_export_payload('graph_versions', jsonb_build_object(
       'graph_version_id', 'a7200000-0000-0000-0000-000000000302',
       'ledger_state_hash', repeat('5', 64)
     )) ? 'ledger_state_hash' then
    raise exception 'recursive ledger_state_hash was not excluded';
  end if;
end;
$$;

select 'PASS' as ac07_sub_ac_2,
  scaler.canonical_ledger_hash() as ledger_hash,
  scaler.canonical_manifest_hash() as manifest_hash,
  (select count(*) from scaler.export_relation_registry
   where relation_scope = 'authoritative') as authoritative_relations,
  (select count(*) from scaler.export_relation_registry
   where relation_scope = 'projection') as excluded_projections,
  (select count(*) from scaler.export_relation_registry
   where relation_scope = 'runtime_metadata') as excluded_runtime_relations;
