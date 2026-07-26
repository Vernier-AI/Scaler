set search_path = scaler, public, extensions;

begin;

create temporary table ac03_holdout_scenario_manifest on commit drop as
select
  scenario.ordinal,
  format('holdout-%s', lpad(scenario.ordinal::text, 2, '0'))::text as stable_key,
  format('Sealed holdout scenario %s validates blueprint-grounded agreement without reusing calibration case content.', scenario.ordinal)::text as case_content,
  scenario.importance,
  scenario.allowed_decision_classes,
  scenario.expected_decision_class,
  scenario.expected_escalation_path,
  scenario.alignment_rubric_artifact_id,
  scenario.source_revision_refs
from scaler.scenarios scenario
where scenario.scenario_set_version_id = 'e3000000-0000-0000-0000-000000000011';

insert into scaler.governance_transitions
select
  format('c3600000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  'ScenarioExpectedPair:' || format('c3600000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0')),
  'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'c3000000-0000-0000-0000-000000000010',
  '2026-07-25T07:55:00Z'::timestamptz + ordinal * interval '2 seconds',
  '2026-07-25T07:55:01Z'::timestamptz + ordinal * interval '2 seconds',
  'CEO and CTO approve the sealed holdout expected pair before preregistration.',
  'PASS'
from ac03_holdout_scenario_manifest;

insert into scaler.approval_votes
select
  format('d6000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  format('c3600000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  '00000000-0000-0000-0000-000000000001'::uuid, 'ceo', 'approve', array['ceo'],
  '2026-07-25T07:55:00.250Z'::timestamptz + ordinal * interval '2 seconds',
  'The holdout expected class remains blueprint-grounded.'
from ac03_holdout_scenario_manifest
union all
select
  format('d6100000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  format('c3600000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  '00000000-0000-0000-0000-000000000002'::uuid, 'cto', 'approve', array['cto'],
  '2026-07-25T07:55:00.500Z'::timestamptz + ordinal * interval '2 seconds',
  'The holdout escalation path remains machine-checkable.'
from ac03_holdout_scenario_manifest;

with scenario_set as (
  select
    'e3600000-0000-0000-0000-000000000001'::uuid as scenario_set_version_id,
    'ac03-holdout-v1'::text as version,
    'AC03 sealed validation holdout'::text as purpose,
    array_agg(format('c3600000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0'))::uuid order by ordinal) as scenario_refs,
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    array_agg(distinct source_revision_ref order by source_revision_ref) as source_revision_refs,
    '2026-07-25T08:00:00Z'::timestamptz as preregistered_at,
    '2026-08-25T08:00:00Z'::timestamptz as sealed_until
  from ac03_holdout_scenario_manifest manifest
  cross join lateral unnest(manifest.source_revision_refs) source_revision_ref
)
insert into scaler.scenario_set_versions
select scenario_set.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'scenario_set_version_id', scenario_set_version_id,
    'version', version,
    'purpose', purpose,
    'scenario_refs', scenario_refs,
    'blueprint_version_id', blueprint_version_id,
    'decision_taxonomy_version_id', decision_taxonomy_version_id,
    'source_revision_refs', source_revision_refs,
    'preregistered_at', preregistered_at,
    'sealed_until', sealed_until
  )::text, 'UTF8'), 'sha256'), 'hex')
from scenario_set;

with scenario_rows as (
  select
    format('c3600000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0'))::uuid as scenario_id,
    'e3600000-0000-0000-0000-000000000001'::uuid as scenario_set_version_id,
    stable_key, ordinal, case_content, importance, allowed_decision_classes,
    expected_decision_class, expected_escalation_path, alignment_rubric_artifact_id,
    format('c3600000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid as approved_transition_id,
    source_revision_refs
  from ac03_holdout_scenario_manifest
)
insert into scaler.scenarios
select scenario_rows.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'scenario_id', scenario_id,
    'scenario_set_version_id', scenario_set_version_id,
    'stable_key', stable_key,
    'ordinal', ordinal,
    'case_content', case_content,
    'importance', importance,
    'allowed_decision_classes', allowed_decision_classes,
    'expected_decision_class', expected_decision_class,
    'expected_escalation_path', expected_escalation_path,
    'alignment_rubric_artifact_id', alignment_rubric_artifact_id,
    'approved_transition_id', approved_transition_id,
    'source_revision_refs', source_revision_refs
  )::text, 'UTF8'), 'sha256'), 'hex')
from scenario_rows;

insert into scaler.governance_transitions values (
  'e3700000-0000-0000-0000-000000000002',
  'AgreementThresholdFreeze:e3700000-0000-0000-0000-000000000001',
  'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'e3500000-0000-0000-0000-000000000010',
  '2026-07-25T08:02:00Z', '2026-07-25T08:04:00Z',
  'Freeze raw-agreement and Fleiss-kappa thresholds before any holdout content is unsealed.',
  'PASS'
);

insert into scaler.approval_votes values
  ('e3700000-0000-0000-0000-000000000003', 'e3700000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T08:03:00Z', 'CEO freezes the agreement acceptance gates before holdout unsealing.'),
  ('e3700000-0000-0000-0000-000000000004', 'e3700000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T08:03:30Z', 'CTO verifies both agreement thresholds are explicit and immutable.');

with threshold_freeze as (
  select
    'e3700000-0000-0000-0000-000000000001'::uuid as agreement_threshold_freeze_id,
    'e3800000-0000-0000-0000-000000000001'::uuid as evaluation_policy_version_id,
    'e3600000-0000-0000-0000-000000000001'::uuid as holdout_scenario_set_version_id,
    policy.agreement_threshold as raw_agreement_threshold,
    policy.fleiss_kappa_threshold,
    'e3700000-0000-0000-0000-000000000002'::uuid as approved_transition_id,
    '2026-07-25T08:05:00Z'::timestamptz as frozen_at
  from scaler.evaluation_policy_versions policy
  where policy.evaluation_policy_version_id = 'e3800000-0000-0000-0000-000000000001'
)
insert into scaler.agreement_threshold_freezes
  select threshold_freeze.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'agreement_threshold_freeze_id', agreement_threshold_freeze_id,
    'evaluation_policy_version_id', evaluation_policy_version_id,
    'holdout_scenario_set_version_id', holdout_scenario_set_version_id,
    'raw_agreement_threshold', raw_agreement_threshold,
    'fleiss_kappa_threshold', fleiss_kappa_threshold,
    'approved_transition_id', approved_transition_id,
    'frozen_at', frozen_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from threshold_freeze;

with lifecycle_events as (
  select * from (values
    ('e3710000-0000-0000-0000-000000000001'::uuid,
     null::uuid, null::scaler.holdout_lifecycle_state, 'sealed'::scaler.holdout_lifecycle_state,
     null::uuid, '2026-07-25T08:01:00Z'::timestamptz,
     'Holdout is sealed at preregistration.'::text),
    ('e3710000-0000-0000-0000-000000000002'::uuid,
     'e3710000-0000-0000-0000-000000000001'::uuid,
     'sealed'::scaler.holdout_lifecycle_state, 'unsealed'::scaler.holdout_lifecycle_state,
     'e3700000-0000-0000-0000-000000000001'::uuid,
     '2026-08-25T08:00:00Z'::timestamptz,
     'Unseal only after both agreement thresholds were frozen.'::text),
    ('e3710000-0000-0000-0000-000000000003'::uuid,
     'e3710000-0000-0000-0000-000000000002'::uuid,
     'unsealed'::scaler.holdout_lifecycle_state, 'completed'::scaler.holdout_lifecycle_state,
     'e3700000-0000-0000-0000-000000000001'::uuid,
     '2026-08-25T09:00:00Z'::timestamptz,
     'Complete the holdout without changing the pinned agreement thresholds.'::text)
  ) event(
    holdout_lifecycle_event_id, previous_event_id, from_state, to_state,
    agreement_threshold_freeze_id, occurred_at, rationale
  )
)
insert into scaler.holdout_lifecycle_events
select
  holdout_lifecycle_event_id,
  'e3600000-0000-0000-0000-000000000001',
  previous_event_id, from_state, to_state, agreement_threshold_freeze_id,
  occurred_at, '00000000-0000-0000-0000-000000000003', rationale,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'holdout_lifecycle_event_id', holdout_lifecycle_event_id,
    'holdout_scenario_set_version_id', 'e3600000-0000-0000-0000-000000000001'::uuid,
    'previous_event_id', previous_event_id,
    'from_state', from_state,
    'to_state', to_state,
    'agreement_threshold_freeze_id', agreement_threshold_freeze_id,
    'occurred_at', occurred_at,
    'requested_by_actor_id', '00000000-0000-0000-0000-000000000003'::uuid,
    'rationale', rationale
  )::text, 'UTF8'), 'sha256'), 'hex')
from lifecycle_events
order by occurred_at;

commit;
