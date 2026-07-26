#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
CORE_MIGRATION = ROOT / "supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
MIGRATION = ROOT / "supabase/migrations/202607250017_ac04_structure_lifecycle.sql"
SEED = ROOT / "supabase/seed_ac04_structure_lifecycle.sql"
ACCEPTANCE = ROOT / "tests/ac04_structure_lifecycle_acceptance.sql"
HARDENING_MIGRATION = ROOT / "supabase/migrations/202607250024_ac04_structure_human_use_gate.sql"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    sources = {
        path: path.read_text(encoding="utf-8")
        for path in (CORE_MIGRATION, MIGRATION, HARDENING_MIGRATION, SEED, ACCEPTANCE)
    }
    for path, text in sources.items():
        if text.count("$$") % 2:
            raise AssertionError(f"{path.relative_to(ROOT)} has unbalanced dollar quotes")

    migration = sources[MIGRATION]
    core_migration = sources[CORE_MIGRATION]
    hardening_migration = sources[HARDENING_MIGRATION]
    seed = sources[SEED]
    acceptance = sources[ACCEPTANCE]

    enum_match = re.search(
        r"create type scaler\.structure_lifecycle_state as enum \((.*?)\);",
        migration,
        re.DOTALL | re.IGNORECASE,
    )
    states = re.findall(r"'([^']+)'", enum_match.group(1) if enum_match else "")
    expected_states = ["draft", "experimental", "candidate", "official", "rejected", "deprecated"]
    if states != expected_states:
        raise AssertionError(f"lifecycle enum is not the exact six-state domain: {states}")

    fixture_pattern = re.compile(r"\('c4500000-[^']+',\s*(\d+),\s*'([^']+)'", re.IGNORECASE)
    fixtures = [(int(ordinal), key) for ordinal, key in fixture_pattern.findall(seed)]
    if [ordinal for ordinal, _ in fixtures] != list(range(1, 7)) or len({key for _, key in fixtures}) != 6:
        raise AssertionError(f"lifecycle fixtures are not exactly six unique ordered cases: {fixtures}")

    for token in (
        "create table scaler.structure_definitions",
        "create table scaler.structure_qualified_uses",
        "create table scaler.rollback_proofs",
        "create table scaler.critical_errors",
        "create table scaler.structure_promotion_error_scope",
        "create function scaler.apply_structure_lifecycle_transition",
        "interval '14 days'",
        "interval '30 days'",
        "use_count < 5",
        "use_count < 10",
        "human_count < 2",
        "distinct_workflow_count < 2",
        "error.severity in ('danger', 'critical')",
        "operation_outcome = 'ROLLBACK'",
        "else 'HOLD'::scaler.operation_outcome",
        "structure_lifecycle_transition_table",
        "insert into scaler.approval_votes",
        "array['human_requester']",
        "revoke all on function scaler.apply_structure_lifecycle_transition",
    ):
        require(migration, token, MIGRATION)

    require(core_migration, "'governance_transitions'", CORE_MIGRATION)
    require(
        core_migration,
        "create trigger %I_reject_mutation before update or delete on scaler.%I",
        CORE_MIGRATION,
    )

    for token in (
        "create function scaler.require_human_structure_qualified_use",
        "actor.actor_kind = 'human'",
        "create trigger structure_qualified_uses_require_human",
        "before insert on scaler.structure_qualified_uses",
        "revoke all on function scaler.require_human_structure_qualified_use",
    ):
        require(hardening_migration, token, HARDENING_MIGRATION)

    for token in (
        "'lifecycle-draft'",
        "'lifecycle-experimental'",
        "'lifecycle-candidate'",
        "'lifecycle-official'",
        "'lifecycle-rejected'",
        "'lifecycle-deprecated'",
        "Reject before experiment without inventing experimental_started_at.",
        "Deprecate while preserving the prior experimental timestamp.",
        "Attempt candidate at 14 elapsed days with only 4 qualified uses.",
        "case when structure_ordinal = 3 then 4 else 10 end",
        "'c4100000-0000-0000-0000-000000000305'",
        "Candidate gate satisfied after 14 elapsed days and at least 5 qualified uses.",
        "'danger', 90",
    ):
        require(seed, token, SEED)

    four_use_attempt = seed.index("Attempt candidate at 14 elapsed days with only 4 qualified uses.")
    fifth_use = seed.index("'c4100000-0000-0000-0000-000000000305'")
    candidate_pass = seed.index("Candidate gate satisfied after 14 elapsed days and at least 5 qualified uses.")
    if not four_use_attempt < fifth_use < candidate_pass:
        raise AssertionError(
            "candidate boundary fixture must attempt HOLD with four uses before adding the fifth use and retrying"
        )

    for token in (
        "only % of 6 structure lifecycle fixtures",
        "one or more six-state fixtures violates its exact experimental_started_at expectation",
        "candidate gate did not anchor 14 elapsed days and 5 qualified uses",
        "candidate promotion at 14 elapsed days did not HOLD with only 4 qualified uses",
        "official gate did not enforce 30 days, 10 uses, 2 humans, 2 workflows, and rollback proof",
        "active promotion-blocking error did not leave authoritative state unchanged with an audited HOLD",
        "failed direct transition did not leave official state unchanged",
        "rejected pre-experiment structure invented experimental_started_at",
        "rejected structure did not preserve its prior experimental_started_at",
        "deprecated structure did not preserve its prior experimental_started_at",
        "official gate matrix did not HOLD on 30 elapsed days",
        "official gate matrix did not HOLD on 10 qualified uses",
        "official gate matrix did not HOLD on 2 distinct humans",
        "official gate matrix did not HOLD on 2 distinct workflows",
        "official gate matrix did not HOLD on verified rollback proof",
        "failed governed transition did not preserve prior official state",
        "agent identity was accepted as a human qualified use",
        "every effective structure transition must retain its human approval vote",
    ):
        require(acceptance, token, ACCEPTANCE)

    print(
        "AC04 structure-lifecycle contract preflight PASS: "
        "states=6 candidate=14d/5uses official=30d/10uses/2humans/2workflows/rollback error_scope=fail_closed"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC04 structure-lifecycle contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
