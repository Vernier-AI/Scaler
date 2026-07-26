set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'e3500000-0000-0000-0000-000000000002',
  'EvaluationPolicyVersion:e3500000-0000-0000-0000-000000000001',
  'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'e3500000-0000-0000-0000-000000000010',
  '2026-07-25T06:41:00Z', '2026-07-25T06:42:00Z',
  'Resolve U07 by adopting the preregistered deterministic lower-confidence threshold in a successor policy.',
  'PASS'
);

insert into scaler.approval_votes values
  ('e3500000-0000-0000-0000-000000000003', 'e3500000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T06:41:30Z', 'CEO approves the U07 threshold and preserved calibration evidence.'),
  ('e3500000-0000-0000-0000-000000000004', 'e3500000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T06:41:35Z', 'CTO verifies the deterministic calculation and immutable successor binding.');

select scaler.resolve_u07_threshold(
  'e3500000-0000-0000-0000-000000000001',
  'e3000000-0000-0000-0000-000000000001',
  'e3400000-0000-0000-0000-000000000001',
  'e3500000-0000-0000-0000-000000000002',
  '2026-07-25T06:42:30Z',
  'U07 is resolved at the preregistered 5th-percentile lower confidence bound of 0.932.'
);

commit;
