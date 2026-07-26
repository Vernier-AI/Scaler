\set ON_ERROR_STOP on

set search_path = scaler, public, extensions;
set timezone = 'Asia/Seoul';

do $$
declare
  actual integer;
  expected_ledger_state_hash text;
  provenance_mutation_blocked boolean := false;
  inaccurate_snapshot_blocked boolean := false;
  incomplete_materialization_blocked boolean := false;
begin
  select count(*) into actual
  from scaler.graph_version_source_revisions provenance
  join scaler.fixture_cases fixture
    on fixture.source_revision_id = provenance.source_revision_id
   and fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
  join scaler.source_revisions revision
    on revision.source_revision_id = provenance.source_revision_id
   and revision.ingestion_run_id = provenance.ingestion_run_id
   and revision.original_locator_snapshot = provenance.original_locator_snapshot
   and revision.captured_at = provenance.captured_at
   and revision.observed_at = provenance.observed_at
   and revision.content_hash = provenance.content_hash
  join scaler.ingestion_runs ingestion
    on ingestion.ingestion_run_id = provenance.ingestion_run_id
  join scaler.extraction_run_sources extraction_source
    on extraction_source.source_revision_id = provenance.source_revision_id
  join scaler.extraction_runs extraction
    on extraction.extraction_run_id = extraction_source.extraction_run_id
   and extraction.ingestion_run_id = provenance.ingestion_run_id
  join scaler.graph_versions graph
    on graph.graph_version_id = provenance.graph_version_id
  where provenance.graph_version_id = 'a0000000-0000-0000-0000-000000000002'
    and ingestion.status = 'succeeded'
    and ingestion.completed_at is not null
    and ingestion.completed_at <= graph.created_at
    and provenance.captured_at <= graph.created_at
    and extraction.status = 'succeeded'
    and extraction.validation_error_count = 0
    and extraction.completed_at is not null
    and extraction.completed_at <= graph.created_at;

  if actual <> 20 then
    raise exception 'AC01 GraphVersion does not preserve all 20 completed source lineages: % matched', actual;
  end if;

  if exists (
    select fixture.source_revision_id
    from scaler.fixture_cases fixture
    where fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
    except
    select provenance.source_revision_id
    from scaler.graph_version_source_revisions provenance
    where provenance.graph_version_id = 'a0000000-0000-0000-0000-000000000002'
  ) or exists (
    select provenance.source_revision_id
    from scaler.graph_version_source_revisions provenance
    where provenance.graph_version_id = 'a0000000-0000-0000-0000-000000000002'
    except
    select fixture.source_revision_id
    from scaler.fixture_cases fixture
    where fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
  ) then
    raise exception 'AC01 GraphVersion source membership differs from the registered fixture corpus';
  end if;

  select encode(extensions.digest(convert_to(jsonb_agg(
    jsonb_build_object(
      'source_revision_id', provenance.source_revision_id,
      'ingestion_run_id', provenance.ingestion_run_id,
      'original_locator_snapshot', provenance.original_locator_snapshot,
      'captured_at', to_char(
        provenance.captured_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
      ),
      'observed_at', to_char(
        provenance.observed_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
      ),
      'content_hash', provenance.content_hash
    ) order by provenance.source_revision_id
  )::text, 'UTF8'), 'sha256'), 'hex')
  into expected_ledger_state_hash
  from scaler.graph_version_source_revisions provenance
  where provenance.graph_version_id = 'a0000000-0000-0000-0000-000000000002';

  if expected_ledger_state_hash is distinct from (
    select graph.ledger_state_hash
    from scaler.graph_versions graph
    where graph.graph_version_id = 'a0000000-0000-0000-0000-000000000002'
      and graph.parent_graph_version_id = 'a0000000-0000-0000-0000-000000000001'
      and graph.trigger_type = 'ac01_fixture_ingestion'
      and graph.schema_version = 'ac01-ledger-v1'
  ) then
    raise exception 'AC01 GraphVersion ledger_state_hash does not bind its complete provenance snapshot';
  end if;

  begin
    update scaler.graph_version_source_revisions
    set original_locator_snapshot = original_locator_snapshot || '/rewritten'
    where graph_version_id = 'a0000000-0000-0000-0000-000000000002'
      and source_revision_id = '20000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    provenance_mutation_blocked := true;
  end;
  if not provenance_mutation_blocked then
    raise exception 'GraphVersion provenance snapshot mutation was not rejected';
  end if;

  begin
    insert into scaler.graph_version_source_revisions (
      graph_version_id, source_revision_id, ingestion_run_id, original_locator_snapshot,
      captured_at, observed_at, content_hash
    )
    select
      'a0000000-0000-0000-0000-000000000002', source_revision_id, ingestion_run_id,
      original_locator_snapshot || '/wrong', captured_at, observed_at, content_hash
    from scaler.source_revisions
    where source_revision_id = '20000000-0000-0000-0000-000000000001';
  exception when raise_exception then
    inaccurate_snapshot_blocked := true;
  end;
  if not inaccurate_snapshot_blocked then
    raise exception 'inaccurate GraphVersion provenance snapshot was accepted';
  end if;

  begin
    perform scaler.materialize_graph_version(
      'a0000000-0000-0000-0000-000000000099',
      'a0000000-0000-0000-0000-000000000001',
      '2026-07-25T00:03:00Z',
      '00000000-0000-0000-0000-000000000003',
      'incomplete_fixture_ingestion',
      'ac01-ledger-v1',
      '{}'
    );
  exception when raise_exception then
    incomplete_materialization_blocked := true;
  end;
  if not incomplete_materialization_blocked then
    raise exception 'GraphVersion materialized before its source runs completed';
  end if;
end;
$$;

select
  'PASS' as ac01_sub_ac_3,
  graph.graph_version_id,
  count(provenance.source_revision_id) as preserved_source_revisions,
  count(distinct provenance.ingestion_run_id) as preserved_ingestion_identities,
  bool_and(provenance.original_locator_snapshot = revision.original_locator_snapshot) as locators_preserved,
  bool_and(provenance.captured_at = revision.captured_at) as capture_times_preserved,
  bool_and(provenance.observed_at = revision.observed_at) as observation_times_preserved,
  bool_and(provenance.content_hash = revision.content_hash) as content_hashes_preserved
from scaler.graph_versions graph
join scaler.graph_version_source_revisions provenance
  on provenance.graph_version_id = graph.graph_version_id
join scaler.source_revisions revision
  on revision.source_revision_id = provenance.source_revision_id
where graph.graph_version_id = 'a0000000-0000-0000-0000-000000000002'
group by graph.graph_version_id;
