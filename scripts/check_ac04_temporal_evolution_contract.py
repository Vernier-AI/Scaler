#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250016_ac04_temporal_evolution.sql"
SEED = ROOT / "supabase/seed_ac04_temporal_evolution.sql"
ACCEPTANCE = ROOT / "tests/ac04_temporal_evolution_acceptance.sql"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    sources = {path: path.read_text(encoding="utf-8") for path in (MIGRATION, SEED, ACCEPTANCE)}
    for path, text in sources.items():
        if text.count("$$") % 2:
            raise AssertionError(f"{path.relative_to(ROOT)} has unbalanced dollar quotes")

    migration = sources[MIGRATION]
    seed = sources[SEED]
    acceptance = sources[ACCEPTANCE]

    fixture_pattern = re.compile(r"\(\s*(\d+),\s*'([^']+)',\s*'a0000000-0000-0000-0000-00000000000[1-6]'::uuid,", re.MULTILINE)
    fixtures = [(int(ordinal), stable_key) for ordinal, stable_key in fixture_pattern.findall(seed)]
    if [ordinal for ordinal, _ in fixtures] != list(range(1, 11)):
        raise AssertionError(f"temporal fixture ordinals are not exactly 1..10: {fixtures}")
    if len({stable_key for _, stable_key in fixtures}) != 10:
        raise AssertionError("temporal fixture stable keys are not unique")

    for token in (
        "create table scaler.claim_revisions",
        "create view scaler.claim_revision_history",
        "create table scaler.relationship_assertions",
        "create table scaler.plan_option_revisions",
        "create view scaler.plan_option_revision_history",
        "create table scaler.decision_selections",
        "create table scaler.alias_assertions",
        "create table scaler.merge_split_decisions",
        "create table scaler.graph_entity_identities",
        "create function scaler.temporal_snapshot",
        "lead(revision.valid_from)",
        "validate_temporal_revision",
        "reject_mutation",
    ):
        require(migration, token, MIGRATION)

    for token in (
        "'temporal_initial'",
        "'temporal_supersession'",
        "'identity_merge'",
        "'identity_split_and_composition'",
        "'selection-a-preserves-minority'",
        "'selection-b-preserves-a-history'",
        "'composition-preserves-exact-a-b-revisions'",
        "'alias-and-resolution-history-survives'",
    ):
        require(seed, token, SEED)

    for token in (
        "actual <> 10",
        "exactly one null-parent genesis",
        "exactly one null-valid_to current item per lineage",
        "half-open validity intervals overlap",
        "SourceRevision append-only guard",
        "ClaimRevision append-only guard",
        "PlanOptionRevision append-only guard",
        "decision append-only guard",
        "ApprovalVote append-only guard",
        "A+B composition does not retain its exact A and B revision identities",
        "alias, merge/split, or historical identity map is incomplete",
    ):
        require(acceptance, token, ACCEPTANCE)

    print(
        "AC04 temporal-evolution contract preflight PASS: "
        "fixtures=10 half_open=true append_only=true selections=A,B,A+B identity=merge,split"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC04 temporal-evolution contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
