#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250040_ac07_production_restore_policy.sql"
SEED = ROOT / "supabase/seed_ac07_production_restore_policy.sql"
ACCEPTANCE = ROOT / "tests/ac07_production_restore_policy_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac07_production_restore_policy.sh"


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
        "create table scaler.production_restore_unknown_slot_decisions",
        "create table scaler.ac07_production_restore_policy_fixture_cases",
        "production_restore_unknown_slot_decisions_reject_mutation",
        "production_restore_unknown_slot_initial_unique",
        "production_restore_unknown_slot_successor_unique",
        "create function scaler.production_restore_policy_outcome",
        "create function scaler.current_production_restore_policy_outcome",
        "create function scaler.assert_production_restore_policy",
        "create function scaler.restore_production_canonical_export",
        "perform scaler.assert_production_restore_policy()",
        "when 'U02' then '00000000-0000-0000-0000-000000000001'",
        "when 'U03' then '00000000-0000-0000-0000-000000000002'",
        "Canonical seed decisions remain open and fail closed",
    ):
        require(files[MIGRATION], token, MIGRATION)

    case_ids = re.findall(
        r"a7500000-0000-0000-0000-00000000010[1-4]", files[SEED], re.IGNORECASE
    )
    if case_ids != [
        "a7500000-0000-0000-0000-000000000101",
        "a7500000-0000-0000-0000-000000000102",
        "a7500000-0000-0000-0000-000000000103",
        "a7500000-0000-0000-0000-000000000104",
    ]:
        raise AssertionError(f"restore-policy fixture IDs/order are not exact: {case_ids}")
    expected_cases = (
        ("u02_open_u03_open", "open", "open", "BLOCK"),
        ("u02_open_u03_closed", "open", "closed", "BLOCK"),
        ("u02_closed_u03_open", "closed", "open", "BLOCK"),
        ("u02_closed_u03_closed", "closed", "closed", "ALLOW"),
    )
    for expected_case in expected_cases:
        for token in expected_case:
            require(files[SEED], token, SEED)

    for rationale in (
        "Canonical U02 retention and legal-hold evidence remains unresolved.",
        "Canonical U03 production RPO and RTO evidence remains unresolved.",
    ):
        require(files[SEED], rationale, SEED)

    for token in (
        "restore-policy fixture truth table is not exact",
        "canonical U02/U03 seed state did not remain fail-closed",
        "legacy production restore path was not disabled",
        "restore-policy decisions or fixtures were mutable",
        "legacy_path_disabled",
        "governed_request_path_required",
        "rollback;",
        "'PASS' as ac07_sub_ac_5",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in ("supabase/migrations/*.sql", SEED.name, ACCEPTANCE.name, pathlib.Path(__file__).name):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC07 Sub-AC 5 production restore policy preflight PASS: fixtures=4 "
        "open_open=BLOCK open_closed=BLOCK closed_open=BLOCK closed_closed=ALLOW "
        "canonical_state=OPEN_U02_U03"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC07 Sub-AC 5 production restore policy preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
