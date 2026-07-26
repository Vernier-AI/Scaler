#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250025_ac05_retrieval_fixture_manifest.sql"
SEED = ROOT / "supabase/seed_ac05_retrieval_fixture_manifest.sql"
ACCEPTANCE = ROOT / "tests/ac05_retrieval_fixture_manifest_contract.sql"
RUNNER = ROOT / "scripts/test_ac05_retrieval_fixture_manifest.sh"

QUERY_CASES = {
    "AC05-Q01": "approved_current_claim_ALLOW_cited",
    "AC05-Q02": "approved_current_relationship_ALLOW_cited",
    "AC05-Q03": "contradiction_returns_both_polarities_partitioned",
    "AC05-Q04": "absent_edge_returns_unknown_not_false",
    "AC05-Q05": "historical_as_of_returns_then_current_revision",
    "AC05-Q06": "explicit_candidate_scope_partitions_status",
    "AC05-Q07": "explicit_rejected_scope_partitions_status",
    "AC05-Q08": "human_tacit_content_preserves_attribution",
    "AC05-Q09": "zero_factual_atom_abstention_not_applicable",
    "AC05-Q10": "authorized_mixed_scope_partitions_every_status",
}
SUMMARY_CASES = {
    "AC05-P01": (8, 4096, 0),
    "AC05-P02": (9, 4096, 1),
    "AC05-P03": (8, 4097, 1),
    "AC05-P04": (9, 4097, 1),
}
CASE_ID_PATTERN = re.compile(r"a5000000-0000-0000-0000-0000000001(?:0[1-9]|1[0-4])")


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def declared_case_ids(text: str) -> tuple[str, ...]:
    return tuple(dict.fromkeys(CASE_ID_PATTERN.findall(text)))


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}

    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    expected_ids = tuple(
        f"a5000000-0000-0000-0000-0000000001{ordinal:02d}" for ordinal in range(1, 15)
    )
    if declared_case_ids(files[SEED]) != expected_ids:
        raise AssertionError("seed does not declare the exact ordered fourteen AC05 case IDs")
    if declared_case_ids(files[ACCEPTANCE]) != expected_ids:
        raise AssertionError("acceptance oracle does not independently declare the exact ordered case IDs")

    for case_key, stable_key in QUERY_CASES.items():
        require(files[SEED], case_key, SEED)
        require(files[SEED], stable_key, SEED)
        require(files[ACCEPTANCE], case_key, ACCEPTANCE)
        require(files[ACCEPTANCE], stable_key, ACCEPTANCE)
    for case_key, pairing in SUMMARY_CASES.items():
        require(files[SEED], case_key, SEED)
        require(files[ACCEPTANCE], case_key, ACCEPTANCE)
        compact_pairing = ", ".join(str(value) for value in pairing)
        require(files[SEED], compact_pairing, SEED)
        require(files[ACCEPTANCE], compact_pairing, ACCEPTANCE)

    for token in (
        "cardinality(case_refs) = 14",
        "scaler.ac05_uuid_array_has_unique_members(case_refs)",
        "category_count_map = '{\"query\":10,\"summary_boundary\":4,\"total\":14}'::jsonb",
        "expected_access_decision = 'ALLOW'",
        "before update or delete on scaler.ac05_retrieval_fixture_manifests",
        "before update or delete on scaler.ac05_retrieval_fixture_cases",
        "create function scaler.ac05_summary_projection_count",
        "create function scaler.execute_ac05_summary_fixture_case",
        "input_count >= 9 or utf8_bytes >= 4097",
    ):
        require(files[MIGRATION], token, MIGRATION)
    for token in (
        "exactly ten ALLOW query fixtures",
        "summary boundary input pairings differ",
        "runtime summary projection policy differs",
        "scaler.execute_ac05_summary_fixture_case",
        "content hash is not reproducible",
        "mutation_rejections <> 4",
        "'PASS' as ac05_sub_ac_1",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)
    for token in (
        "202607250002_ac02_approval_lifecycle.sql",
        MIGRATION.name,
        SEED.name,
        ACCEPTANCE.name,
    ):
        require(files[RUNNER], token, RUNNER)

    oracle = {
        "query_cases": QUERY_CASES,
        "summary_cases": SUMMARY_CASES,
        "category_counts": {"query": 10, "summary_boundary": 4, "total": 14},
    }
    oracle_hash = hashlib.sha256(
        json.dumps(oracle, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC05 Sub-AC 1 retrieval manifest preflight PASS: "
        f"query_cases=10 summary_boundary_cases=4 oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC05 Sub-AC 1 retrieval manifest preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
