set search_path = scaler, public, extensions;

do $$
declare
  fixture scaler.ac07_okf_export_fixture_cases%rowtype;
  fixture_markdown text;
  baseline_record_hashes text[];
  baseline_ledger_hash text;
  baseline_manifest_hash text;
  repeated_hash text;
  mutation_rejections integer := 0;
begin
  perform scaler.validate_export_relation_registry();

  if (select count(*) from scaler.ac07_okf_export_fixture_cases) <> 1 then
    raise exception 'OKF export fixture registry must contain exactly one vector';
  end if;

  select * into strict fixture
  from scaler.ac07_okf_export_fixture_cases
  where case_key = 'non_authoritative_okf_markdown';

  fixture_markdown := scaler.okf_markdown_from_manifest(fixture.canonical_manifest);
  if fixture.expected_authoritative
     or fixture_markdown <> fixture.expected_markdown
     or scaler.canonical_export_sha256(fixture_markdown) <> fixture.expected_sha256 then
    raise exception 'deterministic OKF Markdown vector or independent hash differs';
  end if;

  if fixture_markdown not like E'# Scaler OKF Projection\n\n> NON-AUTHORITATIVE:%'
     or fixture_markdown not like '%PostgreSQL remains the sole authority.%' then
    raise exception 'OKF Markdown is not explicitly marked non-authoritative';
  end if;

  select array_agg(record_hash order by relation_name, stable_id)
  into baseline_record_hashes
  from scaler.canonical_ledger_records();
  baseline_ledger_hash := scaler.canonical_ledger_hash();
  baseline_manifest_hash := scaler.canonical_manifest_hash();

  repeated_hash := scaler.export_okf_markdown(
    'acceptance-baseline', '2026-07-25T18:31:00Z'
  );
  if repeated_hash <> scaler.okf_markdown_hash()
     or not exists (
       select 1 from scaler.okf_markdown_exports
       where projection_key = 'acceptance-baseline'
         and markdown = scaler.okf_markdown_document()
         and okf_sha256 = repeated_hash
         and source_ledger_hash = baseline_ledger_hash
         and source_manifest_hash = baseline_manifest_hash
         and exported_at = '2026-07-25T18:31:00Z'
         and not authoritative
     ) then
    raise exception 'OKF Markdown export is not deterministic, separately hashed, or non-authoritative';
  end if;

  insert into scaler.okf_markdown_exports (
    projection_key, markdown, okf_sha256, source_ledger_hash,
    source_manifest_hash, exported_at, authoritative
  ) values (
    'acceptance-altered-projection', '# independently altered projection' || E'\n',
    scaler.canonical_export_sha256('# independently altered projection' || E'\n'),
    baseline_ledger_hash, baseline_manifest_hash, '2026-07-25T18:32:00Z', false
  );

  if (select array_agg(record_hash order by relation_name, stable_id)
      from scaler.canonical_ledger_records()) is distinct from baseline_record_hashes
     or scaler.canonical_ledger_hash() <> baseline_ledger_hash
     or scaler.canonical_manifest_hash() <> baseline_manifest_hash then
    raise exception 'OKF projection content affected an authoritative record, ledger, or manifest hash';
  end if;

  update scaler.okf_markdown_exports
  set markdown = '# changed again' || E'\n',
      okf_sha256 = scaler.canonical_export_sha256('# changed again' || E'\n'),
      exported_at = '2026-07-25T18:33:00Z'
  where projection_key = 'acceptance-altered-projection';

  if (select array_agg(record_hash order by relation_name, stable_id)
      from scaler.canonical_ledger_records()) is distinct from baseline_record_hashes
     or scaler.canonical_ledger_hash() <> baseline_ledger_hash
     or scaler.canonical_manifest_hash() <> baseline_manifest_hash then
    raise exception 'OKF projection mutation affected an authoritative hash';
  end if;

  begin
    insert into scaler.okf_markdown_exports (
      projection_key, markdown, okf_sha256, source_ledger_hash,
      source_manifest_hash, exported_at, authoritative
    ) values (
      'invalid-authority', '# invalid', scaler.canonical_export_sha256('# invalid'),
      baseline_ledger_hash, baseline_manifest_hash, '2026-07-25T18:34:00Z', true
    );
    raise exception 'authoritative OKF projection was accepted';
  exception when check_violation then null;
  end;

  begin
    update scaler.ac07_okf_export_fixture_cases set ordinal = 2;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac07_okf_export_fixture_cases;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 2 then
    raise exception 'OKF acceptance fixture is not append-only';
  end if;
end;
$$;

select 'PASS' as ac07_sub_ac_4,
  projection_key,
  okf_sha256,
  authoritative,
  source_ledger_hash,
  source_manifest_hash
from scaler.okf_markdown_exports
where projection_key = 'acceptance-baseline';
