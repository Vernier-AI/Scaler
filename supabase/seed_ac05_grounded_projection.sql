set search_path = scaler, public, extensions;

begin;

insert into scaler.claims values
  ('a5400000-0000-0000-0000-000000000001', 'Projection contradiction fixture', 'supports', '"Plan A"'::jsonb, '2026-07-25T04:29:00Z'),
  ('a5400000-0000-0000-0000-000000000002', 'Projection contradiction fixture', 'opposes', '"Plan A"'::jsonb, '2026-07-25T04:29:00Z'),
  ('a5400000-0000-0000-0000-000000000003', 'Missing relationship', 'has_truth_value', '"unknown"'::jsonb, '2026-07-25T04:29:00Z'),
  ('a5400000-0000-0000-0000-000000000004', 'Candidate scope fixture', 'status', '"candidate"'::jsonb, '2026-07-25T04:29:00Z'),
  ('a5400000-0000-0000-0000-000000000005', 'Rejected scope fixture', 'status', '"rejected"'::jsonb, '2026-07-25T04:29:00Z'),
  ('a5400000-0000-0000-0000-000000000006', 'Risky exception', 'requires', '"human escalation"'::jsonb, '2026-07-25T04:29:00Z');

insert into scaler.claim_revisions values
  ('a5410000-0000-0000-0000-000000000001', 'a5400000-0000-0000-0000-000000000001', 1,
   '{"polarity":"support","statement":"Plan A has supporting evidence."}', 'disputed', 'approved',
   array['20000000-0000-0000-0000-000000000002'::uuid], array['60000000-0000-0000-0000-000000000002'::uuid],
   '2026-07-25T00:03:02Z', '2026-07-25T04:30:00Z', '00000000-0000-0000-0000-000000000003', null),
  ('a5410000-0000-0000-0000-000000000002', 'a5400000-0000-0000-0000-000000000002', 1,
   '{"polarity":"oppose","statement":"Plan A has opposing evidence."}', 'disputed', 'approved',
   array['20000000-0000-0000-0000-000000000003'::uuid], array['60000000-0000-0000-0000-000000000003'::uuid],
   '2026-07-25T00:03:03Z', '2026-07-25T04:30:00Z', '00000000-0000-0000-0000-000000000003', null),
  ('a5410000-0000-0000-0000-000000000003', 'a5400000-0000-0000-0000-000000000003', 1,
   '{"statement":"No relationship assertion was found; absence is unknown, not false."}', 'unknown', 'approved',
   array['20000000-0000-0000-0000-000000000005'::uuid], array['60000000-0000-0000-0000-000000000005'::uuid],
   '2026-07-25T00:03:05Z', '2026-07-25T04:30:00Z', '00000000-0000-0000-0000-000000000003', null),
  ('a5410000-0000-0000-0000-000000000004', 'a5400000-0000-0000-0000-000000000004', 1,
   '{"statement":"Candidate knowledge remains outside the approved-current default."}', 'inferred', 'candidate',
   array['20000000-0000-0000-0000-000000000004'::uuid], array['60000000-0000-0000-0000-000000000004'::uuid],
   '2026-07-25T00:03:04Z', '2026-07-25T04:30:00Z', '00000000-0000-0000-0000-000000000010', null),
  ('a5410000-0000-0000-0000-000000000005', 'a5400000-0000-0000-0000-000000000005', 1,
   '{"statement":"Rejected knowledge is returned only under explicit rejected scope."}', 'inferred', 'rejected',
   array['20000000-0000-0000-0000-000000000006'::uuid], array['60000000-0000-0000-0000-000000000006'::uuid],
   '2026-07-25T00:03:06Z', '2026-07-25T04:30:00Z', '00000000-0000-0000-0000-000000000003', null),
  ('a5410000-0000-0000-0000-000000000006', 'a5400000-0000-0000-0000-000000000006', 1,
   '{"human_source_actor_id":"00000000-0000-0000-0000-000000000001","statement":"A risky customer exception requires escalation before a delivery promise."}', 'observed', 'approved',
   array['20000000-0000-0000-0000-000000000019'::uuid], array['60000000-0000-0000-0000-000000000019'::uuid],
   '2026-07-25T00:03:19Z', '2026-07-25T04:30:00Z', '00000000-0000-0000-0000-000000000001', null);

insert into scaler.graph_versions (
  graph_version_id, parent_graph_version_id, created_at, created_by_actor_id,
  trigger_type, schema_version, policy_version_refs, ledger_state_hash
)
select
  'a0000000-0000-0000-0000-000000000007',
  'a0000000-0000-0000-0000-000000000006',
  '2026-07-25T05:00:00Z',
  '00000000-0000-0000-0000-000000000003',
  'ac05_grounded_projection_fixture',
  'ac05-grounded-projection-v1',
  '{}',
  encode(extensions.digest(convert_to(jsonb_build_object(
    'claim_revision_refs', (
      select jsonb_agg(claim_revision_id order by claim_revision_id)
      from scaler.claim_revisions
      where valid_from <= '2026-07-25T05:00:00Z'
    ),
    'relationship_assertion_refs', (
      select jsonb_agg(relationship_assertion_id order by relationship_assertion_id)
      from scaler.relationship_assertions
      where valid_from <= '2026-07-25T05:00:00Z'
    )
  )::text, 'UTF8'), 'sha256'), 'hex');

insert into scaler.governance_transitions values (
  'a5500000-0000-0000-0000-000000000001',
  'PolicyVersion:ac05-grounded-projection-v1',
  'candidate',
  'approved',
  '00000000-0000-0000-0000-000000000003',
  '00000000-0000-0000-0000-000000000003',
  'a5500000-0000-0000-0000-000000000002',
  '2026-07-25T04:50:00Z',
  '2026-07-25T04:51:00Z',
  'CEO and CTO authorize the isolated AC05 grounded-projection fixture against GraphVersion 7.',
  'PASS'
);

insert into scaler.approval_votes values
  ('a5500000-0000-0000-0000-000000000003', 'a5500000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'], '2026-07-25T04:50:30Z', 'Every factual atom must retain its immutable source citation.'),
  ('a5500000-0000-0000-0000-000000000004', 'a5500000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'], '2026-07-25T04:50:40Z', 'Zero-atom retrieval must abstain and disclose its searched scope.');

insert into scaler.capability_grants values (
  'a5500000-0000-0000-0000-000000000005',
  '00000000-0000-0000-0000-000000000003',
  'query',
  jsonb_build_object(
    'fixture_manifest_id', 'a5000000-0000-0000-0000-000000000010',
    'graph_version_id', 'a0000000-0000-0000-0000-000000000007'
  ),
  'ac05_grounded_projection',
  '2026-07-25T05:00:00Z',
  '2026-07-25T06:00:00Z',
  'a5500000-0000-0000-0000-000000000002',
  'a5500000-0000-0000-0000-000000000001',
  'active'
);

insert into scaler.ac05_query_specifications (
  query_specification_id, fixture_case_id, searched_governance_statuses, force_no_match
) values
  ('a5700000-0000-0000-0000-000000000101', 'a5000000-0000-0000-0000-000000000101', array['approved'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000102', 'a5000000-0000-0000-0000-000000000102', array['approved'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000103', 'a5000000-0000-0000-0000-000000000103', array['approved'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000104', 'a5000000-0000-0000-0000-000000000104', array['approved'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000105', 'a5000000-0000-0000-0000-000000000105', array['approved'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000106', 'a5000000-0000-0000-0000-000000000106', array['candidate'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000107', 'a5000000-0000-0000-0000-000000000107', array['rejected'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000108', 'a5000000-0000-0000-0000-000000000108', array['approved'::scaler.governance_status], false),
  ('a5700000-0000-0000-0000-000000000109', 'a5000000-0000-0000-0000-000000000109', array['approved'::scaler.governance_status], true),
  ('a5700000-0000-0000-0000-000000000110', 'a5000000-0000-0000-0000-000000000110', array['approved'::scaler.governance_status, 'candidate'::scaler.governance_status, 'rejected'::scaler.governance_status], false);

insert into scaler.ac05_query_terms (
  query_term_id, query_specification_id, ordinal, atom_kind,
  subject_ref, predicate, object_ref_text, epistemic_status,
  governance_statuses, polarity_values, temporal_mode, require_human_tacit
) values
  ('a5710000-0000-0000-0000-000000000101', 'a5700000-0000-0000-0000-000000000101', 1, 'claim_revision',
   'Scaler', 'uses_authoritative_store', null, null, array['approved'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000102', 'a5700000-0000-0000-0000-000000000102', 1, 'relationship_assertion',
   'Scaler', 'projects_to', null, null, array['approved'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000103', 'a5700000-0000-0000-0000-000000000103', 1, 'claim_revision',
   'Projection contradiction fixture', null, null, 'disputed', array['approved'::scaler.governance_status], array['support','oppose'], 'all', false),
  ('a5710000-0000-0000-0000-000000000104', 'a5700000-0000-0000-0000-000000000104', 1, 'claim_revision',
   'Missing relationship', 'has_truth_value', null, 'unknown', array['approved'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000105', 'a5700000-0000-0000-0000-000000000105', 1, 'claim_revision',
   'Scaler', 'uses_authoritative_store', null, null, array['approved'::scaler.governance_status], '{}', 'all', false),
  ('a5710000-0000-0000-0000-000000000106', 'a5700000-0000-0000-0000-000000000106', 1, 'claim_revision',
   'Candidate scope fixture', 'status', null, null, array['candidate'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000107', 'a5700000-0000-0000-0000-000000000107', 1, 'claim_revision',
   'Rejected scope fixture', 'status', null, null, array['rejected'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000108', 'a5700000-0000-0000-0000-000000000108', 1, 'claim_revision',
   'Risky exception', 'requires', null, null, array['approved'::scaler.governance_status], '{}', 'latest', true),
  ('a5710000-0000-0000-0000-000000000109', 'a5700000-0000-0000-0000-000000000110', 1, 'claim_revision',
   'Scaler', 'uses_authoritative_store', null, null, array['approved'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000110', 'a5700000-0000-0000-0000-000000000110', 2, 'claim_revision',
   'Candidate scope fixture', 'status', null, null, array['candidate'::scaler.governance_status], '{}', 'latest', false),
  ('a5710000-0000-0000-0000-000000000111', 'a5700000-0000-0000-0000-000000000110', 3, 'claim_revision',
   'Rejected scope fixture', 'status', null, null, array['rejected'::scaler.governance_status], '{}', 'latest', false);

do $$
declare
  fixture record;
  request_id uuid;
  decision_id uuid;
  execution_id uuid;
  projection_id uuid;
  request_at timestamptz;
  resource_scope jsonb;
  response_kind scaler.ac05_projection_response_kind;
  citation_assessment scaler.ac05_citation_assessment;
  abstention_reason text;
  atom_bindings jsonb;
  searched_scope jsonb;
  result_hash text;
  returned_rows integer;
  selected_grant_id uuid;
  selected_policy_version_id uuid;
begin
  for fixture in
    select * from scaler.ac05_retrieval_fixture_cases
    where category = 'query'
    order by ordinal
  loop
    request_id := ('a5600000-0000-0000-0000-000000000' || lpad((100 + fixture.ordinal)::text, 3, '0'))::uuid;
    decision_id := ('a5600000-0000-0000-0000-000000000' || lpad((200 + fixture.ordinal)::text, 3, '0'))::uuid;
    execution_id := ('a5600000-0000-0000-0000-000000000' || lpad((300 + fixture.ordinal)::text, 3, '0'))::uuid;
    projection_id := ('a5600000-0000-0000-0000-000000000' || lpad((400 + fixture.ordinal)::text, 3, '0'))::uuid;
    request_at := '2026-07-25T05:10:00Z'::timestamptz + fixture.ordinal * interval '1 second';
    resource_scope := jsonb_build_object(
      'fixture_manifest_id', fixture.fixture_manifest_id,
      'graph_version_id', 'a0000000-0000-0000-0000-000000000007'
    );
    select jsonb_build_object(
      'stable_key', fixture.stable_key,
      'graph_version_id', 'a0000000-0000-0000-0000-000000000007',
      'governance_scope', to_jsonb(specification.searched_governance_statuses)
    ) into strict searched_scope
    from scaler.ac05_query_specifications specification
    where specification.fixture_case_id = fixture.fixture_case_id;

    select
      count(*)::integer,
      coalesce(jsonb_agg(jsonb_build_object(
        'ordinal', atom.atom_ordinal,
        'atom_kind', atom.atom_kind,
        'claim_revision_id', atom.claim_revision_id,
        'relationship_assertion_id', atom.relationship_assertion_id,
        'source_revision_id', atom.source_revision_id
      ) order by atom.atom_ordinal), '[]'::jsonb)
      into returned_rows, atom_bindings
    from scaler.ac05_resolve_query_atoms(
      fixture.fixture_case_id,
      'a0000000-0000-0000-0000-000000000007'
    ) atom;

    response_kind := case when returned_rows = 0 then 'abstention' else 'factual' end;
    citation_assessment := case when returned_rows = 0 then 'not_applicable' else 'complete' end;
    abstention_reason := case when returned_rows = 0
      then 'No factual atom resolved inside the authorized searched scope.' end;

    select grant_row.capability_grant_id, grant_row.policy_version_id
      into strict selected_grant_id, selected_policy_version_id
    from scaler.ac05_active_query_grant(
      fixture.fixture_manifest_id,
      'a0000000-0000-0000-0000-000000000007',
      request_at
    ) grant_row;

    result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', fixture.fixture_case_id,
      'graph_version_id', 'a0000000-0000-0000-0000-000000000007',
      'response_kind', response_kind,
      'searched_scope', searched_scope,
      'citation_assessment', citation_assessment,
      'abstention_reason', abstention_reason,
      'atom_bindings', atom_bindings
    )::text, 'UTF8'), 'sha256'), 'hex');

    insert into scaler.access_decisions values (
      decision_id,
      request_id,
      encode(extensions.digest(convert_to(jsonb_build_object(
        'fixture_case_id', fixture.fixture_case_id,
        'request_id', request_id,
        'resource_scope', resource_scope,
        'request_at', request_at
      )::text, 'UTF8'), 'sha256'), 'hex'),
      '00000000-0000-0000-0000-000000000003',
      'query',
      resource_scope,
      'ALLOW',
      array['active_capability_grant'],
      array[selected_grant_id],
      array[selected_policy_version_id],
      request_at,
      true
    );

    insert into scaler.query_executions values (
      execution_id,
      request_id,
      decision_id,
      fixture.stable_key,
      'a0000000-0000-0000-0000-000000000007',
      request_at + interval '1 millisecond',
      request_at + interval '2 milliseconds',
      returned_rows
    );

    insert into scaler.ac05_grounded_projection_results values (
      projection_id,
      fixture.fixture_case_id,
      decision_id,
      execution_id,
      'a0000000-0000-0000-0000-000000000007',
      response_kind,
      searched_scope,
      citation_assessment,
      abstention_reason,
      result_hash,
      request_at + interval '2 milliseconds'
    );

    insert into scaler.ac05_grounded_projection_atoms
    select
      projection_id,
      atom.atom_ordinal,
      atom.atom_kind,
      atom.claim_revision_id,
      atom.relationship_assertion_id,
      atom.source_revision_id
    from scaler.ac05_resolve_query_atoms(
      fixture.fixture_case_id,
      'a0000000-0000-0000-0000-000000000007'
    ) atom
    order by atom.atom_ordinal;
  end loop;
end;
$$;

commit;
