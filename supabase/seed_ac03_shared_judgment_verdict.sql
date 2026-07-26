set search_path = scaler, public, extensions;

begin;

insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select
  'f4000000-0000-0000-0000-000000000001', 'expected_pair_manifest',
  encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  'sha256/' || encode(extensions.digest(convert_to(payload, 'UTF8'), 'sha256'), 'hex'),
  octet_length(payload), 'application/json', 'ac03-expected-pair-manifest-v1',
  'knowledge-artifacts-private', '2026-08-25T09:02:00Z'
from (values ('{"comparison":"exact decision_class plus escalation_path","scenario_count":24}')) artifact(payload);

with snapshot as (
  select * from scaler.ac03_shared_judgment_snapshot('e3800000-0000-0000-0000-000000000002')
), result_row as (
  select
    'e4000000-0000-0000-0000-000000000001'::uuid as blueprint_alignment_result_id,
    'e3800000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    'f4000000-0000-0000-0000-000000000001'::uuid as expected_pair_manifest_id,
    snapshot.judgment_set_hash, snapshot.aligned_judgment_count,
    snapshot.total_judgment_count, snapshot.alignment_rate,
    snapshot.critical_scenario_count, snapshot.critical_scenario_aligned_count,
    snapshot.critical_alignment_rate,
    'e3800000-0000-0000-0000-000000000001'::uuid as threshold_policy_version_id,
    'PASS'::scaler.operation_outcome as operation_outcome,
    '2026-08-25T09:02:01Z'::timestamptz as computed_at
  from snapshot
)
insert into scaler.blueprint_alignment_results
select result_row.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'blueprint_alignment_result_id', blueprint_alignment_result_id,
    'evaluation_session_id', evaluation_session_id,
    'blueprint_version_id', blueprint_version_id,
    'decision_taxonomy_version_id', decision_taxonomy_version_id,
    'expected_pair_manifest_id', expected_pair_manifest_id,
    'judgment_set_hash', judgment_set_hash,
    'aligned_judgment_count', aligned_judgment_count,
    'total_judgment_count', total_judgment_count,
    'alignment_rate', alignment_rate,
    'critical_scenario_count', critical_scenario_count,
    'critical_scenario_aligned_count', critical_scenario_aligned_count,
    'critical_alignment_rate', critical_alignment_rate,
    'threshold_policy_version_id', threshold_policy_version_id,
    'operation_outcome', operation_outcome,
    'computed_at', computed_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from result_row;

with snapshot as (
  select * from scaler.ac03_shared_judgment_snapshot('e3800000-0000-0000-0000-000000000002')
), verdict_row as (
  select
    'e4100000-0000-0000-0000-000000000001'::uuid as shared_judgment_verdict_id,
    'e3800000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
    'e4000000-0000-0000-0000-000000000001'::uuid as blueprint_alignment_result_id,
    array['e3900000-0000-0000-0000-000000000001','e3900000-0000-0000-0000-000000000002']::uuid[]
      as agreement_metric_result_refs,
    null::uuid as supersedes_verdict_id,
    snapshot.authorization_completeness::numeric(9,6) as authorization_completeness,
    snapshot.citation_completeness::numeric(9,6) as citation_completeness,
    snapshot.tacit_judgment_count,
    snapshot.fabricated_tacit_knowledge_count,
    'HOLD'::scaler.operation_outcome as operation_outcome,
    true as production_claims_blocked,
    '2026-08-25T09:02:02Z'::timestamptz as evaluated_at
  from snapshot
)
insert into scaler.shared_judgment_verdicts
select verdict_row.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'shared_judgment_verdict_id', shared_judgment_verdict_id,
    'evaluation_session_id', evaluation_session_id,
    'blueprint_alignment_result_id', blueprint_alignment_result_id,
    'agreement_metric_result_refs', agreement_metric_result_refs,
    'supersedes_verdict_id', supersedes_verdict_id,
    'authorization_completeness', authorization_completeness,
    'citation_completeness', citation_completeness,
    'tacit_judgment_count', tacit_judgment_count,
    'fabricated_tacit_knowledge_count', fabricated_tacit_knowledge_count,
    'operation_outcome', operation_outcome,
    'production_claims_blocked', production_claims_blocked,
    'evaluated_at', evaluated_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from verdict_row;

insert into scaler.capability_grants
select
  format('a4500000-0000-0000-0000-%s', lpad(actor_ordinal::text, 12, '0'))::uuid,
  actor_id, 'query', jsonb_build_object('graph_version_id', 'a0000000-0000-0000-0000-000000000001'),
  'approved_current', '2026-08-25T08:00:00Z', '2026-08-25T10:00:00Z',
  'a2300000-0000-0000-0000-000000000001',
  'a2300000-0000-0000-0000-000000000002', 'active'
from (values
  (1, '00000000-0000-0000-0000-000000000001'::uuid),
  (2, '00000000-0000-0000-0000-000000000002'::uuid),
  (3, '00000000-0000-0000-0000-000000000003'::uuid),
  (4, '00000000-0000-0000-0000-000000000010'::uuid)
) actor(actor_ordinal, actor_id);

with authorization_rows as (
  select judgment.*,
    scaler.fixture_uuid('ac03-auth-decision:' || judgment.judgment_record_id::text) as access_decision_id,
    scaler.fixture_uuid('ac03-auth-request:' || judgment.judgment_record_id::text) as request_id,
    format('a4500000-0000-0000-0000-%s', lpad(
      case judgment.evaluator_actor_id
        when '00000000-0000-0000-0000-000000000001' then '1'
        when '00000000-0000-0000-0000-000000000002' then '2'
        when '00000000-0000-0000-0000-000000000003' then '3'
        else '4' end, 12, '0'))::uuid as capability_grant_id
  from scaler.judgment_records judgment
  where judgment.evaluation_session_id = 'e3800000-0000-0000-0000-000000000002'
)
insert into scaler.access_decisions
select access_decision_id, request_id,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'request_id', request_id, 'actor_id', evaluator_actor_id,
    'judgment_record_id', judgment_record_id, 'capability', 'query'
  )::text, 'UTF8'), 'sha256'), 'hex'),
  evaluator_actor_id, 'query', jsonb_build_object('graph_version_id', graph_version_id),
  'ALLOW', array['active_capability_grant'], array[capability_grant_id],
  array['a2300000-0000-0000-0000-000000000001'::uuid],
  recorded_at - interval '1 millisecond', true
from authorization_rows;

insert into scaler.judgment_authorization_evidence
select
  scaler.fixture_uuid('ac03-auth-evidence:' || judgment.judgment_record_id::text),
  judgment.judgment_record_id,
  scaler.fixture_uuid('ac03-auth-decision:' || judgment.judgment_record_id::text),
  '2026-08-25T09:02:03Z'
from scaler.judgment_records judgment
where judgment.evaluation_session_id = 'e3800000-0000-0000-0000-000000000002';

with snapshot as (
  select * from scaler.ac03_shared_judgment_snapshot('e3800000-0000-0000-0000-000000000002')
), verdict_row as (
  select
    'e4100000-0000-0000-0000-000000000002'::uuid as shared_judgment_verdict_id,
    'e3800000-0000-0000-0000-000000000002'::uuid as evaluation_session_id,
    'e4000000-0000-0000-0000-000000000001'::uuid as blueprint_alignment_result_id,
    array['e3900000-0000-0000-0000-000000000001','e3900000-0000-0000-0000-000000000002']::uuid[]
      as agreement_metric_result_refs,
    'e4100000-0000-0000-0000-000000000001'::uuid as supersedes_verdict_id,
    snapshot.authorization_completeness::numeric(9,6) as authorization_completeness,
    snapshot.citation_completeness::numeric(9,6) as citation_completeness,
    snapshot.tacit_judgment_count,
    snapshot.fabricated_tacit_knowledge_count,
    'PASS'::scaler.operation_outcome as operation_outcome,
    false as production_claims_blocked,
    '2026-08-25T09:02:04Z'::timestamptz as evaluated_at
  from snapshot
)
insert into scaler.shared_judgment_verdicts
select verdict_row.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'shared_judgment_verdict_id', shared_judgment_verdict_id,
    'evaluation_session_id', evaluation_session_id,
    'blueprint_alignment_result_id', blueprint_alignment_result_id,
    'agreement_metric_result_refs', agreement_metric_result_refs,
    'supersedes_verdict_id', supersedes_verdict_id,
    'authorization_completeness', authorization_completeness,
    'citation_completeness', citation_completeness,
    'tacit_judgment_count', tacit_judgment_count,
    'fabricated_tacit_knowledge_count', fabricated_tacit_knowledge_count,
    'operation_outcome', operation_outcome,
    'production_claims_blocked', production_claims_blocked,
    'evaluated_at', evaluated_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from verdict_row;

commit;
