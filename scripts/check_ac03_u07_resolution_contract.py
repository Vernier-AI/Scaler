#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250010_ac03_u07_resolution.sql"
SEED = ROOT / "supabase/seed_ac03_u07_resolution.sql"
ACCEPTANCE = ROOT / "tests/ac03_u07_resolution_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_u07_resolution.sh"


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
        "add column u07_threshold_calculation_registration_id uuid",
        "add column u07_resolution_metadata jsonb",
        "create function scaler.resolve_u07_threshold",
        "perform scaler.require_joint_executive_approval",
        "first successor EvaluationPolicyVersion requires completed U07 resolution",
        "threshold changes require immutable U07 resolution metadata",
        "registration.registered_at > new.effective_from",
        "U07 resolution metadata does not match the registered calculation",
        "'u07_resolution_metadata', new.u07_resolution_metadata",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "insert into scaler.governance_transitions",
        "CEO approves the U07 threshold",
        "CTO verifies the deterministic calculation",
        "select scaler.resolve_u07_threshold",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "U07 successor content hash does not bind its threshold and resolution metadata",
        "CEO-only U07 resolution was accepted",
        "denied U07 resolution changed authoritative policy state",
        "joint approval accepted U07 metadata that mismatched the calculation",
        "unresolved first successor EvaluationPolicyVersion was accepted",
        "U07 policy was created before calculation registration",
        "premature U07 resolution changed authoritative policy state",
        "approved U07 successor threshold or resolution metadata was mutable",
        "'PASS' as ac03_sub_ac_3_3_2",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250010_ac03_u07_resolution.sql",
        "seed_ac03_u07_resolution.sql",
        "ac03_u07_resolution_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print("AC03 Sub-AC 3.3.2 contract preflight PASS: U07 successor=immutable approvals=CEO+CTO")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3.3.2 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
