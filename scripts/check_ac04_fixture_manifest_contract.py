#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250015_ac04_fixture_manifest.sql"
SEED = ROOT / "supabase/seed_ac04_fixture_manifest.sql"
ACCEPTANCE = ROOT / "tests/ac04_fixture_manifest_contract.sql"
RUNNER = ROOT / "scripts/test_ac04_fixture_manifest_contract.sh"

CASE_ID_PATTERN = re.compile(r"a4000000-0000-0000-0000-00000000010[1-6]")
EXPECTED_CASE_IDS = tuple(
    f"a4000000-0000-0000-0000-00000000010{ordinal}" for ordinal in range(1, 7)
)


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def declared_case_ids(text: str) -> tuple[str, ...]:
    return tuple(dict.fromkeys(CASE_ID_PATTERN.findall(text)))


def main() -> int:
    files = {path: path.read_text(encoding="utf-8") for path in (MIGRATION, SEED, ACCEPTANCE, RUNNER)}

    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    seed_case_ids = declared_case_ids(files[SEED])
    acceptance_case_ids = declared_case_ids(files[ACCEPTANCE])
    if seed_case_ids != EXPECTED_CASE_IDS:
        raise AssertionError(f"seed ac04_fixture_manifest case IDs differ: {seed_case_ids}")
    if acceptance_case_ids != EXPECTED_CASE_IDS:
        raise AssertionError(f"independent contract case IDs differ: {acceptance_case_ids}")

    for token in (
        "create table scaler.ac04_fixture_manifests",
        "scaler.uuid_array_has_unique_members(case_refs)",
        "before update or delete on scaler.ac04_fixture_manifests",
        "check (acceptance_criterion_id = 'AC04')",
        "check (status = 'registered')",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "create temporary table ac04_fixture_manifest",
        "array_agg(fixture_case_id order by ordinal)",
        "jsonb_build_object(",
        "'ac04-fixture-manifest-v1'",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "AC04 FixtureManifest is missing one or more IDs declared in ac04_fixture_manifest",
        "AC04 FixtureManifest contains an ID not declared in ac04_fixture_manifest",
        "AC04 FixtureManifest case IDs do not preserve declared order",
        "AC04 FixtureManifest content hash is not reproducible",
        "expected update and delete of the AC04 FixtureManifest to be rejected",
        "'PASS' as ac04_sub_ac_4_1",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250015_ac04_fixture_manifest.sql",
        "seed_ac04_fixture_manifest.sql",
        "ac04_fixture_manifest_contract.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print("AC04 Sub-AC 4.1 manifest contract preflight PASS: declared_case_ids=6 immutable_rejections=2")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC04 Sub-AC 4.1 manifest contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
