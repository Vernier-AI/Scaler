set search_path = scaler, public, extensions;

begin;

insert into scaler.evidence_records (
  evidence_record_id, evidence_kind, evidence_class, evidence_environment,
  source_relation, source_record_id, artifact_hash, source_commit_sha,
  governance_eligible, supersedes_evidence_record_id,
  recorded_by_actor_id, recorded_at, rationale
) values
  ('e1000000-0000-0000-0000-000000000001',
   'u02_backup_readiness', 'synthetic_acceptance', 'acceptance',
   'acceptance_fixture', null,
   'e6c8d3732814a66388c7f2d82ff5ac1f44b2e7315b001152d3d2d69bc7456a9d',
   '292860d3ca69983d72aa3010d309d6d67c1d5b99', false, null,
   '00000000-0000-0000-0000-000000000001', '2026-07-26T02:00:00Z',
   'Synthetic U02 acceptance evidence is retained for lineage but cannot close U02.'),
  ('e1000000-0000-0000-0000-000000000002',
   'u03_recovery_readiness', 'synthetic_acceptance', 'acceptance',
   'acceptance_fixture', null,
   '5fd942417599a0a82180ea22799bea3f1f0a5868395101456d72f897a88c885f',
   '292860d3ca69983d72aa3010d309d6d67c1d5b99', false, null,
   '00000000-0000-0000-0000-000000000002', '2026-07-26T02:00:01Z',
   'Synthetic U03 two-drill acceptance evidence is retained for lineage but cannot close U03.'),
  ('e1000000-0000-0000-0000-000000000003',
   'u04_dreaming_readiness', 'synthetic_acceptance', 'acceptance',
   'acceptance_fixture', null,
   'b654bf1bbbf031b2c0641751369ba2d9fb6eeabb50111a9043892030e0a6d94a',
   '292860d3ca69983d72aa3010d309d6d67c1d5b99', false, null,
   '00000000-0000-0000-0000-000000000003', '2026-07-26T02:00:02Z',
   'Synthetic U04 four-week acceptance evidence is retained for lineage but cannot promote Dreaming.');

commit;
