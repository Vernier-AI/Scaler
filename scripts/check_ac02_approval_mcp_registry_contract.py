#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = []
# ///

# ─── How to run ───
# 1. Install uv (if not installed):
#      curl -LsSf https://astral.sh/uv/install.sh | sh
# 2. Run directly (no venv, no pip install needed):
#      uv run scripts/check_ac02_approval_mcp_registry_contract.py
# 3. Or make executable and run:
#      chmod +x scripts/check_ac02_approval_mcp_registry_contract.py
#      ./scripts/check_ac02_approval_mcp_registry_contract.py
# ─────────────────

from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
REGISTRY_MIGRATION = ROOT / "supabase/migrations/202607250005_ac02_fixture_registry.sql"
ACCEPTANCE = ROOT / "tests/ac02_approval_mcp_registry_acceptance.sql"
APPROVAL_DECISION_COUNT = 3_840 * 2
MCP_CASE_COUNT = 5 * 4 * 2
COMBINED_CASE_COUNT = APPROVAL_DECISION_COUNT + MCP_CASE_COUNT


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    migration = REGISTRY_MIGRATION.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")

    if COMBINED_CASE_COUNT != 7_720:
        raise AssertionError("approval and MCP dimension products do not total exactly 7,720")

    for source, text in ((REGISTRY_MIGRATION, migration), (ACCEPTANCE, acceptance)):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create view scaler.ac02_approval_mcp_fixture_registry",
        "'approval_matrix'::text as fixture_family",
        "'mcp_access'",
        "fixture.expected_snapshot_hash",
        "fixture.expected_case_hash",
        "7,680 approval decisions and 40 MCP access cases",
    ):
        require(migration, token, REGISTRY_MIGRATION)

    for token in (
        "create temporary table ac02_approval_mcp_registry_oracle",
        "actual <> 7720",
        "expected exactly 7,720",
        "'approval_matrix', 7680",
        "'mcp_access', 40",
        "registered_expected_hash ~ '^[0-9a-f]{64}$'",
        "combined registry differs from the independently composed 7,720-case oracle",
    ):
        require(acceptance, token, ACCEPTANCE)

    print(
        "AC02.2.3 contract preflight PASS: "
        f"approval_decisions={APPROVAL_DECISION_COUNT} "
        f"mcp_cases={MCP_CASE_COUNT} combined_registry_cases={COMBINED_CASE_COUNT}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC02.2.3 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
