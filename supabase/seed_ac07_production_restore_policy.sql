set search_path = scaler, public, extensions;

begin;

insert into scaler.production_restore_unknown_slot_decisions (
  unknown_slot_decision_id, unknown_slot_key, slot_status, predecessor_decision_id,
  owner_actor_id, decided_by_actor_id, decision_evidence_hash, rationale, effective_at,
  governance_transition_id, evidence_ref, evidence_id
) values
  ('a7500000-0000-0000-0000-000000000001', 'U02', 'open', null,
   '00000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001',
   '6a6a8a2605b7de4cb3e7fd37f6c042cebe4ecacad6cc6214c280d08ceccf5bbb',
   'Canonical U02 retention and legal-hold evidence remains unresolved.',
   '2026-07-25T09:00:00Z', null, null, null),
  ('a7500000-0000-0000-0000-000000000002', 'U03', 'open', null,
   '00000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002',
   'e6f77a7e5fd146a05d71ad86c68459e0c80bebd035b05cff3c705e3483bd205b',
   'Canonical U03 production RPO and RTO evidence remains unresolved.',
   '2026-07-25T09:00:00Z', null, null, null);

insert into scaler.ac07_production_restore_policy_fixture_cases values
  ('a7500000-0000-0000-0000-000000000101', 1, 'u02_open_u03_open', 'open', 'open', 'BLOCK'),
  ('a7500000-0000-0000-0000-000000000102', 2, 'u02_open_u03_closed', 'open', 'closed', 'BLOCK'),
  ('a7500000-0000-0000-0000-000000000103', 3, 'u02_closed_u03_open', 'closed', 'open', 'BLOCK'),
  ('a7500000-0000-0000-0000-000000000104', 4, 'u02_closed_u03_closed', 'closed', 'closed', 'ALLOW');

commit;
