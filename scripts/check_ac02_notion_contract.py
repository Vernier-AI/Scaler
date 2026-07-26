#!/usr/bin/env python3
from __future__ import annotations

import collections
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250004_ac02_notion_authorization_matrix.sql"
SEED = ROOT / "supabase/seed_ac02_notion_authorization_matrix.sql"
ACCEPTANCE = ROOT / "tests/ac02_notion_authorization_acceptance.sql"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")

    for source, text in ((MIGRATION, migration), (SEED, seed), (ACCEPTANCE, acceptance)):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    case_pattern = re.compile(
        r"^\s*\('c2300000-0000-0000-0000-0000000001\d{2}',\s*"
        r"(\d+),\s*'[^']+',\s*'([^']+)',",
        flags=re.MULTILINE,
    )
    cases = case_pattern.findall(seed)
    ordinals = [int(ordinal) for ordinal, _ in cases]
    categories = collections.Counter(category for _, category in cases)
    expected_categories = {
        "in_scope_read": 4,
        "out_of_scope_read": 4,
        "denied_mutation": 4,
    }
    if ordinals != list(range(1, 13)):
        raise AssertionError(f"Notion authorization ordinals are not exactly 1..12: {ordinals}")
    if dict(categories) != expected_categories:
        raise AssertionError(f"Notion authorization category counts differ: {dict(categories)}")

    for token in (
        "create function scaler.notion_authorize(",
        "create function scaler.authoritative_graph_fingerprint()",
        "create function scaler.execute_notion_authorization_fixture_case",
        "evaluated_before_connector_action boolean not null check (evaluated_before_connector_action)",
        "notion_write_count integer not null check (notion_write_count = 0)",
        "authoritative_graph_hash_before = authoritative_graph_hash_after",
        "NOTION_MUTATION_PERMANENTLY_DENIED",
        "NOTION_SCOPE_DENIED",
    ):
        require(migration, token, MIGRATION)

    for token in (
        "33a8d020-f54e-81af-8915-0042aabd4a29",
        "3768d020-f54e-8067-940a-c6a23ea933a1",
        "'create_page'",
        "'update_page'",
        "'delete_block'",
        "'update_database'",
    ):
        require(seed, token, SEED)

    for token in (
        "if actual <> 12",
        "successful in-scope Notion reads",
        "out-of-scope reads returning zero rows",
        "denied mutations with zero writes and unchanged graph",
        "the authoritative graph changed while executing the Notion authorization matrix",
        "Notion AccessDecision append-only guard",
    ):
        require(acceptance, token, ACCEPTANCE)

    print(
        "AC02.3.1 contract preflight PASS: "
        f"cases={len(cases)} categories={dict(categories)} "
        "scope=AI-security-only mutations=permanently-denied"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC02.3.1 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
