set search_path = scaler, public, extensions;

begin;

with fixture(ordinal, graph_version_id, identity_map, alias_history, resolution_history) as (values
  (1, 'a0000000-0000-0000-0000-000000000001'::uuid,
    '[]'::jsonb, '[]'::jsonb, '[]'::jsonb),
  (2, 'a0000000-0000-0000-0000-000000000002'::uuid,
    '[]'::jsonb, '[]'::jsonb, '[]'::jsonb),
  (3, 'a0000000-0000-0000-0000-000000000003'::uuid,
    '[{"entity_ref":"entity:customer-alpha","canonical_entity_ref":"entity:customer-alpha"},{"entity_ref":"entity:customer-beta","canonical_entity_ref":"entity:customer-beta"}]'::jsonb,
    '[{"alias_text":"Customer Alpha","entity_ref":"entity:customer-alpha"},{"alias_text":"Customer Beta","entity_ref":"entity:customer-beta"}]'::jsonb,
    '[]'::jsonb),
  (4, 'a0000000-0000-0000-0000-000000000004'::uuid,
    '[{"entity_ref":"entity:customer-alpha","canonical_entity_ref":"entity:customer-alpha"},{"entity_ref":"entity:customer-beta","canonical_entity_ref":"entity:customer-beta"}]'::jsonb,
    '[{"alias_text":"Customer Alpha","entity_ref":"entity:customer-alpha"},{"alias_text":"Customer Beta","entity_ref":"entity:customer-beta"}]'::jsonb,
    '[]'::jsonb),
  (5, 'a0000000-0000-0000-0000-000000000005'::uuid,
    '[{"entity_ref":"entity:customer-alpha","canonical_entity_ref":"entity:customer-alpha"},{"entity_ref":"entity:customer-beta","canonical_entity_ref":"entity:customer-alpha"}]'::jsonb,
    '[{"alias_text":"Customer Alpha","entity_ref":"entity:customer-alpha"},{"alias_text":"Customer Beta","entity_ref":"entity:customer-beta"}]'::jsonb,
    '[{"operation":"merge","input_entity_refs":["entity:customer-alpha","entity:customer-beta"],"output_entity_refs":["entity:customer-alpha"]}]'::jsonb),
  (6, 'a0000000-0000-0000-0000-000000000006'::uuid,
    '[{"entity_ref":"entity:customer-alpha","canonical_entity_ref":"entity:customer-alpha"},{"entity_ref":"entity:customer-beta","canonical_entity_ref":"entity:customer-beta"}]'::jsonb,
    '[{"alias_text":"Customer Alpha","entity_ref":"entity:customer-alpha"},{"alias_text":"Customer Beta","entity_ref":"entity:customer-beta"}]'::jsonb,
    '[{"operation":"merge","input_entity_refs":["entity:customer-alpha","entity:customer-beta"],"output_entity_refs":["entity:customer-alpha"]},{"operation":"split","input_entity_refs":["entity:customer-alpha"],"output_entity_refs":["entity:customer-alpha","entity:customer-beta"]}]'::jsonb)
)
insert into scaler.identity_evolution_fixture_cases (
  fixture_case_id, ordinal, graph_version_id, expected_identity_map,
  expected_alias_history, expected_resolution_history, expected_state_hash
)
select
  format('aa540000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  ordinal,
  graph_version_id,
  identity_map,
  alias_history,
  resolution_history,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'identity_map', identity_map,
    'aliases', alias_history,
    'resolution_history', resolution_history
  )::text, 'UTF8'), 'sha256'), 'hex')
from fixture;

commit;
