#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
SEED = ROOT / "supabase/seed.sql"
ACCEPTANCE = ROOT / "tests/ac01_graph_provenance_acceptance.sql"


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

    for token in (
        "create table scaler.graph_version_source_revisions",
        "create function scaler.materialize_graph_version(",
        "create function scaler.validate_graph_version_source_revision()",
        "ir.completed_at <= p_created_at",
        "er.completed_at <= p_created_at",
        "'original_locator_snapshot', provenance.original_locator_snapshot",
        "provenance.captured_at at time zone 'utc'",
        "provenance.observed_at at time zone 'utc'",
        "'content_hash', provenance.content_hash",
        "'ingestion_run_id', provenance.ingestion_run_id",
        "alter table scaler.graph_version_source_revisions enable row level security",
    ):
        require(migration.lower(), token, MIGRATION)

    require(seed.lower(), "perform scaler.materialize_graph_version(", SEED)
    for token in (
        "if actual <> 20",
        "ledger_state_hash does not bind its complete provenance snapshot",
        "graphversion provenance snapshot mutation was not rejected",
        "inaccurate graphversion provenance snapshot was accepted",
        "graphversion materialized before its source runs completed",
        "preserved_ingestion_identities",
    ):
        require(acceptance.lower(), token, ACCEPTANCE)

    print(
        "AC01 graph provenance contract preflight PASS: "
        "materialization=completed-runs fields=locator,captured,observed,hash,ingestion"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC01 graph provenance contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
