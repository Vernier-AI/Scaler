#!/usr/bin/env python3
from __future__ import annotations

import collections
import hashlib
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
SEED = ROOT / "supabase/seed.sql"
CONTRACT = ROOT / "tests/ac01_fixture_manifest_contract.sql"
RUNNER = ROOT / "scripts/test_ac01_fixture_manifest_contract.sh"

EXPECTED_CATEGORIES = {
    "blueprint": 5,
    "decision": 4,
    "disagreement": 3,
    "operational": 6,
    "tacit": 2,
}


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token not in text:
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


CorpusRow = tuple[int, str, str, str]


def seed_corpus_rows(text: str) -> list[CorpusRow]:
    pattern = re.compile(
        r"^\s*\((\d+),\s+'([^']+)',\s+'([^']+)',\s+'[^']+',\s*"
        r"(?:null|'[^']*'),\s*(?:null|'[^']*'),\s*'([^']*)'\)[,;]$",
        flags=re.MULTILINE,
    )
    return [
        (int(ordinal), key, category, payload)
        for ordinal, key, category, payload in pattern.findall(text)
    ]


def contract_corpus_rows(text: str) -> list[CorpusRow]:
    pattern = re.compile(
        r"^\s*\((\d+),\s+'([^']+)',\s+'([^']+)',\s*'([^']*)'\)[,;]$",
        flags=re.MULTILINE,
    )
    return [
        (int(ordinal), key, category, payload)
        for ordinal, key, category, payload in pattern.findall(text)
    ]


def assert_corpus(source: pathlib.Path, rows: list[CorpusRow]) -> None:
    ordinals = [row[0] for row in rows]
    keys = [row[1] for row in rows]
    categories = collections.Counter(row[2] for row in rows)
    if ordinals != list(range(1, 21)):
        raise AssertionError(f"{source.relative_to(ROOT)} ordinals differ from 1..20: {ordinals}")
    if len(keys) != len(set(keys)):
        raise AssertionError(f"{source.relative_to(ROOT)} stable keys are not unique")
    if dict(categories) != EXPECTED_CATEGORIES:
        raise AssertionError(f"{source.relative_to(ROOT)} category totals differ: {dict(categories)}")
    content_hashes = [hashlib.sha256(row[3].encode("utf-8")).hexdigest() for row in rows]
    if len(content_hashes) != len(set(content_hashes)):
        raise AssertionError(f"{source.relative_to(ROOT)} contains duplicate expected content hashes")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    contract = CONTRACT.read_text(encoding="utf-8")
    runner = RUNNER.read_text(encoding="utf-8")

    seed_rows = seed_corpus_rows(seed)
    contract_rows = contract_corpus_rows(contract)
    assert_corpus(SEED, seed_rows)
    assert_corpus(CONTRACT, contract_rows)
    if seed_rows != contract_rows:
        raise AssertionError("independent AC01 contract corpus differs from the registered seed corpus")

    for token in (
        "check (cardinality(case_refs) = 20)",
        "expected_candidate_count integer not null",
        "expected_span_count integer not null",
        "expected_content_hash text not null",
        "expected_ingestion_status scaler.run_status not null",
        "expected_extraction_status scaler.run_status not null",
        "'fixture_manifests'",
        "'fixture_cases'",
    ):
        require(migration, token, MIGRATION)

    for token in (
        "expected_candidate_count integer not null default 1",
        "expected_span_count integer not null default 1",
        "expected_content_hash text,",
        "set expected_content_hash = encode(",
        "alter column expected_content_hash set not null",
        "expected_ingestion_status scaler.run_status not null default 'succeeded'",
        "expected_extraction_status scaler.run_status not null default 'succeeded'",
        "'cases', (",
        "item.expected_candidate_count",
        "item.expected_span_count",
        "item.expected_content_hash",
        "item.expected_ingestion_status",
        "item.expected_extraction_status",
    ):
        require(seed, token, SEED)

    for token in (
        "registered AC01 FixtureManifest differs from the canonical corpus declaration",
        "complete expected category, candidate, span, hash, or status values",
        "AC01 FixtureManifest and registered fixture case identity sets differ",
        "AC01 FixtureManifest update was not rejected",
        "AC01 FixtureManifest delete was not rejected",
        "AC01 fixture case update was not rejected",
        "AC01 fixture case delete was not rejected",
        "manifest.content_hash = expected_manifest_hash",
    ):
        require(contract, token, CONTRACT)

    for token in (
        "202607250001_ac01_knowledge_ledger.sql",
        "supabase/seed.sql",
        "tests/ac01_fixture_manifest_contract.sql",
    ):
        require(runner, token, RUNNER)

    print(
        "AC01 Sub-AC 1 manifest contract preflight PASS: "
        "declared_items=20 complete_expected_values=20 immutable_rejections=4"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC01 Sub-AC 1 manifest contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
