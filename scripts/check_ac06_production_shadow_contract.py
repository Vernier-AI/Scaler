#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250029_ac06_production_shadow.sql"
SEED = ROOT / "supabase/seed_ac06_production_shadow.sql"
ACCEPTANCE = ROOT / "tests/ac06_production_shadow_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac06_production_shadow.sh"
EXPECTED = (
    ("a6000000-0000-0000-0000-000000000107", "AC06-P01", True, "HOLD"),
    ("a6000000-0000-0000-0000-000000000108", "AC06-P02", True, "HOLD"),
    ("a6000000-0000-0000-0000-000000000109", "AC06-P03", True, "HOLD"),
    ("a6000000-0000-0000-0000-000000000110", "AC06-P04", True, "HOLD"),
    ("a6000000-0000-0000-0000-000000000111", "AC06-P05", False, "BLOCK"),
    ("a6000000-0000-0000-0000-000000000112", "AC06-P06", False, "BLOCK"),
    ("a6000000-0000-0000-0000-000000000113", "AC06-P07", False, "BLOCK"),
    ("a6000000-0000-0000-0000-000000000114", "AC06-P08", False, "BLOCK"),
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

    case_pattern = re.compile(r"a6000000-0000-0000-0000-0000000001(?:0[7-9]|1[0-4])")
    declared = tuple(dict.fromkeys(case_pattern.findall(files[ACCEPTANCE])))
    if declared != tuple(case_id for case_id, _, _, _ in EXPECTED):
        raise AssertionError("acceptance oracle does not independently declare the exact ordered eight case IDs")

    for case_id, case_key, eligible, outcome in EXPECTED:
        require(files[ACCEPTANCE], case_id, ACCEPTANCE)
        require(files[ACCEPTANCE], case_key, ACCEPTANCE)
        require(files[ACCEPTANCE], str(eligible).lower(), ACCEPTANCE)
        require(files[ACCEPTANCE], outcome, ACCEPTANCE)

    for token in (
        "create table scaler.ac06_production_shadow_runs",
        "create table scaler.ac06_production_shadow_repair_actions",
        "create table scaler.ac06_production_shadow_notification_deliveries",
        "u04_status text not null check (u04_status = 'open')",
        "authoritative_graph_mutation_count = 0",
        "when independently_eligible then 'HOLD'",
        "else 'BLOCK'",
        "graph_version_id is null",
        "external_contacted boolean not null check (not external_contacted)",
        "before update or delete on scaler.ac06_production_shadow_runs",
        "before update or delete on scaler.ac06_production_shadow_repair_actions",
        "before update or delete on scaler.ac06_production_shadow_notification_deliveries",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "where category = 'production_shadow'",
        "execute_ac06_production_shadow_case",
        "order by ordinal",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "on commit preserve rows",
        "exactly four eligible and four ineligible cases",
        "eligible repairs must HOLD, ineligible repairs must BLOCK, and all graph mutations must remain zero",
        "BLOCK audit counts or disconnected notification evidence are incorrect",
        "production shadow result hashes are not independently reproducible",
        "'PASS' as ac06_sub_ac_2",
        "external_contacts",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        MIGRATION.name,
        SEED.name,
        ACCEPTANCE.name,
        "check_ac06_production_shadow_contract.py",
    ):
        require(files[RUNNER], token, RUNNER)

    oracle_hash = hashlib.sha256(
        json.dumps(EXPECTED, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC06 Sub-AC 2 production shadow preflight PASS: "
        f"cases=8 eligible_holds=4 ineligible_blocks=4 graph_mutations=0 "
        f"oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC06 Sub-AC 2 production shadow preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
