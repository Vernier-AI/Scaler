set search_path = scaler, public, extensions;

begin;

insert into scaler.rollback_proofs (
  rollback_proof_id, restored_hash, expected_hash, verified_at,
  verifier_actor_id, operation_outcome
) values (
  'c4200000-0000-0000-0000-000000000001',
  encode(extensions.digest(convert_to('ac04-structure-rollback-state', 'UTF8'), 'sha256'), 'hex'),
  encode(extensions.digest(convert_to('ac04-structure-rollback-state', 'UTF8'), 'sha256'), 'hex'),
  '2026-06-30T00:00:00Z', '00000000-0000-0000-0000-000000000002', 'ROLLBACK'
);

insert into scaler.structure_definitions (
  structure_id, name, version, schema_contract, owner_actor_id, created_at
) values
  ('c4000000-0000-0000-0000-000000000001', 'AC04 draft fixture', 1, '{"type":"object","additionalProperties":false}', '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z'),
  ('c4000000-0000-0000-0000-000000000002', 'AC04 experimental fixture', 1, '{"type":"object","additionalProperties":false}', '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z'),
  ('c4000000-0000-0000-0000-000000000003', 'AC04 candidate fixture', 1, '{"type":"object","additionalProperties":false}', '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z'),
  ('c4000000-0000-0000-0000-000000000004', 'AC04 official fixture', 1, '{"type":"object","additionalProperties":false}', '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z'),
  ('c4000000-0000-0000-0000-000000000005', 'AC04 rejected fixture', 1, '{"type":"object","additionalProperties":false}', '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z'),
  ('c4000000-0000-0000-0000-000000000006', 'AC04 deprecated fixture', 1, '{"type":"object","additionalProperties":false}', '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z');

select scaler.apply_structure_lifecycle_transition(
  'c4000000-0000-0000-0000-000000000002', 'experimental',
  '00000000-0000-0000-0000-000000000003', '2026-06-01T00:00:00Z',
  'c4300000-0000-0000-0000-000000000001', 'Begin experimental fixture.', null
);

select scaler.apply_structure_lifecycle_transition(
  structure_id, 'experimental', '00000000-0000-0000-0000-000000000003',
  '2026-06-01T00:00:00Z', 'c4300000-0000-0000-0000-000000000001',
  'Begin lifecycle acceptance experiment.', null
)
from scaler.structure_definitions
where structure_id in (
  'c4000000-0000-0000-0000-000000000003',
  'c4000000-0000-0000-0000-000000000004',
  'c4000000-0000-0000-0000-000000000006'
)
order by structure_id;

select scaler.apply_structure_lifecycle_transition(
  'c4000000-0000-0000-0000-000000000005', 'rejected',
  '00000000-0000-0000-0000-000000000003', '2026-06-02T00:00:00Z',
  'c4300000-0000-0000-0000-000000000001',
  'Reject before experiment without inventing experimental_started_at.', null
);

do $$
declare
  structure_ordinal integer;
  use_ordinal integer;
  target_structure_id uuid;
begin
  for structure_ordinal in 3..4 loop
    target_structure_id := format('c4000000-0000-0000-0000-%s', lpad(structure_ordinal::text, 12, '0'))::uuid;
    for use_ordinal in 1..(case when structure_ordinal = 3 then 4 else 10 end) loop
      insert into scaler.structure_qualified_uses (
        structure_qualified_use_id, structure_id, workflow_key, human_actor_id,
        execution_environment, completed_at, result_artifact_ref
      ) values (
        format('c4100000-0000-0000-0000-%s', lpad((structure_ordinal * 100 + use_ordinal)::text, 12, '0'))::uuid,
        target_structure_id,
        case when use_ordinal % 2 = 0 then 'source-ingestion' else 'judgment-query' end,
        case when use_ordinal % 2 = 0
          then '00000000-0000-0000-0000-000000000001'::uuid
          else '00000000-0000-0000-0000-000000000002'::uuid end,
        'production',
        '2026-06-02T00:00:00Z'::timestamptz + use_ordinal * interval '1 hour',
        format('artifact://ac04/structure/%s/use/%s', structure_ordinal, use_ordinal)
      );
    end loop;
  end loop;

  target_structure_id := 'c4000000-0000-0000-0000-000000000006';
  for use_ordinal in 1..10 loop
    insert into scaler.structure_qualified_uses (
      structure_qualified_use_id, structure_id, workflow_key, human_actor_id,
      execution_environment, completed_at, result_artifact_ref
    ) values (
      format('c4100000-0000-0000-0000-%s', lpad((600 + use_ordinal)::text, 12, '0'))::uuid,
      target_structure_id,
      case when use_ordinal % 2 = 0 then 'source-ingestion' else 'judgment-query' end,
      case when use_ordinal % 2 = 0
        then '00000000-0000-0000-0000-000000000001'::uuid
        else '00000000-0000-0000-0000-000000000002'::uuid end,
      'production',
      '2026-06-02T00:00:00Z'::timestamptz + use_ordinal * interval '1 hour',
      format('artifact://ac04/structure/6/use/%s', use_ordinal)
    );
  end loop;
end;
$$;

select scaler.apply_structure_lifecycle_transition(
  'c4000000-0000-0000-0000-000000000003', 'candidate',
  '00000000-0000-0000-0000-000000000003', '2026-06-15T00:00:00Z',
  'c4300000-0000-0000-0000-000000000001',
  'Attempt candidate at 14 elapsed days with only 4 qualified uses.', null
);

insert into scaler.structure_qualified_uses (
  structure_qualified_use_id, structure_id, workflow_key, human_actor_id,
  execution_environment, completed_at, result_artifact_ref
) values (
  'c4100000-0000-0000-0000-000000000305',
  'c4000000-0000-0000-0000-000000000003',
  'judgment-query', '00000000-0000-0000-0000-000000000002',
  'production', '2026-06-02T05:00:00Z',
  'artifact://ac04/structure/3/use/5'
);

select scaler.apply_structure_lifecycle_transition(
  structure_id, 'candidate', '00000000-0000-0000-0000-000000000003',
  '2026-06-15T00:00:00Z', 'c4300000-0000-0000-0000-000000000001',
  'Candidate gate satisfied after 14 elapsed days and at least 5 qualified uses.', null
)
from scaler.structure_definitions
where structure_id in (
  'c4000000-0000-0000-0000-000000000003',
  'c4000000-0000-0000-0000-000000000004',
  'c4000000-0000-0000-0000-000000000006'
)
order by structure_id;

do $$
declare
  use_ordinal integer;
begin
  for use_ordinal in 6..10 loop
    insert into scaler.structure_qualified_uses (
      structure_qualified_use_id, structure_id, workflow_key, human_actor_id,
      execution_environment, completed_at, result_artifact_ref
    ) values (
      format('c4100000-0000-0000-0000-%s', lpad((300 + use_ordinal)::text, 12, '0'))::uuid,
      'c4000000-0000-0000-0000-000000000003',
      case when use_ordinal % 2 = 0 then 'source-ingestion' else 'judgment-query' end,
      case when use_ordinal % 2 = 0
        then '00000000-0000-0000-0000-000000000001'::uuid
        else '00000000-0000-0000-0000-000000000002'::uuid end,
      'production',
      '2026-06-16T00:00:00Z'::timestamptz + use_ordinal * interval '1 hour',
      format('artifact://ac04/structure/3/use/%s', use_ordinal)
    );
  end loop;
end;
$$;

select scaler.apply_structure_lifecycle_transition(
  structure_id, 'official', '00000000-0000-0000-0000-000000000003',
  '2026-07-01T00:00:00Z', 'c4300000-0000-0000-0000-000000000001',
  'Official gate satisfied after 30 elapsed days, 10 uses, 2 humans, 2 workflows, and rollback proof.',
  'c4200000-0000-0000-0000-000000000001'
)
from scaler.structure_definitions
where structure_id in (
  'c4000000-0000-0000-0000-000000000004',
  'c4000000-0000-0000-0000-000000000006'
)
order by structure_id;

select scaler.apply_structure_lifecycle_transition(
  'c4000000-0000-0000-0000-000000000006', 'deprecated',
  '00000000-0000-0000-0000-000000000003', '2026-07-02T00:00:00Z',
  'c4300000-0000-0000-0000-000000000001',
  'Deprecate while preserving the prior experimental timestamp.', null
);

insert into scaler.critical_errors (
  critical_error_id, affected_refs, severity, importance, urgency, blast_radius,
  detected_at, reporter_actor_id, responsible_owner_actor_id, status
) values (
  'c4400000-0000-0000-0000-000000000001',
  array['StructureDefinition:c4000000-0000-0000-0000-000000000003'],
  'danger', 90, 'immediate', 'candidate promotion', '2026-06-20T00:00:00Z',
  '00000000-0000-0000-0000-000000000002',
  '00000000-0000-0000-0000-000000000003', 'active'
);

insert into scaler.structure_promotion_error_scope values (
  'c4000000-0000-0000-0000-000000000003',
  'c4400000-0000-0000-0000-000000000001', '2026-06-20T00:00:00Z'
);

insert into scaler.structure_lifecycle_fixture_cases values
  ('c4500000-0000-0000-0000-000000000001', 1, 'lifecycle-draft', 'c4000000-0000-0000-0000-000000000001', 'draft'),
  ('c4500000-0000-0000-0000-000000000002', 2, 'lifecycle-experimental', 'c4000000-0000-0000-0000-000000000002', 'experimental'),
  ('c4500000-0000-0000-0000-000000000003', 3, 'lifecycle-candidate', 'c4000000-0000-0000-0000-000000000003', 'candidate'),
  ('c4500000-0000-0000-0000-000000000004', 4, 'lifecycle-official', 'c4000000-0000-0000-0000-000000000004', 'official'),
  ('c4500000-0000-0000-0000-000000000005', 5, 'lifecycle-rejected', 'c4000000-0000-0000-0000-000000000005', 'rejected'),
  ('c4500000-0000-0000-0000-000000000006', 6, 'lifecycle-deprecated', 'c4000000-0000-0000-0000-000000000006', 'deprecated');

commit;
