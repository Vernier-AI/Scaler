#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import itertools
import json
import pathlib
import sys
from typing import TypedDict


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250003_ac02_mcp_access_matrix.sql"
SEED = ROOT / "supabase/seed_ac02_mcp_access_matrix.sql"
ACCEPTANCE = ROOT / "tests/ac02_mcp_access_acceptance.sql"
HUMAN_ACTOR_ID = "00000000-0000-0000-0000-000000000003"
AGENT_ACTOR_ID = "00000000-0000-0000-0000-000000000010"


class ExpectedCase(TypedDict):
    stable_key: str
    mcp_capability: str
    grant_state: str
    actor_id: str
    actor_kind: str
    expected_decision: str
    expected_grant_row_count: int
    expected_returned_row_count: int
    expected_reason_codes: list[str]


def independent_expected_case(capability: str, grant_state: str, actor_kind: str) -> ExpectedCase:
    agent_approve = capability == "approve" and actor_kind == "agent"
    allowed = grant_state == "active" and not agent_approve
    reason_code = (
        "agent_approve_prohibited"
        if agent_approve
        else {
            "active": "active_capability_grant",
            "expired": "grant_expired",
            "future": "grant_not_yet_valid",
            "revoked": "grant_revoked",
        }[grant_state]
    )
    return {
        "stable_key": f"{capability}:{grant_state}:{actor_kind}",
        "mcp_capability": capability,
        "grant_state": grant_state,
        "actor_id": HUMAN_ACTOR_ID if actor_kind == "human" else AGENT_ACTOR_ID,
        "actor_kind": actor_kind,
        "expected_decision": "ALLOW" if allowed else "DENY",
        "expected_grant_row_count": 0 if agent_approve else 1,
        "expected_returned_row_count": 1 if allowed else 0,
        "expected_reason_codes": [reason_code],
    }


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")
    capabilities = ("query", "propose", "edit_candidate", "request_approval", "approve")
    grant_states = ("active", "expired", "future", "revoked")
    actor_kinds = ("human", "agent")
    fixtures = list(itertools.product(capabilities, grant_states, actor_kinds))
    expected_cases = [independent_expected_case(*cell) for cell in fixtures]

    if len(fixtures) != 40 or len(set(fixtures)) != 40:
        raise AssertionError("dimension product is not exactly 40 unique fixtures")
    if len({case["stable_key"] for case in expected_cases}) != 40:
        raise AssertionError("independent oracle does not have exactly 40 unique stable keys")
    allows = [case for case in expected_cases if case["expected_decision"] == "ALLOW"]
    if len(allows) != 9:
        raise AssertionError("active grants do not produce exactly 9 allowed cells")
    if sum(case["expected_grant_row_count"] for case in expected_cases) != 36:
        raise AssertionError("independent oracle does not contain exactly 36 grant rows")
    if sum(case["expected_returned_row_count"] for case in expected_cases) != 9:
        raise AssertionError("independent oracle does not contain exactly 9 retrieval rows")

    for source, text in ((MIGRATION, migration), (SEED, seed), (ACCEPTANCE, acceptance)):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.capability_grants",
        "create table scaler.access_decisions",
        "create table scaler.query_executions",
        "create function scaler.execute_mcp_access_fixture_case",
        "create function scaler.validate_access_decision",
        "create function scaler.validate_query_execution",
        "agents can never receive approve capability",
        "evaluated_before_retrieval boolean not null check (evaluated_before_retrieval)",
    ):
        require(migration, token, MIGRATION)
    for token in (
        "(1, 'query')",
        "(5, 'approve')",
        "(1, 'active')",
        "(4, 'revoked')",
        "agent_approve_prohibited",
        "'expected_reason_codes'",
    ):
        require(seed, token, SEED)
    for token in (
        "create temporary table ac02_mcp_registry_oracle",
        "registered MCP cases differ from the independent identity/value/hash oracle",
        "registered expected-values hash differs from the independent 40-case oracle",
        "registered manifest case_refs differ from the independent ordered oracle",
        "actual <> 40",
        "actual <> 9",
        "actual <> 31",
        "a denied request executed retrieval or returned a row",
        "one or more MCP fixtures changed the graph",
        "database accepted a direct agent approve grant",
    ):
        require(acceptance, token, ACCEPTANCE)

    contract_hash = hashlib.sha256("\n".join(":".join(cell) for cell in fixtures).encode()).hexdigest()
    oracle_registry_hash = hashlib.sha256(
        "\n".join(
            json.dumps(case, sort_keys=True, separators=(",", ":")) for case in expected_cases
        ).encode()
    ).hexdigest()
    print(
        "AC02.2 contract preflight PASS: "
        f"fixtures={len(fixtures)} allows={len(allows)} denies={len(fixtures) - len(allows)} "
        f"dimension_product_hash={contract_hash} oracle_registry_hash={oracle_registry_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC02.2 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
