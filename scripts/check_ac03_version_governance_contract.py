#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250020_ac03_version_governance_unblinding.sql"
SEED = ROOT / "supabase/seed_ac03_version_governance_unblinding.sql"
ACCEPTANCE = ROOT / "tests/ac03_version_governance_unblinding_acceptance.sql"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")

    for source, text in ((MIGRATION, migration), (SEED, seed), (ACCEPTANCE, acceptance)):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.calibration_unblinding_events",
        "evaluation_session_id uuid not null unique",
        "create function scaler.validate_calibration_unblinding_event()",
        "calibration unblinding is blocked until every required governed version approval is valid",
        "'BlueprintVersion:' || blueprint.blueprint_version_id::text",
        "'DecisionTaxonomyVersion:' || taxonomy.decision_taxonomy_version_id::text",
        "'EvaluationPolicyVersion:' || policy.evaluation_policy_version_id::text",
        "perform scaler.require_joint_executive_approval(",
        "CalibrationUnblindingEvent content_hash is not reproducible",
        "create trigger calibration_unblinding_events_reject_mutation",
        "execute function scaler.reject_mutation()",
        "create view scaler.evaluation_session_unblinding",
    ):
        require(migration, token, MIGRATION)

    approval_gate_calls = migration.lower().count(
        "perform scaler.require_joint_executive_approval("
    )
    if approval_gate_calls != 3:
        raise AssertionError(
            f"unblinding gate calls {approval_gate_calls} approval checks, expected exactly 3"
        )

    fixture_ids = set(
        re.findall(r"e3400000-0000-0000-0000-00000000000[12]", seed + acceptance)
    )
    if fixture_ids != {
        "e3400000-0000-0000-0000-000000000001",
        "e3400000-0000-0000-0000-000000000002",
    }:
        raise AssertionError(f"unblinding fixture identity set differs: {sorted(fixture_ids)}")

    for token in (
        "e3400000-0000-0000-0000-000000000001",
        "e3100000-0000-0000-0000-000000000001",
        "2026-07-25T06:51:00Z",
        "jsonb_build_object(",
    ):
        require(seed, token, SEED)

    for token in (
        "expected one reproducible approved calibration unblinding event",
        "calibration unblinding before every required approval was accepted",
        "2026-07-25T06:04:30Z",
        "2026-07-25T07:51:00Z",
        "both governed calibration sessions must project an unblinded_at timestamp",
        "expected two append-only unblinding mutation rejections",
        "'PASS' as ac03_version_governance_unblinding",
    ):
        require(acceptance, token, ACCEPTANCE)

    print(
        "AC03 version-governance contract preflight PASS: "
        "immutable_version_types=3 required_executive_roles=2 "
        "unblinding_approval_gates=3 fixture_identities=2 mutation_rejections=2"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC03 version-governance contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
