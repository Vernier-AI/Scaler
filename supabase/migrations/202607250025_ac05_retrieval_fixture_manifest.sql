set search_path = scaler, public, extensions;

create type scaler.ac05_fixture_category as enum ('query', 'summary_boundary');

create function scaler.ac05_uuid_array_has_unique_members(items uuid[]) returns boolean
language sql
immutable
strict
set search_path = ''
as $$
  select cardinality(items) = (select count(distinct item) from unnest(items) item);
$$;

create table scaler.ac05_retrieval_fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null check (acceptance_criterion_id = 'AC05'),
  version text not null,
  case_refs uuid[] not null check (cardinality(case_refs) = 14),
  category_count_map jsonb not null check (
    category_count_map = '{"query":10,"summary_boundary":4,"total":14}'::jsonb
  ),
  expected_outcome_schema_version text not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id),
  status scaler.fixture_status not null check (status = 'registered'),
  unique (acceptance_criterion_id, version),
  check (scaler.ac05_uuid_array_has_unique_members(case_refs))
);

create table scaler.ac05_retrieval_fixture_cases (
  fixture_case_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.ac05_retrieval_fixture_manifests (fixture_manifest_id),
  ordinal integer not null check (ordinal between 1 and 14),
  case_key text not null check (case_key ~ '^AC05-[QP][0-9]{2}$'),
  stable_key text not null,
  category scaler.ac05_fixture_category not null,
  expected_access_decision scaler.access_decision_outcome,
  input_count integer,
  utf8_bytes integer,
  expected_projection_count integer,
  expected_case_hash text not null unique check (expected_case_hash ~ '^[0-9a-f]{64}$'),
  unique (fixture_manifest_id, ordinal),
  unique (fixture_manifest_id, case_key),
  unique (fixture_manifest_id, stable_key),
  check (
    (category = 'query'
      and expected_access_decision = 'ALLOW'
      and input_count is null
      and utf8_bytes is null
      and expected_projection_count is null)
    or
    (category = 'summary_boundary'
      and expected_access_decision is null
      and input_count in (8, 9)
      and utf8_bytes in (4096, 4097)
      and expected_projection_count in (0, 1))
  )
);

create function scaler.ac05_summary_projection_count(
  input_count integer,
  utf8_bytes integer
) returns integer
language plpgsql
immutable
strict
set search_path = ''
as $$
begin
  if input_count < 0 or utf8_bytes < 0 then
    raise exception 'summary inputs must be non-negative';
  end if;

  return case when input_count >= 9 or utf8_bytes >= 4097 then 1 else 0 end;
end;
$$;

create function scaler.execute_ac05_summary_fixture_case(target_fixture_case_id uuid)
returns integer
language sql
stable
strict
set search_path = ''
as $$
  select scaler.ac05_summary_projection_count(fixture.input_count, fixture.utf8_bytes)
  from scaler.ac05_retrieval_fixture_cases fixture
  where fixture.fixture_case_id = target_fixture_case_id
    and fixture.category = 'summary_boundary';
$$;

create trigger ac05_retrieval_fixture_manifests_reject_mutation
before update or delete on scaler.ac05_retrieval_fixture_manifests
for each row execute function scaler.reject_mutation();

create trigger ac05_retrieval_fixture_cases_reject_mutation
before update or delete on scaler.ac05_retrieval_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.ac05_retrieval_fixture_manifests enable row level security;
alter table scaler.ac05_retrieval_fixture_cases enable row level security;
revoke all on scaler.ac05_retrieval_fixture_manifests from public;
revoke all on scaler.ac05_retrieval_fixture_cases from public;

comment on table scaler.ac05_retrieval_fixture_manifests is
  'Immutable AC05 grounded-retrieval manifest with an exact ordered fourteen-case declaration.';
comment on table scaler.ac05_retrieval_fixture_cases is
  'Immutable AC05 query and summary-boundary inputs; query fixtures are pre-authorized ALLOW expectations only.';
comment on function scaler.ac05_summary_projection_count(integer, integer) is
  'Runtime summary projection policy: create a projection at nine inputs or 4097 UTF-8 bytes.';
comment on function scaler.execute_ac05_summary_fixture_case(uuid) is
  'Executes the runtime summary projection policy against one persisted AC05 summary fixture.';
