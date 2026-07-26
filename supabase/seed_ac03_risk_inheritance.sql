set search_path = scaler, public, extensions;

begin;

insert into scaler.relationship_assertions values
  ('ab000000-0000-0000-0000-000000000001', 'ac000000-0000-0000-0000-000000000001', 1, 'risk:01:root', 'contains', 'risk:01:leaf', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000002', 'ac000000-0000-0000-0000-000000000002', 1, 'risk:02:root', 'contains', 'risk:02:leaf', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000003', 'ac000000-0000-0000-0000-000000000003', 1, 'risk:03:leaf', 'part_of', 'risk:03:root', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000004', 'ac000000-0000-0000-0000-000000000004', 1, 'risk:04:leaf', 'part_of', 'risk:04:root', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000005', 'ac000000-0000-0000-0000-000000000005', 1, 'risk:05:leaf', 'derived_from', 'risk:05:root', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000006', 'ac000000-0000-0000-0000-000000000006', 1, 'risk:06:leaf', 'derived_from', 'risk:06:root', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000007', 'ac000000-0000-0000-0000-000000000007', 1, 'risk:07:root', 'contains', 'risk:07:middle', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000008', 'ac000000-0000-0000-0000-000000000008', 1, 'risk:07:leaf', 'part_of', 'risk:07:middle', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000009', 'ac000000-0000-0000-0000-000000000009', 1, 'risk:08:root', 'contains', 'risk:08:a', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000010', 'ac000000-0000-0000-0000-000000000010', 1, 'risk:08:a', 'contains', 'risk:08:b', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000011', 'ac000000-0000-0000-0000-000000000011', 1, 'risk:08:b', 'contains', 'risk:08:root', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000012', 'ac000000-0000-0000-0000-000000000012', 1, 'risk:09:root', 'contains', 'risk:09:leaf', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T12:00:00Z', '2026-07-25T12:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000013', 'ac000000-0000-0000-0000-000000000013', 1, 'risk:10:root', 'contains', 'risk:10:a', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000014', 'ac000000-0000-0000-0000-000000000014', 1, 'risk:10:root', 'contains', 'risk:10:b', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000015', 'ac000000-0000-0000-0000-000000000015', 1, 'risk:10:a', 'contains', 'risk:10:target', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000016', 'ac000000-0000-0000-0000-000000000015', 2, 'risk:10:a', 'contains', 'risk:10:target', 'observed', 'superseded', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T10:00:00Z', '2026-07-25T10:00:00Z', 'ab000000-0000-0000-0000-000000000015'),
  ('ab000000-0000-0000-0000-000000000017', 'ac000000-0000-0000-0000-000000000017', 1, 'risk:10:b', 'contains', 'risk:10:target', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000018', 'ac000000-0000-0000-0000-000000000017', 2, 'risk:10:b', 'contains', 'risk:10:target', 'observed', 'superseded', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T10:00:00Z', '2026-07-25T10:00:00Z', 'ab000000-0000-0000-0000-000000000017'),
  ('ab000000-0000-0000-0000-000000000019', 'ac000000-0000-0000-0000-000000000019', 1, 'risk:11:root', 'contains', 'risk:11:leaf', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null),
  ('ab000000-0000-0000-0000-000000000020', 'ac000000-0000-0000-0000-000000000020', 1, 'risk:12:leaf', 'derived_from', 'risk:12:root', 'observed', 'approved', array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', '2026-07-25T08:00:00Z', null);

insert into scaler.risk_flags values
  ('ad000000-0000-0000-0000-000000000001', 'risk:01:root', 'confidentiality', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000002', 'risk:02:root', 'edit_restriction', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000003', 'risk:03:root', 'confidentiality', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000004', 'risk:04:root', 'edit_restriction', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000005', 'risk:05:root', 'confidentiality', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000006', 'risk:06:root', 'edit_restriction', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000007', 'risk:07:root', 'confidentiality', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000008', 'risk:08:root', 'edit_restriction', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000009', 'risk:09:root', 'confidentiality', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000010', 'risk:10:root', 'confidentiality', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null),
  ('ad000000-0000-0000-0000-000000000011', 'risk:11:root', 'legal', 'local', '2026-07-25T08:00:00Z', null, '00000000-0000-0000-0000-000000000003', array['20000000-0000-0000-0000-000000000001'::uuid], null, null);

insert into scaler.review_requirements values
  ('ae000000-0000-0000-0000-000000000001', 'risk:12:root', 'legal_review_required', 'LegalMatter:risk-12', array['20000000-0000-0000-0000-000000000001'::uuid], '2026-07-25T08:00:00Z', null, 'ae000000-0000-0000-0000-000000000002');

with fixture(ordinal, stable_key, evaluated_at, expected_result) as (values
  (1, 'direct-contains-confidentiality', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:01:leaf","risk_flag_type":"confidentiality"}],"review_requirements":[]}'::jsonb),
  (2, 'direct-contains-edit-restriction', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:02:leaf","risk_flag_type":"edit_restriction"}],"review_requirements":[]}'::jsonb),
  (3, 'direct-part-of-confidentiality', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:03:leaf","risk_flag_type":"confidentiality"}],"review_requirements":[]}'::jsonb),
  (4, 'direct-part-of-edit-restriction', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:04:leaf","risk_flag_type":"edit_restriction"}],"review_requirements":[]}'::jsonb),
  (5, 'direct-derived-from-confidentiality', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:05:leaf","risk_flag_type":"confidentiality"}],"review_requirements":[]}'::jsonb),
  (6, 'direct-derived-from-edit-restriction', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:06:leaf","risk_flag_type":"edit_restriction"}],"review_requirements":[]}'::jsonb),
  (7, 'two-hop-transitive', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:07:leaf","risk_flag_type":"confidentiality"},{"target_ref":"risk:07:middle","risk_flag_type":"confidentiality"}],"review_requirements":[]}'::jsonb),
  (8, 'terminating-cycle', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:08:a","risk_flag_type":"edit_restriction"},{"target_ref":"risk:08:b","risk_flag_type":"edit_restriction"}],"review_requirements":[]}'::jsonb),
  (9, 'inactive-edge-as-of', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[],"review_requirements":[]}'::jsonb),
  (10, 'alternate-path-clearing', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[{"target_ref":"risk:10:a","risk_flag_type":"confidentiality"},{"target_ref":"risk:10:b","risk_flag_type":"confidentiality"}],"review_requirements":[]}'::jsonb),
  (11, 'legal-conclusion-non-inheritance', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[],"review_requirements":[]}'::jsonb),
  (12, 'legal-review-required-propagation', '2026-07-25T10:30:00Z'::timestamptz, '{"risk_flags":[],"review_requirements":[{"target_ref":"risk:12:leaf","requirement_type":"legal_review_required"}]}'::jsonb)
)
insert into scaler.risk_inheritance_fixture_cases
select
  format('af000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  ordinal,
  stable_key,
  format('risk:%s:', lpad(ordinal::text, 2, '0')),
  evaluated_at,
  expected_result
from fixture;

commit;
