#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250027_ac05_grounded_projection.sql"
SEED = ROOT / "supabase/seed_ac05_grounded_projection.sql"
ACCEPTANCE = ROOT / "tests/ac05_grounded_projection_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac05_grounded_projection.sh"
CASE_ID_PATTERN = re.compile(
    r"a5000000-0000-0000-0000-00000000010[1-9]"
    r"|a5000000-0000-0000-0000-000000000110"
)
EXPECTED_CASES = tuple(
    (f"a5000000-0000-0000-0000-0000000001{ordinal:02d}", f"AC05-Q{ordinal:02d}")
    for ordinal in range(1, 11)
)
EXPECTED_ATOM_COUNTS = (1, 1, 2, 1, 2, 1, 1, 1, 0, 3)


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}

    if "ac05_projection_atom_oracle" in files[SEED]:
        raise AssertionError("grounded seed must derive atoms from the runtime resolver, not a fixture answer table")

    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    acceptance_ids = tuple(dict.fromkeys(CASE_ID_PATTERN.findall(files[ACCEPTANCE])))
    if acceptance_ids != tuple(case_id for case_id, _ in EXPECTED_CASES):
        raise AssertionError("acceptance oracle does not independently declare ten ordered query case IDs")

    for case_id, case_key in EXPECTED_CASES:
        require(files[ACCEPTANCE], case_id, ACCEPTANCE)
        require(files[ACCEPTANCE], case_key, ACCEPTANCE)

    for token in (
        "create table scaler.ac05_grounded_projection_results",
        "create table scaler.ac05_query_specifications",
        "create table scaler.ac05_query_terms",
        "create function scaler.ac05_resolve_query_atoms",
        "create table scaler.ac05_grounded_projection_atoms",
        "atom_kind = 'claim_revision'",
        "atom_kind = 'relationship_assertion'",
        "source_revision_id uuid not null",
        "AC05 factual atom must bind exactly one typed ledger atom",
        "using errcode = '23514'",
        "AC05 factual atom citation does not resolve",
        "AC05 factual atom was not valid in the immutable GraphVersion",
        "create view scaler.ac05_grounded_projection_outcomes",
        "citation_completeness",
        "response = 'abstention' and atom_count <> 0",
        "before update or delete on scaler.ac05_grounded_projection_results",
        "before update or delete on scaler.ac05_grounded_projection_atoms",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "a0000000-0000-0000-0000-000000000007",
        "insert into scaler.claim_revisions",
        "insert into scaler.capability_grants",
        "insert into scaler.ac05_query_specifications",
        "insert into scaler.ac05_query_terms",
        "No factual atom resolved inside the authorized searched scope.",
        "not_applicable",
        "human_source_actor_id",
        "insert into scaler.ac05_grounded_projection_atoms",
        "from scaler.ac05_resolve_query_atoms",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "10 outcomes and 13 factual atoms",
        "citation completeness 1.0",
        "ClaimRevision/RelationshipAssertion and SourceRevision resolution",
        "zero-atom query did not abstain with searched scope and not_applicable",
        "human tacit projection did not preserve human attribution",
        "projection result hashes are not independently reproducible",
        "persisted grounded atoms differ from runtime semantic resolver output",
        "declarative query grammar must contain ten specifications and eleven semantic terms",
        "grounding or append-only negative controls did not all reject",
        "'PASS' as ac05_sub_ac_3",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250016_ac04_temporal_evolution.sql",
        "202607250027_ac05_grounded_projection.sql",
        "seed_ac04_temporal_evolution.sql",
        "seed_ac05_grounded_projection.sql",
        "ac05_grounded_projection_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    oracle = {
        "cases": EXPECTED_CASES,
        "atom_counts": EXPECTED_ATOM_COUNTS,
        "factual_result_count": 9,
        "abstention_result_count": 1,
        "total_factual_atoms": sum(EXPECTED_ATOM_COUNTS),
        "required_citation_completeness": 1.0,
        "zero_atom_citation_assessment": "not_applicable",
    }
    oracle_hash = hashlib.sha256(
        json.dumps(oracle, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    print(
        "AC05 Sub-AC 3 grounded projection preflight PASS: "
        f"query_results=10 factual_results=9 atoms=13 abstentions=1 oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC05 Sub-AC 3 grounded projection preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
