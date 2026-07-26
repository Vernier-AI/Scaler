set search_path = scaler, public, extensions;

do $$
declare
  fixture scaler.ac07_restore_fixture_cases%rowtype;
  production_blocked boolean := false;
begin
  if (select count(*) from scaler.ac07_restore_fixture_cases) <> 1 then
    raise exception 'portable restore fixture registry must contain exactly one case';
  end if;
  select * into strict fixture from scaler.ac07_restore_fixture_cases;
  if to_regnamespace(fixture.target_schema) is not null then
    raise exception 'restore target schema was not clean before execution';
  end if;

  begin
    perform scaler.restore_canonical_export(
      scaler.canonical_export_package(), 'scaler_restore_production_probe', true
    );
  exception when sqlstate '55000' then
    production_blocked := true;
  end;
  if not production_blocked
     or to_regnamespace('scaler_restore_production_probe') is not null then
    raise exception 'production restore did not remain fail-closed for U02 and U03';
  end if;

  perform scaler.restore_canonical_export(
    scaler.canonical_export_package(), fixture.target_schema, false
  );
end;
$$;

do $$
declare
  fixture scaler.ac07_restore_fixture_cases%rowtype;
  source_manifest text := scaler.canonical_ledger_manifest();
  restored_manifest text;
  source_ledger_hash text := scaler.canonical_ledger_hash();
  restored_ledger_hash text;
  source_manifest_hash text := scaler.canonical_manifest_hash();
  restored_manifest_hash text;
  source_record_count integer;
  restored_record_count integer;
  record_hash_differences integer;
  relation_count_differences integer;
  mutation_rejections integer := 0;
begin
  select * into strict fixture from scaler.ac07_restore_fixture_cases;
  restored_manifest := scaler.restored_canonical_ledger_manifest(fixture.target_schema);
  restored_ledger_hash := scaler.restored_canonical_ledger_hash(fixture.target_schema);
  restored_manifest_hash := scaler.restored_canonical_manifest_hash(fixture.target_schema);

  select count(*) into source_record_count from scaler.canonical_ledger_records();
  select count(*) into restored_record_count
  from scaler.restored_canonical_ledger_records(fixture.target_schema);

  select count(*) into record_hash_differences
  from (
    (select relation_name, stable_id, record_hash from scaler.canonical_ledger_records()
     except
     select relation_name, stable_id, record_hash
     from scaler.restored_canonical_ledger_records(fixture.target_schema))
    union all
    (select relation_name, stable_id, record_hash
     from scaler.restored_canonical_ledger_records(fixture.target_schema)
     except
     select relation_name, stable_id, record_hash from scaler.canonical_ledger_records())
  ) differences;

  execute format($query$
    select count(*) from (
      (select relation_name, record_count from %1$I.relation_counts
       except
       select relation ->> 'type', (relation ->> 'record_count')::integer
       from jsonb_array_elements($1::jsonb -> 'relations') relation)
      union all
      (select relation ->> 'type', (relation ->> 'record_count')::integer
       from jsonb_array_elements($1::jsonb -> 'relations') relation
       except
       select relation_name, record_count from %1$I.relation_counts)
    ) differences
  $query$, fixture.target_schema) into relation_count_differences using source_manifest;

  if source_record_count <> restored_record_count
     or relation_count_differences <> 0 then
    raise exception 'restored export record counts are not exact';
  end if;
  if record_hash_differences <> 0 then
    raise exception 'restored export per-record hashes are not exact';
  end if;
  if source_ledger_hash <> restored_ledger_hash then
    raise exception 'restored export ledger hash is not exact';
  end if;
  if source_manifest_hash <> restored_manifest_hash
     or source_manifest <> restored_manifest then
    raise exception 'restored export manifest hash is not exact';
  end if;

  begin
    execute format('update %I.canonical_records set record_hash = repeat(''0'', 64)',
      fixture.target_schema);
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    execute format('delete from %I.relation_counts', fixture.target_schema);
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 2 then
    raise exception 'restored canonical records and counts are not immutable';
  end if;
end;
$$;

begin;

create temporary table ac07_rollback_baseline (
  ledger_hash text primary key check (ledger_hash ~ '^[0-9a-f]{64}$')
) on commit drop;
insert into ac07_rollback_baseline values (scaler.canonical_ledger_hash());

savepoint before_reversible_migration;
insert into scaler.actors values (
  'a7300000-0000-0000-0000-000000000101',
  'human',
  'Portable restore reversible migration fixture',
  'isolated_restore_test',
  null
);

do $$
begin
  if scaler.canonical_ledger_hash() = (select ledger_hash from ac07_rollback_baseline) then
    raise exception 'reversible migration did not change the ledger hash';
  end if;
end;
$$;

rollback to savepoint before_reversible_migration;

do $$
begin
  if scaler.canonical_ledger_hash() <> (select ledger_hash from ac07_rollback_baseline) then
    raise exception 'migration rollback did not restore the original ledger hash';
  end if;
end;
$$;

select 'PASS' as ac07_sub_ac_3,
  (select count(*) from scaler.canonical_ledger_records()) as exact_record_count,
  scaler.canonical_ledger_hash() as original_and_restored_ledger_hash,
  scaler.canonical_manifest_hash() as original_and_restored_manifest_hash,
  'BLOCK_U02_U03' as production_restore_outcome;

commit;
