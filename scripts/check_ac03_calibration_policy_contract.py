#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250022_ac03_calibration_policy.sql"
SEED = ROOT / "supabase/seed_ac03_calibration_policy.sql"
ACCEPTANCE = ROOT / "tests/ac03_calibration_policy_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_calibration_policy.sh"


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
        "create function scaler.calculate_calibration_policy_thresholds",
        "generate_series(1, registration.resample_count)",
        "percentile_disc(0.025)",
        "string_agg(scenario_set.content_hash, '' order by scenario_set.content_hash)",
        "add column agreement_threshold numeric(4,3)",
        "add column fleiss_kappa_threshold numeric(4,3)",
        "new.agreement_threshold not between 0.800 and 0.950",
        "new.fleiss_kappa_threshold not between 0.600 and 0.850",
        "create function scaler.freeze_calibration_policy_thresholds",
        "calibration thresholds must be frozen before holdout unsealing",
        "agreement_threshold_freezes_calibration_policy_validate",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "CEO approves the deterministic bounded calibration thresholds",
        "CTO verifies the 10,000-resample calculation and immutable successor",
        "select scaler.freeze_calibration_policy_thresholds",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "deterministic calibration calculation changed across identical executions",
        "successor policy did not freeze both bounded calibration thresholds",
        "calibration policy was not frozen before holdout unsealing",
        "calibration policy was created after holdout unsealing",
        "out-of-range calibration thresholds were accepted",
        "CEO-only calibration policy freeze was accepted",
        "approved calibration policy thresholds were mutable",
        "'PASS' as ac03_sub_ac_3_calibration_policy",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250022_ac03_calibration_policy.sql",
        "seed_ac03_calibration_policy.sql",
        "ac03_calibration_policy_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 3 calibration-policy contract preflight PASS: "
        "resamples=10000 unit=scenario metrics=raw_agreement,fleiss_kappa "
        "ranges=0.800..0.950,0.600..0.850 successor=immutable pre_holdout=true"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3 calibration-policy contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
