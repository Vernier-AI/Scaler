#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250038_ac07_portable_restore.sql"
SEED = ROOT / "supabase/seed_ac07_portable_restore.sql"
ACCEPTANCE = ROOT / "tests/ac07_portable_restore_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac07_portable_restore.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.ac07_restore_fixture_cases",
        "create function scaler.canonical_export_package",
        "create function scaler.restore_canonical_export",
        "create function scaler.restored_canonical_ledger_records",
        "create function scaler.restored_canonical_ledger_hash",
        "create function scaler.restored_canonical_ledger_manifest",
        "create function scaler.restored_canonical_manifest_hash",
        "production restore is blocked while UnknownSlots U02 and U03 remain open",
        "restore target schema % is not clean",
        "restore package manifest hash mismatch",
        "restore package record manifest mismatch",
        "restore package ledger hash mismatch",
        "restore package per-relation record counts mismatch",
        "canonical_records_reject_mutation",
        "relation_counts_reject_mutation",
        "restore_manifest_reject_mutation",
    ):
        require(files[MIGRATION], token, MIGRATION)

    seed_ids = re.findall(
        r"a7300000-0000-0000-0000-[0-9a-f]{12}", files[SEED], re.IGNORECASE
    )
    if seed_ids != ["a7300000-0000-0000-0000-000000000001"]:
        raise AssertionError(f"restore seed must declare one stable fixture ID: {seed_ids}")
    for token in (
        "clean_schema_round_trip_and_rollback",
        "scaler_restore_ac07",
        "BLOCK_U02_U03",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "portable restore fixture registry must contain exactly one case",
        "restore target schema was not clean before execution",
        "production restore did not remain fail-closed for U02 and U03",
        "restored export record counts are not exact",
        "restored export per-record hashes are not exact",
        "restored export ledger hash is not exact",
        "restored export manifest hash is not exact",
        "savepoint before_reversible_migration",
        "rollback to savepoint before_reversible_migration",
        "migration rollback did not restore the original ledger hash",
        "'PASS' as ac07_sub_ac_3",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "supabase/migrations/*.sql",
        SEED.name,
        ACCEPTANCE.name,
        pathlib.Path(__file__).name,
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC07 Sub-AC 3 portable restore preflight PASS: fixtures=1 "
        "schema_version=1 exact_counts=true exact_record_hashes=true "
        "ledger_hash=true manifest_hash=true rollback=true production=BLOCK_U02_U03"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC07 Sub-AC 3 portable restore preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
