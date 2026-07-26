#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250012_ac03_holdout_integrity.sql"
SEED = ROOT / "supabase/seed_ac03_holdout_integrity.sql"
ACCEPTANCE = ROOT / "tests/ac03_holdout_integrity_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_holdout_integrity.sh"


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
        "create table scaler.holdout_integrity_attestations",
        "scenario_count integer not null check (scenario_count = 24)",
        "overlap_count integer not null check (overlap_count = 0)",
        "normalized_scenario_fingerprint",
        "prior_scenario.stable_key = holdout_scenario.stable_key",
        "exactly 24 sealed previously unseen scenarios disjoint from all development and calibration sets",
        "before update or delete on scaler.holdout_integrity_attestations",
        "check (purpose in ('calibration', 'validation'))",
        "validation EvaluationSession must be the third blinded session after threshold freezing",
        "prior_calibration_session_count <> 2",
        "prior_validation_session_count <> 0",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "'PASS'::scaler.holdout_integrity_status",
        "'validation'",
        "'2026-08-25T08:01:00Z'",
        "'2026-08-25T08:59:00Z'",
        "from generate_series(1, 5)",
        "row_number() over (order by scenario.ordinal, clean.evaluator_actor_id)",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "holdout attestation did not prove exactly 24 sealed previously unseen scenarios",
        "holdout scenarios overlap development or calibration content",
        "holdout validation requires exactly 96 independent judgments",
        "holdout validation was not the third blinded session after threshold freezing",
        "validation EvaluationSession started before threshold freezing",
        "holdout judgments are not an independent 24 by 4 cross-product",
        "a development or calibration set was accepted as holdout validation",
        "expected two immutable holdout-attestation mutation rejections",
        "'PASS' as ac03_sub_ac_3_4_2",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250012_ac03_holdout_integrity.sql",
        "seed_ac03_holdout_integrity.sql",
        "ac03_holdout_integrity_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 3.4.2 contract preflight PASS: "
        "sealed_scenarios=24 overlap=0 independent_judgments=96"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3.4.2 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
