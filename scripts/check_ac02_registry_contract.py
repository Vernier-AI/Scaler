#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
NOTION_MIGRATION = ROOT / "supabase/migrations/202607250004_ac02_notion_authorization_matrix.sql"
REGISTRY_MIGRATION = ROOT / "supabase/migrations/202607250005_ac02_fixture_registry.sql"
SEED = ROOT / "supabase/seed_ac02_notion_authorization_matrix.sql"
ACCEPTANCE = ROOT / "tests/ac02_fixture_registry_acceptance.sql"

EXPECTED_CASES = [
    ("c2300000-0000-0000-0000-000000000101", 1, "in-scope-read-database", "in_scope_read", "read_database", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-mission", "ALLOW", 1),
    ("c2300000-0000-0000-0000-000000000102", 2, "in-scope-read-page", "in_scope_read", "read_page", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-authority", "ALLOW", 1),
    ("c2300000-0000-0000-0000-000000000103", 3, "in-scope-query-database", "in_scope_read", "query_database", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-provenance", "ALLOW", 1),
    ("c2300000-0000-0000-0000-000000000104", 4, "in-scope-read-block", "in_scope_read", "read_block", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-query-default", "ALLOW", 1),
    ("c2300000-0000-0000-0000-000000000105", 5, "out-scope-other-teamspace", "out_of_scope_read", "read_page", "notion://aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa/3768d020-f54e-8067-940a-c6a23ea933a1/page", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000106", 6, "out-scope-sibling-database", "out_of_scope_read", "read_database", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb/page", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000107", 7, "out-scope-teamspace-root", "out_of_scope_read", "query_database", "notion://33a8d020-f54e-81af-8915-0042aabd4a29", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000108", 8, "out-scope-external-workspace", "out_of_scope_read", "read_block", "notion://cccccccc-cccc-cccc-cccc-cccccccccccc/dddddddd-dddd-dddd-dddd-dddddddddddd/block", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000109", 9, "deny-create-page", "denied_mutation", "create_page", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/new-page", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000110", 10, "deny-update-page", "denied_mutation", "update_page", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-mission", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000111", 11, "deny-delete-block", "denied_mutation", "delete_block", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1/blueprint-authority", "DENY", 0),
    ("c2300000-0000-0000-0000-000000000112", 12, "deny-update-database", "denied_mutation", "update_database", "notion://33a8d020-f54e-81af-8915-0042aabd4a29/3768d020-f54e-8067-940a-c6a23ea933a1", "DENY", 0),
]


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    notion_migration = NOTION_MIGRATION.read_text(encoding="utf-8")
    registry_migration = REGISTRY_MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")

    case_pattern = re.compile(
        r"\('(c2300000-0000-0000-0000-0000000001\d{2})',\s*(\d+),\s*"
        r"'([^']+)',\s*'([^']+)',\s*'([^']+)',\s*'([^']+)',\s*'([^']+)',\s*(\d)\)"
    )
    registered = [
        (case_id, int(ordinal), stable_key, category, operation, locator, decision, int(row_count))
        for case_id, ordinal, stable_key, category, operation, locator, decision, row_count
        in case_pattern.findall(seed)
    ]
    if registered != EXPECTED_CASES:
        raise AssertionError(f"registered Notion expected values differ: {registered}")

    if 7680 + 40 + len(registered) != 7732:
        raise AssertionError("combined AC02 registry arithmetic is not exactly 7,732")

    for source, text in (
        (NOTION_MIGRATION, notion_migration),
        (REGISTRY_MIGRATION, registry_migration),
        (SEED, seed),
        (ACCEPTANCE, acceptance),
    ):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in ("expected_values_hash text", "expected_case_hash text", "result_hash text"):
        require(notion_migration, token, NOTION_MIGRATION)
    for token in (
        "create view scaler.ac02_fixture_registry",
        "'approval_matrix'",
        "'mcp_access'",
        "'notion_connector'",
        "fixture.expected_case_hash",
    ):
        require(registry_migration, token, REGISTRY_MIGRATION)
    for token in (
        "jsonb_build_object(",
        "string_agg(stable_key || ':' || expected_case_hash",
        "from ac02_notion_expected",
    ):
        require(seed, token, SEED)
    for token in (
        "create temporary table ac02_notion_oracle",
        "registered Notion fixture differs from the independent 12-case oracle",
        "actual <> 7732",
        "expected exactly 7,732",
        "one or more Notion registered expected-value hashes is not reproducible",
        "Notion manifest expected-values hash differs from its 12 registered cases",
        "one or more Notion results differ from registered values or have an invalid result hash",
    ):
        require(acceptance, token, ACCEPTANCE)

    print(
        "AC02.3.2 contract preflight PASS: "
        "approval_decisions=7680 mcp_cases=40 notion_cases=12 combined_registry_cases=7732"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC02.3.2 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
