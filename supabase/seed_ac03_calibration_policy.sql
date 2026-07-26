set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'e3800000-0000-0000-0000-000000000002',
  'EvaluationPolicyVersion:e3800000-0000-0000-0000-000000000001',
  'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'e3500000-0000-0000-0000-000000000010',
  '2026-07-25T06:58:00Z', '2026-07-25T06:59:00Z',
  'Freeze the deterministic raw-agreement and Fleiss-kappa calibration thresholds before holdout unsealing.',
  'PASS'
);

insert into scaler.approval_votes values
  ('e3800000-0000-0000-0000-000000000003', 'e3800000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T06:58:30Z', 'CEO approves the deterministic bounded calibration thresholds.'),
  ('e3800000-0000-0000-0000-000000000004', 'e3800000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T06:58:35Z', 'CTO verifies the 10,000-resample calculation and immutable successor.');

select scaler.freeze_calibration_policy_thresholds(
  'e3800000-0000-0000-0000-000000000001',
  'e3500000-0000-0000-0000-000000000001',
  'e3800000-0000-0000-0000-000000000002',
  '2026-07-25T07:00:00Z'
);

commit;
