#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250037_ac07_ledger_manifest_hashing.sql"
SEED = ROOT / "supabase/seed_ac07_ledger_manifest_hashing.sql"
ACCEPTANCE = ROOT / "tests/ac07_ledger_manifest_hashing_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac07_ledger_manifest_hashing.sh"
EXPECTED_SCOPE_HASH = "41b028730cf70f3a1e484856de22773338806d1057545cb237f70fef8a46215b"

PROJECTION_TABLES = {
    "ac05_grounded_projection_atoms",
    "ac05_grounded_projection_results",
    "ledger_hash_projection_cache",
    "okf_markdown_exports",
}
RUNTIME_TABLES = {"export_run_metadata"}
EXPLICIT_FIXTURE_TABLES = {
    "ac05_query_specifications",
    "ac05_query_terms",
    "approval_matrix_decisions",
    "ac06_isolated_repair_actions",
    "ac06_isolated_repair_runs",
    "ac06_notification_attempts",
    "ac06_notification_deliveries",
    "ac06_notification_evaluations",
    "ac06_production_shadow_notification_deliveries",
    "ac06_production_shadow_repair_actions",
    "ac06_production_shadow_runs",
    "ac06_rollback_case_1_runs",
    "ac06_rollback_case_2_runs",
    "ac06_rollback_case_3_runs",
    "ac06_rollback_case_4_runs",
}


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def declared_relations() -> tuple[set[str], set[str]]:
    tables: set[str] = set()
    views: set[str] = set()
    for path in sorted((ROOT / "supabase/migrations").glob("*.sql")):
        text = path.read_text(encoding="utf-8")
        tables.update(re.findall(r"^create table scaler\.([a-z0-9_]+)", text, re.MULTILINE))
        views.update(
            re.findall(
                r"^create (?:materialized )?view scaler\.([a-z0-9_]+)",
                text,
                re.MULTILINE,
            )
        )
    return tables, views


def authoritative_tables_without_primary_keys() -> list[str]:
    missing: list[str] = []
    for path in sorted((ROOT / "supabase/migrations").glob("*.sql")):
        text = path.read_text(encoding="utf-8")
        for match in re.finditer(
            r"^create table scaler\.([a-z0-9_]+) \((.*?)^\);",
            text,
            re.MULTILINE | re.DOTALL,
        ):
            name, body = match.groups()
            if scope_for(name, set()) == "authoritative" and "primary key" not in body.lower():
                missing.append(name)
    return sorted(missing)


def scope_for(name: str, views: set[str]) -> str:
    if name in views or name in PROJECTION_TABLES:
        return "projection"
    if name in RUNTIME_TABLES:
        return "runtime_metadata"
    if "fixture" in name or name in EXPLICIT_FIXTURE_TABLES:
        return "acceptance_fixture"
    return "authoritative"


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    tables, views = declared_relations()
    relations = tables | views
    scoped = tuple(sorted((name, scope_for(name, views)) for name in relations))
    scope_hash = hashlib.sha256(
        "\n".join(f"{name}|{scope}" for name, scope in scoped).encode("utf-8")
    ).hexdigest()
    if scope_hash != EXPECTED_SCOPE_HASH:
        raise AssertionError(
            f"authoritative relation scope changed: expected={EXPECTED_SCOPE_HASH} actual={scope_hash}"
        )

    for name in PROJECTION_TABLES | RUNTIME_TABLES | EXPLICIT_FIXTURE_TABLES:
        if name not in relations:
            raise AssertionError(f"classified relation is not declared: {name}")

    missing_primary_keys = authoritative_tables_without_primary_keys()
    if missing_primary_keys:
        raise AssertionError(
            f"authoritative tables lack deterministic primary keys: {missing_primary_keys}"
        )

    core_authoritative = {
        "actors",
        "actor_auth_bindings",
        "governance_transitions",
        "approval_votes",
        "sources",
        "source_revisions",
        "claims",
        "claim_revisions",
        "relationship_assertions",
        "graph_versions",
        "export_relation_registry",
        "export_column_exclusions",
        "production_restore_unknown_slot_decisions",
        "production_restore_requests",
        "production_restore_request_approvals",
        "production_restore_executions",
        "production_restore_cutover_authorizations",
        "production_restore_cutover_executions",
        "retention_policy_versions",
        "storage_backup_runs",
        "recovery_drill_runs",
        "dreaming_policy_versions",
        "dreaming_metric_windows",
        "dreaming_stage_transitions",
        "evidence_records",
        "evidence_environment_attestations",
    }
    incorrectly_scoped = sorted(
        name for name in core_authoritative if scope_for(name, views) != "authoritative"
    )
    if incorrectly_scoped:
        raise AssertionError(f"core ledger relations are not authoritative: {incorrectly_scoped}")

    counts = {scope: sum(actual == scope for _, actual in scoped) for scope in (
        "authoritative", "projection", "runtime_metadata", "acceptance_fixture"
    )}
    if min(counts.values()) < 1:
        raise AssertionError(f"every export relation scope must be represented: {counts}")

    for token in (
        "create table scaler.export_relation_registry",
        "create table scaler.export_column_exclusions",
        "create function scaler.validate_export_relation_registry",
        "create function scaler.authoritative_export_payload",
        "create function scaler.canonical_ledger_records",
        "create function scaler.canonical_ledger_hash",
        "create function scaler.canonical_ledger_manifest",
        "create function scaler.canonical_manifest_hash",
        "artifact_objects', 'content_address', 'storage_locator",
        "artifact_objects', 'storage_bucket_ref', 'storage_locator",
        "graph_versions', 'ledger_state_hash', 'ledger_hash",
        "before update or delete on scaler.export_relation_registry",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for ordinal, case_key in enumerate((
        "authoritative_record_coverage",
        "authoritative_relationship_coverage",
        "projection_exclusion",
        "runtime_metadata_exclusion",
        "storage_locator_exclusion",
        "manifest_reproducibility",
    ), start=1):
        require(files[SEED], f"00000000000{ordinal}", SEED)
        require(files[SEED], case_key, SEED)

    for token in (
        "ledger or manifest hashing is not reproducible",
        "authoritative logical record did not change both hashes",
        "authoritative relationship did not contribute to the ledger hash",
        "excluded projection, runtime metadata, or fixture changed a hash",
        "storage locators contributed to authoritative payload hashing",
        "'PASS' as ac07_sub_ac_2",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "supabase/migrations/*.sql",
        SEED.name,
        ACCEPTANCE.name,
        pathlib.Path(__file__).name,
    ):
        require(files[RUNNER], token, RUNNER)

    print(
        "AC07 Sub-AC 2 ledger/manifest hashing preflight PASS: "
        f"relations={len(relations)} authoritative={counts['authoritative']} "
        f"projections={counts['projection']} runtime={counts['runtime_metadata']} "
        f"fixtures={counts['acceptance_fixture']} scope_hash={scope_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC07 Sub-AC 2 ledger/manifest hashing preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
