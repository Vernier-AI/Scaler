#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250016_ac04_temporal_evolution.sql"
SEED = ROOT / "supabase/seed_ac04_temporal_evolution.sql"
ACCEPTANCE = ROOT / "tests/ac04_alternative_dissent_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac04_alternative_dissent.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    files = {path: path.read_text(encoding="utf-8") for path in (MIGRATION, SEED, ACCEPTANCE, RUNNER)}

    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.plan_options",
        "create table scaler.plan_option_revisions",
        "create table scaler.decision_selections",
        "create function scaler.temporal_snapshot",
        "'decision_selections'",
        "create trigger %I_reject_mutation",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "DecisionSet:architecture-path:selection:A",
        "DecisionSet:architecture-path:selection:B",
        "DecisionSet:architecture-path:composition:A+B",
        "Minority view: broad evidence ingestion should precede commitment.",
        "Minority view: blueprint-first remains useful for constraining ingestion.",
        "Minority rationale retained: neither exact revision should be silently absorbed by the composition.",
    ):
        require(files[SEED], token, SEED)
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "create temporary table expected_alternative_decisions",
        "actual <> 3",
        "prior_decision.ordinal <= current_decision.ordinal",
        "a historical GraphVersion overwrote an earlier decision or minority rationale",
        "a historical GraphVersion failed to preserve both A and B alternatives",
        "decision overwrite was not rejected",
        "decision deletion was not rejected",
        "approval vote overwrite was not rejected",
        "approval vote deletion was not rejected",
        "governance decision overwrite was not rejected",
        "'PASS' as ac04_sub_ac_2",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250001_ac01_knowledge_ledger.sql",
        "202607250016_ac04_temporal_evolution.sql",
        "seed_ac04_temporal_evolution.sql",
        "ac04_alternative_dissent_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC04 Sub-AC 2 alternative/dissent contract preflight PASS: "
        "decisions=3 labels=A,B,A+B exact_rationales=3 immutable_mutations=5"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC04 Sub-AC 2 alternative/dissent contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
