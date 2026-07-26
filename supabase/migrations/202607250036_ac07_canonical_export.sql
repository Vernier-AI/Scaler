set search_path = scaler, public, extensions;

create table scaler.export_schema_versions (
  export_schema_version_id uuid primary key,
  version integer not null unique check (version = 1),
  canonicalization_spec text not null check (canonicalization_spec = 'RFC 8785'),
  text_encoding text not null check (text_encoding = 'UTF-8 NFC'),
  timestamp_format text not null check (timestamp_format = 'UTC RFC 3339 microseconds'),
  uuid_format text not null check (uuid_format = 'lowercase'),
  hash_algorithm text not null check (hash_algorithm = 'SHA-256'),
  ledger_hash_scope jsonb not null,
  package_manifest_scope jsonb not null,
  schema_artifact_id uuid not null references scaler.artifact_objects (artifact_object_id),
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id),
  effective_from timestamptz not null,
  check (ledger_hash_scope = '{"exclude":["projections","storage_locators","export_runtime_metadata","ledger_state_hash","package_manifest_hash"],"include":"all_authoritative_logical_records_and_relationships"}'::jsonb),
  check (package_manifest_scope = '{"exclude":["package_manifest_hash"],"include":"sorted_file_manifest"}'::jsonb)
);

create table scaler.ac07_canonical_export_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique,
  case_key text not null unique,
  input_value jsonb not null,
  input_kind text not null check (input_kind in ('value', 'set')),
  expected_canonical_json text not null,
  expected_sha256 text not null unique check (expected_sha256 ~ '^[0-9a-f]{64}$')
);

create function scaler.rfc8785_utf16_sort_key(p_value text) returns text
language plpgsql
immutable
strict
set search_path = ''
as $$
declare
  normalized text := normalize(p_value, NFC);
  codepoint integer;
  position integer;
  result text := '';
begin
  for position in 1..char_length(normalized) loop
    codepoint := ascii(substr(normalized, position, 1));
    if codepoint <= 65535 then
      result := result || lpad(to_hex(codepoint), 4, '0');
    else
      codepoint := codepoint - 65536;
      result := result
        || lpad(to_hex(55296 + (codepoint / 1024)), 4, '0')
        || lpad(to_hex(56320 + (codepoint % 1024)), 4, '0');
    end if;
  end loop;
  return result;
end;
$$;

create function scaler.rfc8785_number(p_value jsonb) returns text
language plpgsql
immutable
strict
set search_path = ''
as $$
declare
  raw text;
  mantissa text;
  digits text;
  sign text := '';
  exponent integer := 0;
  decimal_places integer := 0;
  scientific_exponent integer;
  decimal_position integer;
begin
  if jsonb_typeof(p_value) <> 'number' then
    raise exception 'RFC 8785 number serializer requires a JSON number';
  end if;

  raw := ((p_value #>> '{}')::double precision)::text;
  if raw in ('Infinity', '-Infinity', 'NaN') then
    raise exception 'RFC 8785 forbids non-finite numbers';
  end if;
  if raw::double precision = 0 then
    return '0';
  end if;
  if left(raw, 1) = '-' then
    sign := '-';
    raw := substr(raw, 2);
  end if;
  if position('e' in lower(raw)) > 0 then
    mantissa := split_part(lower(raw), 'e', 1);
    exponent := split_part(lower(raw), 'e', 2)::integer;
  else
    mantissa := raw;
  end if;
  if position('.' in mantissa) > 0 then
    decimal_places := length(split_part(mantissa, '.', 2));
    digits := replace(mantissa, '.', '');
  else
    digits := mantissa;
  end if;

  digits := regexp_replace(digits, '^0+', '');
  exponent := exponent - decimal_places;
  while right(digits, 1) = '0' loop
    digits := left(digits, -1);
    exponent := exponent + 1;
  end loop;
  scientific_exponent := length(digits) + exponent - 1;

  if scientific_exponent between -6 and 20 then
    decimal_position := length(digits) + exponent;
    if decimal_position <= 0 then
      return sign || '0.' || repeat('0', -decimal_position) || digits;
    elsif decimal_position < length(digits) then
      return sign || left(digits, decimal_position) || '.' || substr(digits, decimal_position + 1);
    end if;
    return sign || digits || repeat('0', decimal_position - length(digits));
  end if;

  return sign || left(digits, 1)
    || case when length(digits) > 1 then '.' || substr(digits, 2) else '' end
    || 'e' || case when scientific_exponent >= 0 then '+' else '' end
    || scientific_exponent::text;
end;
$$;

create function scaler.rfc8785_canonical_json(p_value jsonb) returns text
language plpgsql
immutable
strict
set search_path = ''
as $$
declare
  value_type text := jsonb_typeof(p_value);
  string_value text;
  result text;
begin
  case value_type
    when 'null' then return 'null';
    when 'boolean' then return p_value::text;
    when 'number' then return scaler.rfc8785_number(p_value);
    when 'string' then
      string_value := p_value #>> '{}';
      if string_value ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
        string_value := lower(string_value);
      elsif string_value ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$' then
        string_value := to_char(string_value::timestamptz at time zone 'UTC',
          'YYYY-MM-DD"T"HH24:MI:SS.US"Z"');
      else
        string_value := normalize(string_value, NFC);
      end if;
      return to_jsonb(string_value)::text;
    when 'array' then
      select '[' || coalesce(string_agg(scaler.rfc8785_canonical_json(item.value), ',' order by item.ordinal), '') || ']'
      into result
      from jsonb_array_elements(p_value) with ordinality as item(value, ordinal);
      return result;
    when 'object' then
      if (select count(*) from jsonb_each(p_value))
          <> (select count(distinct normalize(entry.key, NFC)) from jsonb_each(p_value) entry) then
        raise exception 'NFC normalization creates duplicate JSON object keys';
      end if;
      select '{' || coalesce(string_agg(
        to_jsonb(normalize(entry.key, NFC))::text || ':'
          || scaler.rfc8785_canonical_json(entry.value),
        ',' order by scaler.rfc8785_utf16_sort_key(entry.key)
      ), '') || '}'
      into result
      from jsonb_each(p_value) entry;
      return result;
    else
      raise exception 'unsupported JSON type %', value_type;
  end case;
end;
$$;

create function scaler.rfc8785_canonical_set(p_value jsonb) returns text
language plpgsql
immutable
strict
set search_path = ''
as $$
declare
  result text;
begin
  if jsonb_typeof(p_value) <> 'array'
     or exists (
       select 1 from jsonb_array_elements(p_value) item
       where jsonb_typeof(item) <> 'object'
          or nullif(item ->> 'type', '') is null
          or nullif(item ->> 'stable_id', '') is null
     ) then
    raise exception 'canonical sets require objects with type and stable_id';
  end if;

  select '[' || coalesce(string_agg(
    scaler.rfc8785_canonical_json(item.value), ','
    order by scaler.rfc8785_utf16_sort_key(item.value ->> 'type'),
      scaler.rfc8785_utf16_sort_key(lower(item.value ->> 'stable_id'))
  ), '') || ']'
  into result
  from jsonb_array_elements(p_value) item(value);
  return result;
end;
$$;

create function scaler.canonical_export_sha256(p_canonical_json text) returns text
language sql
immutable
strict
set search_path = ''
return encode(extensions.digest(convert_to(p_canonical_json, 'UTF8'), 'sha256'), 'hex');

create trigger export_schema_versions_reject_mutation
before update or delete on scaler.export_schema_versions
for each row execute function scaler.reject_mutation();

create trigger ac07_canonical_export_fixture_cases_reject_mutation
before update or delete on scaler.ac07_canonical_export_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.export_schema_versions enable row level security;
alter table scaler.ac07_canonical_export_fixture_cases enable row level security;
revoke all on scaler.export_schema_versions from public;
revoke all on scaler.ac07_canonical_export_fixture_cases from public;
revoke all on function scaler.rfc8785_utf16_sort_key(text) from public;
revoke all on function scaler.rfc8785_number(jsonb) from public;
revoke all on function scaler.rfc8785_canonical_json(jsonb) from public;
revoke all on function scaler.rfc8785_canonical_set(jsonb) from public;
revoke all on function scaler.canonical_export_sha256(text) from public;

comment on table scaler.export_schema_versions is
  'Governed immutable export contract. Version 1 is the canonical serializer boundary consumed by portable restore.';
comment on table scaler.ac07_canonical_export_fixture_cases is
  'Isolated deterministic acceptance vectors only; excluded from authoritative ledger export scope.';
