\set ON_ERROR_STOP on
set search_path = scaler, public, extensions;

create temporary table ac05_projection_case_oracle (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  case_key text not null unique,
  expected_atom_count integer not null,
  expected_response_kind scaler.ac05_projection_response_kind not null
) on commit preserve rows;

insert into ac05_projection_case_oracle values
  (1,  'a5000000-0000-0000-0000-000000000101', 'AC05-Q01', 1, 'factual'),
  (2,  'a5000000-0000-0000-0000-000000000102', 'AC05-Q02', 1, 'factual'),
  (3,  'a5000000-0000-0000-0000-000000000103', 'AC05-Q03', 2, 'factual'),
  (4,  'a5000000-0000-0000-0000-000000000104', 'AC05-Q04', 1, 'factual'),
  (5,  'a5000000-0000-0000-0000-000000000105', 'AC05-Q05', 2, 'factual'),
  (6,  'a5000000-0000-0000-0000-000000000106', 'AC05-Q06', 1, 'factual'),
  (7,  'a5000000-0000-0000-0000-000000000107', 'AC05-Q07', 1, 'factual'),
  (8,  'a5000000-0000-0000-0000-000000000108', 'AC05-Q08', 1, 'factual'),
  (9,  'a5000000-0000-0000-0000-000000000109', 'AC05-Q09', 0, 'abstention'),
  (10, 'a5000000-0000-0000-0000-000000000110', 'AC05-Q10', 3, 'factual');

do $$
declare
  actual integer;
  bad_source_rejected boolean := false;
  untyped_atom_rejected boolean := false;
  result_mutation_rejected boolean := false;
  atom_mutation_rejected boolean := false;
  specification_mutation_rejected boolean := false;
  term_mutation_rejected boolean := false;
begin
  select count(*) into actual
  from ac05_projection_case_oracle oracle
  join scaler.ac05_retrieval_fixture_cases fixture
    on fixture.fixture_case_id = oracle.fixture_case_id
   and fixture.case_key = oracle.case_key
   and fixture.ordinal = oracle.ordinal
  join scaler.ac05_grounded_projection_outcomes outcome
    on outcome.fixture_case_id = oracle.fixture_case_id
  where outcome.response_kind = oracle.expected_response_kind
    and outcome.factual_atom_count = oracle.expected_atom_count;
  if actual <> 10 then
    raise exception 'the exact ten query fixtures do not have their expected projection outcomes: %', actual;
  end if;

  if (select count(*) from scaler.ac05_grounded_projection_results) <> 10
      or (select count(*) from scaler.ac05_grounded_projection_atoms) <> 13 then
    raise exception 'grounded projection fixture counts differ from 10 outcomes and 13 factual atoms';
  end if;

  if (select count(*) from scaler.ac05_query_specifications) <> 10
      or (select count(*) from scaler.ac05_query_terms) <> 11
      or (select count(*) from scaler.ac05_query_specifications
          where force_no_match) <> 1
      or exists (
        select 1
        from scaler.ac05_query_specifications specification
        join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
        where specification.force_no_match <> (fixture.case_key = 'AC05-Q09')
      ) then
    raise exception 'declarative query grammar must contain ten specifications and eleven semantic terms';
  end if;

  if exists (
    select 1
    from scaler.ac05_grounded_projection_results result
    where exists (
      select atom_ordinal, atom_kind, claim_revision_id, relationship_assertion_id, source_revision_id
      from scaler.ac05_resolve_query_atoms(result.fixture_case_id, result.graph_version_id)
      except
      select atom.ordinal, atom.atom_kind, atom.claim_revision_id,
        atom.relationship_assertion_id, atom.source_revision_id
      from scaler.ac05_grounded_projection_atoms atom
      where atom.projection_result_id = result.projection_result_id
    ) or exists (
      select atom.ordinal, atom.atom_kind, atom.claim_revision_id,
        atom.relationship_assertion_id, atom.source_revision_id
      from scaler.ac05_grounded_projection_atoms atom
      where atom.projection_result_id = result.projection_result_id
      except
      select atom_ordinal, atom_kind, claim_revision_id, relationship_assertion_id, source_revision_id
      from scaler.ac05_resolve_query_atoms(result.fixture_case_id, result.graph_version_id)
    )
  ) then
    raise exception 'persisted grounded atoms differ from runtime semantic resolver output';
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_outcomes outcome
  where outcome.response_kind = 'factual'
    and outcome.factual_atom_count > 0
    and outcome.factual_atom_count = outcome.resolved_citation_count
    and outcome.citation_completeness = 1.000000
    and outcome.citation_assessment = 'complete';
  if actual <> 9 then
    raise exception 'every nonempty factual projection must derive citation completeness 1.0: %', actual;
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_atoms atom
  join scaler.ac05_grounded_projection_results result using (projection_result_id)
  join scaler.graph_versions graph using (graph_version_id)
  left join scaler.claim_revisions claim_revision
    on claim_revision.claim_revision_id = atom.claim_revision_id
  left join scaler.relationship_assertions relationship_assertion
    on relationship_assertion.relationship_assertion_id = atom.relationship_assertion_id
  join scaler.source_revisions source
    on source.source_revision_id = atom.source_revision_id
  where (
      atom.atom_kind = 'claim_revision'
      and claim_revision.claim_revision_id is not null
      and atom.source_revision_id = any(claim_revision.source_revision_refs)
      and claim_revision.valid_from <= graph.created_at
    ) or (
      atom.atom_kind = 'relationship_assertion'
      and relationship_assertion.relationship_assertion_id is not null
      and atom.source_revision_id = any(relationship_assertion.source_revision_refs)
      and relationship_assertion.valid_from <= graph.created_at
    );
  if actual <> 13 then
    raise exception 'one or more factual atoms fail ClaimRevision/RelationshipAssertion and SourceRevision resolution: %', actual;
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_results result
  join scaler.query_executions execution
    on execution.query_execution_id = result.query_execution_id
  join scaler.access_decisions decision
    on decision.access_decision_id = result.access_decision_id
   and decision.access_decision_id = execution.access_decision_id
  where execution.graph_version_id = result.graph_version_id
    and decision.request_id = execution.request_id
    and decision.decision = 'ALLOW'
    and decision.evaluated_before_retrieval
    and decision.evaluated_at < execution.started_at
    and decision.resource_scope = jsonb_build_object(
      'fixture_manifest_id', 'a5000000-0000-0000-0000-000000000010',
      'graph_version_id', result.graph_version_id
    );
  if actual <> 10 then
    raise exception 'projection executions do not preserve a prior in-scope ALLOW and immutable GraphVersion';
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_outcomes outcome
  join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
  where fixture.case_key = 'AC05-Q09'
    and outcome.response_kind = 'abstention'
    and outcome.factual_atom_count = 0
    and outcome.resolved_citation_count = 0
    and outcome.citation_completeness is null
    and outcome.citation_assessment = 'not_applicable'
    and btrim(outcome.abstention_reason) <> ''
    and outcome.searched_scope @> jsonb_build_object(
      'stable_key', 'zero_factual_atom_abstention_not_applicable',
      'graph_version_id', 'a0000000-0000-0000-0000-000000000007'
    );
  if actual <> 1 then
    raise exception 'zero-atom query did not abstain with searched scope and not_applicable';
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_atoms atom
  join scaler.claim_revisions revision using (claim_revision_id)
  join scaler.ac05_grounded_projection_results result using (projection_result_id)
  join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
  where (fixture.case_key = 'AC05-Q01' and revision.governance_status = 'approved')
     or (fixture.case_key = 'AC05-Q03' and revision.epistemic_status = 'disputed'
         and revision.content ->> 'polarity' in ('support', 'oppose'))
     or (fixture.case_key = 'AC05-Q04' and revision.epistemic_status = 'unknown')
     or (fixture.case_key = 'AC05-Q06' and revision.governance_status = 'candidate')
     or (fixture.case_key = 'AC05-Q07' and revision.governance_status = 'rejected');
  if actual <> 6 then
    raise exception 'claim, contradiction, unknown, candidate, or rejected projection semantics differ';
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_atoms atom
  join scaler.claim_revisions revision using (claim_revision_id)
  join scaler.ac05_grounded_projection_results result using (projection_result_id)
  join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
  join scaler.tacit_knowledge_records tacit
    on tacit.source_revision_id = atom.source_revision_id
  where fixture.case_key = 'AC05-Q08'
    and revision.content ->> 'human_source_actor_id' = tacit.human_source_actor_id::text;
  if actual <> 1 then
    raise exception 'human tacit projection did not preserve human attribution';
  end if;

  select count(distinct revision.revision) into actual
  from scaler.ac05_grounded_projection_atoms atom
  join scaler.claim_revisions revision using (claim_revision_id)
  join scaler.ac05_grounded_projection_results result using (projection_result_id)
  join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
  where fixture.case_key = 'AC05-Q05'
    and revision.claim_id = 'aa430000-0000-0000-0000-000000000001';
  if actual <> 2 then
    raise exception 'historical as-of projection did not return both immutable revisions';
  end if;

  select count(distinct revision.governance_status) into actual
  from scaler.ac05_grounded_projection_atoms atom
  join scaler.claim_revisions revision using (claim_revision_id)
  join scaler.ac05_grounded_projection_results result using (projection_result_id)
  join scaler.ac05_retrieval_fixture_cases fixture using (fixture_case_id)
  where fixture.case_key = 'AC05-Q10';
  if actual <> 3 then
    raise exception 'mixed scope does not partition approved, candidate, and rejected atoms';
  end if;

  select count(*) into actual
  from scaler.ac05_grounded_projection_results result
  cross join lateral (
    select coalesce(jsonb_agg(jsonb_build_object(
      'ordinal', atom.ordinal,
      'atom_kind', atom.atom_kind,
      'claim_revision_id', atom.claim_revision_id,
      'relationship_assertion_id', atom.relationship_assertion_id,
      'source_revision_id', atom.source_revision_id
    ) order by atom.ordinal), '[]'::jsonb) as atom_bindings
    from scaler.ac05_grounded_projection_atoms atom
    where atom.projection_result_id = result.projection_result_id
  ) aggregate
  where result.result_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', result.fixture_case_id,
    'graph_version_id', result.graph_version_id,
    'response_kind', result.response_kind,
    'searched_scope', result.searched_scope,
    'citation_assessment', result.citation_assessment,
    'abstention_reason', result.abstention_reason,
    'atom_bindings', aggregate.atom_bindings
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 10 then
    raise exception 'projection result hashes are not independently reproducible';
  end if;

  begin
    insert into scaler.ac05_grounded_projection_atoms values (
      'a5600000-0000-0000-0000-000000000401', 99, 'claim_revision',
      'aa440000-0000-0000-0000-000000000002', null,
      '20000000-0000-0000-0000-000000000002'
    );
  exception when others then bad_source_rejected := true;
  end;
  begin
    insert into scaler.ac05_grounded_projection_atoms values (
      'a5600000-0000-0000-0000-000000000401', 99, 'claim_revision',
      null, null, '20000000-0000-0000-0000-000000000001'
    );
  exception when check_violation then untyped_atom_rejected := true;
  end;
  begin
    update scaler.ac05_grounded_projection_results set searched_scope = '{"changed":true}'
    where projection_result_id = 'a5600000-0000-0000-0000-000000000401';
  exception when sqlstate '55000' then result_mutation_rejected := true;
  end;
  begin
    update scaler.ac05_grounded_projection_atoms set source_revision_id = '20000000-0000-0000-0000-000000000002'
    where projection_result_id = 'a5600000-0000-0000-0000-000000000401' and ordinal = 1;
  exception when sqlstate '55000' then atom_mutation_rejected := true;
  end;
  begin
    update scaler.ac05_query_specifications set force_no_match = true
    where query_specification_id = 'a5700000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then specification_mutation_rejected := true;
  end;
  begin
    update scaler.ac05_query_terms set subject_ref = 'changed'
    where query_term_id = 'a5710000-0000-0000-0000-000000000101';
  exception when sqlstate '55000' then term_mutation_rejected := true;
  end;

  if not (bad_source_rejected and untyped_atom_rejected
      and result_mutation_rejected and atom_mutation_rejected
      and specification_mutation_rejected and term_mutation_rejected) then
    raise exception 'grounding or append-only negative controls did not all reject';
  end if;
end;
$$;

select
  'PASS' as ac05_sub_ac_3,
  count(*) as projection_results,
  sum(factual_atom_count) as factual_atoms,
  min(citation_completeness) filter (where factual_atom_count > 0) as minimum_citation_completeness,
  count(*) filter (where response_kind = 'abstention'
    and citation_assessment = 'not_applicable') as zero_atom_abstentions
from scaler.ac05_grounded_projection_outcomes;
