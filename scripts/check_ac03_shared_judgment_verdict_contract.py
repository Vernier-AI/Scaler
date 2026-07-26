#!/usr/bin/env python3
from __future__ import annotations

import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250014_ac03_shared_judgment_verdict.sql"
SEED = ROOT / "supabase/seed_ac03_shared_judgment_verdict.sql"
ACCEPTANCE = ROOT / "tests/ac03_shared_judgment_verdict_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_shared_judgment_verdict.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")
    for token in (
        "create table scaler.judgment_authorization_evidence",
        "create table scaler.blueprint_alignment_results",
        "create table scaler.shared_judgment_verdicts",
        "judgment.decision_class = scenario.expected_decision_class",
        "judgment.escalation_path = scenario.expected_escalation_path",
        "authorization_completeness = 1", "citation_completeness = 1",
        "fabricated_tacit_knowledge_count = 0", "alignment_rate >= 0.90",
        "critical_alignment_rate = 1",
        "then 'PASS'::scaler.operation_outcome else 'HOLD'",
        "production claims require the latest PASS shared-judgment verdict",
        "before update or delete",
    ):
        require(files[MIGRATION], token, MIGRATION)
    for token in (
        "'HOLD'::scaler.operation_outcome", "'PASS'::scaler.operation_outcome",
        "insert into scaler.judgment_authorization_evidence",
        "insert into scaler.access_decisions", "ac03_shared_judgment_snapshot",
    ):
        require(files[SEED], token, SEED)
    for token in (
        "missing authorization did not produce an immutable HOLD",
        "final shared-judgment verdict does not satisfy every compliance gate",
        "failure fixture % did not derive HOLD", "HOLD verdict did not block a production claim",
        "'PASS' as ac03_sub_ac_3_5",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)
    for token in (
        "202607250014_ac03_shared_judgment_verdict.sql",
        "seed_ac03_shared_judgment_verdict.sql",
        "ac03_shared_judgment_verdict_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)
    print("AC03 Sub-AC 3.5 contract preflight PASS: authorization=1.0 citation=1.0 fabricated_tacit=0 alignment>=0.90 critical=1.0 failures=HOLD")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, FileNotFoundError) as error:
        print(f"AC03 Sub-AC 3.5 contract preflight FAIL: {error}")
        raise SystemExit(1)
