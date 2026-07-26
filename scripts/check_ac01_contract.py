#!/usr/bin/env python3
from __future__ import annotations

import collections
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
SEED = ROOT / "supabase/seed.sql"
ACCEPTANCE = ROOT / "tests/ac01_acceptance.sql"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token not in text:
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def check_balanced_sql(text: str, source: pathlib.Path) -> None:
    without_dollar_blocks = re.sub(r"\$\$.*?\$\$", "", text, flags=re.DOTALL)
    if without_dollar_blocks.count("'") % 2:
        raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced single quotes")
    if text.count("$$") % 2:
        raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")

    for source, text in ((MIGRATION, migration), (SEED, seed), (ACCEPTANCE, acceptance)):
        check_balanced_sql(text, source)

    corpus_pattern = re.compile(
        r"^\s*\((\d+),\s+'([^']+)',\s+'([^']+)',\s+'([^']+)',",
        flags=re.MULTILINE,
    )
    corpus = corpus_pattern.findall(seed)
    ordinals = [int(item[0]) for item in corpus]
    keys = [item[1] for item in corpus]
    category_counts = collections.Counter(item[2] for item in corpus)
    expected_counts = {
        "blueprint": 5,
        "decision": 4,
        "disagreement": 3,
        "operational": 6,
        "tacit": 2,
    }
    if ordinals != list(range(1, 21)):
        raise AssertionError(f"AC01 corpus ordinals are not exactly 1..20: {ordinals}")
    if len(keys) != len(set(keys)):
        raise AssertionError("AC01 corpus stable keys are not unique")
    if dict(category_counts) != expected_counts:
        raise AssertionError(f"AC01 category counts differ: {dict(category_counts)}")

    required_migration_tokens = (
        "create table scaler.source_revisions",
        "create table scaler.source_spans",
        "create table scaler.extraction_runs",
        "create table scaler.model_route_versions",
        "create table scaler.tacit_knowledge_records",
        "create table scaler.fixture_manifests",
        "create function scaler.reject_mutation()",
        "create function scaler.validate_source_span()",
        "create function scaler.validate_candidate_payload()",
        "create function scaler.validate_human_approval_vote()",
        "alter table scaler.source_revisions enable row level security",
    )
    for token in required_migration_tokens:
        require(migration.lower(), token, MIGRATION)

    required_seed_tokens = (
        "'human_note'",
        "'tacit_ai_interpretation'",
        "'restricted_team'",
        "'private'",
        "'knowledge-artifacts-private'",
        "'ac01_fixture_ingestion'",
        "'00000000-0000-0000-0000-000000000010'",
    )
    for token in required_seed_tokens:
        require(seed, token, SEED)
    if seed.count("'human_note'") != 2:
        raise AssertionError("AC01 must contain exactly two human-authored tacit source items")

    required_acceptance_tokens = (
        "if actual is distinct from 20",
        "if actual <> 2 then raise exception 'the two tacit items",
        "sourcerevision append-only guard",
        "out-of-bounds sourcespan",
        "actual_manifest_hash = fm.content_hash",
    )
    for token in required_acceptance_tokens:
        require(acceptance.lower(), token, ACCEPTANCE)

    print(
        "AC01 contract preflight PASS: "
        f"items={len(corpus)} categories={dict(category_counts)} "
        "authority=human-voted provenance=append-only"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC01 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
