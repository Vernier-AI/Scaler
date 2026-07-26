set search_path = scaler, public, extensions;

do $$
declare
  fixture record;
  actual_json text;
  mutation_rejections integer := 0;
begin
  if (select count(*) from scaler.export_schema_versions) <> 1
     or not exists (
       select 1 from scaler.export_schema_versions version
       join scaler.governance_transitions transition
         on transition.transition_id = version.approved_transition_id
       join scaler.artifact_objects artifact
         on artifact.artifact_object_id = version.schema_artifact_id
       where version.version = 1
         and version.canonicalization_spec = 'RFC 8785'
         and version.text_encoding = 'UTF-8 NFC'
         and version.timestamp_format = 'UTC RFC 3339 microseconds'
         and version.uuid_format = 'lowercase'
         and version.hash_algorithm = 'SHA-256'
         and transition.operation_outcome = 'PASS'
         and (select count(*) from scaler.approval_votes vote
              join scaler.actors actor on actor.actor_id = vote.approver_actor_id
              where vote.transition_id = transition.transition_id
                and vote.outcome = 'approve' and actor.actor_kind = 'human') = 2
         and artifact.sha256 = scaler.canonical_export_sha256(
           '{"canonicalization_spec":"RFC 8785","hash_algorithm":"SHA-256","ledger_hash_scope":{"exclude":["projections","storage_locators","export_runtime_metadata","ledger_state_hash","package_manifest_hash"],"include":"all_authoritative_logical_records_and_relationships"},"package_manifest_scope":{"exclude":["package_manifest_hash"],"include":"sorted_file_manifest"},"text_encoding":"UTF-8 NFC","timestamp_format":"UTC RFC 3339 microseconds","uuid_format":"lowercase","version":1}'
         )
     ) then
    raise exception 'ExportSchemaVersion 1 is not exactly governed and content-addressed';
  end if;

  if (select count(*) from scaler.ac07_canonical_export_fixture_cases) <> 3 then
    raise exception 'canonical export fixture registry must contain exactly three vectors';
  end if;

  for fixture in
    select * from scaler.ac07_canonical_export_fixture_cases order by ordinal
  loop
    actual_json := case fixture.input_kind
      when 'value' then scaler.rfc8785_canonical_json(fixture.input_value)
      when 'set' then scaler.rfc8785_canonical_set(fixture.input_value)
    end;
    if actual_json <> fixture.expected_canonical_json
       or scaler.canonical_export_sha256(actual_json) <> fixture.expected_sha256 then
      raise exception 'canonical export vector % differs: json=%, hash=%',
        fixture.case_key, actual_json, scaler.canonical_export_sha256(actual_json);
    end if;
    if convert_from(convert_to(actual_json, 'UTF8'), 'UTF8') <> actual_json
       or actual_json is not normalized NFC then
      raise exception 'canonical export vector % is not valid UTF-8 NFC', fixture.case_key;
    end if;
  end loop;

  if scaler.rfc8785_canonical_json('{"דּ":1,"😀":2,"€":3}'::jsonb)
       <> '{"דּ":1,"€":3,"😀":2}'
     or scaler.rfc8785_canonical_json('{"דּ":1,"😀":2,"€":3}'::jsonb)
       is not normalized NFC then
    raise exception 'object keys are not ordered by UTF-16 code units';
  end if;

  begin
    update scaler.export_schema_versions set hash_algorithm = 'SHA-1';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac07_canonical_export_fixture_cases;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 2 then
    raise exception 'canonical export governance records are not append-only';
  end if;
end;
$$;

select 'PASS' as ac07_sub_ac_1,
  version,
  canonicalization_spec,
  text_encoding,
  timestamp_format,
  uuid_format,
  hash_algorithm,
  (select count(*) from scaler.ac07_canonical_export_fixture_cases) as canonical_vectors
from scaler.export_schema_versions;
