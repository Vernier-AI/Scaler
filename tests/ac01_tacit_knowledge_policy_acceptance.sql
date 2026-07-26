\set ON_ERROR_STOP on

set search_path = scaler, public, extensions;

create temporary table ac01_tacit_fixture_policy (
  ordinal integer primary key check (ordinal in (19, 20)),
  stable_key text not null unique,
  human_source_actor_id uuid not null,
  sharing_scope text not null check (sharing_scope in ('private', 'restricted_team')),
  payload text not null,
  expected_content_hash text,
  expected_ingestion_status scaler.run_status not null default 'succeeded',
  expected_extraction_status scaler.run_status not null default 'succeeded',
  expected_tacit_epistemic_status scaler.epistemic_status not null default 'observed',
  expected_ai_epistemic_status scaler.epistemic_status not null default 'inferred',
  expected_governance_status scaler.governance_status not null default 'candidate',
  expected_candidate_count integer not null default 1,
  expected_span_count integer not null default 1
) on commit preserve rows;

insert into ac01_tacit_fixture_policy (
  ordinal, stable_key, human_source_actor_id, sharing_scope, payload
) values
  (19, 'tacit-escalation-signal',  '00000000-0000-0000-0000-000000000001', 'restricted_team', 'When a customer asks who personally owns a risky exception, escalate before promising delivery.'),
  (20, 'tacit-security-heuristic', '00000000-0000-0000-0000-000000000002', 'private', 'When evidence and intuition conflict on a security boundary, preserve both and request a fresh test.');

update ac01_tacit_fixture_policy
set expected_content_hash = encode(
  extensions.digest(convert_to(payload, 'UTF8'), 'sha256'),
  'hex'
);

alter table ac01_tacit_fixture_policy
  alter column expected_content_hash set not null;

do $$
declare
  actual integer;
  ai_promotion_blocked boolean := false;
  tacit_promotion_blocked boolean := false;
  approved_ai_insert_blocked boolean := false;
begin
  if (select count(*) from ac01_tacit_fixture_policy) <> 2 then
    raise exception 'explicit AC01 tacit policy corpus must contain exactly two human-authored fixtures';
  end if;

  if (select count(distinct human_source_actor_id) from ac01_tacit_fixture_policy) <> 2
    or (select count(distinct sharing_scope) from ac01_tacit_fixture_policy) <> 2 then
    raise exception 'tacit policy corpus must preserve both human Actors and both declared sharing scopes';
  end if;

  if exists (
    select fixture.fixture_case_id
    from scaler.fixture_cases fixture
    where fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
      and fixture.category = 'tacit'
    except
    select format(
      '90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
    from ac01_tacit_fixture_policy expected
  ) or exists (
    select format(
      '90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
    from ac01_tacit_fixture_policy expected
    except
    select fixture.fixture_case_id
    from scaler.fixture_cases fixture
    where fixture.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
      and fixture.category = 'tacit'
  ) then
    raise exception 'registered tacit fixture identity set differs from the explicit policy corpus';
  end if;

  select count(*) into actual
  from ac01_tacit_fixture_policy expected
  join scaler.fixture_manifests manifest
    on manifest.fixture_manifest_id = 'f0000000-0000-0000-0000-000000000001'
   and manifest.acceptance_criterion_id = 'AC01'
   and manifest.version = 'ac01-corpus-v1'
   and manifest.status = 'registered'
   and manifest.category_count_map ->> 'tacit' = '2'
  join scaler.fixture_cases fixture
    on fixture.fixture_case_id = format(
      '90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
   and fixture.fixture_case_id = any(manifest.case_refs)
   and fixture.fixture_manifest_id = manifest.fixture_manifest_id
   and fixture.stable_key = expected.stable_key
   and fixture.category = 'tacit'
   and fixture.expected_candidate_count = expected.expected_candidate_count
   and fixture.expected_span_count = expected.expected_span_count
   and fixture.expected_content_hash = expected.expected_content_hash
   and fixture.expected_ingestion_status = expected.expected_ingestion_status
   and fixture.expected_extraction_status = expected.expected_extraction_status
  join scaler.source_revisions revision
    on revision.source_revision_id = fixture.source_revision_id
   and revision.source_revision_id = format(
      '20000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
   and revision.original_locator_snapshot =
      'human-note://' || expected.human_source_actor_id::text || '/' || expected.stable_key
   and revision.content_hash = expected.expected_content_hash
   and revision.observed_at <= revision.captured_at
  join scaler.sources source
    on source.source_id = revision.source_id
   and source.source_system = 'human_note'
   and source.original_locator = revision.original_locator_snapshot
   and source.authority_class = 'human_primary'
   and source.read_write_direction = 'read_only'
  join scaler.artifact_objects payload_artifact
    on payload_artifact.artifact_object_id = revision.immutable_payload_artifact_id
   and payload_artifact.artifact_kind = 'source_revision_payload'
   and payload_artifact.sha256 = expected.expected_content_hash
   and payload_artifact.content_address = 'sha256/' || expected.expected_content_hash
   and payload_artifact.byte_length = octet_length(expected.payload)
   and payload_artifact.media_type = 'text/plain; charset=utf-8'
   and payload_artifact.storage_bucket_ref = 'knowledge-artifacts-private'
  join scaler.ingestion_runs ingestion
    on ingestion.ingestion_run_id = revision.ingestion_run_id
   and ingestion.connector = 'human_note'
   and ingestion.initiated_by_actor_id = expected.human_source_actor_id
   and ingestion.read_count = 1
   and ingestion.write_count = 0
   and ingestion.status = expected.expected_ingestion_status
  join scaler.extraction_runs extraction
    on extraction.ingestion_run_id = ingestion.ingestion_run_id
   and extraction.validation_error_count = 0
   and extraction.source_span_count = expected.expected_span_count
   and extraction.status = expected.expected_extraction_status
  join scaler.extraction_schema_versions schema_version
    on schema_version.extraction_schema_version_id = extraction.extraction_schema_version_id
   and schema_version.json_schema_dialect = 'https://json-schema.org/draft/2020-12/schema'
   and 'tacit_ai_interpretation' = any(schema_version.allowed_output_types)
  join scaler.extraction_run_sources extraction_source
    on extraction_source.extraction_run_id = extraction.extraction_run_id
   and extraction_source.source_revision_id = revision.source_revision_id
  join scaler.source_spans span
    on span.source_revision_id = revision.source_revision_id
   and span.source_span_id = format(
      '60000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
   and span.locator_type = 'utf8_byte_offset'
   and span.start_locator = 0
   and span.end_locator = octet_length(expected.payload)
   and span.end_locator <= payload_artifact.byte_length
   and span.excerpt_hash = expected.expected_content_hash
  join scaler.candidate_outputs ai
    on ai.extraction_run_id = extraction.extraction_run_id
   and ai.candidate_output_id = format(
      '70000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
   and ai.output_type = 'tacit_ai_interpretation'
   and ai.epistemic_status = expected.expected_ai_epistemic_status
   and ai.governance_status = expected.expected_governance_status
   and ai.payload = jsonb_build_object(
      'schema_version', 'ac01-candidate-v1',
      'output_type', 'tacit_ai_interpretation',
      'source_span_refs', jsonb_build_array(span.source_span_id),
      'interpretation', expected.payload
    )
  join scaler.actors ai_actor
    on ai_actor.actor_id = ai.created_by_actor_id
   and ai_actor.actor_kind = 'agent'
  join scaler.candidate_output_spans candidate_span
    on candidate_span.candidate_output_id = ai.candidate_output_id
   and candidate_span.source_span_id = span.source_span_id
  join scaler.tacit_knowledge_records tacit
    on tacit.source_revision_id = revision.source_revision_id
   and tacit.tacit_knowledge_record_id = format(
      'd0000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
    )::uuid
   and tacit.tacit_knowledge_record_id <> ai.candidate_output_id
   and tacit.human_source_actor_id = expected.human_source_actor_id
   and tacit.captured_at = revision.captured_at
   and tacit.context = expected.stable_key
   and tacit.content = expected.payload
   and tacit.sharing_scope = expected.sharing_scope
   and tacit.epistemic_status = expected.expected_tacit_epistemic_status
   and tacit.governance_status = expected.expected_governance_status
   and tacit.ai_interpretation_candidate_id = ai.candidate_output_id
  join scaler.actors human_actor
    on human_actor.actor_id = tacit.human_source_actor_id
   and human_actor.actor_kind = 'human';

  if actual <> 2 then
    raise exception 'one or more tacit fixtures lack exact Actor, scope, manifest, hash, span, status, or separate AI-candidate results: % of 2 matched', actual;
  end if;

  if exists (
    select 1
    from scaler.tacit_knowledge_records tacit
    join scaler.candidate_outputs ai
      on ai.candidate_output_id = tacit.ai_interpretation_candidate_id
    where tacit.governance_status <> 'candidate'
       or ai.governance_status <> 'candidate'
       or ai.output_type <> 'tacit_ai_interpretation'
  ) then
    raise exception 'tacit content or its AI interpretation was promoted into shared official knowledge';
  end if;

  begin
    update scaler.candidate_outputs
    set governance_status = 'approved'
    where candidate_output_id = '70000000-0000-0000-0000-000000000019';
  exception when sqlstate '55000' then
    ai_promotion_blocked := true;
  end;
  if not ai_promotion_blocked then
    raise exception 'append-only guard did not block AI tacit interpretation promotion';
  end if;

  begin
    update scaler.tacit_knowledge_records
    set governance_status = 'approved'
    where tacit_knowledge_record_id = 'd0000000-0000-0000-0000-000000000019';
  exception when sqlstate '55000' then
    tacit_promotion_blocked := true;
  end;
  if not tacit_promotion_blocked then
    raise exception 'append-only guard did not block human tacit record promotion';
  end if;

  begin
    insert into scaler.candidate_outputs (
      candidate_output_id, extraction_run_id, output_type, payload,
      epistemic_status, governance_status, created_by_actor_id, created_at
    )
    select
      '7f000000-0000-0000-0000-000000000019', extraction_run_id, output_type, payload,
      epistemic_status, 'approved', created_by_actor_id, created_at
    from scaler.candidate_outputs
    where candidate_output_id = '70000000-0000-0000-0000-000000000019';
  exception when check_violation then
    approved_ai_insert_blocked := true;
  end;
  if not approved_ai_insert_blocked then
    raise exception 'database accepted a newly inserted approved AI tacit interpretation';
  end if;
end;
$$;

select
  'PASS' as ac01_sub_ac_4,
  count(distinct tacit.tacit_knowledge_record_id) as human_tacit_records,
  count(distinct tacit.human_source_actor_id) as attributed_human_actors,
  count(distinct tacit.sharing_scope) as retained_sharing_scopes,
  count(distinct ai.candidate_output_id) as separate_ai_candidates,
  count(distinct span.source_span_id) as typed_bounded_source_spans,
  bool_and(revision.content_hash = expected.expected_content_hash) as hashes_match,
  bool_and(tacit.governance_status = 'candidate'
    and ai.governance_status = 'candidate') as candidate_only
from ac01_tacit_fixture_policy expected
join scaler.fixture_cases fixture
  on fixture.fixture_case_id = format(
    '90000000-0000-0000-0000-%s', lpad(expected.ordinal::text, 12, '0')
  )::uuid
join scaler.source_revisions revision on revision.source_revision_id = fixture.source_revision_id
join scaler.source_spans span on span.source_revision_id = revision.source_revision_id
join scaler.tacit_knowledge_records tacit on tacit.source_revision_id = revision.source_revision_id
join scaler.candidate_outputs ai on ai.candidate_output_id = tacit.ai_interpretation_candidate_id;
