#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250008_ac03_evaluation_sessions.sql"
SEED = ROOT / "supabase/seed_ac03_evaluation_sessions.sql"
ACCEPTANCE = ROOT / "tests/ac03_evaluation_sessions_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac03_evaluation_sessions.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    files = {path: path.read_text(encoding="utf-8") for path in (MIGRATION, SEED, ACCEPTANCE, RUNNER)}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.evaluation_sessions",
        "create table scaler.clean_sessions",
        "create table scaler.judgment_records",
        "check (cardinality(participant_actor_ids) = 4)",
        "AC03 validation requires exactly two blinded sessions using distinct valid ScenarioSetVersions",
        "EvaluationSession requires the four required actors: CEO, CTO, security lead, and authorized agent",
        "EvaluationSession requires four clean sessions and exactly 96 independent judgments",
        "EvaluationSession is missing an independent judgment for a required actor and scenario",
        "JudgmentRecord cited_source_revision_refs must all resolve",
        "deferrable initially deferred",
        "before update or delete on scaler.judgment_records",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "'e3000000-0000-0000-0000-000000000012'::uuid as scenario_set_version_id",
        "CEO and CTO approve the second calibration scenario expected pair before preregistration",
        "insert into scaler.evaluation_sessions values",
        "insert into scaler.clean_sessions",
        "insert into scaler.judgment_records",
        "from generate_series(1, 10) ordinal",
        "'ac03-evaluation-session-v1'",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "expected exactly two completed blinded calibration sessions",
        "each session must contain exactly 96 independent judgments from four required actors",
        "each EvaluationSession requires CEO, CTO, security lead, and one authorized agent",
        "all 192 judgments require complete structured fields and valid source citations",
        "an unblinded EvaluationSession was accepted",
        "a JudgmentRecord with an incomplete structured rationale was accepted",
        "a cross-evaluator JudgmentRecord was accepted",
        "expected six append-only mutation rejections",
        "'PASS' as ac03_sub_ac_3_2_2",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250008_ac03_evaluation_sessions.sql",
        "seed_ac03_evaluation_sessions.sql",
        "ac03_evaluation_sessions_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC03 Sub-AC 3.2.2 contract preflight PASS: "
        "blinded_sessions=2 distinct_scenario_sets=2 clean_sessions=8 independent_judgments=192"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC03 Sub-AC 3.2.2 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
