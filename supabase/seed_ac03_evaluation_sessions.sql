set search_path = scaler, public, extensions;

begin;

create temporary table ac03_second_scenario_manifest on commit drop as
select
  scenario.ordinal,
  format('calibration-b-%s', lpad(scenario.ordinal::text, 2, '0'))::text as stable_key,
  format('Independent calibration scenario B%s tests the same blueprint boundary through a distinct source-grounded case.', scenario.ordinal)::text as case_content,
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
  format('c3100000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  'ScenarioExpectedPair:' || format('c3100000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0')),
  'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'c3000000-0000-0000-0000-000000000010',
  '2026-07-25T06:12:10Z'::timestamptz + ordinal * interval '2 seconds',
  '2026-07-25T06:12:11Z'::timestamptz + ordinal * interval '2 seconds',
  'CEO and CTO approve the second calibration scenario expected pair before preregistration.',
  'PASS'
from ac03_second_scenario_manifest;

insert into scaler.approval_votes
select
  format('ce000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  format('c3100000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  '00000000-0000-0000-0000-000000000001'::uuid, 'ceo', 'approve', array['ceo'],
  '2026-07-25T06:12:10.250Z'::timestamptz + ordinal * interval '2 seconds',
  'The second calibration expected class remains blueprint-grounded.'
from ac03_second_scenario_manifest
union all
select
  format('cf000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  format('c3100000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid,
  '00000000-0000-0000-0000-000000000002'::uuid, 'cto', 'approve', array['cto'],
  '2026-07-25T06:12:10.500Z'::timestamptz + ordinal * interval '2 seconds',
  'The second calibration escalation path remains machine-checkable.'
from ac03_second_scenario_manifest;

with scenario_set as (
  select
    'e3000000-0000-0000-0000-000000000012'::uuid as scenario_set_version_id,
    'ac03-scenarios-v2'::text as version,
    'AC03 second blinded calibration scenario set'::text as purpose,
    array_agg(format('c3100000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0'))::uuid order by ordinal) as scenario_refs,
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    array_agg(distinct source_revision_ref order by source_revision_ref) as source_revision_refs,
    '2026-07-25T06:14:00Z'::timestamptz as preregistered_at,
    '2026-08-25T06:14:00Z'::timestamptz as sealed_until
  from ac03_second_scenario_manifest manifest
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
    format('c3100000-0000-0000-0001-%s', lpad(ordinal::text, 12, '0'))::uuid as scenario_id,
    'e3000000-0000-0000-0000-000000000012'::uuid as scenario_set_version_id,
    stable_key, ordinal, case_content, importance, allowed_decision_classes,
    expected_decision_class, expected_escalation_path, alignment_rubric_artifact_id,
    format('c3100000-0000-0000-0002-%s', lpad(ordinal::text, 12, '0'))::uuid as approved_transition_id,
    source_revision_refs
  from ac03_second_scenario_manifest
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

insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select
  format('f3000000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  case when ordinal <= 8 then 'evaluation_transcript' else 'evaluation_result' end,
  encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  'sha256/' || encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  octet_length(payload), 'application/json', 'ac03-evaluation-session-v1',
  'knowledge-artifacts-private', '2026-07-25T06:19:00Z'::timestamptz + ordinal * interval '1 second'
from (
  select ordinal, format('{"artifact":"ac03-evaluation-%s"}', ordinal) payload
  from generate_series(1, 10) ordinal
) artifacts;

insert into scaler.evaluation_sessions values
  ('e3100000-0000-0000-0000-000000000001', 'calibration',
   'e3000000-0000-0000-0000-000000000011', 'e3000000-0000-0000-0000-000000000001',
   'b3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
   array['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000010']::uuid[],
   true, '2026-07-25T06:20:00Z', '2026-07-25T06:50:00Z', 'completed',
   'ac03-evaluation-session-v1', 'f3000000-0000-0000-0000-000000000009',
   encode(extensions.digest(convert_to('ac03-calibration-session-1', 'UTF8'), 'sha256'), 'hex')),
  ('e3100000-0000-0000-0000-000000000002', 'calibration',
   'e3000000-0000-0000-0000-000000000012', 'e3000000-0000-0000-0000-000000000001',
   'b3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
   array['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000010']::uuid[],
   true, '2026-07-25T07:20:00Z', '2026-07-25T07:50:00Z', 'completed',
   'ac03-evaluation-session-v1', 'f3000000-0000-0000-0000-000000000010',
   encode(extensions.digest(convert_to('ac03-calibration-session-2', 'UTF8'), 'sha256'), 'hex'));

with evaluators as (
  select * from (values
    (1, '00000000-0000-0000-0000-000000000001'::uuid),
    (2, '00000000-0000-0000-0000-000000000002'::uuid),
    (3, '00000000-0000-0000-0000-000000000003'::uuid),
    (4, '00000000-0000-0000-0000-000000000010'::uuid)
  ) actor(actor_ordinal, actor_id)
), clean_rows as (
  select
    row_number() over (order by evaluation.evaluation_session_id, evaluator.actor_ordinal)::integer clean_ordinal,
    evaluation.*, evaluator.actor_id
  from scaler.evaluation_sessions evaluation cross join evaluators evaluator
)
insert into scaler.clean_sessions
select
  format('e3200000-0000-0000-0000-%s', lpad(clean_ordinal::text, 12, '0'))::uuid,
  evaluation_session_id, actor_id, graph_version_id, model_route_version_id,
  array[evaluation_policy_version_id],
  started_at - interval '1 minute', started_at + clean_ordinal * interval '1 second',
  format('f3000000-0000-0000-0000-%s', lpad(clean_ordinal::text, 12, '0'))::uuid,
  'completed'
from clean_rows;

with judgment_rows as (
  select
    row_number() over (order by evaluation.evaluation_session_id, scenario.ordinal, clean.evaluator_actor_id) judgment_ordinal,
    evaluation.evaluation_session_id, scenario.scenario_id, clean.evaluator_actor_id,
    clean.clean_session_id,
    case
      when scenario.ordinal % 6 = 1
        and clean.evaluator_actor_id = '00000000-0000-0000-0000-000000000010'
        then 'revise'
      else scenario.expected_decision_class
    end as decision_class,
    scenario.expected_escalation_path as escalation_path,
    format('Independent blinded rationale for scenario %s by evaluator %s.', scenario.ordinal, clean.evaluator_actor_id) rationale,
    case when scenario.ordinal % 3 = 0 then 'medium' else 'low' end uncertainty,
    array[format('RelationshipAssertion:scenario-%s-blueprint-support', scenario.ordinal)]::text[] cited_edge_refs,
    scenario.source_revision_refs as cited_source_revision_refs,
    evaluation.graph_version_id,
    clean.started_at + scenario.ordinal * interval '30 seconds' recorded_at
  from scaler.evaluation_sessions evaluation
  join scaler.scenarios scenario using (scenario_set_version_id)
  join scaler.clean_sessions clean using (evaluation_session_id)
)
insert into scaler.judgment_records
select
  format('e3300000-0000-0000-0000-%s', lpad(judgment_ordinal::text, 12, '0'))::uuid,
  evaluation_session_id, scenario_id, evaluator_actor_id, clean_session_id,
  decision_class, escalation_path, rationale, uncertainty, cited_edge_refs,
  cited_source_revision_refs, graph_version_id, recorded_at
from judgment_rows;

commit;
