#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# ///
# ─── How to run ───
# python3 scripts/check_ac03_u07_threshold_contract.py
from __future__ import annotations

import pathlib
import hashlib
import math
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250009_ac03_u07_threshold.sql"
SEED = ROOT / "supabase/seed_ac03_u07_threshold.sql"
ACCEPTANCE = ROOT / "tests/ac03_u07_threshold_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_u07_threshold.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def reference_metric_thresholds(session_id: str) -> tuple[float, float, float, float]:
    scores: list[float] = []
    for scenario_ordinal in range(1, 25):
        scores.extend(
            [2.0 / 3.0, 2.0 / 3.0, 2.0 / 3.0, 0.0]
            if scenario_ordinal % 6 == 1
            else [1.0, 1.0, 1.0, 1.0]
        )
    expected_agreement = (12 / 96) ** 2 + (20 / 96) ** 2 + 4 * (16 / 96) ** 2
    resampled: list[float] = []
    for resample_ordinal in range(1, 10_001):
        score_sum = 0.0
        for draw_ordinal in range(1, 97):
            counter = f"20260725:{session_id}:{resample_ordinal}:{draw_ordinal}"
            digest_prefix = hashlib.sha256(counter.encode()).hexdigest()[:8]
            score_sum += scores[int(digest_prefix, 16) % 96]
        resampled.append(score_sum / 96)
    resampled.sort()
    raw_lower_bound = resampled[math.ceil(0.05 * len(resampled)) - 1]
    kappa_lower_bound = (raw_lower_bound - expected_agreement) / (1 - expected_agreement)
    return (
        round(raw_lower_bound, 6),
        math.floor(raw_lower_bound * 1000) / 1000,
        round(kappa_lower_bound, 6),
        min(0.85, max(0.60, math.floor(kappa_lower_bound * 1000) / 1000)),
    )


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.threshold_calculation_registrations",
        "create function scaler.calculate_u07_threshold",
        "create function scaler.calculate_u07_calibration_metric_thresholds",
        "configured_resample_count <> 10000",
        "sha256_counter_v1",
        "lower_quantile",
        "before update or delete on scaler.threshold_calculation_registrations",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "insert into scaler.threshold_calculation_registrations",
        "20260725",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "identical registered inputs and seed produced different U07 results",
        "lower confidence bound",
        "resample_count <> 10000",
        "'PASS' as ac03_sub_ac_3_3_1",
        "both calibration sessions did not reproduce byte-identical agreement and Fleiss-kappa results",
        "result.selected_threshold = 0.878",
        "result.selected_threshold = 0.850",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250009_ac03_u07_threshold.sql",
        "seed_ac03_u07_threshold.sql",
        "ac03_u07_threshold_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    session_ids = (
        "e3100000-0000-0000-0000-000000000001",
        "e3100000-0000-0000-0000-000000000002",
    )
    expected = (0.878472, 0.878, 0.853556, 0.85)
    for session_id in session_ids:
        actual = reference_metric_thresholds(session_id)
        if actual != expected:
            raise AssertionError(
                f"independent reference result for {session_id} was {actual}, expected {expected}"
            )

    print(
        "AC03 Sub-AC 3.3.1 contract preflight PASS: "
        "sessions=2 metrics=raw_agreement,fleiss_kappa resamples=10000 "
        "raw_threshold=0.878 kappa_threshold=0.850 deterministic=true"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3.3.1 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
