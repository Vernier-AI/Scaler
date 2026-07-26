set search_path = scaler, public, extensions;

begin;

insert into scaler.ac07_okf_export_fixture_cases values (
  'a7400000-0000-0000-0000-000000000001',
  1,
  'non_authoritative_okf_markdown',
  '{"export_schema_version":1,"ledger_hash":"0000000000000000000000000000000000000000000000000000000000000000","record_count":0,"records":[],"relations":[]}',
  E'# Scaler OKF Projection\n\n> NON-AUTHORITATIVE: rebuildable projection; PostgreSQL remains the sole authority.\n\n- Export schema version: 1\n- Ledger hash: `0000000000000000000000000000000000000000000000000000000000000000`\n- Record count: 0\n\n```json\n{"export_schema_version":1,"ledger_hash":"0000000000000000000000000000000000000000000000000000000000000000","record_count":0,"records":[],"relations":[]}\n```\n',
  '6b5aa7d138a4ad36f596c54b6a30cf450fb93f9fc7e91146e2d6fa1d2da16191',
  false
);

select scaler.export_okf_markdown('acceptance-baseline', '2026-07-25T18:30:00Z');

commit;
