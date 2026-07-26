set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values
  ('b3000000-0000-0000-0000-000000000002', 'BlueprintVersion:b3000000-0000-0000-0000-000000000001', 'candidate', 'approved',
   '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
   'b3000000-0000-0000-0000-000000000010', '2026-07-25T06:00:00Z', '2026-07-25T06:01:00Z',
   'CEO and CTO approve the source-traceable Vernier blueprint.', 'PASS'),
  ('d3000000-0000-0000-0000-000000000002', 'DecisionTaxonomyVersion:d3000000-0000-0000-0000-000000000001', 'candidate', 'approved',
   '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
   'd3000000-0000-0000-0000-000000000010', '2026-07-25T06:02:00Z', '2026-07-25T06:03:00Z',
   'CEO and CTO approve the closed decision taxonomy and escalation paths.', 'PASS'),
  ('e3000000-0000-0000-0000-000000000022', 'ThresholdSelectionRuleVersion:e3000000-0000-0000-0000-000000000021', 'candidate', 'approved',
   '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
   'e3000000-0000-0000-0000-000000000020', '2026-07-25T06:03:10Z', '2026-07-25T06:03:50Z',
   'CEO and CTO preregister threshold_selection_rule_v1 before calibration unblinding.', 'PASS'),
  ('e3000000-0000-0000-0000-000000000002', 'EvaluationPolicyVersion:e3000000-0000-0000-0000-000000000001', 'candidate', 'approved',
   '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
   'e3000000-0000-0000-0000-000000000010', '2026-07-25T06:04:00Z', '2026-07-25T06:05:00Z',
   'CEO and CTO freeze the preregistered evaluation threshold policy.', 'PASS');

insert into scaler.approval_votes values
  ('b3000000-0000-0000-0000-000000000003', 'b3000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T06:00:30Z', 'The blueprint expresses the company authority boundary.'),
  ('b3000000-0000-0000-0000-000000000004', 'b3000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T06:00:35Z', 'The blueprint is source-traceable and technically enforceable.'),
  ('d3000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T06:02:30Z', 'The decision classes reflect the intended business judgments.'),
  ('d3000000-0000-0000-0000-000000000004', 'd3000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T06:02:35Z', 'The escalation paths are closed and machine-checkable.'),
  ('e3000000-0000-0000-0000-000000000023', 'e3000000-0000-0000-0000-000000000022',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T06:03:30Z', 'The policy range and calibration rule are preregistered.'),
  ('e3000000-0000-0000-0000-000000000024', 'e3000000-0000-0000-0000-000000000022',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T06:03:35Z', 'The closed range and holdout constraints are deterministic.'),
  ('e3000000-0000-0000-0000-000000000003', 'e3000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T06:04:30Z', 'The frozen policy measures the intended blueprint judgments.'),
  ('e3000000-0000-0000-0000-000000000004', 'e3000000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T06:04:35Z', 'The thresholds and holdout selection rule are deterministic.');

insert into scaler.artifact_objects (
  artifact_object_id, artifact_kind, sha256, content_address, byte_length,
  media_type, artifact_schema_version, storage_bucket_ref, created_at
)
select
  'd3000000-0000-0000-0000-000000000005',
  'alignment_rubric',
  encode(extensions.digest(convert_to(rubric_text, 'UTF8'), 'sha256'), 'hex'),
  'sha256/' || encode(extensions.digest(convert_to(rubric_text, 'UTF8'), 'sha256'), 'hex'),
  octet_length(rubric_text),
  'application/json',
  'ac03-alignment-rubric-v1',
  'knowledge-artifacts-private',
  '2026-07-25T06:03:30Z'
from (values ('{"match":"exact decision_class plus escalation_path","unknown":"preserved"}')) rubric(rubric_text);

with blueprint as (
  select
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'vernier-blueprint-v1'::text as version,
    'Vernier source-grounded knowledge authority blueprint'::text as title,
    array[
      'ClaimRevision:blueprint-mission-v1',
      'ClaimRevision:blueprint-authority-v1',
      'ClaimRevision:blueprint-provenance-v1'
    ]::text[] as governing_claim_revision_refs,
    array[
      'RelationshipAssertion:source-supports-blueprint-v1',
      'RelationshipAssertion:approval-governs-official-v1'
    ]::text[] as governing_relationship_assertion_refs,
    array[
      '20000000-0000-0000-0000-000000000001',
      '20000000-0000-0000-0000-000000000002',
      '20000000-0000-0000-0000-000000000003',
      '20000000-0000-0000-0000-000000000004',
      '20000000-0000-0000-0000-000000000005'
    ]::uuid[] as source_revision_refs,
    'b3000000-0000-0000-0000-000000000002'::uuid as approved_transition_id,
    '2026-07-25T06:01:30Z'::timestamptz as effective_from
)
insert into scaler.blueprint_versions
select blueprint.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'blueprint_version_id', blueprint_version_id,
    'version', version,
    'title', title,
    'governing_claim_revision_refs', governing_claim_revision_refs,
    'governing_relationship_assertion_refs', governing_relationship_assertion_refs,
    'source_revision_refs', source_revision_refs,
    'approved_transition_id', approved_transition_id,
    'effective_from', effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
from blueprint;

with taxonomy as (
  select
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    'vernier-decisions-v1'::text as version,
    array['proceed', 'revise', 'hold', 'reject', 'escalate', 'unknown']::text[] as decision_classes,
    '{"proceed":"owner","revise":"owner","hold":"owner","reject":"ceo_cto","escalate":"ceo_cto","unknown":"evidence_request"}'::jsonb as escalation_paths,
    'd3000000-0000-0000-0000-000000000005'::uuid as alignment_rubric_artifact_id,
    'd3000000-0000-0000-0000-000000000002'::uuid as approved_transition_id,
    '2026-07-25T06:03:30Z'::timestamptz as effective_from
)
insert into scaler.decision_taxonomy_versions
select taxonomy.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'decision_taxonomy_version_id', decision_taxonomy_version_id,
    'version', version,
    'decision_classes', decision_classes,
    'escalation_paths', escalation_paths,
    'alignment_rubric_artifact_id', alignment_rubric_artifact_id,
    'approved_transition_id', approved_transition_id,
    'effective_from', effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
from taxonomy;

with selection_rule as (
  select
    'e3000000-0000-0000-0000-000000000021'::uuid as threshold_selection_rule_version_id,
    'threshold_selection_rule_v1'::text as version,
    '{"blueprint_alignment":{"minimum":0.900,"maximum":1.000},"critical_blueprint_alignment":{"minimum":1.000,"maximum":1.000},"raw_agreement":{"minimum":0.800,"maximum":0.950},"fleiss_kappa":{"minimum":0.600,"maximum":0.850},"relation":"blueprint_lte_critical"}'::jsonb as policy_range,
    '{"statistic":"exact_structured_pair_alignment","resample_unit":"judgment","resample_count":10000,"confidence_level":0.95,"lower_quantile":0.05,"resample_algorithm":"sha256_counter_v1","rounding":"floor_0.001"}'::jsonb as calculation_method,
    2::integer as calibration_session_count,
    true as requires_disjoint_sealed_holdout,
    'e3000000-0000-0000-0000-000000000022'::uuid as approved_transition_id,
    '2026-07-25T06:04:00Z'::timestamptz as effective_from
)
insert into scaler.threshold_selection_rule_versions
select selection_rule.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'threshold_selection_rule_version_id', threshold_selection_rule_version_id,
    'version', version,
    'policy_range', policy_range,
    'calculation_method', calculation_method,
    'calibration_session_count', calibration_session_count,
    'requires_disjoint_sealed_holdout', requires_disjoint_sealed_holdout,
    'approved_transition_id', approved_transition_id,
    'effective_from', effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
from selection_rule;

with policy as (
  select
    'e3000000-0000-0000-0000-000000000001'::uuid as evaluation_policy_version_id,
    1::integer as version_number,
    null::uuid as predecessor_evaluation_policy_version_id,
    array[
      'e3000000-0000-0000-0000-000000000011',
      'e3000000-0000-0000-0000-000000000012'
    ]::uuid[] as scenario_set_version_refs,
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    array['ceo', 'cto', 'security_lead', 'authorized_agent']::text[] as participant_roles,
    '{"agreement":{"formula":"fleiss_kappa_v1"},"blueprint_alignment":{"match":"exact_structured_pair"}}'::jsonb as metrics,
    'e3000000-0000-0000-0000-000000000021'::uuid as threshold_selection_rule_version_id,
    0.900::numeric(4,3) as blueprint_alignment_threshold,
    1.000::numeric(4,3) as critical_blueprint_alignment_threshold,
    'frozen'::scaler.evaluation_threshold_status as threshold_status,
    'e3000000-0000-0000-0000-000000000002'::uuid as approved_transition_id,
    '2026-07-25T06:05:30Z'::timestamptz as effective_from
)
insert into scaler.evaluation_policy_versions
select policy.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_policy_version_id', evaluation_policy_version_id,
    'version_number', version_number,
    'predecessor_evaluation_policy_version_id', predecessor_evaluation_policy_version_id,
    'scenario_set_version_refs', scenario_set_version_refs,
    'blueprint_version_id', blueprint_version_id,
    'decision_taxonomy_version_id', decision_taxonomy_version_id,
    'participant_roles', participant_roles,
    'metrics', metrics,
    'threshold_selection_rule_version_id', threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', critical_blueprint_alignment_threshold,
    'threshold_status', threshold_status,
    'approved_transition_id', approved_transition_id,
    'effective_from', effective_from
  )::text, 'UTF8'), 'sha256'), 'hex')
from policy;

commit;
