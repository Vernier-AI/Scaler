set search_path = scaler, public, extensions;

begin;

do $$
declare
  original_timezone text := current_setting('TimeZone');
  utc_hash text;
  seoul_hash text;
begin
  perform set_config('TimeZone', 'UTC', true);
  utc_hash := scaler.evidence_environment_attestation_payload_hash(
    'ef000000-0000-0000-0000-000000000001',
    'u02_backup_readiness', 'supabase_project', 'u02_closure_evidence',
    'ef000000-0000-0000-0000-000000000002', repeat('1', 64),
    'supabase', 'supabase://timezone/canonicalization-probe', repeat('2', 64),
    '2026-07-26T01:30:00Z', 'ef000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    '2026-07-26T01:51:00Z', 'Cross-TimeZone canonicalization probe.'
  );
  perform set_config('TimeZone', 'Asia/Seoul', true);
  seoul_hash := scaler.evidence_environment_attestation_payload_hash(
    'ef000000-0000-0000-0000-000000000001',
    'u02_backup_readiness', 'supabase_project', 'u02_closure_evidence',
    'ef000000-0000-0000-0000-000000000002', repeat('1', 64),
    'supabase', 'supabase://timezone/canonicalization-probe', repeat('2', 64),
    '2026-07-26T01:30:00Z', 'ef000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    '2026-07-26T01:51:00Z', 'Cross-TimeZone canonicalization probe.'
  );
  perform set_config('TimeZone', original_timezone, true);
  if utc_hash <> seoul_hash then
    raise exception 'attestation payload hash changed across TimeZone';
  end if;
end;
$$;

insert into scaler.production_restore_requests (
  restore_request_id, canonical_package_hash, ledger_hash, manifest_hash,
  target_schema, target_environment, target_project_ref,
  requested_by_actor_id, requested_at, expires_at, rationale
)
select
  'd1000000-0000-0000-0000-000000000001',
  scaler.canonical_export_sha256(package.payload),
  package.payload::jsonb -> 'manifest' ->> 'ledger_hash',
  package.payload::jsonb ->> 'manifest_hash',
  'scaler_restore_approval_probe', 'production', 'hdqqfodlmiratsgohaft',
  '00000000-0000-0000-0000-000000000002',
  '2026-07-26T00:00:00Z', '2026-07-26T00:30:00Z',
  'Acceptance-only immutable restore request.'
from (select scaler.canonical_export_package() payload) package;

insert into scaler.production_restore_request_approvals values (
  'd1100000-0000-0000-0000-000000000001',
  'd1000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001',
  '2026-07-26T00:05:00Z', 'CEO approves this exact package and target.'
);

do $$
declare rejection_count integer := 0;
begin
  if scaler.production_restore_request_approved(
    'd1000000-0000-0000-0000-000000000001'
  ) then
    raise exception 'one representative approval incorrectly satisfied a restore request';
  end if;
  begin
    insert into scaler.production_restore_request_approvals values (
      'd1100000-0000-0000-0000-000000000003',
      'd1000000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000003',
      '2026-07-26T00:06:00Z', 'Security cannot replace either representative.'
    );
  exception when sqlstate '42501' then rejection_count := rejection_count + 1;
  end;
  begin
    perform scaler.restore_production_canonical_export(
      scaler.canonical_export_package(), 'scaler_legacy_restore_probe'
    );
  exception when sqlstate '55000' then rejection_count := rejection_count + 1;
  end;
  begin
    perform scaler.execute_production_restore_request(
      'd1000000-0000-0000-0000-000000000001',
      scaler.canonical_export_package(),
      '00000000-0000-0000-0000-000000000002'
    );
  exception when sqlstate '55000' then rejection_count := rejection_count + 1;
  end;
  if rejection_count <> 3 or to_regnamespace('scaler_legacy_restore_probe') is not null then
    raise exception 'restore approval actor or legacy path boundary failed';
  end if;
end;
$$;

insert into scaler.production_restore_request_approvals values (
  'd1100000-0000-0000-0000-000000000002',
  'd1000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000002',
  '2026-07-26T00:06:00Z', 'CTO cross-approves this exact package and target.'
);

do $$
begin
  if not scaler.production_restore_request_approved(
    'd1000000-0000-0000-0000-000000000001'
  ) then
    raise exception 'distinct CEO and CTO restore approvals were not recognized';
  end if;
end;
$$;

insert into scaler.governance_transitions values
  ('d2000000-0000-0000-0000-000000000001',
   'RetentionPolicy:d2100000-0000-0000-0000-000000000001', 'proposed', 'approved',
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001',
   'd2000000-0000-0000-0000-000000000101', '2026-07-26T01:00:00Z',
   '2026-07-26T01:10:00Z', 'Approve retention policy for U02 acceptance.', 'PASS'),
  ('d2000000-0000-0000-0000-000000000002',
   'StorageBackupPolicy:d2200000-0000-0000-0000-000000000001', 'proposed', 'approved',
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001',
   'd2000000-0000-0000-0000-000000000102', '2026-07-26T01:00:00Z',
   '2026-07-26T01:10:00Z', 'Approve Storage backup policy for U02 acceptance.', 'PASS');

insert into scaler.approval_votes values
  ('d2010000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['owner'],
   '2026-07-26T01:05:00Z', 'CEO owner approval.'),
  ('d2010000-0000-0000-0000-000000000002', 'd2000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cross_representative'],
   '2026-07-26T01:06:00Z', 'CTO cross approval.'),
  ('d2010000-0000-0000-0000-000000000003', 'd2000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['owner'],
   '2026-07-26T01:05:00Z', 'CEO owner approval.'),
  ('d2010000-0000-0000-0000-000000000004', 'd2000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cross_representative'],
   '2026-07-26T01:06:00Z', 'CTO cross approval.');

insert into scaler.retention_policy_versions values (
  'd2100000-0000-0000-0000-000000000001', 'acceptance-retention-v1',
  'd2000000-0000-0000-0000-000000000001', repeat('1', 64),
  '2026-07-26T01:10:00Z', '00000000-0000-0000-0000-000000000001', null
);

insert into scaler.retention_rules (
  retention_rule_id, retention_policy_version_id, data_class, retention_days,
  retain_indefinitely, deletion_mode, legal_hold_overrides_deletion, rationale
)
select scaler.fixture_uuid('retention-rule:' || data_class),
  'd2100000-0000-0000-0000-000000000001', data_class,
  case when data_class = 'financial_records' then null else 365 end,
  data_class = 'financial_records', 'verified_delete', true,
  'Acceptance-only explicit retention boundary.'
from unnest(array[
  'knowledge_ledger', 'audit_evidence', 'security_records', 'financial_records'
]) data_class;

insert into scaler.storage_backup_policy_versions values (
  'd2200000-0000-0000-0000-000000000001', 'acceptance-storage-backup-v1',
  'd2000000-0000-0000-0000-000000000002', repeat('2', 64),
  24, 24, true, true, 30, '2026-07-26T01:10:00Z',
  '00000000-0000-0000-0000-000000000001', null
);

insert into scaler.storage_backup_runs values (
  'd2300000-0000-0000-0000-000000000001',
  'd2200000-0000-0000-0000-000000000001',
  '2026-07-26T01:15:00Z', '2026-07-26T01:20:00Z', 'succeeded',
  repeat('3', 64), repeat('4', 64), 12, 4096,
  's3://vernier-backup-evidence/acceptance-manifest',
  '00000000-0000-0000-0000-000000000002'
);

insert into scaler.u02_closure_evidence values (
  'd2400000-0000-0000-0000-000000000001',
  'd2100000-0000-0000-0000-000000000001',
  'd2200000-0000-0000-0000-000000000001',
  'd2300000-0000-0000-0000-000000000001',
  '2026-07-26T01:30:00Z',
  scaler.u02_closure_evidence_hash(
    'd2100000-0000-0000-0000-000000000001',
    'd2200000-0000-0000-0000-000000000001',
    'd2300000-0000-0000-0000-000000000001'
  ),
  '00000000-0000-0000-0000-000000000002'
);

insert into scaler.governance_transitions values (
  'd2450000-0000-0000-0000-000000000001',
  scaler.evidence_environment_attestation_target_ref(
    'e2100000-0000-0000-0000-000000000001',
    'u02_backup_readiness', 'supabase_project', 'u02_closure_evidence',
    'd2400000-0000-0000-0000-000000000001',
    scaler.u02_closure_evidence_hash(
      'd2100000-0000-0000-0000-000000000001',
      'd2200000-0000-0000-0000-000000000001',
      'd2300000-0000-0000-0000-000000000001'
    ),
    'supabase',
    'supabase://hdqqfodlmiratsgohaft/backups/u02-acceptance-probe',
    repeat('1', 64), '2026-07-26T01:30:00Z',
    'd2450000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000003',
    '2026-07-26T01:51:00Z',
    'Acceptance-only simulation of a separately approved external provider attestation.'
  ),
  'proposed', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'd2450000-0000-0000-0000-000000000101',
  '2026-07-26T01:40:00Z', '2026-07-26T01:50:00Z',
  'Approve the exact external U02 environment attestation.', 'PASS'
);
insert into scaler.approval_votes values
  ('d2460000-0000-0000-0000-000000000001', 'd2450000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-26T01:45:00Z', 'CEO approves the external environment attestation.'),
  ('d2460000-0000-0000-0000-000000000002', 'd2450000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-26T01:46:00Z', 'CTO approves the external environment attestation.'),
  ('d2460000-0000-0000-0000-000000000003', 'd2450000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
   '2026-07-26T01:47:00Z', 'Security owns the external environment attestation.');

do $$
declare substitution_blocked boolean := false;
begin
  begin
    insert into scaler.evidence_environment_attestations
    select
      'e2100000-0000-0000-0000-000000000001',
      'u02_backup_readiness', 'supabase_project',
      'u02_closure_evidence', evidence.u02_closure_evidence_id,
      evidence.evidence_hash,
      'post-vote-substituted-provider',
      'supabase://hdqqfodlmiratsgohaft/backups/u02-acceptance-probe',
      repeat('1', 64), evidence.evaluated_at,
      'd2450000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000003',
      '2026-07-26T01:51:00Z',
      'Acceptance-only simulation of a separately approved external provider attestation.'
    from scaler.u02_closure_evidence evidence
    where evidence.u02_closure_evidence_id = 'd2400000-0000-0000-0000-000000000001';
  exception when insufficient_privilege then substitution_blocked := true;
  end;
  if not substitution_blocked then
    raise exception 'post-vote initial attestation substitution was accepted';
  end if;
end;
$$;

insert into scaler.evidence_environment_attestations
select
  'e2100000-0000-0000-0000-000000000001',
  'u02_backup_readiness', 'supabase_project',
  'u02_closure_evidence', evidence.u02_closure_evidence_id, evidence.evidence_hash,
  'supabase', 'supabase://hdqqfodlmiratsgohaft/backups/u02-acceptance-probe', repeat('1', 64),
  evidence.evaluated_at, 'd2450000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003', '2026-07-26T01:51:00Z',
  'Acceptance-only simulation of a separately approved external provider attestation.'
from scaler.u02_closure_evidence evidence
where evidence.u02_closure_evidence_id = 'd2400000-0000-0000-0000-000000000001';

do $$
declare unattested_blocked boolean := false;
begin
  begin
    insert into scaler.evidence_records (
      evidence_record_id, evidence_kind, evidence_class, evidence_environment,
      source_relation, source_record_id, artifact_hash, source_commit_sha,
      governance_eligible, supersedes_evidence_record_id,
      recorded_by_actor_id, recorded_at, rationale
    )
    select
      'e2000000-0000-0000-0000-000000000010',
      'u02_backup_readiness', 'observed', 'supabase_project',
      'u02_closure_evidence', evidence.u02_closure_evidence_id, evidence.evidence_hash,
      repeat('9', 40), true, 'e1000000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000001', '2026-07-26T02:00:00Z',
      'Governance-eligible evidence without an attestation must be rejected.'
    from scaler.u02_closure_evidence evidence
    where evidence.u02_closure_evidence_id = 'd2400000-0000-0000-0000-000000000001';
  exception when sqlstate '42501' then unattested_blocked := true;
  end;
  if not unattested_blocked then
    raise exception 'unattested observed evidence became governance eligible';
  end if;
end;
$$;

insert into scaler.evidence_records (
  evidence_record_id, evidence_kind, evidence_class, evidence_environment,
  source_relation, source_record_id, artifact_hash, source_commit_sha,
  governance_eligible, supersedes_evidence_record_id, environment_attestation_id,
  recorded_by_actor_id, recorded_at, rationale
)
select
  'e2000000-0000-0000-0000-000000000001',
  'u02_backup_readiness', 'observed', 'supabase_project',
  'u02_closure_evidence', evidence.u02_closure_evidence_id, evidence.evidence_hash,
  repeat('a', 40), true, 'e1000000-0000-0000-0000-000000000001',
  'e2100000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001', '2026-07-26T02:01:00Z',
  'Acceptance transaction proves an observed record can replace the ineligible synthetic U02 leaf.'
from scaler.u02_closure_evidence evidence
where evidence.u02_closure_evidence_id = 'd2400000-0000-0000-0000-000000000001';

insert into scaler.governance_transitions values (
  'd2500000-0000-0000-0000-000000000001', 'UnknownSlot:U02', 'open', 'closed',
  '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001',
   'd2500000-0000-0000-0000-000000000101', '2026-07-26T02:02:00Z',
   '2026-07-26T02:05:00Z', 'Close U02 with approved policy and observed backup evidence.', 'PASS'
);
insert into scaler.approval_votes values
  ('d2510000-0000-0000-0000-000000000001', 'd2500000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['owner'],
   '2026-07-26T02:03:00Z', 'CEO owns U02 closure.'),
  ('d2510000-0000-0000-0000-000000000002', 'd2500000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cross_representative'],
   '2026-07-26T02:04:00Z', 'CTO cross-approves U02 closure.');

insert into scaler.production_restore_unknown_slot_decisions (
  unknown_slot_decision_id, unknown_slot_key, slot_status, predecessor_decision_id,
  owner_actor_id, decided_by_actor_id, decision_evidence_hash, rationale, effective_at,
  governance_transition_id, evidence_ref, evidence_id
)
select
  'd2520000-0000-0000-0000-000000000001', 'U02', 'closed',
  'a7500000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001', evidence.evidence_hash,
  'Acceptance-only U02 closure inside a rolled-back transaction.',
  '2026-07-26T02:06:00Z', 'd2500000-0000-0000-0000-000000000001',
  'U02ClosureEvidence', evidence.u02_closure_evidence_id
from scaler.u02_closure_evidence evidence
where evidence.u02_closure_evidence_id = 'd2400000-0000-0000-0000-000000000001';

insert into scaler.governance_transitions values (
  'd3000000-0000-0000-0000-000000000001',
  'RecoveryObjective:d3100000-0000-0000-0000-000000000001', 'proposed', 'approved',
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000002',
  'd3000000-0000-0000-0000-000000000101', '2026-07-26T02:00:00Z',
  '2026-07-26T02:10:00Z', 'Approve recovery objectives for U03 acceptance.', 'PASS'
);
insert into scaler.approval_votes values
  ('d3010000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['owner'],
   '2026-07-26T02:05:00Z', 'CTO owns recovery objectives.'),
  ('d3010000-0000-0000-0000-000000000002', 'd3000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['cross_representative'],
   '2026-07-26T02:06:00Z', 'CEO cross-approves recovery objectives.');

insert into scaler.recovery_objective_versions values (
  'd3100000-0000-0000-0000-000000000001', 'acceptance-rpo-rto-v1',
  'd3000000-0000-0000-0000-000000000001', 120, 120, repeat('5', 64),
  '2026-07-26T02:10:00Z', '00000000-0000-0000-0000-000000000002', null
);

insert into scaler.recovery_drill_runs values
  ('d3200000-0000-0000-0000-000000000001',
   'd3100000-0000-0000-0000-000000000001', 'recovery-project-a',
   'backup://logical/acceptance-a', '2026-07-01T00:00:00Z',
   '2026-07-01T00:30:00Z', '2026-07-01T01:00:00Z', 30, 30,
   repeat('6', 64), repeat('6', 64), repeat('7', 64), repeat('7', 64),
   repeat('8', 64), repeat('8', 64), 12, 12, true, true, true, true, 'succeeded',
   '00000000-0000-0000-0000-000000000002', repeat('9', 64)),
  ('d3200000-0000-0000-0000-000000000002',
   'd3100000-0000-0000-0000-000000000001', 'recovery-project-b',
   'backup://logical/acceptance-b', '2026-07-15T00:00:00Z',
   '2026-07-15T00:20:00Z', '2026-07-15T00:50:00Z', 20, 30,
   repeat('a', 64), repeat('a', 64), repeat('b', 64), repeat('b', 64),
   repeat('c', 64), repeat('c', 64), 13, 13, true, true, true, true, 'succeeded',
   '00000000-0000-0000-0000-000000000002', repeat('d', 64));

insert into scaler.recovery_closure_evidence values (
  'd3300000-0000-0000-0000-000000000001',
  'd3100000-0000-0000-0000-000000000001',
  'd3200000-0000-0000-0000-000000000001',
  'd3200000-0000-0000-0000-000000000002',
  '2026-07-26T02:20:00Z',
  scaler.recovery_closure_evidence_hash(
    'd3100000-0000-0000-0000-000000000001',
    'd3200000-0000-0000-0000-000000000001',
    'd3200000-0000-0000-0000-000000000002'
  ),
  '00000000-0000-0000-0000-000000000001'
);

insert into scaler.governance_transitions values (
  'd3350000-0000-0000-0000-000000000001',
  scaler.evidence_environment_attestation_target_ref(
    'e2100000-0000-0000-0000-000000000002',
    'u03_recovery_readiness', 'isolated_recovery',
    'recovery_closure_evidence',
    'd3300000-0000-0000-0000-000000000001',
    scaler.recovery_closure_evidence_hash(
      'd3100000-0000-0000-0000-000000000001',
      'd3200000-0000-0000-0000-000000000001',
      'd3200000-0000-0000-0000-000000000002'
    ),
    'independent-recovery-runner',
    'external://recovery/u03-acceptance-probe', repeat('2', 64),
    '2026-07-26T02:20:00Z',
    'd3350000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000003',
    '2026-07-26T02:20:30Z',
    'Acceptance-only simulation of a separately approved recovery-runner attestation.'
  ),
  'proposed', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'd3350000-0000-0000-0000-000000000101',
  '2026-07-26T02:20:05Z', '2026-07-26T02:20:20Z',
  'Approve the exact external U03 recovery attestation.', 'PASS'
);
insert into scaler.approval_votes values
  ('d3360000-0000-0000-0000-000000000001', 'd3350000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-26T02:20:10Z', 'CEO approves the recovery environment attestation.'),
  ('d3360000-0000-0000-0000-000000000002', 'd3350000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-26T02:20:12Z', 'CTO approves the recovery environment attestation.'),
  ('d3360000-0000-0000-0000-000000000003', 'd3350000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
   '2026-07-26T02:20:14Z', 'Security owns the recovery environment attestation.');

insert into scaler.evidence_environment_attestations
select
  'e2100000-0000-0000-0000-000000000002',
  'u03_recovery_readiness', 'isolated_recovery',
  'recovery_closure_evidence', evidence.recovery_closure_evidence_id, evidence.evidence_hash,
  'independent-recovery-runner', 'external://recovery/u03-acceptance-probe', repeat('2', 64),
  evidence.evaluated_at, 'd3350000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003', '2026-07-26T02:20:30Z',
  'Acceptance-only simulation of a separately approved recovery-runner attestation.'
from scaler.recovery_closure_evidence evidence
where evidence.recovery_closure_evidence_id = 'd3300000-0000-0000-0000-000000000001';

insert into scaler.evidence_records (
  evidence_record_id, evidence_kind, evidence_class, evidence_environment,
  source_relation, source_record_id, artifact_hash, source_commit_sha,
  governance_eligible, supersedes_evidence_record_id, environment_attestation_id,
  recorded_by_actor_id, recorded_at, rationale
)
select
  'e2000000-0000-0000-0000-000000000002',
  'u03_recovery_readiness', 'observed', 'isolated_recovery',
  'recovery_closure_evidence', evidence.recovery_closure_evidence_id, evidence.evidence_hash,
  repeat('b', 40), true, 'e1000000-0000-0000-0000-000000000002',
  'e2100000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000002', '2026-07-26T02:21:00Z',
  'Acceptance transaction proves observed recovery evidence can replace the ineligible synthetic U03 leaf.'
from scaler.recovery_closure_evidence evidence
where evidence.recovery_closure_evidence_id = 'd3300000-0000-0000-0000-000000000001';

insert into scaler.governance_transitions values (
  'd3400000-0000-0000-0000-000000000001', 'UnknownSlot:U03', 'open', 'closed',
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000002',
  'd3400000-0000-0000-0000-000000000101', '2026-07-26T02:21:00Z',
  '2026-07-26T02:25:00Z', 'Close U03 with two observed full-stack recovery drills.', 'PASS'
);
insert into scaler.approval_votes values
  ('d3410000-0000-0000-0000-000000000001', 'd3400000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['owner'],
   '2026-07-26T02:23:00Z', 'CTO owns U03 closure.'),
  ('d3410000-0000-0000-0000-000000000002', 'd3400000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['cross_representative'],
   '2026-07-26T02:24:00Z', 'CEO cross-approves U03 closure.');

insert into scaler.production_restore_unknown_slot_decisions (
  unknown_slot_decision_id, unknown_slot_key, slot_status, predecessor_decision_id,
  owner_actor_id, decided_by_actor_id, decision_evidence_hash, rationale, effective_at,
  governance_transition_id, evidence_ref, evidence_id
)
select
  'd3420000-0000-0000-0000-000000000001', 'U03', 'closed',
  'a7500000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000002', evidence.evidence_hash,
  'Acceptance-only U03 closure inside a rolled-back transaction.',
  '2026-07-26T02:26:00Z', 'd3400000-0000-0000-0000-000000000001',
  'RecoveryClosureEvidence', evidence.recovery_closure_evidence_id
from scaler.recovery_closure_evidence evidence
where evidence.recovery_closure_evidence_id = 'd3300000-0000-0000-0000-000000000001';

do $$
begin
  if scaler.current_production_restore_policy_outcome() <> 'ALLOW' then
    raise exception 'validated U02 and U03 closures did not open the restore policy gate';
  end if;
end;
$$;

do $$
declare
  approved_package text;
  stage_execution_id uuid;
  stage_executed_at timestamptz;
  reuse_blocked boolean := false;
  expiry_blocked boolean := false;
  mismatched_project_blocked boolean := false;
  request_time timestamptz := clock_timestamp();
begin
  approved_package := scaler.canonical_export_package();
  insert into scaler.production_restore_requests (
    restore_request_id, canonical_package_hash, ledger_hash, manifest_hash,
    target_schema, target_environment, target_project_ref,
    requested_by_actor_id, requested_at, expires_at, rationale
  ) values (
    'd3500000-0000-0000-0000-000000000001',
    scaler.canonical_export_sha256(approved_package),
    approved_package::jsonb -> 'manifest' ->> 'ledger_hash',
    approved_package::jsonb ->> 'manifest_hash',
    'scaler_restore_runtime_governance', 'production', 'hdqqfodlmiratsgohaft',
    '00000000-0000-0000-0000-000000000002',
    request_time, request_time + interval '30 minutes',
    'Acceptance-only approved one-time restore.'
  );
  insert into scaler.production_restore_request_approvals values
    ('d3510000-0000-0000-0000-000000000001', 'd3500000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000001', request_time, 'CEO approval.'),
    ('d3510000-0000-0000-0000-000000000002', 'd3500000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000002', request_time, 'CTO approval.');
  stage_execution_id := scaler.stage_production_restore_request(
    'd3500000-0000-0000-0000-000000000001', approved_package,
    '00000000-0000-0000-0000-000000000002'
  );
  select execution.executed_at into strict stage_executed_at
  from scaler.production_restore_executions execution
  where execution.restore_execution_id = stage_execution_id;
  if stage_execution_id is null or to_regnamespace('scaler_restore_runtime_governance') is null then
    raise exception 'approved one-time restore staging did not create the isolated target';
  end if;
  begin
    perform scaler.stage_production_restore_request(
      'd3500000-0000-0000-0000-000000000001', approved_package,
      '00000000-0000-0000-0000-000000000002'
    );
  exception when sqlstate '55000' then reuse_blocked := true;
  end;
  if not reuse_blocked then
    raise exception 'one-time restore staging approval was reusable';
  end if;

  insert into scaler.governance_transitions values (
    'd3520000-0000-0000-0000-000000000001',
    scaler.evidence_environment_attestation_target_ref(
      'e2200000-0000-0000-0000-000000000001',
      'production_restore_execution', 'production',
      'production_restore_executions', stage_execution_id,
      scaler.canonical_export_sha256(approved_package),
      'supabase',
      'supabase://hdqqfodlmiratsgohaft/restore-staging/acceptance-probe',
      repeat('4', 64), stage_executed_at,
      'd3520000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000003',
      request_time + interval '4 minutes 30 seconds',
      'Acceptance-only simulation of independent staged package verification.'
    ),
    'proposed', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'd3520000-0000-0000-0000-000000000101',
    request_time + interval '1 minute', request_time + interval '4 minutes',
    'Approve external staging verification before production cutover.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('d3530000-0000-0000-0000-000000000001', 'd3520000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     request_time + interval '2 minutes', 'CEO approves the staged package attestation.'),
    ('d3530000-0000-0000-0000-000000000002', 'd3520000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     request_time + interval '3 minutes', 'CTO approves the staged package attestation.'),
    ('d3530000-0000-0000-0000-000000000003', 'd3520000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
     request_time + interval '3 minutes 30 seconds', 'Security owns the staged package attestation.');
  insert into scaler.evidence_environment_attestations
  select
    'e2200000-0000-0000-0000-000000000001',
    'production_restore_execution', 'production',
    'production_restore_executions', staged.restore_execution_id,
    staged.canonical_package_hash,
    'supabase', 'supabase://hdqqfodlmiratsgohaft/restore-staging/acceptance-probe', repeat('4', 64),
    staged.executed_at, 'd3520000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000003',
    request_time + interval '4 minutes 30 seconds',
    'Acceptance-only simulation of independent staged package verification.'
  from scaler.production_restore_executions staged
  where staged.restore_execution_id = stage_execution_id;

  begin
    insert into scaler.production_restore_cutover_authorizations values (
      'd3540000-0000-0000-0000-000000000002', stage_execution_id,
      'wrong-project-ref', 'production', 'supabase_platform_restore',
      'e2200000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000002',
      request_time + interval '5 minutes', request_time + interval '20 minutes',
      'The target project differs from the approved request and must fail.'
    );
  exception when sqlstate '22000' then mismatched_project_blocked := true;
  end;
  if not mismatched_project_blocked then
    raise exception 'cutover target project was not bound to the approved restore request';
  end if;

  insert into scaler.production_restore_cutover_authorizations values (
    'd3540000-0000-0000-0000-000000000001', stage_execution_id,
    'hdqqfodlmiratsgohaft', 'production', 'supabase_platform_restore',
    'e2200000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000002',
    request_time + interval '5 minutes', request_time + interval '20 minutes',
    'Authorize one externally executed production cutover after isolated staging.'
  );

  insert into scaler.production_restore_cutover_executions values (
    'd3550000-0000-0000-0000-000000000001',
    'd3540000-0000-0000-0000-000000000001',
    'supabase://operations/acceptance-cutover-1',
    '00000000-0000-0000-0000-000000000002',
    request_time + interval '6 minutes', request_time + interval '7 minutes',
    scaler.canonical_export_sha256(approved_package),
    approved_package::jsonb -> 'manifest' ->> 'ledger_hash',
    approved_package::jsonb ->> 'manifest_hash',
    'e2200000-0000-0000-0000-000000000002', 'PASS'
  );

  insert into scaler.governance_transitions values (
    'd3560000-0000-0000-0000-000000000001',
    scaler.evidence_environment_attestation_target_ref(
      'e2200000-0000-0000-0000-000000000002',
      'production_restore_execution', 'production',
      'production_restore_cutover_executions',
      'd3550000-0000-0000-0000-000000000001',
      scaler.canonical_export_sha256(approved_package),
      'supabase',
      'supabase://hdqqfodlmiratsgohaft/restore-cutover/acceptance-probe',
      repeat('5', 64), request_time + interval '7 minutes',
      'd3560000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000003',
      request_time + interval '8 minutes 10 seconds',
      'Acceptance-only simulation of independent post-cutover verification.'
    ),
    'proposed', 'approved',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000003',
    'd3560000-0000-0000-0000-000000000101',
    request_time + interval '7 minutes 10 seconds', request_time + interval '8 minutes',
    'Approve the exact post-cutover external verification.', 'PASS'
  );
  insert into scaler.approval_votes values
    ('d3570000-0000-0000-0000-000000000001', 'd3560000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
     request_time + interval '7 minutes 20 seconds', 'CEO approves the cutover verification.'),
    ('d3570000-0000-0000-0000-000000000002', 'd3560000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
     request_time + interval '7 minutes 30 seconds', 'CTO approves the cutover verification.'),
    ('d3570000-0000-0000-0000-000000000003', 'd3560000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
     request_time + interval '7 minutes 40 seconds', 'Security owns the cutover verification.');
  insert into scaler.evidence_environment_attestations values (
    'e2200000-0000-0000-0000-000000000002',
    'production_restore_execution', 'production',
    'production_restore_cutover_executions',
    'd3550000-0000-0000-0000-000000000001',
    scaler.canonical_export_sha256(approved_package),
    'supabase', 'supabase://hdqqfodlmiratsgohaft/restore-cutover/acceptance-probe', repeat('5', 64),
    request_time + interval '7 minutes',
    'd3560000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000003',
    request_time + interval '8 minutes 10 seconds',
    'Acceptance-only simulation of independent post-cutover verification.'
  );

  insert into scaler.production_restore_requests (
    restore_request_id, canonical_package_hash, ledger_hash, manifest_hash,
    target_schema, target_environment, target_project_ref,
    requested_by_actor_id, requested_at, expires_at, rationale
  ) values (
    'd3500000-0000-0000-0000-000000000002',
    scaler.canonical_export_sha256(approved_package),
    approved_package::jsonb -> 'manifest' ->> 'ledger_hash',
    approved_package::jsonb ->> 'manifest_hash',
    'scaler_restore_expired_probe', 'production', 'hdqqfodlmiratsgohaft',
    '00000000-0000-0000-0000-000000000002',
    request_time - interval '1 hour', request_time - interval '30 minutes',
    'Acceptance-only expired restore request.'
  );
  insert into scaler.production_restore_request_approvals values
    ('d3510000-0000-0000-0000-000000000003', 'd3500000-0000-0000-0000-000000000002',
     '00000000-0000-0000-0000-000000000001', request_time - interval '45 minutes', 'CEO approval.'),
    ('d3510000-0000-0000-0000-000000000004', 'd3500000-0000-0000-0000-000000000002',
     '00000000-0000-0000-0000-000000000002', request_time - interval '44 minutes', 'CTO approval.');
  begin
    perform scaler.stage_production_restore_request(
      'd3500000-0000-0000-0000-000000000002', approved_package,
      '00000000-0000-0000-0000-000000000002'
    );
  exception when sqlstate '55000' then expiry_blocked := true;
  end;
  if not expiry_blocked or to_regnamespace('scaler_restore_expired_probe') is not null then
    raise exception 'expired production restore request was executable';
  end if;
end;
$$;

set constraints production_restore_cutover_verification_attestation_fk,
  production_restore_cutover_executions_validate immediate;

insert into scaler.governance_transitions values (
  'd4000000-0000-0000-0000-000000000001',
  'DreamingPolicy:d4100000-0000-0000-0000-000000000001', 'proposed', 'approved',
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000002',
  'd4000000-0000-0000-0000-000000000101', '2026-05-31T00:00:00Z',
  '2026-05-31T00:10:00Z', 'Approve Dreaming D1 evidence thresholds.', 'PASS'
);
insert into scaler.approval_votes values
  ('d4010000-0000-0000-0000-000000000001', 'd4000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-05-31T00:05:00Z', 'CEO approval.'),
  ('d4010000-0000-0000-0000-000000000002', 'd4000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-05-31T00:06:00Z', 'CTO approval.'),
  ('d4010000-0000-0000-0000-000000000003', 'd4000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
   '2026-05-31T00:07:00Z', 'Security approval.');

insert into scaler.dreaming_policy_versions values (
  'd4100000-0000-0000-0000-000000000001', 'dreaming-d1-v1',
  'd4000000-0000-0000-0000-000000000001', repeat('e', 64),
  4, 8, 50, 0.02, 0, 4, 1,
  '2026-05-31T00:10:00Z', '00000000-0000-0000-0000-000000000002', null
);

insert into scaler.dreaming_runtime_runs
select scaler.fixture_uuid('dreaming-run:' || ordinal),
  'd4100000-0000-0000-0000-000000000001', 'shadow', 'production',
  '2026-06-01T00:00:00Z'::timestamptz + ordinal * interval '3 days',
  '2026-06-01T00:05:00Z'::timestamptz + ordinal * interval '3 days',
  '00000000-0000-0000-0000-000000000010', 'succeeded',
  encode(extensions.digest(convert_to('dreaming-run:' || ordinal, 'UTF8'), 'sha256'), 'hex')
from generate_series(1, 8) ordinal;

insert into scaler.dreaming_proposed_actions
select scaler.fixture_uuid('dreaming-action:' || ordinal),
  scaler.fixture_uuid('dreaming-run:' || (((ordinal - 1) % 8) + 1)),
  'trim_redundant_projection', 'Candidate:' || ordinal, 'derived_candidate',
  40, false, false, false, false, false, true, 'HOLD', false, 0,
  encode(extensions.digest(convert_to('dreaming-payload:' || ordinal, 'UTF8'), 'sha256'), 'hex'),
  '2026-06-01T00:06:00Z'::timestamptz + (((ordinal - 1) % 8) + 1) * interval '3 days',
  'Acceptance-only shadow proposal.'
from generate_series(1, 50) ordinal;

insert into scaler.dreaming_human_reviews
select scaler.fixture_uuid('dreaming-review:' || ordinal),
  scaler.fixture_uuid('dreaming-action:' || ordinal),
  case when ordinal % 2 = 0
    then '00000000-0000-0000-0000-000000000001'::uuid
    else '00000000-0000-0000-0000-000000000002'::uuid end,
  'correct', '2026-06-27T00:00:00Z', 'Human accepted the shadow proposal.'
from generate_series(1, 50) ordinal;

insert into scaler.dreaming_rollback_attempts
select scaler.fixture_uuid('dreaming-rollback:' || ordinal),
  scaler.fixture_uuid('dreaming-action:' || ordinal),
  '2026-06-27T01:00:00Z'::timestamptz + ordinal * interval '1 minute', true,
  encode(extensions.digest(convert_to('rollback-state:' || ordinal, 'UTF8'), 'sha256'), 'hex'),
  encode(extensions.digest(convert_to('rollback-state:' || ordinal, 'UTF8'), 'sha256'), 'hex'),
  '00000000-0000-0000-0000-000000000002',
  encode(extensions.digest(convert_to('rollback-evidence:' || ordinal, 'UTF8'), 'sha256'), 'hex')
from generate_series(1, 4) ordinal;

insert into scaler.dreaming_metric_windows values (
  'd4200000-0000-0000-0000-000000000001',
  'd4100000-0000-0000-0000-000000000001',
  '2026-06-01T00:00:00Z', '2026-06-29T00:00:00Z',
  4, 8, 50, 50, 0, 0, 0, 4, 4, 1,
  '2026-06-29T00:10:00Z', '00000000-0000-0000-0000-000000000002'
);

insert into scaler.governance_transitions values (
  'd4250000-0000-0000-0000-000000000001',
  scaler.evidence_environment_attestation_target_ref(
    'e2100000-0000-0000-0000-000000000003',
    'u04_dreaming_readiness', 'production', 'dreaming_metric_windows',
    'd4200000-0000-0000-0000-000000000001',
    scaler.dreaming_metric_window_evidence_hash(
      'd4200000-0000-0000-0000-000000000001'
    ),
    'production-observer', 'external://dreaming/u04-acceptance-probe',
    repeat('3', 64), '2026-06-29T00:10:00Z',
    'd4250000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000003',
    '2026-07-26T02:29:30Z',
    'Acceptance-only simulation of a separately approved production observer attestation.'
  ),
  'proposed', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'd4250000-0000-0000-0000-000000000101',
  '2026-07-26T02:20:00Z', '2026-07-26T02:29:00Z',
  'Approve the exact external U04 production attestation.', 'PASS'
);
insert into scaler.approval_votes values
  ('d4260000-0000-0000-0000-000000000001', 'd4250000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-26T02:25:00Z', 'CEO approves the production Dreaming attestation.'),
  ('d4260000-0000-0000-0000-000000000002', 'd4250000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-26T02:26:00Z', 'CTO approves the production Dreaming attestation.'),
  ('d4260000-0000-0000-0000-000000000003', 'd4250000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
   '2026-07-26T02:27:00Z', 'Security owns the production Dreaming attestation.');

insert into scaler.evidence_environment_attestations values (
  'e2100000-0000-0000-0000-000000000003',
  'u04_dreaming_readiness', 'production',
  'dreaming_metric_windows', 'd4200000-0000-0000-0000-000000000001',
  scaler.dreaming_metric_window_evidence_hash('d4200000-0000-0000-0000-000000000001'),
  'production-observer', 'external://dreaming/u04-acceptance-probe', repeat('3', 64),
  '2026-06-29T00:10:00Z', 'd4250000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000003', '2026-07-26T02:29:30Z',
  'Acceptance-only simulation of a separately approved production observer attestation.'
);

insert into scaler.evidence_records (
  evidence_record_id, evidence_kind, evidence_class, evidence_environment,
  source_relation, source_record_id, artifact_hash, source_commit_sha,
  governance_eligible, supersedes_evidence_record_id, environment_attestation_id,
  recorded_by_actor_id, recorded_at, rationale
) values (
  'e2000000-0000-0000-0000-000000000003',
  'u04_dreaming_readiness', 'observed', 'production',
  'dreaming_metric_windows', 'd4200000-0000-0000-0000-000000000001',
  scaler.dreaming_metric_window_evidence_hash('d4200000-0000-0000-0000-000000000001'),
  repeat('c', 40), true, 'e1000000-0000-0000-0000-000000000003',
  'e2100000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003', '2026-07-26T02:30:00Z',
  'Acceptance transaction proves observed Dreaming metrics can replace the ineligible synthetic U04 leaf.'
);

insert into scaler.governance_transitions values (
  'd4300000-0000-0000-0000-000000000001',
  'DreamingStage:candidate_write', 'shadow', 'candidate_write',
  '00000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000002',
  'd4300000-0000-0000-0000-000000000101', '2026-07-26T02:31:00Z',
  '2026-07-26T02:40:00Z', 'Promote only to D1 candidate-write.', 'PASS'
);
insert into scaler.approval_votes values
  ('d4310000-0000-0000-0000-000000000001', 'd4300000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-26T02:35:00Z', 'CEO approval.'),
  ('d4310000-0000-0000-0000-000000000002', 'd4300000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-26T02:36:00Z', 'CTO approval.'),
  ('d4310000-0000-0000-0000-000000000003', 'd4300000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000003', 'security_lead', 'approve', array['security'],
   '2026-07-26T02:37:00Z', 'Security approval.');

insert into scaler.dreaming_stage_transitions values (
  'd4320000-0000-0000-0000-000000000001',
  'd4100000-0000-0000-0000-000000000001',
  'd4200000-0000-0000-0000-000000000001',
  'd4300000-0000-0000-0000-000000000001',
  'shadow', 'candidate_write', '2026-07-26T02:40:00Z',
  'Four observed weeks satisfy D1; official knowledge remains human-only.'
);

insert into scaler.dreaming_runtime_runs values (
  'd4400000-0000-0000-0000-000000000001',
  'd4100000-0000-0000-0000-000000000001', 'candidate_write', 'production',
  '2026-07-26T02:41:00Z', '2026-07-26T02:46:00Z',
  '00000000-0000-0000-0000-000000000010', 'succeeded', repeat('f', 64)
);
insert into scaler.dreaming_proposed_actions values (
  'd4410000-0000-0000-0000-000000000001',
  'd4400000-0000-0000-0000-000000000001', 'normalize_derived_metadata',
  'Candidate:D1', 'derived_candidate', 60, false, false, false, false, false,
  true, 'REPAIR', true, 0, repeat('0', 64), '2026-07-26T02:45:00Z',
  'D1 writes only an eligible derived candidate.'
);

do $$
declare rejection_count integer := 0;
begin
  if scaler.current_dreaming_stage() <> 'candidate_write' then
    raise exception 'valid four-week D1 evidence did not open candidate_write';
  end if;
  begin
    insert into scaler.dreaming_proposed_actions values (
      'd4410000-0000-0000-0000-000000000002',
      'd4400000-0000-0000-0000-000000000001', 'normalize_derived_metadata',
      'Official:unsafe', 'official', 90, false, false, false, false, false,
      false, 'REPAIR', true, 0, repeat('1', 64), '2026-07-26T02:45:30Z',
      'This must be rejected.'
    );
  exception when sqlstate '55000' then rejection_count := rejection_count + 1;
  end;
  begin
    insert into scaler.dreaming_proposed_actions values (
      'd4410000-0000-0000-0000-000000000003',
      'd4400000-0000-0000-0000-000000000001', 'normalize_derived_metadata',
      'Official:mutation', 'derived_candidate', 60, false, false, false, false, false,
      true, 'REPAIR', true, 1, repeat('2', 64), '2026-07-26T02:45:31Z',
      'Official mutation count must stay zero.'
    );
  exception when check_violation then rejection_count := rejection_count + 1;
  end;
  if rejection_count <> 2 then
    raise exception 'D1 exceeded candidate-only or zero-official-mutation boundaries';
  end if;
end;
$$;

insert into scaler.dreaming_metric_windows values (
  'd4200000-0000-0000-0000-000000000002',
  'd4100000-0000-0000-0000-000000000001',
  '2026-07-01T00:00:00Z', '2026-07-29T00:00:00Z',
  4, 0, 0, 0, 0, 0, 0, 0, 0, 0,
  '2026-07-29T00:10:00Z', '00000000-0000-0000-0000-000000000002'
);

do $$
declare stage_blocked boolean := false;
begin
  if scaler.current_dreaming_stage() <> 'shadow' then
    raise exception 'failed latest Dreaming metric window did not automatically fail down to shadow';
  end if;
  begin
    insert into scaler.dreaming_runtime_runs values (
      'd4400000-0000-0000-0000-000000000002',
      'd4100000-0000-0000-0000-000000000001', 'candidate_write', 'production',
      '2026-07-30T00:00:00Z', '2026-07-30T00:05:00Z',
      '00000000-0000-0000-0000-000000000010', 'succeeded', repeat('3', 64)
    );
  exception when sqlstate '55000' then stage_blocked := true;
  end;
  if not stage_blocked then
    raise exception 'candidate-write continued after Dreaming automatic fail-down';
  end if;
end;
$$;

do $$
declare
  attestation_id uuid;
begin
  select environment_attestation_id into strict attestation_id
  from scaler.evidence_environment_attestations
  order by environment_attestation_id
  limit 1;
  begin
    update scaler.evidence_environment_attestations
    set external_provider = 'post-approval-substitution'
    where environment_attestation_id = attestation_id;
    raise exception 'approved external attestation content was mutable';
  exception when sqlstate '55000' then null;
  end;
end;
$$;

insert into scaler.actor_auth_bindings values
  ('e5000000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-000000000001',
   'e5000000-0000-0000-0000-000000000101', 'supabase_auth',
   '2026-01-01T00:00:00Z', '2027-01-01T00:00:00Z',
   '00000000-0000-0000-0000-000000000003', repeat('1', 64),
   'Acceptance-only CEO authentication binding; rolled back.'),
  ('e5000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002',
   'e5000000-0000-0000-0000-000000000102', 'supabase_auth',
   '2026-01-01T00:00:00Z', '2027-01-01T00:00:00Z',
   '00000000-0000-0000-0000-000000000003', repeat('2', 64),
   'Acceptance-only CTO authentication binding; rolled back.'),
  ('e5000000-0000-0000-0000-000000000003',
   '00000000-0000-0000-0000-000000000003',
   'e5000000-0000-0000-0000-000000000103', 'supabase_auth',
   '2026-01-01T00:00:00Z', '2027-01-01T00:00:00Z',
   '00000000-0000-0000-0000-000000000003', repeat('3', 64),
   'Acceptance-only security authentication binding; rolled back.');

insert into scaler.governance_transitions values (
  'e5000000-0000-0000-0000-000000000201',
  'AuthenticatedActorBinding:adversarial', 'candidate', 'proposed',
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000001',
  'e5000000-0000-0000-0000-000000000301',
  '2026-07-26T03:00:00Z', null,
  'Acceptance-only authentication identity mismatch probe.', 'HOLD'
);

select set_config('scaler.acceptance_actor_binding_mode', 'enforce', true);
select set_config(
  'request.jwt.claims',
  '{"role":"authenticated","sub":"e5000000-0000-0000-0000-000000000101"}',
  true
);

do $$
begin
  begin
    insert into scaler.approval_votes values (
      'e5000000-0000-0000-0000-000000000401',
      'e5000000-0000-0000-0000-000000000201',
      '00000000-0000-0000-0000-000000000002', 'cto', 'approve',
      array['authenticated_actor_binding'], '2026-07-26T03:01:00Z',
      'Caller is authenticated as CEO but attempts to write a CTO vote.'
    );
    raise exception 'caller-supplied approval actor bypassed Supabase Auth binding';
  exception when insufficient_privilege then null;
  end;
end;
$$;

insert into scaler.approval_votes values (
  'e5000000-0000-0000-0000-000000000402',
  'e5000000-0000-0000-0000-000000000201',
  '00000000-0000-0000-0000-000000000001', 'ceo', 'approve',
  array['authenticated_actor_binding'], '2026-07-26T03:02:00Z',
  'Authenticated CEO writes only the matching CEO vote.'
);

select set_config('request.jwt.claims', '', true);
select set_config('scaler.acceptance_actor_binding_mode', 'fixture', true);

do $$
declare
  runtime_tables text[] := array[
    'actor_auth_bindings',
    'production_restore_requests', 'production_restore_request_approvals',
    'production_restore_executions', 'production_restore_cutover_authorizations',
    'production_restore_cutover_executions',
    'retention_policy_versions', 'retention_rules',
    'legal_holds', 'storage_backup_policy_versions', 'storage_backup_runs',
    'u02_closure_evidence', 'recovery_objective_versions', 'recovery_drill_runs',
    'recovery_closure_evidence', 'dreaming_policy_versions', 'dreaming_runtime_runs',
    'dreaming_proposed_actions', 'dreaming_human_reviews',
    'dreaming_rollback_attempts', 'dreaming_metric_windows', 'dreaming_stage_transitions',
    'evidence_records', 'evidence_environment_attestations'
  ];
  missing_rls integer;
  public_table_access integer;
  public_definer_execution integer;
  missing_fk_indexes integer;
  missing_append_only integer;
begin
  select count(*) into missing_rls
  from pg_class relation
  join pg_namespace namespace on namespace.oid = relation.relnamespace
  where namespace.nspname = 'scaler'
    and relation.relname = any(runtime_tables)
    and not relation.relrowsecurity;
  select count(*) into public_table_access
  from unnest(runtime_tables) runtime_table(name)
  where has_table_privilege(
    'public', format('scaler.%I', runtime_table.name),
    'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'
  );
  select count(*) into public_definer_execution
  from pg_proc procedure
  join pg_namespace namespace on namespace.oid = procedure.pronamespace
  where namespace.nspname = 'scaler'
    and procedure.prosecdef
    and procedure.proname = any(array[
      'governed_transition_approved', 'validate_production_restore_unknown_slot_decision',
      'validate_production_restore_request', 'validate_production_restore_request_approval',
      'production_restore_request_approved', 'stage_production_restore_request',
      'execute_production_restore_request',
      'validate_production_restore_cutover_authorization',
      'validate_production_restore_cutover_execution',
      'validate_retention_policy_version', 'validate_storage_backup_policy_version',
      'validate_legal_hold', 'u02_closure_evidence_hash', 'validate_u02_closure_evidence',
      'validate_recovery_objective_version', 'validate_recovery_drill_run',
      'recovery_closure_evidence_hash', 'validate_recovery_closure_evidence',
      'validate_dreaming_policy_version', 'dreaming_stage_gate_outcome',
      'current_dreaming_stage', 'validate_dreaming_runtime_run',
      'validate_dreaming_proposed_action', 'validate_dreaming_human_review',
      'validate_dreaming_metric_window', 'validate_dreaming_stage_transition'
      , 'validate_evidence_record', 'validate_evidence_environment_attestation',
      'require_evidence_environment_attestation', 'current_governance_evidence_exists',
      'require_unknown_slot_governance_evidence',
      'require_dreaming_stage_governance_evidence',
      'validate_actor_auth_binding', 'current_request_auth_subject',
      'require_request_actor_binding', 'validate_authenticated_actor_write'
    ])
    and has_function_privilege('public', procedure.oid, 'EXECUTE');
  select count(*) into missing_fk_indexes
  from pg_constraint constraint_definition
  join pg_class relation on relation.oid = constraint_definition.conrelid
  join pg_namespace namespace on namespace.oid = relation.relnamespace
  where constraint_definition.contype = 'f'
    and namespace.nspname = 'scaler'
    and relation.relname = any(runtime_tables)
    and not exists (
      select 1 from pg_index index_definition
      where index_definition.indrelid = constraint_definition.conrelid
        and index_definition.indisvalid
        and constraint_definition.conkey <@ index_definition.indkey::smallint[]
    );
  select count(*) into missing_append_only
  from unnest(runtime_tables) runtime_table(name)
  where not exists (
    select 1
    from pg_trigger trigger_definition
    join pg_class relation on relation.oid = trigger_definition.tgrelid
    join pg_namespace namespace on namespace.oid = relation.relnamespace
    where namespace.nspname = 'scaler'
      and relation.relname = runtime_table.name
      and not trigger_definition.tgisinternal
      and trigger_definition.tgname like '%reject_mutation'
  );
  perform scaler.validate_export_relation_registry();
  if missing_rls <> 0
     or public_table_access <> 0
     or public_definer_execution <> 0
     or missing_fk_indexes <> 0
     or missing_append_only <> 0 then
    raise exception 'runtime security audit failed: rls=% public_tables=% public_definers=% fk_indexes=% append_only=%',
      missing_rls, public_table_access, public_definer_execution,
      missing_fk_indexes, missing_append_only;
  end if;
  if (select count(*) from scaler.evidence_records) <> 6
     or (select count(*) from scaler.evidence_records
         where evidence_class = 'synthetic_acceptance' and not governance_eligible) <> 3
     or (select count(*) from scaler.current_evidence_records
         where evidence_class = 'observed' and governance_eligible) <> 3 then
    raise exception 'synthetic-to-observed evidence replacement lineage is not exact';
  end if;
  if (select count(*) from scaler.evidence_environment_attestations) <> 5
     or (select count(*) from scaler.production_restore_cutover_authorizations) <> 1
     or (select count(*) from scaler.production_restore_cutover_executions) <> 1 then
    raise exception 'external environment attestation or production cutover ledger is not exact';
  end if;
end;
$$;

select 'PASS' as runtime_governance,
  scaler.current_production_restore_policy_outcome() as u02_u03_gate,
  scaler.current_dreaming_stage() as dreaming_fail_closed_stage,
  2 as isolated_recovery_drills,
  4 as observed_shadow_weeks,
  0 as official_knowledge_mutations,
  1 as externally_attested_cutovers;

rollback;
