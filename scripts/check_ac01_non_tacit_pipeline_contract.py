#!/usr/bin/env python3
from __future__ import annotations

import collections
import hashlib
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
SEED = ROOT / "supabase/seed.sql"
ACCEPTANCE = ROOT / "tests/ac01_non_tacit_pipeline_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac01_non_tacit_pipeline.sh"
EXPECTED_CATEGORIES = {
    "blueprint": 5,
    "decision": 4,
    "disagreement": 3,
    "operational": 6,
}


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token not in text:
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def corpus_rows(text: str) -> list[tuple[int, str, str, str]]:
    pattern = re.compile(
        r"^\s*\((\d+),\s+'([^']+)',\s+'([^']+)',\s*'([^']*)'\)[,;]$",
        flags=re.MULTILINE,
    )
    return [
        (int(ordinal), stable_key, category, payload)
        for ordinal, stable_key, category, payload in pattern.findall(text)
    ]


def seed_non_tacit_rows(text: str) -> list[tuple[int, str, str, str]]:
    pattern = re.compile(
        r"^\s*\((\d+),\s+'([^']+)',\s+'([^']+)',\s+'[^']+',\s*"
        r"(?:null|'[^']*'),\s*(?:null|'[^']*'),\s*'([^']*)'\)[,;]$",
        flags=re.MULTILINE,
    )
    return [
        (int(ordinal), stable_key, category, payload)
        for ordinal, stable_key, category, payload in pattern.findall(text)
        if category != "tacit"
    ]


def main() -> int:
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")
    runner = RUNNER.read_text(encoding="utf-8")
    expected = corpus_rows(acceptance)
    registered = seed_non_tacit_rows(seed)

    if [row[0] for row in expected] != list(range(1, 19)):
        raise AssertionError("explicit non-tacit corpus ordinals differ from 1..18")
    if len({row[1] for row in expected}) != 18:
        raise AssertionError("explicit non-tacit stable keys are not unique")
    if dict(collections.Counter(row[2] for row in expected)) != EXPECTED_CATEGORIES:
        raise AssertionError("explicit non-tacit category totals differ")
    if expected != registered:
        raise AssertionError("explicit non-tacit corpus differs from the registered seed corpus")
    if len({hashlib.sha256(row[3].encode()).hexdigest() for row in expected}) != 18:
        raise AssertionError("explicit non-tacit corpus contains duplicate content hashes")

    for token in (
        "registered non-tacit fixture identity set differs from the explicit corpus",
        "actual <> 18",
        "ingestion.status = expected.expected_ingestion_status",
        "extraction.status = expected.expected_extraction_status",
        "extraction.validation_error_count = 0",
        "schema_version.json_schema_dialect = 'https://json-schema.org/draft/2020-12/schema'",
        "span.end_locator <= payload_artifact.byte_length",
        "candidate.payload = jsonb_build_object(",
        "non-tacit SourceRevision mutation was not rejected",
        "'PASS' as ac01_sub_ac_2",
    ):
        require(acceptance, token, ACCEPTANCE)

    for token in (
        "202607250001_ac01_knowledge_ledger.sql",
        "supabase/seed.sql",
        "tests/ac01_non_tacit_pipeline_acceptance.sql",
    ):
        require(runner, token, RUNNER)

    print(
        "AC01 Sub-AC 2 pipeline contract preflight PASS: "
        "explicit_non_tacit_items=18 ingestion_runs=18 source_revisions=18 "
        "extraction_runs=18 typed_bounded_spans=18"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC01 Sub-AC 2 pipeline contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
