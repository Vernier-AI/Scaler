#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250039_ac07_okf_markdown_export.sql"
SEED = ROOT / "supabase/seed_ac07_okf_markdown_export.sql"
ACCEPTANCE = ROOT / "tests/ac07_okf_markdown_export_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac07_okf_markdown_export.sh"
MANIFEST = (
    '{"export_schema_version":1,"ledger_hash":"'
    + "0" * 64
    + '","record_count":0,"records":[],"relations":[]}'
)
MARKDOWN = (
    "# Scaler OKF Projection\n\n"
    "> NON-AUTHORITATIVE: rebuildable projection; PostgreSQL remains the sole authority.\n\n"
    "- Export schema version: 1\n"
    f"- Ledger hash: `{'0' * 64}`\n"
    "- Record count: 0\n\n"
    f"```json\n{MANIFEST}\n```\n"
)
EXPECTED_HASH = "6b5aa7d138a4ad36f596c54b6a30cf450fb93f9fc7e91146e2d6fa1d2da16191"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    actual_hash = hashlib.sha256(MARKDOWN.encode("utf-8")).hexdigest()
    if actual_hash != EXPECTED_HASH:
        raise AssertionError("independent OKF Markdown fixture hash differs")
    require(files[SEED], MANIFEST.replace("'", "''"), SEED)
    require(files[SEED], EXPECTED_HASH, SEED)

    for token in (
        "create table scaler.okf_markdown_exports",
        "authoritative boolean not null default false check (not authoritative)",
        "okf_sha256 = encode(extensions.digest",
        "'okf_markdown_exports', 'projection'",
        "'ac07_okf_export_fixture_cases', 'acceptance_fixture'",
        "create function scaler.okf_markdown_from_manifest",
        "create function scaler.okf_markdown_document",
        "create function scaler.okf_markdown_hash",
        "create function scaler.export_okf_markdown",
        "NON-AUTHORITATIVE: rebuildable projection",
        "before update or delete on scaler.ac07_okf_export_fixture_cases",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "exactly one vector",
        "deterministic OKF Markdown vector or independent hash differs",
        "not explicitly marked non-authoritative",
        "affected an authoritative record, ledger, or manifest hash",
        "OKF projection mutation affected an authoritative hash",
        "authoritative OKF projection was accepted",
        "OKF acceptance fixture is not append-only",
        "'PASS' as ac07_sub_ac_4",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    require(files[RUNNER], 'supabase/migrations/*.sql', RUNNER)
    for token in (SEED.name, ACCEPTANCE.name, pathlib.Path(__file__).name):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC07 Sub-AC 4 OKF Markdown preflight PASS: "
        f"fixtures=1 authoritative=false okf_sha256={EXPECTED_HASH}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC07 Sub-AC 4 OKF Markdown preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
