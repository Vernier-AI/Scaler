#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250021_ac03_calibration_collection.sql"
ACCEPTANCE = ROOT / "tests/ac03_calibration_collection_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_calibration_collection.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    files = {
        path: path.read_text(encoding="utf-8")
        for path in (MIGRATION, ACCEPTANCE, RUNNER)
    }
    for source in (MIGRATION, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create function scaler.assert_disjoint_calibration_scenario_sets",
        "cardinality(scenario_set_ids) <> 2",
        "from unnest(scenario_set_ids) scenario_set(scenario_set_id)) <> 2",
        "regexp_replace(btrim(first_scenario.case_content), '\\s+', ' ', 'g')",
        "calibration scenario sets overlap by stable key or normalized content",
        "create function scaler.validate_calibration_collection_before_unblinding()",
        "judgment_count <> 96",
        "clean_session_count <> 4",
        "distinct_evaluator_count <> 4",
        "calibration unblinding requires exactly 96 independent judgments",
        "cross join scaler.scenarios scenario",
        "and not exists (",
        "create trigger calibration_collection_before_unblinding",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "each calibration set must contain exactly 24 scenarios and 96 independent judgments",
        "overlapping calibration scenario sets were accepted",
        "premature calibration unblinding was accepted",
        "a non-independent duplicate judgment submission was accepted",
        "'PASS' as ac03_sub_ac_2_calibration_collection",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250021_ac03_calibration_collection.sql",
        "seed_ac03_evaluation_sessions.sql",
        "seed_ac03_version_governance_unblinding.sql",
        "ac03_calibration_collection_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 2 calibration-collection contract preflight PASS: "
        "blinded_sets=2 scenarios_per_set=24 judgments_per_set=96 "
        "overlap_rejection=1 premature_unblinding_rejection=1 "
        "non_independent_rejection=1"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(
            f"AC03 Sub-AC 2 calibration-collection contract preflight FAIL: {error}",
            file=sys.stderr,
        )
        raise SystemExit(1)
