set search_path = scaler, public, extensions;

begin;

create temporary table ac02_approval_mcp_registry_oracle (
  fixture_family text not null,
  acceptance_criterion_id text not null,
  fixture_manifest_id uuid not null,
  fixture_case_id uuid not null,
  registry_case_key text not null,
  registered_expected_hash text not null,
  primary key (fixture_family, registry_case_key)
) on commit drop;

insert into ac02_approval_mcp_registry_oracle
select
  'approval_matrix', manifest.acceptance_criterion_id, manifest.fixture_manifest_id,
  fixture.fixture_case_id, fixture.stable_key || ':' || mode.fixture_mode::text,
  fixture.expected_snapshot_hash
from scaler.approval_matrix_fixture_manifests manifest
join scaler.approval_matrix_fixture_cases fixture using (fixture_manifest_id)
cross join (values
  ('complete'::scaler.approval_fixture_mode),
  ('first_actor_omitted'::scaler.approval_fixture_mode)
) mode(fixture_mode)
union all
select
  'mcp_access', manifest.acceptance_criterion_id, manifest.fixture_manifest_id,
  fixture.fixture_case_id, fixture.stable_key, fixture.expected_case_hash
from scaler.mcp_access_fixture_manifests manifest
join scaler.mcp_access_fixture_cases fixture using (fixture_manifest_id);

do $$
declare
  actual integer;
begin
  select count(*) into actual from ac02_approval_mcp_registry_oracle;
  if actual <> 7720 then
    raise exception 'independent approval/MCP oracle contains % cases, expected exactly 7,720', actual;
  end if;

  select count(*) into actual from scaler.ac02_approval_mcp_fixture_registry;
  if actual <> 7720 then
    raise exception 'combined approval/MCP registry contains % cases, expected exactly 7,720', actual;
  end if;

  if (select jsonb_object_agg(fixture_family, case_count order by fixture_family)
      from (
        select fixture_family, count(*) as case_count
        from scaler.ac02_approval_mcp_fixture_registry
        group by fixture_family
      ) counts)
      <> (select jsonb_object_agg(fixture_family, case_count order by fixture_family)
          from (values ('approval_matrix', 7680), ('mcp_access', 40)) expected(fixture_family, case_count)) then
    raise exception 'combined approval/MCP registry family counts differ from 7,680 + 40';
  end if;

  select count(*) into actual
  from scaler.ac02_approval_mcp_fixture_registry
  where registered_expected_hash ~ '^[0-9a-f]{64}$';
  if actual <> 7720 then raise exception 'combined registry contains a malformed expected hash'; end if;

  select count(*) into actual
  from (
    (select * from ac02_approval_mcp_registry_oracle
     except
     select * from scaler.ac02_approval_mcp_fixture_registry)
    union all
    (select * from scaler.ac02_approval_mcp_fixture_registry
     except
     select * from ac02_approval_mcp_registry_oracle)
  ) differences;
  if actual <> 0 then
    raise exception 'combined registry differs from the independently composed 7,720-case oracle';
  end if;
end;
$$;

select
  count(*) as combined_registry_cases,
  count(*) filter (where fixture_family = 'approval_matrix') as approval_decisions,
  count(*) filter (where fixture_family = 'mcp_access') as mcp_cases
from scaler.ac02_approval_mcp_fixture_registry;

commit;
