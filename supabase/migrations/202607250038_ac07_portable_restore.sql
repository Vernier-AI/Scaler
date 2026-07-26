set search_path = scaler, public, extensions;

create table scaler.ac07_restore_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal = 1),
  case_key text not null unique check (case_key = 'clean_schema_round_trip_and_rollback'),
  target_schema text not null unique check (target_schema = 'scaler_restore_ac07'),
  expected_export_schema_version integer not null check (expected_export_schema_version = 1),
  require_exact_record_counts boolean not null check (require_exact_record_counts),
  require_exact_record_hashes boolean not null check (require_exact_record_hashes),
  require_exact_ledger_hash boolean not null check (require_exact_ledger_hash),
  require_exact_manifest_hash boolean not null check (require_exact_manifest_hash),
  require_migration_rollback boolean not null check (require_migration_rollback),
  production_restore_outcome text not null
    check (production_restore_outcome = 'BLOCK_U02_U03')
);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values (
  'ac07_restore_fixture_cases', 'acceptance_fixture', array['fixture_case_id'],
  'Acceptance-only portable restore round-trip and rollback declaration.'
);

create function scaler.canonical_export_package() returns text
language sql
stable
set search_path = ''
return (
  with records as materialized (
    select * from scaler.canonical_ledger_records()
  ), manifest as materialized (
    select scaler.canonical_ledger_manifest() as canonical_manifest
  )
  select scaler.rfc8785_canonical_json(jsonb_build_object(
    'export_schema_version', 1,
    'manifest', manifest.canonical_manifest::jsonb,
    'manifest_hash', scaler.canonical_export_sha256(manifest.canonical_manifest),
    'records', coalesce(jsonb_agg(jsonb_build_object(
      'canonical_record', records.canonical_record,
      'record_hash', records.record_hash,
      'stable_id', records.stable_id,
      'type', records.relation_name
    ) order by scaler.rfc8785_utf16_sort_key(records.relation_name),
      scaler.rfc8785_utf16_sort_key(records.stable_id)), '[]'::jsonb)
  ))
  from manifest
  left join records on true
  group by manifest.canonical_manifest
);

create function scaler.restore_canonical_export(
  p_canonical_package text,
  p_target_schema text,
  p_production boolean default false
) returns void
language plpgsql
set search_path = ''
as $$
declare
  package jsonb;
  manifest jsonb;
  canonical_manifest text;
  computed_ledger_hash text;
  package_record_count integer;
  manifest_record_count integer;
  invalid_record_count integer;
  relation_count_mismatches integer;
begin
  if p_production then
    raise exception 'production restore is blocked while UnknownSlots U02 and U03 remain open'
      using errcode = '55000';
  end if;
  if p_target_schema !~ '^[a-z][a-z0-9_]*$' or p_target_schema = 'scaler' then
    raise exception 'restore target schema name is invalid' using errcode = '22023';
  end if;
  if to_regnamespace(p_target_schema) is not null then
    raise exception 'restore target schema % is not clean', p_target_schema
      using errcode = '55000';
  end if;

  begin
    package := p_canonical_package::jsonb;
  exception when others then
    raise exception 'restore package is not valid JSON' using errcode = '22023';
  end;
  if scaler.rfc8785_canonical_json(package) <> p_canonical_package
     or package ->> 'export_schema_version' <> '1'
     or jsonb_typeof(package -> 'records') <> 'array'
     or jsonb_typeof(package -> 'manifest') <> 'object' then
    raise exception 'restore package is not canonical ExportSchemaVersion 1'
      using errcode = '22023';
  end if;

  manifest := package -> 'manifest';
  canonical_manifest := scaler.rfc8785_canonical_json(manifest);
  if package ->> 'manifest_hash' <> scaler.canonical_export_sha256(canonical_manifest) then
    raise exception 'restore package manifest hash mismatch' using errcode = '22023';
  end if;

  select count(*) into package_record_count
  from jsonb_array_elements(package -> 'records');
  manifest_record_count := (manifest ->> 'record_count')::integer;
  if package_record_count <> manifest_record_count then
    raise exception 'restore package record count differs from manifest' using errcode = '22023';
  end if;

  select count(*) into invalid_record_count
  from jsonb_array_elements(package -> 'records') item
  where nullif(item ->> 'type', '') is null
     or nullif(item ->> 'stable_id', '') is null
     or nullif(item ->> 'canonical_record', '') is null
     or (item ->> 'record_hash') !~ '^[0-9a-f]{64}$'
     or scaler.canonical_export_sha256(item ->> 'canonical_record') <> item ->> 'record_hash'
     or scaler.rfc8785_canonical_json((item ->> 'canonical_record')::jsonb)
          <> item ->> 'canonical_record'
     or (item ->> 'canonical_record')::jsonb ->> 'type' <> item ->> 'type'
     or scaler.rfc8785_canonical_json((item ->> 'canonical_record')::jsonb -> 'stable_id')
          <> item ->> 'stable_id';
  if invalid_record_count <> 0 then
    raise exception 'restore package contains % invalid canonical records', invalid_record_count
      using errcode = '22023';
  end if;

  if manifest -> 'records' <> (
    select coalesce(jsonb_agg(jsonb_build_object(
      'record_hash', item ->> 'record_hash',
      'stable_id', item ->> 'stable_id',
      'type', item ->> 'type'
    ) order by scaler.rfc8785_utf16_sort_key(item ->> 'type'),
      scaler.rfc8785_utf16_sort_key(item ->> 'stable_id')), '[]'::jsonb)
    from jsonb_array_elements(package -> 'records') item
  ) then
    raise exception 'restore package record manifest mismatch' using errcode = '22023';
  end if;

  select scaler.canonical_export_sha256(scaler.rfc8785_canonical_json(jsonb_build_object(
    'export_schema_version', 1,
    'records', coalesce(jsonb_agg(jsonb_build_object(
      'record_hash', item ->> 'record_hash',
      'stable_id', item ->> 'stable_id',
      'type', item ->> 'type'
    ) order by scaler.rfc8785_utf16_sort_key(item ->> 'type'),
      scaler.rfc8785_utf16_sort_key(item ->> 'stable_id')), '[]'::jsonb)
  ))) into computed_ledger_hash
  from jsonb_array_elements(package -> 'records') item;
  if computed_ledger_hash <> manifest ->> 'ledger_hash' then
    raise exception 'restore package ledger hash mismatch' using errcode = '22023';
  end if;

  select count(*) into relation_count_mismatches
  from jsonb_array_elements(manifest -> 'relations') relation
  where (relation ->> 'record_count')::integer <> (
    select count(*)
    from jsonb_array_elements(package -> 'records') item
    where item ->> 'type' = relation ->> 'type'
  );
  if relation_count_mismatches <> 0
     or (select coalesce(sum((relation ->> 'record_count')::integer), 0)
         from jsonb_array_elements(manifest -> 'relations') relation)
        <> package_record_count then
    raise exception 'restore package per-relation record counts mismatch'
      using errcode = '22023';
  end if;

  execute format('create schema %I', p_target_schema);
  execute format(
    'create table %I.canonical_records ('
      'relation_name text not null, stable_id text not null, '
      'canonical_record text not null, record_hash text not null, '
      'primary key (relation_name, stable_id))',
    p_target_schema
  );
  execute format(
    'create table %I.relation_counts ('
      'relation_name text primary key, record_count integer not null check (record_count >= 0))',
    p_target_schema
  );
  execute format(
    'create table %I.restore_manifest ('
      'singleton boolean primary key default true check (singleton), '
      'export_schema_version integer not null check (export_schema_version = 1), '
      'source_manifest text not null, ledger_hash text not null, manifest_hash text not null, '
      'record_count integer not null check (record_count >= 0))',
    p_target_schema
  );

  execute format(
    'insert into %I.canonical_records '
      'select item ->> ''type'', item ->> ''stable_id'', '
      'item ->> ''canonical_record'', item ->> ''record_hash'' '
      'from jsonb_array_elements($1 -> ''records'') item',
    p_target_schema
  ) using package;
  execute format(
    'insert into %I.relation_counts '
      'select relation ->> ''type'', (relation ->> ''record_count'')::integer '
      'from jsonb_array_elements($1 -> ''relations'') relation',
    p_target_schema
  ) using manifest;
  execute format(
    'insert into %I.restore_manifest '
      '(export_schema_version, source_manifest, ledger_hash, manifest_hash, record_count) '
      'values (1, $1, $2, $3, $4)',
    p_target_schema
  ) using canonical_manifest, computed_ledger_hash,
    package ->> 'manifest_hash', package_record_count;

  execute format(
    'create trigger canonical_records_reject_mutation before insert or update or delete on %I.canonical_records '
      'for each row execute function scaler.reject_mutation()',
    p_target_schema
  );
  execute format(
    'create trigger relation_counts_reject_mutation before insert or update or delete on %I.relation_counts '
      'for each row execute function scaler.reject_mutation()',
    p_target_schema
  );
  execute format(
    'create trigger restore_manifest_reject_mutation before insert or update or delete on %I.restore_manifest '
      'for each row execute function scaler.reject_mutation()',
    p_target_schema
  );
end;
$$;

create function scaler.restored_canonical_ledger_records(p_target_schema text)
returns table (
  relation_name text,
  stable_id text,
  canonical_record text,
  record_hash text
)
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_target_schema !~ '^[a-z][a-z0-9_]*$' then
    raise exception 'restore target schema name is invalid' using errcode = '22023';
  end if;
  return query execute format(
    'select relation_name, stable_id, canonical_record, record_hash '
      'from %I.canonical_records order by relation_name, stable_id',
    p_target_schema
  );
end;
$$;

create function scaler.restored_canonical_ledger_hash(p_target_schema text) returns text
language sql
stable
set search_path = ''
return (
  select scaler.canonical_export_sha256(scaler.rfc8785_canonical_json(jsonb_build_object(
    'export_schema_version', 1,
    'records', coalesce(jsonb_agg(jsonb_build_object(
      'record_hash', record.record_hash,
      'stable_id', record.stable_id,
      'type', record.relation_name
    ) order by scaler.rfc8785_utf16_sort_key(record.relation_name),
      scaler.rfc8785_utf16_sort_key(record.stable_id)), '[]'::jsonb)
  )))
  from scaler.restored_canonical_ledger_records(p_target_schema) record
);

create function scaler.restored_canonical_ledger_manifest(p_target_schema text) returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  result text;
begin
  if p_target_schema !~ '^[a-z][a-z0-9_]*$' then
    raise exception 'restore target schema name is invalid' using errcode = '22023';
  end if;
  execute format($query$
    with records as materialized (
      select * from scaler.restored_canonical_ledger_records(%1$L)
    ), relation_counts as (
      select relation_name, record_count from %2$I.relation_counts
    )
    select scaler.rfc8785_canonical_json(jsonb_build_object(
      'export_schema_version', 1,
      'ledger_hash', scaler.restored_canonical_ledger_hash(%1$L),
      'record_count', (select count(*) from records),
      'relations', (select coalesce(jsonb_agg(jsonb_build_object(
        'record_count', relation_counts.record_count,
        'type', relation_counts.relation_name
      ) order by scaler.rfc8785_utf16_sort_key(relation_counts.relation_name)), '[]'::jsonb)
        from relation_counts),
      'records', (select coalesce(jsonb_agg(jsonb_build_object(
        'record_hash', records.record_hash,
        'stable_id', records.stable_id,
        'type', records.relation_name
      ) order by scaler.rfc8785_utf16_sort_key(records.relation_name),
        scaler.rfc8785_utf16_sort_key(records.stable_id)), '[]'::jsonb) from records)
    ))
  $query$, p_target_schema, p_target_schema) into result;
  return result;
end;
$$;

create function scaler.restored_canonical_manifest_hash(p_target_schema text) returns text
language sql
stable
set search_path = ''
return scaler.canonical_export_sha256(
  scaler.restored_canonical_ledger_manifest(p_target_schema)
);

create trigger ac07_restore_fixture_cases_reject_mutation
before update or delete on scaler.ac07_restore_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.ac07_restore_fixture_cases enable row level security;
revoke all on scaler.ac07_restore_fixture_cases from public;
revoke all on function scaler.canonical_export_package() from public;
revoke all on function scaler.restore_canonical_export(text, text, boolean) from public;
revoke all on function scaler.restored_canonical_ledger_records(text) from public;
revoke all on function scaler.restored_canonical_ledger_hash(text) from public;
revoke all on function scaler.restored_canonical_ledger_manifest(text) from public;
revoke all on function scaler.restored_canonical_manifest_hash(text) from public;

comment on table scaler.ac07_restore_fixture_cases is
  'One immutable Sub-AC 3 clean-schema restore, re-export, rollback, and production-block boundary.';
comment on function scaler.restore_canonical_export(text, text, boolean) is
  'Restores a verified canonical package only into a new isolated schema; production use is fail-closed while U02/U03 remain open.';
