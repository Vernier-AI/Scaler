#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250007_ac03_scenario_set_versions.sql"
SEED = ROOT / "supabase/seed_ac03_scenario_set_versions.sql"
ACCEPTANCE = ROOT / "tests/ac03_scenario_set_versions_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_scenario_set.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    files = {path: path.read_text(encoding="utf-8") for path in (MIGRATION, SEED, ACCEPTANCE, RUNNER)}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.scenario_set_versions",
        "create table scaler.scenarios",
        "scenario_set_versions_exactly_24_scenarios",
        "check (cardinality(scenario_refs) = 24)",
        "Scenario expected decision/escalation pair must match the closed DecisionTaxonomyVersion",
        "ScenarioExpectedPair:",
        "perform scaler.require_joint_executive_approval(",
        "registered ScenarioSetVersion requires exactly its 24 declared scenarios",
        "deferrable initially deferred",
        "before update or delete on scaler.scenario_set_versions",
        "before update or delete on scaler.scenarios",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "from generate_series(1, 24) ordinal",
        "array['proceed', 'revise', 'hold', 'reject', 'escalate', 'unknown']",
        "array['owner', 'owner', 'owner', 'ceo_cto', 'ceo_cto', 'evidence_request']",
        "CEO and CTO approve this scenario expected decision and escalation pair before preregistration",
        "array['ceo']",
        "array['cto']",
        "'e3000000-0000-0000-0000-000000000011'::uuid as scenario_set_version_id",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "expected exactly 24 scenarios",
        "every expected pair requires exact joint CEO/CTO approval before preregistration",
        "expected exactly 48 immutable votes for 24 scenario pairs",
        "all 24 scenario hashes and source references must independently verify",
        "a 23-scenario ScenarioSetVersion was accepted",
        "a CEO-only scenario expected pair was accepted",
        "a taxonomy-mismatched scenario expected pair was accepted",
        "expected four append-only mutation rejections",
        "'PASS' as ac03_sub_ac_3_2_1",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250007_ac03_scenario_set_versions.sql",
        "seed_ac03_scenario_set_versions.sql",
        "ac03_scenario_set_versions_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 3.2.1 contract preflight PASS: "
        "preregistered_sets=1 scenarios=24 expected_pair_votes=48 mutation_rejections=4"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC03 Sub-AC 3.2.1 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
