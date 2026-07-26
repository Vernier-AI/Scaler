#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = []
# ///

# ─── How to run ───
# 1. Install uv (if not installed):
#      curl -LsSf https://astral.sh/uv/install.sh | sh
# 2. Run directly (no venv, no pip install needed):
#      uv run scripts/check_ac05_query_execution_contract.py
# 3. Or make executable and run:
#      chmod +x scripts/check_ac05_query_execution_contract.py && ./scripts/check_ac05_query_execution_contract.py
# ──────────────────

from __future__ import annotations

import hashlib
import json
import pathlib
import re
import sys
from typing import Final


ROOT: Final = pathlib.Path(__file__).resolve().parents[1]
MIGRATION: Final = ROOT / "supabase/migrations/202607250026_ac05_query_execution.sql"
RESOLVER_MIGRATION: Final = ROOT / "supabase/migrations/202607250027_ac05_grounded_projection.sql"
SEED: Final = ROOT / "supabase/seed_ac05_query_execution.sql"
KNOWLEDGE_SEED: Final = ROOT / "supabase/seed_ac05_grounded_projection.sql"
ACCEPTANCE: Final = ROOT / "tests/ac05_query_execution_acceptance.sql"
RUNNER: Final = ROOT / "scripts/test_ac05_query_execution.sh"
GRAPH_VERSION_ID: Final = "a0000000-0000-0000-0000-000000000007"
MANIFEST_ID: Final = "a5000000-0000-0000-0000-000000000010"
QUERY_CASES: Final = tuple(
    (
        f"a5000000-0000-0000-0000-0000000001{ordinal:02d}",
        f"AC05-Q{ordinal:02d}",
    )
    for ordinal in range(1, 11)
)
CASE_ID_PATTERN: Final = re.compile(
    r"a5000000-0000-0000-0000-00000000010[1-9]"
    r"|a5000000-0000-0000-0000-000000000110"
)


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, RESOLVER_MIGRATION, SEED, KNOWLEDGE_SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}

    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    expected_ids = tuple(case_id for case_id, _ in QUERY_CASES)
    acceptance_ids = tuple(dict.fromkeys(CASE_ID_PATTERN.findall(files[ACCEPTANCE])))
    if acceptance_ids != expected_ids:
        raise AssertionError("acceptance oracle does not independently declare the ten ordered query case IDs")

    for case_id, case_key in QUERY_CASES:
        require(files[ACCEPTANCE], case_id, ACCEPTANCE)
        require(files[ACCEPTANCE], case_key, ACCEPTANCE)

    for token in (
        "create table scaler.ac05_query_fixture_results",
        "fixture_case_id uuid not null unique",
        "graph_version_id uuid not null references scaler.graph_versions",
        "graph_version_ledger_state_hash",
        "create function scaler.execute_ac05_query_fixture_case",
        "create function scaler.ac05_active_query_grant",
        "scaler.ac05_resolve_query_atoms",
        "returned_row_count >= 0",
        "decision.decision = 'ALLOW'",
        "decision.evaluated_at < execution.started_at",
        "'fixture_manifest_id', fixture.fixture_manifest_id",
        "'graph_version_id', new.graph_version_id",
        "before update or delete on scaler.ac05_query_fixture_results",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "create table scaler.ac05_query_specifications",
        "create table scaler.ac05_query_terms",
        "create function scaler.ac05_resolve_query_atoms",
        "claim.subject_ref = term.subject_ref",
        "assertion.predicate = term.predicate",
        "revision.epistemic_status = term.epistemic_status",
        "revision.governance_status = any(term.governance_statuses)",
        "term.temporal_mode = 'all'",
        "not term.require_human_tacit or exists",
    ):
        require(files[RESOLVER_MIGRATION], token, RESOLVER_MIGRATION)

    for forbidden in (
        "fixture.stable_key",
        "claim.subject_ref = 'Scaler'",
        "assertion.predicate = 'projects_to'",
        "approved_current_claim_ALLOW_cited",
        "authorized_mixed_scope_partitions_every_status",
    ):
        if forbidden.lower() in files[RESOLVER_MIGRATION].lower():
            raise AssertionError(
                f"runtime resolver contains fixture-specific branch or domain constant {forbidden!r}"
            )

    for token in (
        "insert into scaler.ac05_query_specifications",
        "insert into scaler.ac05_query_terms",
        "force_no_match",
        "temporal_mode",
        "require_human_tacit",
    ):
        require(files[KNOWLEDGE_SEED], token, KNOWLEDGE_SEED)

    for token in (
        "insert into scaler.capability_grants",
        "select scaler.execute_ac05_query_fixture_case",
        "where category = 'query'",
        GRAPH_VERSION_ID,
        MANIFEST_ID,
    ):
        require(files[SEED], token, SEED)

    for token in (
        "manifest-driven query cases do not have exactly one execution chain",
        "QueryExecution does not use its result''s immutable GraphVersion",
        "AccessDecision was not ALLOW before retrieval",
        "thirteen total atoms and zero for AC05-Q09",
        "pre-retrieval enforcement did not reject",
        "graph_version_mutation_rejected",
        "'PASS' as ac05_sub_ac_2",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250003_ac02_mcp_access_matrix.sql",
        "202607250025_ac05_retrieval_fixture_manifest.sql",
        "202607250016_ac04_temporal_evolution.sql",
        "202607250027_ac05_grounded_projection.sql",
        "seed_ac04_temporal_evolution.sql",
        "seed_ac05_grounded_projection.sql",
        MIGRATION.name,
        SEED.name,
        ACCEPTANCE.name,
    ):
        require(files[RUNNER], token, RUNNER)

    oracle = {
        "query_cases": QUERY_CASES,
        "manifest_id": MANIFEST_ID,
        "graph_version_id": GRAPH_VERSION_ID,
        "access_decision": "ALLOW",
        "evaluated_before_retrieval": True,
    }
    oracle_hash = hashlib.sha256(
        json.dumps(oracle, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    print(
        "AC05 Sub-AC 2 query execution preflight PASS: "
        f"query_cases=10 graph_version={GRAPH_VERSION_ID} oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC05 Sub-AC 2 query execution preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
