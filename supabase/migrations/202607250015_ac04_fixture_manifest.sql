set search_path = scaler, public, extensions;

create function scaler.uuid_array_has_unique_members(items uuid[]) returns boolean
language sql
immutable
strict
set search_path = ''
as $$
  select cardinality(items) = (select count(distinct item) from unnest(items) item);
$$;

create table scaler.ac04_fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null check (acceptance_criterion_id = 'AC04'),
  version text not null,
  case_refs uuid[] not null check (
    cardinality(case_refs) > 0
    and scaler.uuid_array_has_unique_members(case_refs)
  ),
  expected_outcome_schema_version text not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id),
  status scaler.fixture_status not null check (status = 'registered'),
  unique (acceptance_criterion_id, version)
);

create trigger ac04_fixture_manifests_reject_mutation
before update or delete on scaler.ac04_fixture_manifests
for each row execute function scaler.reject_mutation();

alter table scaler.ac04_fixture_manifests enable row level security;
revoke all on scaler.ac04_fixture_manifests from public;

comment on table scaler.ac04_fixture_manifests is
  'Immutable AC04 FixtureManifest. case_refs is the exact ordered declaration of registered AC04 acceptance cases.';
