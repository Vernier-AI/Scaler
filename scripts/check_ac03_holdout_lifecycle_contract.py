#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250011_ac03_holdout_lifecycle.sql"
SEED = ROOT / "supabase/seed_ac03_holdout_lifecycle.sql"
ACCEPTANCE = ROOT / "tests/ac03_holdout_lifecycle_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_holdout_lifecycle.sh"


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
        "create type scaler.holdout_lifecycle_state as enum ('sealed', 'unsealed', 'completed')",
        "create table scaler.agreement_threshold_freezes",
        "raw_agreement_threshold numeric(4,3)",
        "fleiss_kappa_threshold numeric(4,3)",
        "unique (evaluation_policy_version_id, holdout_scenario_set_version_id)",
        "create table scaler.holdout_lifecycle_events",
        "holdout_lifecycle_events_one_root_per_holdout",
        "sealed holdout lifecycle requires a preregistered holdout inside its seal window",
        "agreement thresholds require an effective U07-resolved frozen EvaluationPolicyVersion",
        "holdout unsealing requires previously frozen raw-agreement and Fleiss-kappa thresholds",
        "threshold_policy.u07_threshold_calculation_registration_id is null",
        "previous_event.agreement_threshold_freeze_id",
        "before update or delete on scaler.agreement_threshold_freezes",
        "before update or delete on scaler.holdout_lifecycle_events",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "'AC03 sealed validation holdout'::text as purpose",
        "insert into scaler.agreement_threshold_freezes",
        "policy.agreement_threshold as raw_agreement_threshold",
        "policy.fleiss_kappa_threshold",
        "e3800000-0000-0000-0000-000000000001",
        "'sealed'::scaler.holdout_lifecycle_state",
        "'unsealed'::scaler.holdout_lifecycle_state",
        "'completed'::scaler.holdout_lifecycle_state",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "thresholds were not frozen before unsealing",
        "holdout lifecycle did not follow sealed to unsealed to completed",
        "unsealed and completed states did not pin the same frozen thresholds",
        "holdout unsealed without frozen agreement thresholds",
        "holdout unsealed before the threshold freeze and sealed-until boundary",
        "unresolved U07 policy authorized holdout threshold freezing",
        "holdout skipped directly from sealed to completed",
        "expected five frozen-threshold/lifecycle mutation rejections",
        "'PASS' as ac03_sub_ac_3_4_1",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250011_ac03_holdout_lifecycle.sql",
        "seed_ac03_holdout_lifecycle.sql",
        "ac03_holdout_lifecycle_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 3.4.1 contract preflight PASS: "
        "states=sealed>unsealed>completed thresholds=raw_agreement+fleiss_kappa immutable=true"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3.4.1 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
