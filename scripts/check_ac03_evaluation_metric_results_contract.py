#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250013_ac03_evaluation_metric_results.sql"
SEED = ROOT / "supabase/seed_ac03_evaluation_metric_results.sql"
ACCEPTANCE = ROOT / "tests/ac03_evaluation_metric_results_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_evaluation_metric_results.sh"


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
        "create table scaler.evaluation_metric_results",
        "create function scaler.derive_evaluation_metric_outcome",
        "'raw_agreement', 'fleiss_kappa'",
        "threshold_policy_version_id uuid not null",
        "EvaluationMetricResult requires the exact pre-frozen holdout threshold identity",
        "threshold_freeze.frozen_at >= unsealed_at",
        "EvaluationMetricResult threshold identity does not match the completed holdout lifecycle",
        "sum(count_ij * (count_ij - 1))",
        "sum(category_share * category_share)",
        "actual_measured := (actual_observed - actual_expected) / (1 - actual_expected)",
        "metric_name = 'fleiss_kappa' and expected_agreement = 1 then 'HOLD'",
        "required_outcome := scaler.derive_evaluation_metric_outcome",
        "must use only the exact pre-frozen threshold and derived outcome",
        "before update or delete on scaler.evaluation_metric_results",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "'raw_agreement'::scaler.evaluation_metric_name",
        "'fleiss_kappa'::scaler.evaluation_metric_name",
        "threshold_freeze.raw_agreement_threshold",
        "threshold_freeze.fleiss_kappa_threshold",
        "scaler.derive_evaluation_metric_outcome",
        "'e3700000-0000-0000-0000-000000000001'::uuid as threshold_policy_version_id",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "raw agreement was not evaluated against its pre-frozen threshold",
        "Fleiss kappa was not evaluated against its pre-frozen threshold",
        "requires the exact pre-frozen holdout threshold identity",
        "must use only the exact pre-frozen threshold and derived outcome",
        "expected four missing, mismatched, modified-threshold, and derived-outcome rejections",
        "raw-agreement threshold miss did not return HOLD",
        "Fleiss-kappa threshold miss did not return HOLD",
        "'PASS' as ac03_sub_ac_3_4_3",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250013_ac03_evaluation_metric_results.sql",
        "seed_ac03_evaluation_metric_results.sql",
        "ac03_evaluation_metric_results_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 3.4.3 contract preflight PASS: "
        "metrics=raw_agreement+fleiss_kappa threshold_source=pre_frozen immutable=true"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3.4.3 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
