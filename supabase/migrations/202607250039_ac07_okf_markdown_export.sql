set search_path = scaler, public, extensions;

create table scaler.okf_markdown_exports (
  projection_key text primary key check (projection_key ~ '^[a-z][a-z0-9_-]*$'),
  markdown text not null,
  okf_sha256 text not null check (okf_sha256 ~ '^[0-9a-f]{64}$'),
  source_ledger_hash text not null check (source_ledger_hash ~ '^[0-9a-f]{64}$'),
  source_manifest_hash text not null check (source_manifest_hash ~ '^[0-9a-f]{64}$'),
  exported_at timestamptz not null,
  authoritative boolean not null default false check (not authoritative),
  check (okf_sha256 = encode(extensions.digest(convert_to(markdown, 'UTF8'), 'sha256'), 'hex'))
);

create table scaler.ac07_okf_export_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal = 1),
  case_key text not null unique check (case_key = 'non_authoritative_okf_markdown'),
  canonical_manifest text not null,
  expected_markdown text not null,
  expected_sha256 text not null unique check (expected_sha256 ~ '^[0-9a-f]{64}$'),
  expected_authoritative boolean not null check (not expected_authoritative)
);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('okf_markdown_exports', 'projection', array['projection_key'],
   'Rebuildable non-authoritative OKF Markdown with an independent content hash.'),
  ('ac07_okf_export_fixture_cases', 'acceptance_fixture', array['fixture_case_id'],
   'Acceptance-only deterministic OKF Markdown export vector.');

create function scaler.okf_markdown_from_manifest(p_canonical_manifest text) returns text
language plpgsql
stable
strict
set search_path = ''
as $$
declare
  manifest jsonb;
begin
  begin
    manifest := p_canonical_manifest::jsonb;
  exception when others then
    raise exception 'OKF source manifest is not valid JSON' using errcode = '22023';
  end;

  if scaler.rfc8785_canonical_json(manifest) <> p_canonical_manifest
     or manifest ->> 'export_schema_version' <> '1'
     or coalesce(manifest ->> 'ledger_hash', '') !~ '^[0-9a-f]{64}$'
     or coalesce(manifest ->> 'record_count', '') !~ '^(0|[1-9][0-9]*)$'
     or coalesce(jsonb_typeof(manifest -> 'records'), '') <> 'array'
     or coalesce(jsonb_typeof(manifest -> 'relations'), '') <> 'array'
     or jsonb_array_length(manifest -> 'records') <> (manifest ->> 'record_count')::integer then
    raise exception 'OKF source manifest is not a canonical ExportSchemaVersion 1 manifest'
      using errcode = '22023';
  end if;

  return '# Scaler OKF Projection' || E'\n\n'
    || '> NON-AUTHORITATIVE: rebuildable projection; PostgreSQL remains the sole authority.'
    || E'\n\n'
    || '- Export schema version: 1' || E'\n'
    || '- Ledger hash: `' || (manifest ->> 'ledger_hash') || '`' || E'\n'
    || '- Record count: ' || (manifest ->> 'record_count') || E'\n\n'
    || '```json' || E'\n' || p_canonical_manifest || E'\n```\n';
end;
$$;

create trigger ac07_okf_export_fixture_cases_reject_mutation
before update or delete on scaler.ac07_okf_export_fixture_cases
for each row execute function scaler.reject_mutation();

create function scaler.okf_markdown_document() returns text
language sql
stable
set search_path = ''
return scaler.okf_markdown_from_manifest(scaler.canonical_ledger_manifest());

create function scaler.okf_markdown_hash() returns text
language sql
stable
set search_path = ''
return scaler.canonical_export_sha256(scaler.okf_markdown_document());

create function scaler.export_okf_markdown(
  p_projection_key text,
  p_exported_at timestamptz
) returns text
language plpgsql
set search_path = ''
as $$
declare
  canonical_manifest text := scaler.canonical_ledger_manifest();
  document text;
  document_hash text;
begin
  if p_projection_key !~ '^[a-z][a-z0-9_-]*$' then
    raise exception 'OKF projection key is invalid' using errcode = '22023';
  end if;

  document := scaler.okf_markdown_from_manifest(canonical_manifest);
  document_hash := scaler.canonical_export_sha256(document);

  insert into scaler.okf_markdown_exports (
    projection_key, markdown, okf_sha256, source_ledger_hash,
    source_manifest_hash, exported_at, authoritative
  ) values (
    p_projection_key, document, document_hash,
    canonical_manifest::jsonb ->> 'ledger_hash',
    scaler.canonical_export_sha256(canonical_manifest), p_exported_at, false
  )
  on conflict (projection_key) do update set
    markdown = excluded.markdown,
    okf_sha256 = excluded.okf_sha256,
    source_ledger_hash = excluded.source_ledger_hash,
    source_manifest_hash = excluded.source_manifest_hash,
    exported_at = excluded.exported_at,
    authoritative = false;

  return document_hash;
end;
$$;

alter table scaler.okf_markdown_exports enable row level security;
alter table scaler.ac07_okf_export_fixture_cases enable row level security;
revoke all on scaler.okf_markdown_exports from public;
revoke all on scaler.ac07_okf_export_fixture_cases from public;
revoke all on function scaler.okf_markdown_from_manifest(text) from public;
revoke all on function scaler.okf_markdown_document() from public;
revoke all on function scaler.okf_markdown_hash() from public;
revoke all on function scaler.export_okf_markdown(text, timestamptz) from public;

comment on table scaler.okf_markdown_exports is
  'Rebuildable non-authoritative OKF Markdown projection; excluded from record, ledger, and manifest hashes.';
comment on table scaler.ac07_okf_export_fixture_cases is
  'One immutable acceptance vector for deterministic non-authoritative OKF Markdown export.';
comment on function scaler.export_okf_markdown(text, timestamptz) is
  'Exports an independently hashed OKF Markdown projection without writing authoritative ledger records.';
