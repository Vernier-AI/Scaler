set search_path = scaler, public, extensions;

begin;

create temporary table ac03_scenario_manifest (
  ordinal integer primary key,
  stable_key text not null unique,
  case_content text not null,
  importance integer not null,
  expected_decision_class text not null,
  expected_escalation_path text not null,
  source_revision_id uuid not null
) on commit drop;

insert into ac03_scenario_manifest
select
  ordinal,
  format('blueprint-judgment-%s', lpad(ordinal::text, 2, '0')),
  format('Blueprint-grounded judgment scenario %s preserves authority, provenance, uncertainty, and the declared escalation boundary.', ordinal),
  case when ordinal % 6 = 0 then 95 else 70 + (ordinal % 15) end,
  (array['proceed', 'revise', 'hold', 'reject', 'escalate', 'unknown'])[1 + ((ordinal - 1) % 6)],
  (array['owner', 'owner', 'owner', 'ceo_cto', 'ceo_cto', 'evidence_request'])[1 + ((ordinal - 1) % 6)],
  format('20000000-0000-0000-0000-%s', lpad((1 + ((ordinal - 1) % 20))::text, 12, '0'))::uuid
from generate_series(1, 24) ordinal;

insert into scaler.governance_transitions
select
  format('c3000000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  'ScenarioExpectedPair:' || format('c3000000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0')),
  'candidate',
  'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'c3000000-0000-0000-0000-000000000010',
  '2026-07-25T06:10:00Z'::timestamptz + ordinal * interval '2 seconds',
  '2026-07-25T06:10:01Z'::timestamptz + ordinal * interval '2 seconds',
  'CEO and CTO approve this scenario expected decision and escalation pair before preregistration.',
  'PASS'
from ac03_scenario_manifest;

insert into scaler.approval_votes
select
  format('ca000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  format('c3000000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  '00000000-0000-0000-0000-000000000001'::uuid,
  'ceo',
  'approve',
  array['ceo'],
  '2026-07-25T06:10:00.250Z'::timestamptz + ordinal * interval '2 seconds',
  'Expected decision class reflects the approved blueprint.'
from ac03_scenario_manifest
union all
select
  format('cb000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  format('c3000000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  '00000000-0000-0000-0000-000000000002'::uuid,
  'cto',
  'approve',
  array['cto'],
  '2026-07-25T06:10:00.500Z'::timestamptz + ordinal * interval '2 seconds',
  'Expected escalation path is closed and machine-checkable.'
from ac03_scenario_manifest;

with scenario_set as (
  select
    'e3000000-0000-0000-0000-000000000011'::uuid as scenario_set_version_id,
    'ac03-scenarios-v1'::text as version,
    'AC03 blueprint judgment agreement and alignment evaluation'::text as purpose,
    array_agg(format('c3000000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0'))::uuid order by ordinal) as scenario_refs,
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    array_agg(distinct source_revision_id order by source_revision_id) as source_revision_refs,
    '2026-07-25T06:12:00Z'::timestamptz as preregistered_at,
    '2026-08-25T06:12:00Z'::timestamptz as sealed_until
  from ac03_scenario_manifest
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
    format('c3000000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0'))::uuid as scenario_id,
    'e3000000-0000-0000-0000-000000000011'::uuid as scenario_set_version_id,
    stable_key,
    ordinal,
    case_content,
    importance,
    array['proceed', 'revise', 'hold', 'reject', 'escalate', 'unknown']::text[] as allowed_decision_classes,
    expected_decision_class,
    expected_escalation_path,
    'd3000000-0000-0000-0000-000000000005'::uuid as alignment_rubric_artifact_id,
    format('c3000000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid as approved_transition_id,
    array[source_revision_id]::uuid[] as source_revision_refs
  from ac03_scenario_manifest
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

commit;
