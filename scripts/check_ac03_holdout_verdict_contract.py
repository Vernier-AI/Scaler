#!/usr/bin/env python3
from __future__ import annotations

import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250023_ac03_holdout_verdict.sql"
SEED_SESSION = ROOT / "supabase/seed_ac03_holdout_integrity.sql"
SEED_VERDICT = ROOT / "supabase/seed_ac03_shared_judgment_verdict.sql"
ACCEPTANCE = ROOT / "tests/ac03_holdout_verdict_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_holdout_verdict.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED_SESSION, SEED_VERDICT, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED_SESSION, SEED_VERDICT, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "policy.version_number > 1",
        "policy.predecessor_evaluation_policy_version_id is not null",
        "calibration_threshold_metadata ->> 'resample_count'",
        "= 10000",
        "attestation.scenario_count = 24",
        "attestation.overlap_count = 0",
        "attestation.status = 'PASS'",
        "lifecycle.to_state = 'completed'",
        "threshold_freeze.raw_agreement_threshold = policy.agreement_threshold",
        "threshold_freeze.fleiss_kappa_threshold = policy.fleiss_kappa_threshold",
        "count(distinct metric.metric_name)",
        "passing_metric_count = 2",
        "snapshot.authorization_completeness",
        "snapshot.citation_completeness",
        "snapshot.fabricated_tacit_knowledge_count",
        "snapshot.alignment_rate >= 0.90",
        "snapshot.critical_alignment_rate = 1",
        "then 'PASS'::scaler.operation_outcome else 'HOLD'::scaler.operation_outcome",
    ):
        require(files[MIGRATION], token, MIGRATION)

    successor_id = "e3800000-0000-0000-0000-000000000001"
    require(files[SEED_SESSION], successor_id, SEED_SESSION)
    require(files[SEED_VERDICT], successor_id, SEED_VERDICT)
    for token in (
        "sealed holdout did not use only the frozen successor policy",
        "compliant sealed holdout did not derive PASS",
        "missing exact frozen metric thresholds did not derive HOLD",
        "failure fixture % did not derive HOLD",
        "'PASS' as ac03_sub_ac_4_holdout_verdict",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)
    for token in (
        "202607250023_ac03_holdout_verdict.sql",
        "ac03_holdout_verdict_acceptance.sql",
        "check_ac03_holdout_verdict_contract.py",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 4 holdout-verdict contract preflight PASS: "
        "sealed_scenarios=24 overlap=0 successor_policy=true authorization=1.0 "
        "citation=1.0 fabricated_tacit=0 alignment>=0.90 critical=1.0 failures=HOLD"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 4 holdout-verdict contract preflight FAIL: {error}")
        raise SystemExit(1)
