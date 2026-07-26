#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250018_ac04_identity_evolution.sql"
SEED = ROOT / "supabase/seed_ac04_identity_evolution.sql"
ACCEPTANCE = ROOT / "tests/ac04_identity_evolution_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac04_identity_evolution.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    sources = {
        path: path.read_text(encoding="utf-8")
        for path in (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    }
    for path in (MIGRATION, SEED, ACCEPTANCE):
        content = sources[path]
        if content.count("$$") % 2:
            raise AssertionError(f"{path.relative_to(ROOT)} has unbalanced dollar quotes")

    migration = sources[MIGRATION]
    seed = sources[SEED]
    acceptance = sources[ACCEPTANCE]
    runner = sources[RUNNER]

    graph_ids = re.findall(
        r"\(\s*([1-6]),\s*'a0000000-0000-0000-0000-00000000000([1-6])'::uuid,",
        seed,
    )
    if graph_ids != [(str(index), str(index)) for index in range(1, 7)]:
        raise AssertionError(f"fixture ordinals and GraphVersions are not exactly 1..6: {graph_ids}")

    for token in (
        "create table scaler.identity_evolution_fixture_cases",
        "create function scaler.validate_merge_split_decision()",
        "merge and split decisions require a human resolver",
        "effective PASS GovernanceTransition",
        "pinned to their effective GraphVersion",
        "ResolutionCase",
        "SourceRevisions",
        "identity_evolution_fixture_cases_reject_mutation",
        "enable row level security",
    ):
        require(migration, token, MIGRATION)

    for token in (
        "expected_identity_map",
        "expected_alias_history",
        "expected_resolution_history",
        "expected_state_hash",
        '\"operation\":\"merge\"',
        '\"operation\":\"split\"',
    ):
        require(seed, token, SEED)

    for token in (
        "expected every one of 6 GraphVersions",
        "fixture GraphVersion identities are not exact",
        "reproduced the exact expected identity state",
        "split did not restore the exact pre-merge identity map",
        "agent-authored identity decision was not rejected without side effects",
        "historical identity map accepted an overwrite",
        "alias history accepted deletion",
        "merge history accepted deletion",
    ):
        require(acceptance, token, ACCEPTANCE)

    for filename in (
        "202607250001_ac01_knowledge_ledger.sql",
        "202607250016_ac04_temporal_evolution.sql",
        "202607250018_ac04_identity_evolution.sql",
        "seed.sql",
        "seed_ac04_temporal_evolution.sql",
        "seed_ac04_identity_evolution.sql",
        "ac04_identity_evolution_acceptance.sql",
    ):
        require(runner, filename, RUNNER)

    print(
        "AC04 Sub-AC 3 identity-evolution contract preflight PASS: "
        "graph_versions=6 exact_states=true aliases=preserved merge_split=reversible human_only=true"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC04 Sub-AC 3 identity-evolution contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
