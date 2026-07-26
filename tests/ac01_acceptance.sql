\set ON_ERROR_STOP on

do $$
declare
  actual integer;
  mutation_blocked boolean := false;
  bounds_blocked boolean := false;
begin
  select cardinality(case_refs) into actual
  from scaler.fixture_manifests
  where fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    and acceptance_criterion_id = 'AC01'
    and version = 'ac01-corpus-v1'
    and status = 'registered'
    and category_count_map = '{"blueprint":5,"decision":4,"disagreement":3,"operational":6,"tacit":2}'::jsonb;
  if actual is distinct from 20 then raise exception 'AC01 manifest is not the exact registered 20-case corpus'; end if;

  select count(*) into actual
  from scaler.governance_transitions gt
  join scaler.approval_votes ceo on ceo.transition_id = gt.transition_id and ceo.approver_role = 'ceo' and ceo.outcome = 'approve'
  join scaler.approval_votes cto on cto.transition_id = gt.transition_id and cto.approver_role = 'cto' and cto.outcome = 'approve'
  join scaler.actors ceo_actor on ceo_actor.actor_id = ceo.approver_actor_id and ceo_actor.actor_kind = 'human'
  join scaler.actors cto_actor on cto_actor.actor_id = cto.approver_actor_id and cto_actor.actor_kind = 'human'
  where gt.transition_id in (
    'b0000000-0000-0000-0000-000000000003',
    'f0000000-0000-0000-0000-000000000002'
  ) and gt.operation_outcome = 'PASS' and gt.effective_at is not null;
  if actual <> 2 then raise exception 'schema and fixture registration lack distinct CEO/CTO human approvals'; end if;

  select count(*) into actual
  from scaler.fixture_cases fc
  join scaler.fixture_manifests fm on fm.fixture_manifest_id = fc.fixture_manifest_id
  where fc.fixture_case_id = any(fm.case_refs)
    and fc.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001';
  if actual <> 20 then raise exception 'manifest case_refs do not resolve to exactly 20 immutable cases'; end if;

  select count(*) into actual
  from scaler.fixture_cases fc
  join scaler.source_revisions sr on sr.source_revision_id = fc.source_revision_id
  join scaler.sources s on s.source_id = sr.source_id
  join scaler.artifact_objects a on a.artifact_object_id = sr.immutable_payload_artifact_id
  join scaler.ingestion_runs ir on ir.ingestion_run_id = sr.ingestion_run_id
  join scaler.extraction_runs er on er.ingestion_run_id = ir.ingestion_run_id
  join scaler.model_route_versions mr on mr.model_route_version_id = er.model_route_version_id
  join scaler.extraction_run_sources ers
    on ers.extraction_run_id = er.extraction_run_id and ers.source_revision_id = sr.source_revision_id
  where fc.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    and ir.status = fc.expected_ingestion_status and ir.status = 'succeeded'
    and er.status = fc.expected_extraction_status and er.status = 'succeeded'
    and er.validation_error_count = 0
    and mr.output_schema_version = 'ac01-candidate-v1'
    and sr.original_locator_snapshot = s.original_locator
    and sr.content_hash = fc.expected_content_hash
    and sr.content_hash = a.sha256
    and sr.captured_at is not null and sr.observed_at is not null
    and sr.ingestion_run_id is not null;
  if actual <> 20 then raise exception 'not every fixture has one successful, hash-valid ingestion/revision/extraction lineage'; end if;

  select count(*) into actual
  from scaler.fixture_cases fc
  join scaler.source_revisions sr on sr.source_revision_id = fc.source_revision_id
  join scaler.source_spans ss on ss.source_revision_id = sr.source_revision_id
  join scaler.artifact_objects a on a.artifact_object_id = sr.immutable_payload_artifact_id
  join scaler.extraction_run_sources ers on ers.source_revision_id = sr.source_revision_id
  join scaler.candidate_outputs co on co.extraction_run_id = ers.extraction_run_id
  join scaler.candidate_output_spans cos
    on cos.candidate_output_id = co.candidate_output_id and cos.source_span_id = ss.source_span_id
  where fc.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    and ss.locator_type = 'utf8_byte_offset'
    and ss.start_locator = 0 and ss.end_locator <= a.byte_length
    and ss.excerpt_hash = sr.content_hash
    and co.governance_status = 'candidate'
    and co.payload ->> 'schema_version' = 'ac01-candidate-v1'
    and co.payload ->> 'output_type' = co.output_type
    and jsonb_array_length(co.payload -> 'source_span_refs') = 1
    and co.payload -> 'source_span_refs' ->> 0 = ss.source_span_id::text;
  if actual <> 20 then raise exception 'not every output has one schema-valid candidate and typed bounded SourceSpan'; end if;

  select count(*) into actual from (
    select fc.fixture_case_id
    from scaler.fixture_cases fc
    join scaler.source_revisions sr on sr.source_revision_id = fc.source_revision_id
    join scaler.source_spans ss on ss.source_revision_id = sr.source_revision_id
    join scaler.extraction_run_sources ers on ers.source_revision_id = sr.source_revision_id
    join scaler.candidate_outputs co on co.extraction_run_id = ers.extraction_run_id
    where fc.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    group by fc.fixture_case_id, fc.expected_candidate_count, fc.expected_span_count
    having count(distinct co.candidate_output_id) = fc.expected_candidate_count
       and count(distinct ss.source_span_id) = fc.expected_span_count
  ) exact_counts;
  if actual <> 20 then raise exception 'per-case expected and actual candidate/span counts differ'; end if;

  select count(*) into actual
  from scaler.tacit_knowledge_records tkr
  join scaler.actors human on human.actor_id = tkr.human_source_actor_id and human.actor_kind = 'human'
  join scaler.candidate_outputs ai on ai.candidate_output_id = tkr.ai_interpretation_candidate_id
  join scaler.extraction_run_sources ers on ers.extraction_run_id = ai.extraction_run_id
  where tkr.source_revision_id = ers.source_revision_id
    and tkr.tacit_knowledge_record_id <> ai.candidate_output_id
    and tkr.sharing_scope in ('private', 'restricted_team')
    and tkr.governance_status = 'candidate'
    and ai.output_type = 'tacit_ai_interpretation'
    and ai.epistemic_status = 'inferred'
    and ai.governance_status = 'candidate';
  if actual <> 2 then raise exception 'the two tacit items did not preserve human attribution/scope and separate AI candidates'; end if;

  select count(*) into actual
  from scaler.candidate_outputs co
  join scaler.extraction_run_sources ers on ers.extraction_run_id = co.extraction_run_id
  join scaler.tacit_knowledge_records tkr on tkr.source_revision_id = ers.source_revision_id
  where co.governance_status <> 'candidate' or tkr.governance_status <> 'candidate';
  if actual <> 0 then raise exception 'tacit content was promoted into shared official fact'; end if;

  select count(*) into actual
  from scaler.fixture_executions fe
  join scaler.fixture_manifests fm on fm.fixture_manifest_id = fe.fixture_manifest_id
  join scaler.graph_versions gv on gv.graph_version_id = fe.graph_version_id
  where fm.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    and fe.status = 'succeeded'
    and fe.actual_category_count_map = fm.category_count_map
    and fe.actual_candidate_count = 20
    and fe.actual_span_count = 20
    and fe.actual_manifest_hash = fm.content_hash
    and gv.parent_graph_version_id = 'a0000000-0000-0000-0000-000000000001'
    and gv.trigger_type = 'ac01_fixture_ingestion';
  if actual <> 1 then raise exception 'fixture execution counts/hash/status or resulting GraphVersion differ from manifest'; end if;

  begin
    update scaler.source_revisions
    set original_locator_snapshot = original_locator_snapshot || '/rewritten'
    where source_revision_id = '20000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'SourceRevision append-only guard did not reject update'; end if;

  begin
    insert into scaler.source_spans values (
      '60000000-0000-0000-0000-000000000099',
      '20000000-0000-0000-0000-000000000001',
      'utf8_byte_offset', 0, 2147483647,
      repeat('0', 64)
    );
  exception when raise_exception then bounds_blocked := true;
  end;
  if not bounds_blocked then raise exception 'out-of-bounds SourceSpan was accepted'; end if;
end;
$$;

select
  fm.acceptance_criterion_id,
  cardinality(fm.case_refs) as fixture_items,
  fm.category_count_map,
  count(distinct sr.source_revision_id) as source_revisions,
  count(distinct er.extraction_run_id) as extraction_runs,
  count(distinct co.candidate_output_id) as candidate_outputs,
  count(distinct ss.source_span_id) as source_spans,
  fe.status,
  gv.graph_version_id
from scaler.fixture_manifests fm
join scaler.fixture_cases fc on fc.fixture_manifest_id = fm.fixture_manifest_id
join scaler.source_revisions sr on sr.source_revision_id = fc.source_revision_id
join scaler.source_spans ss on ss.source_revision_id = sr.source_revision_id
join scaler.extraction_run_sources ers on ers.source_revision_id = sr.source_revision_id
join scaler.extraction_runs er on er.extraction_run_id = ers.extraction_run_id
join scaler.candidate_outputs co on co.extraction_run_id = er.extraction_run_id
join scaler.fixture_executions fe on fe.fixture_manifest_id = fm.fixture_manifest_id
join scaler.graph_versions gv on gv.graph_version_id = fe.graph_version_id
group by fm.acceptance_criterion_id, fm.case_refs, fm.category_count_map, fe.status, gv.graph_version_id;
