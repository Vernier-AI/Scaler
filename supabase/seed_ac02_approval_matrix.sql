set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'a2000000-0000-0000-0000-000000000002', 'ApprovalMatrixFixtureManifest:ac02.1-approval-matrix-v1',
  'candidate', 'approved', '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003', 'a2000000-0000-0000-0000-000000000001',
  '2026-07-25T00:55:00Z', '2026-07-25T00:56:00Z',
  'Human approval of the closed 3,840-configuration approval matrix.', 'PASS'
);

insert into scaler.approval_votes values
  ('a2100000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T00:55:30Z', 'The matrix covers the approved governance dimensions.'),
  ('a2100000-0000-0000-0000-000000000002', 'a2000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T00:55:35Z', 'The fixture and hashes are deterministic.');

insert into scaler.approval_decision_table (
  approval_rule_id, policy_version_id, rule_order, dimension, importance_band,
  overlay_state, requirement_key, actor_selector
) values
  (scaler.fixture_uuid('rule:001'), 'a2000000-0000-0000-0000-000000000001', 1, 'base', 'reference', null, 'owner', 'owner'),
  (scaler.fixture_uuid('rule:002'), 'a2000000-0000-0000-0000-000000000001', 2, 'base', 'operational', null, 'owner', 'owner'),
  (scaler.fixture_uuid('rule:003'), 'a2000000-0000-0000-0000-000000000001', 3, 'base', 'core', null, 'owner', 'owner'),
  (scaler.fixture_uuid('rule:004'), 'a2000000-0000-0000-0000-000000000001', 4, 'base', 'core', null, 'representative', 'cross_representative'),
  (scaler.fixture_uuid('rule:005'), 'a2000000-0000-0000-0000-000000000001', 5, 'base', 'major', null, 'owner', 'owner'),
  (scaler.fixture_uuid('rule:006'), 'a2000000-0000-0000-0000-000000000001', 6, 'base', 'major', null, 'representative', 'cross_representative'),
  (scaler.fixture_uuid('rule:007'), 'a2000000-0000-0000-0000-000000000001', 7, 'base', 'critical', null, 'owner', 'owner'),
  (scaler.fixture_uuid('rule:008'), 'a2000000-0000-0000-0000-000000000001', 8, 'base', 'critical', null, 'ceo', 'ceo'),
  (scaler.fixture_uuid('rule:009'), 'a2000000-0000-0000-0000-000000000001', 9, 'base', 'critical', null, 'cto', 'cto'),
  (scaler.fixture_uuid('rule:010'), 'a2000000-0000-0000-0000-000000000001', 10, 'confidentiality', null, null, 'cross_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:011'), 'a2000000-0000-0000-0000-000000000001', 11, 'edit_restriction', null, null, 'cross_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:020'), 'a2000000-0000-0000-0000-000000000001', 20, 'legal', null, 'risk', 'risk_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:021'), 'a2000000-0000-0000-0000-000000000001', 21, 'legal', null, 'domain', 'domain_review', 'domain_reviewer'),
  (scaler.fixture_uuid('rule:022'), 'a2000000-0000-0000-0000-000000000001', 22, 'legal', null, 'risk_and_domain', 'risk_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:023'), 'a2000000-0000-0000-0000-000000000001', 23, 'legal', null, 'risk_and_domain', 'domain_review', 'domain_reviewer'),
  (scaler.fixture_uuid('rule:030'), 'a2000000-0000-0000-0000-000000000001', 30, 'security', null, 'risk', 'risk_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:031'), 'a2000000-0000-0000-0000-000000000001', 31, 'security', null, 'domain', 'domain_review', 'domain_reviewer'),
  (scaler.fixture_uuid('rule:032'), 'a2000000-0000-0000-0000-000000000001', 32, 'security', null, 'risk_and_domain', 'risk_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:033'), 'a2000000-0000-0000-0000-000000000001', 33, 'security', null, 'risk_and_domain', 'domain_review', 'domain_reviewer'),
  (scaler.fixture_uuid('rule:040'), 'a2000000-0000-0000-0000-000000000001', 40, 'finance', null, 'risk', 'risk_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:041'), 'a2000000-0000-0000-0000-000000000001', 41, 'finance', null, 'domain', 'domain_review', 'domain_reviewer'),
  (scaler.fixture_uuid('rule:042'), 'a2000000-0000-0000-0000-000000000001', 42, 'finance', null, 'risk_and_domain', 'risk_review', 'cross_representative'),
  (scaler.fixture_uuid('rule:043'), 'a2000000-0000-0000-0000-000000000001', 43, 'finance', null, 'risk_and_domain', 'domain_review', 'domain_reviewer');

create temporary table ac02_expected_cases on commit drop as
with dimensions as (
  select
    importance.value as importance,
    importance.band as importance_band,
    owner.actor_id as owner_actor_id,
    owner.kind as owner_kind,
    confidentiality.active as confidentiality_active,
    edit_restriction.active as edit_restriction_active,
    legal.state::scaler.approval_overlay_state as legal_state,
    security.state::scaler.approval_overlay_state as security_state,
    finance.state::scaler.approval_overlay_state as finance_state
  from (values (30, 'reference'), (50, 'operational'), (70, 'core'), (85, 'major'), (95, 'critical')) importance(value, band)
  cross join (values
    ('00000000-0000-0000-0000-000000000003'::uuid, 'owner'),
    ('00000000-0000-0000-0000-000000000001'::uuid, 'ceo'),
    ('00000000-0000-0000-0000-000000000002'::uuid, 'cto')
  ) owner(actor_id, kind)
  cross join (values (false), (true)) confidentiality(active)
  cross join (values (false), (true)) edit_restriction(active)
  cross join (values ('none'), ('risk'), ('domain'), ('risk_and_domain')) legal(state)
  cross join (values ('none'), ('risk'), ('domain'), ('risk_and_domain')) security(state)
  cross join (values ('none'), ('risk'), ('domain'), ('risk_and_domain')) finance(state)
), keyed as (
  select *, format(
    'i%s-o%s-c%s-e%s-l%s-s%s-f%s', importance, owner_kind,
    confidentiality_active::integer, edit_restriction_active::integer,
    legal_state, security_state, finance_state
  ) as stable_key
  from dimensions
), requirement_sets as (
  select keyed.*,
    (select array_agg(requirement_key order by requirement_order, requirement_key) from scaler.approval_requirements(
      importance, owner_actor_id, confidentiality_active, edit_restriction_active, legal_state, security_state, finance_state
    )) as requirement_keys,
    (select array_agg(required_actor_id order by first_order, required_actor_id)
      from (select required_actor_id, min(requirement_order) first_order
            from scaler.approval_requirements(importance, owner_actor_id, confidentiality_active, edit_restriction_active, legal_state, security_state, finance_state)
            group by required_actor_id) actors) as actor_ids,
    (select jsonb_object_agg(required_actor_id::text, to_jsonb(keys) order by first_order, required_actor_id)
      from (select required_actor_id, min(requirement_order) first_order,
                   array_agg(requirement_key order by requirement_order, requirement_key) keys
            from scaler.approval_requirements(importance, owner_actor_id, confidentiality_active, edit_restriction_active, legal_state, security_state, finance_state)
            group by required_actor_id) actors) as actor_map,
    (select jsonb_object_agg(requirement_key, jsonb_build_array(required_actor_id::text) order by requirement_order, requirement_key)
      from scaler.approval_requirements(importance, owner_actor_id, confidentiality_active, edit_restriction_active, legal_state, security_state, finance_state)) as eligible_sets
  from keyed
), payloads as (
  select *, array_remove(array[
      case when confidentiality_active then 'confidentiality' end,
      case when edit_restriction_active then 'edit_restriction' end,
      case when legal_state in ('risk', 'risk_and_domain') then 'legal' end,
      case when security_state in ('risk', 'risk_and_domain') then 'security' end,
      case when finance_state in ('risk', 'risk_and_domain') then 'finance' end
    ], null) risk_keys,
    array_remove(array[
      case when legal_state in ('domain', 'risk_and_domain') then 'legal' end,
      case when security_state in ('domain', 'risk_and_domain') then 'security' end,
      case when finance_state in ('domain', 'risk_and_domain') then 'finance' end
    ], null) domain_scopes
  from requirement_sets
)
select *, encode(extensions.digest(convert_to(jsonb_build_object(
  'importance_band', importance_band, 'active_risk_keys', risk_keys,
  'active_domain_scopes', domain_scopes, 'requirement_keys', requirement_keys,
  'eligible_actor_sets', eligible_sets, 'actor_requirement_map', actor_map,
  'distinctness_rules', jsonb_build_object('deduplicate_by', 'actor_identity', 'cross_review_must_differ_from_owner', true),
  'policy_version_id', 'a2000000-0000-0000-0000-000000000001'
)::text, 'UTF8'), 'sha256'), 'hex') snapshot_hash
from payloads;

insert into scaler.approval_matrix_fixture_manifests values (
  'a2200000-0000-0000-0000-000000000001', 'AC02.1', 'ac02.1-approval-matrix-v1', 3840, 7680,
  '{"importance_bands":5,"owner_kinds":3,"confidentiality":2,"edit_restriction":2,"legal":4,"security":4,"finance":4}',
  (select encode(extensions.digest(convert_to(string_agg(stable_key || ':' || snapshot_hash, E'\n' order by stable_key), 'UTF8'), 'sha256'), 'hex') from ac02_expected_cases),
  '2026-07-25T00:56:00Z', 'a2000000-0000-0000-0000-000000000001',
  'a2000000-0000-0000-0000-000000000002'
);

insert into scaler.approval_matrix_fixture_cases (
  fixture_case_id, fixture_manifest_id, stable_key, importance, importance_band,
  owner_actor_id, owner_kind, confidentiality_active, edit_restriction_active,
  legal_state, security_state, finance_state, expected_requirement_keys,
  expected_required_actor_ids, expected_actor_requirement_map, expected_omitted_actor_id,
  expected_snapshot_hash
)
select scaler.fixture_uuid('case:' || stable_key), 'a2200000-0000-0000-0000-000000000001',
  stable_key, importance, importance_band, owner_actor_id, owner_kind,
  confidentiality_active, edit_restriction_active, legal_state, security_state, finance_state,
  requirement_keys, actor_ids, actor_map, actor_ids[1], snapshot_hash
from ac02_expected_cases
order by stable_key;

do $$
declare fixture record;
begin
  for fixture in select fixture_case_id from scaler.approval_matrix_fixture_cases order by stable_key loop
    perform scaler.execute_approval_matrix_case(fixture.fixture_case_id, 'complete');
    perform scaler.execute_approval_matrix_case(fixture.fixture_case_id, 'first_actor_omitted');
  end loop;
end;
$$;

commit;
