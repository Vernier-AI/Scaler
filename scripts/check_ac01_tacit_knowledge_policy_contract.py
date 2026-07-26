#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250001_ac01_knowledge_ledger.sql"
SEED = ROOT / "supabase/seed.sql"
ACCEPTANCE = ROOT / "tests/ac01_tacit_knowledge_policy_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac01_tacit_knowledge_policy.sh"

TacitRow = tuple[int, str, str, str, str]


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token not in text:
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def rows(text: str) -> list[TacitRow]:
    pattern = re.compile(
        r"^\s*\((19|20),\s*'([^']+)',\s*(?:'tacit',\s*'human_note',\s*)?"
        r"'([0-9a-f-]{36})',\s*'([^']+)',\s*'([^']*)'\)[,;]$",
        flags=re.MULTILINE,
    )
    return [
        (int(ordinal), key, actor_id, scope, payload)
        for ordinal, key, actor_id, scope, payload in pattern.findall(text)
    ]


def main() -> int:
    files = {
        path: path.read_text(encoding="utf-8")
        for path in (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    }
    seed_rows = rows(files[SEED])
    acceptance_rows = rows(files[ACCEPTANCE])

    if [row[0] for row in acceptance_rows] != [19, 20]:
        raise AssertionError("explicit tacit policy corpus ordinals differ from [19, 20]")
    if seed_rows != acceptance_rows:
        raise AssertionError("explicit tacit policy corpus differs from the registered seed corpus")
    if len({row[1] for row in acceptance_rows}) != 2:
        raise AssertionError("tacit fixture stable keys are not unique")
    if len({row[2] for row in acceptance_rows}) != 2:
        raise AssertionError("tacit fixtures do not retain two distinct human Actor attributions")
    if {row[3] for row in acceptance_rows} != {"private", "restricted_team"}:
        raise AssertionError("tacit fixtures do not retain the exact sharing scopes")
    if len({hashlib.sha256(row[4].encode()).hexdigest() for row in acceptance_rows}) != 2:
        raise AssertionError("tacit fixtures do not have two distinct expected content hashes")

    for token in (
        "create table scaler.tacit_knowledge_records",
        "human_source_actor_id uuid not null references scaler.actors",
        "sharing_scope text not null check (sharing_scope in ('private', 'restricted_team'))",
        "governance_status scaler.governance_status not null check (governance_status = 'candidate')",
        "ai_interpretation_candidate_id uuid not null unique references scaler.candidate_outputs",
        "'candidate_output_spans', 'tacit_knowledge_records'",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "registered tacit fixture identity set differs from the explicit policy corpus",
        "manifest.category_count_map ->> 'tacit' = '2'",
        "fixture.expected_candidate_count = expected.expected_candidate_count",
        "fixture.expected_span_count = expected.expected_span_count",
        "payload_artifact.sha256 = expected.expected_content_hash",
        "span.end_locator = octet_length(expected.payload)",
        "tacit.human_source_actor_id = expected.human_source_actor_id",
        "tacit.sharing_scope = expected.sharing_scope",
        "tacit.tacit_knowledge_record_id <> ai.candidate_output_id",
        "ai.output_type = 'tacit_ai_interpretation'",
        "ai.epistemic_status = expected.expected_ai_epistemic_status",
        "append-only guard did not block AI tacit interpretation promotion",
        "append-only guard did not block human tacit record promotion",
        "database accepted a newly inserted approved AI tacit interpretation",
        "'PASS' as ac01_sub_ac_4",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250001_ac01_knowledge_ledger.sql",
        "supabase/seed.sql",
        "tests/ac01_tacit_knowledge_policy_acceptance.sql",
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC01 Sub-AC 4 tacit policy preflight PASS: "
        "human_tacit_records=2 attributed_human_actors=2 retained_sharing_scopes=2 "
        "separate_ai_candidates=2 typed_bounded_spans=2 candidate_only=true"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC01 Sub-AC 4 tacit policy preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
