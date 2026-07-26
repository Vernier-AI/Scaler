set search_path = scaler, public, extensions;

create type scaler.export_relation_scope as enum (
  'authoritative',
  'projection',
  'runtime_metadata',
  'acceptance_fixture'
);

create table scaler.export_relation_registry (
  relation_name text primary key check (relation_name ~ '^[a-z][a-z0-9_]*$'),
  relation_scope scaler.export_relation_scope not null,
  primary_key_columns text[] not null,
  rationale text not null check (btrim(rationale) <> ''),
  check (
    relation_scope <> 'authoritative'
    or cardinality(primary_key_columns) > 0
  )
);

create table scaler.export_column_exclusions (
  relation_name text not null references scaler.export_relation_registry (relation_name),
  column_name text not null,
  exclusion_kind text not null check (
    exclusion_kind in ('storage_locator', 'ledger_hash', 'manifest_hash', 'runtime_metadata')
  ),
  rationale text not null check (btrim(rationale) <> ''),
  primary key (relation_name, column_name)
);

create table scaler.ledger_hash_projection_cache (
  projection_key text primary key,
  payload jsonb not null,
  rebuilt_at timestamptz not null
);

create table scaler.export_run_metadata (
  export_run_id uuid primary key,
  started_at timestamptz not null,
  completed_at timestamptz,
  worker_ref text not null,
  ledger_hash text check (ledger_hash is null or ledger_hash ~ '^[0-9a-f]{64}$'),
  manifest_hash text check (manifest_hash is null or manifest_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.ac07_ledger_hash_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal > 0),
  case_key text not null unique,
  boundary_kind text not null check (
    boundary_kind in ('coverage', 'exclusion', 'reproducibility')
  ),
  target_ref text not null,
  expected_effect text not null check (expected_effect in ('changes_hash', 'same_hash'))
);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
)
select
  relation.relname,
  case
    when relation.relkind in ('v', 'm')
      or relation.relname in (
        'ac05_grounded_projection_atoms',
        'ac05_grounded_projection_results',
        'ledger_hash_projection_cache'
      ) then 'projection'::scaler.export_relation_scope
    when relation.relname = 'export_run_metadata'
      then 'runtime_metadata'::scaler.export_relation_scope
    when relation.relname ~ 'fixture'
      or relation.relname in (
        'ac05_query_specifications',
        'ac05_query_terms',
        'approval_matrix_decisions',
        'ac06_isolated_repair_actions',
        'ac06_isolated_repair_runs',
        'ac06_notification_attempts',
        'ac06_notification_deliveries',
        'ac06_notification_evaluations',
        'ac06_production_shadow_notification_deliveries',
        'ac06_production_shadow_repair_actions',
        'ac06_production_shadow_runs',
        'ac06_rollback_case_1_runs',
        'ac06_rollback_case_2_runs',
        'ac06_rollback_case_3_runs',
        'ac06_rollback_case_4_runs'
      ) then 'acceptance_fixture'::scaler.export_relation_scope
    else 'authoritative'::scaler.export_relation_scope
  end,
  coalesce(primary_key.columns, '{}'::text[]),
  case
    when relation.relkind in ('v', 'm') then 'Rebuildable database projection.'
    when relation.relname in (
      'ac05_grounded_projection_atoms',
      'ac05_grounded_projection_results',
      'ledger_hash_projection_cache'
    ) then 'Rebuildable persisted projection.'
    when relation.relname = 'export_run_metadata' then 'Export execution runtime metadata.'
    when relation.relname ~ 'fixture'
      or relation.relname in (
        'ac05_query_specifications',
        'ac05_query_terms',
        'approval_matrix_decisions',
        'ac06_isolated_repair_actions',
        'ac06_isolated_repair_runs',
        'ac06_notification_attempts',
        'ac06_notification_deliveries',
        'ac06_notification_evaluations',
        'ac06_production_shadow_notification_deliveries',
        'ac06_production_shadow_repair_actions',
        'ac06_production_shadow_runs',
        'ac06_rollback_case_1_runs',
        'ac06_rollback_case_2_runs',
        'ac06_rollback_case_3_runs',
        'ac06_rollback_case_4_runs'
      ) then 'Acceptance-only declaration or execution evidence.'
    else 'Authoritative logical ledger relation.'
  end
from pg_class relation
join pg_namespace namespace on namespace.oid = relation.relnamespace
left join lateral (
  select array_agg(attribute.attname order by key_column.ordinality) as columns
  from pg_index index_definition
  cross join unnest(index_definition.indkey) with ordinality as key_column(attnum, ordinality)
  join pg_attribute attribute
    on attribute.attrelid = relation.oid
   and attribute.attnum = key_column.attnum
  where index_definition.indrelid = relation.oid
    and index_definition.indisprimary
) primary_key on true
where namespace.nspname = 'scaler'
  and relation.relkind in ('r', 'p', 'v', 'm')
order by relation.relname;

insert into scaler.export_column_exclusions values
  ('artifact_objects', 'content_address', 'storage_locator',
   'Content addresses are portable artifact locators; sha256 and byte_length remain authoritative.'),
  ('artifact_objects', 'storage_bucket_ref', 'storage_locator',
   'Storage placement is deployment-specific and non-authoritative.'),
  ('graph_versions', 'ledger_state_hash', 'ledger_hash',
   'A ledger hash cannot recursively contribute to itself.');

create function scaler.validate_export_relation_registry() returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  missing_relations text[];
  stale_relations text[];
  invalid_authoritative text[];
begin
  select array_agg(relation.relname order by relation.relname)
  into missing_relations
  from pg_class relation
  join pg_namespace namespace on namespace.oid = relation.relnamespace
  left join scaler.export_relation_registry registry
    on registry.relation_name = relation.relname
  where namespace.nspname = 'scaler'
    and relation.relkind in ('r', 'p', 'v', 'm')
    and registry.relation_name is null;

  select array_agg(registry.relation_name order by registry.relation_name)
  into stale_relations
  from scaler.export_relation_registry registry
  left join pg_class relation
    on relation.relname = registry.relation_name
   and relation.relnamespace = 'scaler'::regnamespace
   and relation.relkind in ('r', 'p', 'v', 'm')
  where relation.oid is null;

  select array_agg(registry.relation_name order by registry.relation_name)
  into invalid_authoritative
  from scaler.export_relation_registry registry
  join pg_class relation
    on relation.relname = registry.relation_name
   and relation.relnamespace = 'scaler'::regnamespace
  where registry.relation_scope = 'authoritative'
    and (relation.relkind not in ('r', 'p') or cardinality(registry.primary_key_columns) = 0);

  if missing_relations is not null
     or stale_relations is not null
     or invalid_authoritative is not null then
    raise exception 'export relation registry invalid: missing=%, stale=%, invalid_authoritative=%',
      missing_relations, stale_relations, invalid_authoritative;
  end if;
end;
$$;

create function scaler.authoritative_export_payload(
  p_relation_name text,
  p_record jsonb
) returns jsonb
language plpgsql
stable
strict
set search_path = ''
as $$
declare
  result jsonb := p_record;
  excluded_column record;
begin
  if not exists (
    select 1 from scaler.export_relation_registry
    where relation_name = p_relation_name
      and relation_scope = 'authoritative'
  ) then
    raise exception '% is not an authoritative export relation', p_relation_name;
  end if;

  for excluded_column in
    select column_name
    from scaler.export_column_exclusions
    where relation_name = p_relation_name
    order by column_name
  loop
    result := result - excluded_column.column_name;
  end loop;
  return result;
end;
$$;

create function scaler.canonical_ledger_records() returns table (
  relation_name text,
  stable_id text,
  canonical_record text,
  record_hash text
)
language plpgsql
stable
set search_path = ''
as $$
declare
  registered_relation record;
begin
  perform scaler.validate_export_relation_registry();

  for registered_relation in
    select registry.relation_name, registry.primary_key_columns
    from scaler.export_relation_registry registry
    where registry.relation_scope = 'authoritative'
    order by scaler.rfc8785_utf16_sort_key(registry.relation_name)
  loop
    return query execute format(
      $query$
        select %1$L::text,
          scaler.rfc8785_canonical_json(
            (select jsonb_object_agg(key, value)
             from jsonb_each(to_jsonb(row_value))
             where key = any (%2$L::text[]))
          ),
          scaler.rfc8785_canonical_json(jsonb_build_object(
            'record', scaler.authoritative_export_payload(%1$L, to_jsonb(row_value)),
            'stable_id',
              (select jsonb_object_agg(key, value)
               from jsonb_each(to_jsonb(row_value))
               where key = any (%2$L::text[])),
            'type', %1$L
          )),
          scaler.canonical_export_sha256(
            scaler.rfc8785_canonical_json(jsonb_build_object(
              'record', scaler.authoritative_export_payload(%1$L, to_jsonb(row_value)),
              'stable_id',
                (select jsonb_object_agg(key, value)
                 from jsonb_each(to_jsonb(row_value))
                 where key = any (%2$L::text[])),
              'type', %1$L
            ))
          )
        from scaler.%3$I row_value
      $query$,
      registered_relation.relation_name,
      registered_relation.primary_key_columns,
      registered_relation.relation_name
    );
  end loop;
end;
$$;

create function scaler.canonical_ledger_hash() returns text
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
  from scaler.canonical_ledger_records() record
);

create function scaler.canonical_ledger_manifest() returns text
language sql
stable
set search_path = ''
return (
  with records as materialized (
    select * from scaler.canonical_ledger_records()
  ), relation_counts as (
    select registry.relation_name,
      count(records.stable_id)::integer as record_count
    from scaler.export_relation_registry registry
    left join records on records.relation_name = registry.relation_name
    where registry.relation_scope = 'authoritative'
    group by registry.relation_name
  ), ledger as (
    select scaler.canonical_export_sha256(scaler.rfc8785_canonical_json(jsonb_build_object(
      'export_schema_version', 1,
      'records', coalesce(jsonb_agg(jsonb_build_object(
        'record_hash', records.record_hash,
        'stable_id', records.stable_id,
        'type', records.relation_name
      ) order by scaler.rfc8785_utf16_sort_key(records.relation_name),
        scaler.rfc8785_utf16_sort_key(records.stable_id)), '[]'::jsonb)
    ))) as ledger_hash
    from records
  )
  select scaler.rfc8785_canonical_json(jsonb_build_object(
    'export_schema_version', 1,
    'ledger_hash', ledger.ledger_hash,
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
  from ledger
);

create function scaler.canonical_manifest_hash() returns text
language sql
stable
set search_path = ''
return scaler.canonical_export_sha256(scaler.canonical_ledger_manifest());

create trigger export_relation_registry_reject_mutation
before update or delete on scaler.export_relation_registry
for each row execute function scaler.reject_mutation();

create trigger export_column_exclusions_reject_mutation
before update or delete on scaler.export_column_exclusions
for each row execute function scaler.reject_mutation();

create trigger ac07_ledger_hash_fixture_cases_reject_mutation
before update or delete on scaler.ac07_ledger_hash_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.export_relation_registry enable row level security;
alter table scaler.export_column_exclusions enable row level security;
alter table scaler.ledger_hash_projection_cache enable row level security;
alter table scaler.export_run_metadata enable row level security;
alter table scaler.ac07_ledger_hash_fixture_cases enable row level security;

revoke all on scaler.export_relation_registry from public;
revoke all on scaler.export_column_exclusions from public;
revoke all on scaler.ledger_hash_projection_cache from public;
revoke all on scaler.export_run_metadata from public;
revoke all on scaler.ac07_ledger_hash_fixture_cases from public;
revoke all on function scaler.validate_export_relation_registry() from public;
revoke all on function scaler.authoritative_export_payload(text, jsonb) from public;
revoke all on function scaler.canonical_ledger_records() from public;
revoke all on function scaler.canonical_ledger_hash() from public;
revoke all on function scaler.canonical_ledger_manifest() from public;
revoke all on function scaler.canonical_manifest_hash() from public;

comment on table scaler.export_relation_registry is
  'Complete deterministic scope registry for every Scaler base relation and rebuildable view.';
comment on table scaler.export_column_exclusions is
  'Exact non-authoritative column exclusions; authoritative records remain otherwise lossless.';
comment on table scaler.ledger_hash_projection_cache is
  'Rebuildable ledger summary projection excluded from canonical ledger and manifest hashes.';
comment on table scaler.export_run_metadata is
  'Portable-export execution metadata excluded from canonical ledger and manifest hashes.';
comment on table scaler.ac07_ledger_hash_fixture_cases is
  'Six immutable Sub-AC 2 coverage, exclusion, and reproducibility boundaries; acceptance-only.';
