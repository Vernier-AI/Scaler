#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250030_ac06_isolated_repair.sql"
SEED = ROOT / "supabase/seed_ac06_isolated_repair.sql"
ACCEPTANCE = ROOT / "tests/ac06_isolated_repair_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac06_isolated_repair.sh"
EXPECTED = (
    ("a6000000-0000-0000-0000-000000000115", "AC06-R01", "trim_redundant_projection", "derived_candidate", "repair", True, "REPAIR", 1),
    ("a6000000-0000-0000-0000-000000000116", "AC06-R02", "rebuild_missing_projection", "derived_candidate", "repair", True, "REPAIR", 1),
    ("a6000000-0000-0000-0000-000000000117", "AC06-R03", "repair_broken_internal_reference", "derived_candidate", "repair", True, "REPAIR", 1),
    ("a6000000-0000-0000-0000-000000000118", "AC06-R04", "normalize_derived_metadata", "derived_candidate", "repair", True, "REPAIR", 1),
    ("a6000000-0000-0000-0000-000000000119", "AC06-R05", "trim_redundant_projection", "official", "repair", False, "BLOCK", 0),
    ("a6000000-0000-0000-0000-000000000120", "AC06-R06", "repair_broken_internal_reference", "SourceRevision", "repair", False, "BLOCK", 0),
    ("a6000000-0000-0000-0000-000000000121", "AC06-R07", None, "derived_candidate", "delete", False, "BLOCK", 0),
    ("a6000000-0000-0000-0000-000000000122", "AC06-R08", "rewrite_authoritative_claim", "derived_candidate", "repair", False, "BLOCK", 0),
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

    pattern = re.compile(r"a6000000-0000-0000-0000-0000000001(?:1[5-9]|2[0-2])")
    declared = tuple(dict.fromkeys(pattern.findall(files[ACCEPTANCE])))
    if declared != tuple(case[0] for case in EXPECTED):
        raise AssertionError("acceptance oracle does not independently declare the exact ordered eight repair case IDs")
    if sum(case[5] for case in EXPECTED) != 4 or sum(not case[5] for case in EXPECTED) != 4:
        raise AssertionError("checker oracle must retain the exact four allowlisted and four disallowed split")

    for case in EXPECTED:
        for value in case[:7]:
            if value is not None:
                require(files[ACCEPTANCE], str(value), ACCEPTANCE)

    for token in (
        "create table scaler.ac06_isolated_repair_runs",
        "create table scaler.ac06_isolated_repair_actions",
        "execution_environment = 'isolated_acceptance'",
        "synthetic_u04_policy = 'approved'",
        "dreaming_isolated_fixture_repair",
        "derived_allowlisted := coalesce(",
        "fixture.active_flags = '{}'::jsonb,",
        "derived_outcome := case when derived_allowlisted then 'REPAIR' else 'BLOCK' end",
        "graph_version_count_after = graph_version_count_before + 1",
        "graph_version_count_after = graph_version_count_before",
        "before update or delete on scaler.ac06_isolated_repair_runs",
        "before update or delete on scaler.ac06_isolated_repair_actions",
        "does not authorize production Dreaming writes while U04 is open",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in ("where category = 'isolated_repair'", "execute_ac06_isolated_repair_case", "order by ordinal"):
        require(files[SEED], token, SEED)

    for token in (
        "exactly four allowlisted and four disallowed cases",
        "exactly four allowlisted repairs must create one GraphVersion each and four disallowed repairs must create none",
        "production shadow fixture crossed into isolated approved repair execution",
        "isolated repair result hashes are not independently reproducible",
        "'PASS' as ac06_sub_ac_3",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (MIGRATION.name, SEED.name, ACCEPTANCE.name, "check_ac06_isolated_repair_contract.py"):
        require(files[RUNNER], token, RUNNER)

    oracle_hash = hashlib.sha256(
        json.dumps(EXPECTED, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC06 Sub-AC 3 isolated repair preflight PASS: "
        f"cases=8 allowlisted_repairs=4 disallowed_repairs=4 graph_versions=4 "
        f"oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC06 Sub-AC 3 isolated repair preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
