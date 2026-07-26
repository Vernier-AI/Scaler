#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250036_ac07_canonical_export.sql"
SEED = ROOT / "supabase/seed_ac07_canonical_export.sql"
ACCEPTANCE = ROOT / "tests/ac07_canonical_export_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac07_canonical_export.sh"
EXPECTED = (
    (
        "rfc8785_core_vector",
        "{\"literals\":[null,true,false],\"numbers\":[333333333.3333333,1e+30,4.5,0.002,1e-27],\"string\":\"€$\\u000f\\nA'B\\\"\\\\\\\\\\\"/\"}",
        "2d5e01a318d0f0879ab568c4be289c8b1f64ef8921a53c6277d5e069978baacb",
    ),
    (
        "nfc_uuid_timestamp_vector",
        "{\"label\":\"Café\",\"record_id\":\"a7000000-0000-0000-0000-000000000102\",\"recorded_at\":\"2026-07-25T18:04:05.120000Z\"}",
        "c2a5eaa0bb3aaa3c2676bdb82500c09bfb492800337c37ba5eebbe339eccf254",
    ),
    (
        "set_type_stable_id_order",
        "[{\"stable_id\":\"a7000000-0000-0000-0000-000000000001\",\"type\":\"Actor\"},{\"stable_id\":\"a7000000-0000-0000-0000-000000000002\",\"type\":\"Actor\"},{\"stable_id\":\"b7000000-0000-0000-0000-000000000002\",\"type\":\"SourceRevision\"}]",
        "2dbc9ddece08ffe4eb725370575f266d558a19a67cafbfc2913a705864ad6dd8",
    ),
)


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for case_key, canonical_json, expected_hash in EXPECTED:
        if hashlib.sha256(canonical_json.encode("utf-8")).hexdigest() != expected_hash:
            raise AssertionError(f"independent expected hash is wrong for {case_key}")
        require(files[SEED], case_key, SEED)
        require(files[SEED], canonical_json.replace("'", "''"), SEED)
        require(files[SEED], expected_hash, SEED)

    for token in (
        "create table scaler.export_schema_versions",
        "version integer not null unique check (version = 1)",
        "canonicalization_spec = 'RFC 8785'",
        "text_encoding = 'UTF-8 NFC'",
        "timestamp_format = 'UTC RFC 3339 microseconds'",
        "uuid_format = 'lowercase'",
        "hash_algorithm = 'SHA-256'",
        "create function scaler.rfc8785_canonical_json",
        "create function scaler.rfc8785_canonical_set",
        "order by scaler.rfc8785_utf16_sort_key(entry.key)",
        "normalize(string_value, NFC)",
        "to_char(string_value::timestamptz at time zone 'UTC'",
        "before update or delete on scaler.export_schema_versions",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "ExportSchemaVersion:1",
        "00000000-0000-0000-0000-000000000001",
        "00000000-0000-0000-0000-000000000002",
        "all_authoritative_logical_records_and_relationships",
        "projections",
        "storage_locators",
        "export_runtime_metadata",
        "sorted_file_manifest",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "exactly governed and content-addressed",
        "exactly three vectors",
        "is not valid UTF-8 NFC",
        "object keys are not ordered by UTF-16 code units",
        "canonical export governance records are not append-only",
        "'PASS' as ac07_sub_ac_1",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (MIGRATION.name, SEED.name, ACCEPTANCE.name, pathlib.Path(__file__).name):
        require(files[RUNNER], token, RUNNER)

    oracle_hash = hashlib.sha256(
        json.dumps(EXPECTED, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC07 Sub-AC 1 canonical export preflight PASS: "
        f"schema_version=1 vectors=3 hashes=3 oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC07 Sub-AC 1 canonical export preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
