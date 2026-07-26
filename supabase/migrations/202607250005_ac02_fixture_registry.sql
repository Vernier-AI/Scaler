create view scaler.ac02_approval_mcp_fixture_registry
with (security_invoker = true)
as
select
  'approval_matrix'::text as fixture_family,
  manifest.acceptance_criterion_id,
  manifest.fixture_manifest_id,
  fixture.fixture_case_id,
  fixture.stable_key || ':' || mode.fixture_mode::text as registry_case_key,
  fixture.expected_snapshot_hash as registered_expected_hash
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

comment on view scaler.ac02_approval_mcp_fixture_registry is
  'Rebuildable AC02.2.3 registry projection: 7,680 approval decisions and 40 MCP access cases.';

create view scaler.ac02_fixture_registry
with (security_invoker = true)
as
select
  'approval_matrix'::text as fixture_family,
  manifest.acceptance_criterion_id,
  manifest.fixture_manifest_id,
  fixture.fixture_case_id,
  fixture.stable_key || ':' || mode.fixture_mode::text as registry_case_key,
  fixture.expected_snapshot_hash as registered_expected_hash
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
join scaler.mcp_access_fixture_cases fixture using (fixture_manifest_id)
union all
select
  'notion_connector', manifest.acceptance_criterion_id, manifest.fixture_manifest_id,
  fixture.fixture_case_id, fixture.stable_key, fixture.expected_case_hash
from scaler.notion_authorization_fixture_manifests manifest
join scaler.notion_authorization_fixture_cases fixture using (fixture_manifest_id);

comment on view scaler.ac02_fixture_registry is
  'Rebuildable AC02 registry projection: 7,680 approval decisions, 40 MCP cases, and 12 Notion connector cases.';
