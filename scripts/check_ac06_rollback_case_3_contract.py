#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250033_ac06_rollback_case_3.sql"
SEED = ROOT / "supabase/seed_ac06_rollback_case_3.sql"
ACCEPTANCE = ROOT / "tests/ac06_rollback_case_3_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac06_rollback_case_3.sh"
EXPECTED = {
    "rollback_case_id": "a6000000-0000-0000-0000-000000000125",
    "rollback_case_key": "AC06-B03",
    "source_repair_case_id": "a6000000-0000-0000-0000-000000000117",
    "source_repair_case_key": "AC06-R03",
    "stable_key": "rollback_repair_broken_internal_reference_hash_verified",
    "repair_type": "repair_broken_internal_reference",
    "expected_graph_version_count": 0,
    "expected_rollback_proof_count": 1,
}


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for value in EXPECTED.values():
        require(files[ACCEPTANCE], str(value), ACCEPTANCE)

    for token in (
        "create table scaler.ac06_rollback_case_3_runs",
        "create function scaler.execute_ac06_rollback_case_3",
        "fixture.case_key <> 'AC06-B03'",
        "fixture.context ->> 'consumes_repair_case' <> 'AC06-R03'",
        "source_graph.ledger_state_hash <> source_fixture.expected_result_hash",
        "'ac06-prior:' || fixture.stable_key",
        "independently_derived_expected_hash <> fixture.expected_result_hash",
        "insert into scaler.rollback_proofs",
        "before update or delete on scaler.ac06_rollback_case_3_runs",
        "does not enable production Dreaming writes while U04 is open",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "exactly one RollbackProof",
        "proof is not linked to the successful AC06-R03 repaired hash",
        "rollback result_hash is not independently reproducible",
        "duplicate, non-case-3, or agent-authored rollback did not fail closed",
        "run and RollbackProof immutability was not enforced",
        "'PASS' as ac06_sub_ac_4_4_3",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (MIGRATION.name, SEED.name, ACCEPTANCE.name, "check_ac06_rollback_case_3_contract.py"):
        require(files[RUNNER], token, RUNNER)

    expected_hash = hashlib.sha256(
        f"ac06-prior:{EXPECTED['stable_key']}".encode("utf-8")
    ).hexdigest()
    oracle_hash = hashlib.sha256(
        json.dumps(EXPECTED, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC06 Sub-AC 4.4.3 rollback case 3 preflight PASS: "
        f"case=AC06-B03 source=AC06-R03 rollback_proofs=1 "
        f"expected_hash={expected_hash} oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC06 Sub-AC 4.4.3 rollback case 3 preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
