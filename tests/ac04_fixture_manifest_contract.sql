set search_path = scaler, public, extensions;

create temporary table ac04_fixture_manifest (
  ordinal integer primary key,
  fixture_case_id uuid not null unique
) on commit preserve rows;

insert into ac04_fixture_manifest values
  (1, 'a4000000-0000-0000-0000-000000000101'),
  (2, 'a4000000-0000-0000-0000-000000000102'),
  (3, 'a4000000-0000-0000-0000-000000000103'),
  (4, 'a4000000-0000-0000-0000-000000000104'),
  (5, 'a4000000-0000-0000-0000-000000000105'),
  (6, 'a4000000-0000-0000-0000-000000000106');

do $$
declare
  actual_case_refs uuid[];
  expected_case_refs uuid[];
  expected_hash text;
  mutation_rejections integer := 0;
begin
  select case_refs into strict actual_case_refs
  from scaler.ac04_fixture_manifests
  where fixture_manifest_id = 'a4000000-0000-0000-0000-000000000010'
    and acceptance_criterion_id = 'AC04'
    and version = 'ac04-fixture-manifest-v1'
    and status = 'registered';

  select array_agg(fixture_case_id order by ordinal)
  into expected_case_refs
  from ac04_fixture_manifest;

  if exists (
    select fixture_case_id from ac04_fixture_manifest
    except
    select unnest(actual_case_refs)
  ) then
    raise exception 'AC04 FixtureManifest is missing one or more IDs declared in ac04_fixture_manifest';
  end if;

  if exists (
    select unnest(actual_case_refs)
    except
    select fixture_case_id from ac04_fixture_manifest
  ) then
    raise exception 'AC04 FixtureManifest contains an ID not declared in ac04_fixture_manifest';
  end if;

  if actual_case_refs <> expected_case_refs then
    raise exception 'AC04 FixtureManifest case IDs do not preserve declared order';
  end if;

  select encode(extensions.digest(convert_to(jsonb_build_object(
    'acceptance_criterion_id', 'AC04',
    'version', 'ac04-fixture-manifest-v1',
    'case_refs', expected_case_refs,
    'expected_outcome_schema_version', 'ac04-outcome-v1'
  )::text, 'UTF8'), 'sha256'), 'hex')
  into expected_hash;

  if expected_hash is distinct from (
    select content_hash from scaler.ac04_fixture_manifests
    where fixture_manifest_id = 'a4000000-0000-0000-0000-000000000010'
  ) then
    raise exception 'AC04 FixtureManifest content hash is not reproducible from the declared case IDs';
  end if;

  begin
    update scaler.ac04_fixture_manifests
    set case_refs = case_refs[1:5]
    where fixture_manifest_id = 'a4000000-0000-0000-0000-000000000010';
  exception when sqlstate '55000' then
    mutation_rejections := mutation_rejections + 1;
  end;

  begin
    delete from scaler.ac04_fixture_manifests
    where fixture_manifest_id = 'a4000000-0000-0000-0000-000000000010';
  exception when sqlstate '55000' then
    mutation_rejections := mutation_rejections + 1;
  end;

  if mutation_rejections <> 2 then
    raise exception 'expected update and delete of the AC04 FixtureManifest to be rejected';
  end if;
end;
$$;

select
  'PASS' as ac04_sub_ac_4_1,
  cardinality(manifest.case_refs) as declared_case_ids,
  manifest.content_hash,
  manifest.status
from scaler.ac04_fixture_manifests manifest
where fixture_manifest_id = 'a4000000-0000-0000-0000-000000000010';
