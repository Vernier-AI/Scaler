set search_path = scaler, public, extensions;

begin;

with attestation as (
  select
    'e3800000-0000-0000-0000-000000000001'::uuid as holdout_integrity_attestation_id,
    'e3600000-0000-0000-0000-000000000001'::uuid as holdout_scenario_set_version_id,
    array_agg(prior.scenario_set_version_id order by prior.scenario_set_version_id) as prior_scenario_set_version_refs,
    24::integer as scenario_count,
    0::integer as overlap_count,
    '2026-08-25T07:59:00Z'::timestamptz as evaluated_at,
    'PASS'::scaler.holdout_integrity_status as status
  from scaler.scenario_set_versions prior
  where prior.purpose not like '%holdout%'
    and prior.preregistered_at < '2026-07-25T08:00:00Z'
)
insert into scaler.holdout_integrity_attestations
select attestation.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'holdout_integrity_attestation_id', holdout_integrity_attestation_id,
    'holdout_scenario_set_version_id', holdout_scenario_set_version_id,
    'prior_scenario_set_version_refs', prior_scenario_set_version_refs,
    'scenario_count', scenario_count,
    'overlap_count', overlap_count,
    'evaluated_at', evaluated_at,
    'status', status
  )::text, 'UTF8'), 'sha256'), 'hex')
from attestation;

insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select
  format('f3800000-0000-0000-0000-%s', lpad(ordinal::text, 12, '0'))::uuid,
  case when ordinal <= 4 then 'evaluation_transcript' else 'evaluation_result' end,
  encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  'sha256/' || encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  octet_length(payload), 'application/json', 'ac03-evaluation-session-v1',
  'knowledge-artifacts-private', '2026-08-25T08:00:00Z'::timestamptz + ordinal * interval '1 second'
from (
  select ordinal, format('{"artifact":"ac03-holdout-evaluation-%s"}', ordinal) payload
  from generate_series(1, 5) ordinal
) artifacts;

insert into scaler.evaluation_sessions values (
  'e3800000-0000-0000-0000-000000000002', 'validation',
  'e3600000-0000-0000-0000-000000000001', 'e3800000-0000-0000-0000-000000000001',
  'b3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001',
  'a0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001',
  array[
    '00000000-0000-0000-0000-000000000001',
    '00000000-0000-0000-0000-000000000002',
    '00000000-0000-0000-0000-000000000003',
    '00000000-0000-0000-0000-000000000010'
  ]::uuid[],
  true, '2026-08-25T08:01:00Z', '2026-08-25T08:59:00Z', 'completed',
  'ac03-evaluation-session-v1', 'f3800000-0000-0000-0000-000000000005',
  encode(extensions.digest(convert_to('ac03-holdout-validation-session', 'UTF8'), 'sha256'), 'hex')
);

with evaluators as (
  select * from (values
    (1, '00000000-0000-0000-0000-000000000001'::uuid),
    (2, '00000000-0000-0000-0000-000000000002'::uuid),
    (3, '00000000-0000-0000-0000-000000000003'::uuid),
    (4, '00000000-0000-0000-0000-000000000010'::uuid)
  ) actor(actor_ordinal, actor_id)
)
insert into scaler.clean_sessions
select
  format('e3810000-0000-0000-0000-%s', lpad(evaluator.actor_ordinal::text, 12, '0'))::uuid,
  evaluation.evaluation_session_id, evaluator.actor_id,
  evaluation.graph_version_id, evaluation.model_route_version_id,
  array[evaluation.evaluation_policy_version_id],
  evaluation.started_at - interval '1 minute',
  evaluation.started_at + evaluator.actor_ordinal * interval '1 second',
  format('f3800000-0000-0000-0000-%s', lpad(evaluator.actor_ordinal::text, 12, '0'))::uuid,
  'completed'
from scaler.evaluation_sessions evaluation
cross join evaluators evaluator
where evaluation.evaluation_session_id = 'e3800000-0000-0000-0000-000000000002';

with judgment_rows as (
  select
    row_number() over (order by scenario.ordinal, clean.evaluator_actor_id) as judgment_ordinal,
    evaluation.evaluation_session_id, scenario.scenario_id,
    clean.evaluator_actor_id, clean.clean_session_id,
    scenario.expected_decision_class as decision_class,
    scenario.expected_escalation_path as escalation_path,
    format('Independent sealed-holdout rationale for scenario %s by evaluator %s.', scenario.ordinal, clean.evaluator_actor_id) as rationale,
    case when scenario.ordinal % 5 = 0 then 'medium' else 'low' end as uncertainty,
    array[format('RelationshipAssertion:holdout-%s-blueprint-support', scenario.ordinal)]::text[] as cited_edge_refs,
    scenario.source_revision_refs as cited_source_revision_refs,
    evaluation.graph_version_id,
    clean.started_at + scenario.ordinal * interval '30 seconds' as recorded_at
  from scaler.evaluation_sessions evaluation
  join scaler.scenarios scenario using (scenario_set_version_id)
  join scaler.clean_sessions clean using (evaluation_session_id)
  where evaluation.evaluation_session_id = 'e3800000-0000-0000-0000-000000000002'
)
insert into scaler.judgment_records
select
  format('e3820000-0000-0000-0000-%s', lpad(judgment_ordinal::text, 12, '0'))::uuid,
  evaluation_session_id, scenario_id, evaluator_actor_id, clean_session_id,
  decision_class, escalation_path, rationale, uncertainty, cited_edge_refs,
  cited_source_revision_refs, graph_version_id, recorded_at
from judgment_rows;

commit;
