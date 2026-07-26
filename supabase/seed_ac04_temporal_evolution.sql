set search_path = scaler, public, extensions;

begin;

insert into scaler.graph_versions (
  graph_version_id, parent_graph_version_id, created_at, created_by_actor_id,
  trigger_type, schema_version, policy_version_refs, ledger_state_hash
) values
  ('a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000002', '2026-07-25T01:00:00Z', '00000000-0000-0000-0000-000000000003', 'temporal_initial', 'ac04-temporal-v1', '{}', encode(extensions.digest(convert_to('ac04-temporal-graph-3', 'UTF8'), 'sha256'), 'hex')),
  ('a0000000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000003', '2026-07-25T02:00:00Z', '00000000-0000-0000-0000-000000000003', 'temporal_supersession', 'ac04-temporal-v1', '{}', encode(extensions.digest(convert_to('ac04-temporal-graph-4', 'UTF8'), 'sha256'), 'hex')),
  ('a0000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000004', '2026-07-25T03:00:00Z', '00000000-0000-0000-0000-000000000003', 'identity_merge', 'ac04-temporal-v1', '{}', encode(extensions.digest(convert_to('ac04-temporal-graph-5', 'UTF8'), 'sha256'), 'hex')),
  ('a0000000-0000-0000-0000-000000000006', 'a0000000-0000-0000-0000-000000000005', '2026-07-25T04:00:00Z', '00000000-0000-0000-0000-000000000003', 'identity_split_and_composition', 'ac04-temporal-v1', '{}', encode(extensions.digest(convert_to('ac04-temporal-graph-6', 'UTF8'), 'sha256'), 'hex'));

insert into scaler.governance_transitions values
  ('aa410000-0000-0000-0000-000000000001', 'DecisionSet:architecture-path:selection:A', 'open', 'selected', '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003', 'aa410000-0000-0000-0000-000000000101', '2026-07-25T01:59:00Z', '2026-07-25T02:00:00Z', 'Select exact Plan A revision 2 while preserving Plan B and the minority concern.', 'PASS'),
  ('aa410000-0000-0000-0000-000000000002', 'DecisionSet:architecture-path:selection:B', 'selected', 'selected', '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003', 'aa410000-0000-0000-0000-000000000101', '2026-07-25T02:59:00Z', '2026-07-25T03:00:00Z', 'Select exact Plan B revision 1 without deleting the prior A selection.', 'PASS'),
  ('aa410000-0000-0000-0000-000000000003', 'DecisionSet:architecture-path:composition:A+B', 'selected', 'composed', '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003', 'aa410000-0000-0000-0000-000000000101', '2026-07-25T03:59:00Z', '2026-07-25T04:00:00Z', 'Compose exact A revision 2 and B revision 1 while retaining every alternative and rationale.', 'PASS'),
  ('aa410000-0000-0000-0000-000000000004', 'ResolutionCase:customer-identity:merge', 'open', 'merged', '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003', 'aa410000-0000-0000-0000-000000000102', '2026-07-25T02:58:00Z', '2026-07-25T03:00:00Z', 'Human-reviewed alias evidence supports a reversible merge.', 'PASS'),
  ('aa410000-0000-0000-0000-000000000005', 'ResolutionCase:customer-identity:split', 'merged', 'split', '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003', 'aa410000-0000-0000-0000-000000000102', '2026-07-25T03:58:00Z', '2026-07-25T04:00:00Z', 'Later evidence distinguishes the entities; split without deleting merge history.', 'PASS');

insert into scaler.approval_votes values
  ('aa420000-0000-0000-0000-000000000001', 'aa410000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000003', 'owner', 'approve', array['owner'], '2026-07-25T01:59:30Z', 'Plan A revision 2 is the selected current path.'),
  ('aa420000-0000-0000-0000-000000000002', 'aa410000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000003', 'owner', 'approve', array['owner'], '2026-07-25T02:59:30Z', 'Plan B is selected for this graph version.'),
  ('aa420000-0000-0000-0000-000000000003', 'aa410000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003', 'owner', 'approve', array['owner'], '2026-07-25T03:59:30Z', 'The exact A plus B composition is authorized.'),
  ('aa420000-0000-0000-0000-000000000004', 'aa410000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'], '2026-07-25T02:59:30Z', 'Merge is reviewed and reversible.'),
  ('aa420000-0000-0000-0000-000000000005', 'aa410000-0000-0000-0000-000000000005', '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'], '2026-07-25T03:59:30Z', 'Split restores both identities and retains the merge record.');

insert into scaler.claims values
  ('aa430000-0000-0000-0000-000000000001', 'Scaler', 'uses_authoritative_store', '"Supabase PostgreSQL"'::jsonb, '2026-07-25T01:00:00Z');

insert into scaler.claim_revisions values
  ('aa440000-0000-0000-0000-000000000001', 'aa430000-0000-0000-0000-000000000001', 1,
   '{"statement":"PostgreSQL metadata is authoritative; rendered views are projections."}', 'observed', 'approved',
   array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid],
   '2026-07-25T00:03:01Z', '2026-07-25T01:00:00Z', '00000000-0000-0000-0000-000000000003', null),
  ('aa440000-0000-0000-0000-000000000002', 'aa430000-0000-0000-0000-000000000001', 2,
   '{"statement":"Supabase-managed PostgreSQL is the sole authoritative control ledger; every view is rebuildable."}', 'observed', 'approved',
   array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid],
   '2026-07-25T00:03:01Z', '2026-07-25T02:00:00Z', '00000000-0000-0000-0000-000000000003', 'aa440000-0000-0000-0000-000000000001');

insert into scaler.relationship_assertions values
  ('aa450000-0000-0000-0000-000000000001', 'aa450000-0000-0000-0000-000000000100', 1,
   'Scaler', 'projects_to', 'OKF Markdown', 'observed', 'approved',
   array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid],
   '2026-07-25T00:03:01Z', '2026-07-25T01:00:00Z', null),
  ('aa450000-0000-0000-0000-000000000002', 'aa450000-0000-0000-0000-000000000100', 2,
   'Scaler', 'projects_to', 'Rebuildable OKF Markdown', 'observed', 'approved',
   array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid],
   '2026-07-25T00:03:01Z', '2026-07-25T02:00:00Z', 'aa450000-0000-0000-0000-000000000001');

insert into scaler.decision_sets values
  ('aa460000-0000-0000-0000-000000000001', 'Which architecture path should Scaler follow?', '00000000-0000-0000-0000-000000000003', 'open', '2026-07-25T01:00:00Z');

insert into scaler.plan_options values
  ('aa470000-0000-0000-0000-000000000001', 'aa460000-0000-0000-0000-000000000001', 'A', '00000000-0000-0000-0000-000000000003', '2026-07-25T01:00:00Z'),
  ('aa470000-0000-0000-0000-000000000002', 'aa460000-0000-0000-0000-000000000001', 'B', '00000000-0000-0000-0000-000000000003', '2026-07-25T01:00:00Z');

insert into scaler.plan_option_revisions values
  ('aa480000-0000-0000-0000-000000000001', 'aa470000-0000-0000-0000-000000000001', 1, 'Curate the blueprint first.', '{"phase":"manual-curation"}', '{"result":"compact blueprint"}', array['20000000-0000-0000-0000-000000000010'::uuid], 'observed', 'candidate', '2026-07-25T01:00:00Z', '2026-07-25T00:59:00Z', '00000000-0000-0000-0000-000000000003', null),
  ('aa480000-0000-0000-0000-000000000002', 'aa470000-0000-0000-0000-000000000001', 2, 'Curate a source-traceable blueprint first.', '{"phase":"governed-curation"}', '{"result":"compact traceable blueprint"}', array['20000000-0000-0000-0000-000000000010'::uuid], 'observed', 'approved', '2026-07-25T02:00:00Z', '2026-07-25T01:59:00Z', '00000000-0000-0000-0000-000000000003', 'aa480000-0000-0000-0000-000000000001'),
  ('aa480000-0000-0000-0000-000000000003', 'aa470000-0000-0000-0000-000000000002', 1, 'Ingest evidence before final structure selection.', '{"phase":"evidence-ingestion"}', '{"result":"evidence-led structure"}', array['20000000-0000-0000-0000-000000000011'::uuid], 'observed', 'approved', '2026-07-25T01:00:00Z', '2026-07-25T00:59:00Z', '00000000-0000-0000-0000-000000000003', null);

insert into scaler.decision_selections values
  ('aa490000-0000-0000-0000-000000000001', 'aa460000-0000-0000-0000-000000000001', 'selected', array['aa480000-0000-0000-0000-000000000002'::uuid], 'aa410000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000004', '2026-07-25T02:00:00Z', 'Minority view: broad evidence ingestion should precede commitment.'),
  ('aa490000-0000-0000-0000-000000000002', 'aa460000-0000-0000-0000-000000000001', 'selected', array['aa480000-0000-0000-0000-000000000003'::uuid], 'aa410000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000005', '2026-07-25T03:00:00Z', 'Minority view: blueprint-first remains useful for constraining ingestion.'),
  ('aa490000-0000-0000-0000-000000000003', 'aa460000-0000-0000-0000-000000000001', 'composed', array['aa480000-0000-0000-0000-000000000002'::uuid, 'aa480000-0000-0000-0000-000000000003'::uuid], 'aa410000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000006', '2026-07-25T04:00:00Z', 'Minority rationale retained: neither exact revision should be silently absorbed by the composition.');

insert into scaler.resolution_cases values
  ('aa500000-0000-0000-0000-000000000001', array['entity:customer-alpha', 'entity:customer-beta'], array['20000000-0000-0000-0000-000000000012'::uuid], array['60000000-0000-0000-0000-000000000012'::uuid], 'open', null, '2026-07-25T01:00:00Z', '00000000-0000-0000-0000-000000000003');

insert into scaler.alias_assertions values
  ('aa510000-0000-0000-0000-000000000001', 'Customer Alpha', 'entity:customer-alpha', '20000000-0000-0000-0000-000000000012', array['60000000-0000-0000-0000-000000000012'::uuid], '2026-07-25T01:00:00Z', 'observed', 'approved'),
  ('aa510000-0000-0000-0000-000000000002', 'Customer Beta', 'entity:customer-beta', '20000000-0000-0000-0000-000000000012', array['60000000-0000-0000-0000-000000000012'::uuid], '2026-07-25T01:00:00Z', 'observed', 'approved');

insert into scaler.merge_split_decisions values
  ('aa520000-0000-0000-0000-000000000001', 'aa500000-0000-0000-0000-000000000001', 'merge', array['entity:customer-alpha', 'entity:customer-beta'], array['entity:customer-alpha'], '00000000-0000-0000-0000-000000000001', '2026-07-25T03:00:00Z', 'Alias evidence temporarily resolves both records to customer alpha.', array['20000000-0000-0000-0000-000000000012'::uuid], 'aa410000-0000-0000-0000-000000000004', 'a0000000-0000-0000-0000-000000000005'),
  ('aa520000-0000-0000-0000-000000000002', 'aa500000-0000-0000-0000-000000000001', 'split', array['entity:customer-alpha'], array['entity:customer-alpha', 'entity:customer-beta'], '00000000-0000-0000-0000-000000000002', '2026-07-25T04:00:00Z', 'Later evidence restores two distinct identities without erasing the merge.', array['20000000-0000-0000-0000-000000000012'::uuid], 'aa410000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000006');

insert into scaler.graph_entity_identities values
  ('a0000000-0000-0000-0000-000000000003', 'entity:customer-alpha', 'entity:customer-alpha', null),
  ('a0000000-0000-0000-0000-000000000003', 'entity:customer-beta', 'entity:customer-beta', null),
  ('a0000000-0000-0000-0000-000000000004', 'entity:customer-alpha', 'entity:customer-alpha', null),
  ('a0000000-0000-0000-0000-000000000004', 'entity:customer-beta', 'entity:customer-beta', null),
  ('a0000000-0000-0000-0000-000000000005', 'entity:customer-alpha', 'entity:customer-alpha', 'aa520000-0000-0000-0000-000000000001'),
  ('a0000000-0000-0000-0000-000000000005', 'entity:customer-beta', 'entity:customer-alpha', 'aa520000-0000-0000-0000-000000000001'),
  ('a0000000-0000-0000-0000-000000000006', 'entity:customer-alpha', 'entity:customer-alpha', 'aa520000-0000-0000-0000-000000000002'),
  ('a0000000-0000-0000-0000-000000000006', 'entity:customer-beta', 'entity:customer-beta', 'aa520000-0000-0000-0000-000000000002');

with fixture(ordinal, stable_key, graph_version_id, expected_fragment) as (values
  (1, 'genesis-empty-temporal-state', 'a0000000-0000-0000-0000-000000000001'::uuid, '{"claims":[],"relationships":[],"options":[],"selection_history":[],"identity_map":[]}'::jsonb),
  (2, 'claim-revision-one-as-of', 'a0000000-0000-0000-0000-000000000003'::uuid, '{"claims":[{"claim_revision_id":"aa440000-0000-0000-0000-000000000001","revision":1}]}'::jsonb),
  (3, 'claim-and-edge-revision-two-as-of', 'a0000000-0000-0000-0000-000000000004'::uuid, '{"claims":[{"claim_revision_id":"aa440000-0000-0000-0000-000000000002","revision":2}],"relationships":[{"relationship_assertion_id":"aa450000-0000-0000-0000-000000000002","revision":2,"to_ref":"Rebuildable OKF Markdown"}]}'::jsonb),
  (4, 'option-a-revision-two-as-of', 'a0000000-0000-0000-0000-000000000004'::uuid, '{"options":[{"stable_label":"A","option_revision_id":"aa480000-0000-0000-0000-000000000002","revision":2}]}'::jsonb),
  (5, 'selection-a-preserves-minority', 'a0000000-0000-0000-0000-000000000004'::uuid, '{"selection_history":[{"decision_selection_id":"aa490000-0000-0000-0000-000000000001","selection_kind":"selected","minority_rationale":"Minority view: broad evidence ingestion should precede commitment."}]}'::jsonb),
  (6, 'selection-b-preserves-a-history', 'a0000000-0000-0000-0000-000000000005'::uuid, '{"selection_history":[{"decision_selection_id":"aa490000-0000-0000-0000-000000000001"},{"decision_selection_id":"aa490000-0000-0000-0000-000000000002"}]}'::jsonb),
  (7, 'composition-preserves-exact-a-b-revisions', 'a0000000-0000-0000-0000-000000000006'::uuid, '{"selection_history":[{"decision_selection_id":"aa490000-0000-0000-0000-000000000001"},{"decision_selection_id":"aa490000-0000-0000-0000-000000000002"},{"decision_selection_id":"aa490000-0000-0000-0000-000000000003","selection_kind":"composed","selected_option_revision_refs":["aa480000-0000-0000-0000-000000000002","aa480000-0000-0000-0000-000000000003"]}]}'::jsonb),
  (8, 'merged-identity-as-of', 'a0000000-0000-0000-0000-000000000005'::uuid, '{"identity_map":[{"entity_ref":"entity:customer-alpha","canonical_entity_ref":"entity:customer-alpha"},{"entity_ref":"entity:customer-beta","canonical_entity_ref":"entity:customer-alpha"}],"resolution_history":[{"operation":"merge"}]}'::jsonb),
  (9, 'split-identity-as-of', 'a0000000-0000-0000-0000-000000000006'::uuid, '{"identity_map":[{"entity_ref":"entity:customer-alpha","canonical_entity_ref":"entity:customer-alpha"},{"entity_ref":"entity:customer-beta","canonical_entity_ref":"entity:customer-beta"}]}'::jsonb),
  (10, 'alias-and-resolution-history-survives', 'a0000000-0000-0000-0000-000000000006'::uuid, '{"aliases":[{"alias_text":"Customer Alpha","entity_ref":"entity:customer-alpha"},{"alias_text":"Customer Beta","entity_ref":"entity:customer-beta"}],"resolution_history":[{"operation":"merge"},{"operation":"split"}]}'::jsonb)
)
insert into scaler.temporal_evolution_fixture_cases
select
  format('aa530000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  ordinal, stable_key, graph_version_id, expected_fragment,
  encode(extensions.digest(convert_to(expected_fragment::text, 'UTF8'), 'sha256'), 'hex')
from fixture;

commit;
