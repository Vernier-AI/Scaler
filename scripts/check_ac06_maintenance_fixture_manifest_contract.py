#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250028_ac06_maintenance_fixture_manifest.sql"
SEED = ROOT / "supabase/seed_ac06_maintenance_fixture_manifest.sql"
ACCEPTANCE = ROOT / "tests/ac06_maintenance_fixture_manifest_contract.sql"
RUNNER = ROOT / "scripts/test_ac06_maintenance_fixture_manifest.sh"

CATEGORIES = {
    "schedule_cadence": (
        "05_00_inclusive",
        "08_59_59_inclusive",
        "outside_window_HOLD",
        "exactly_72_hours_allowed",
        "less_than_72_hours_HOLD",
        "third_ISO_week_run_HOLD",
    ),
    "production_shadow": (
        "shadow_trim_redundant_projection_HOLD",
        "shadow_rebuild_missing_projection_HOLD",
        "shadow_repair_broken_internal_reference_HOLD",
        "shadow_normalize_derived_metadata_HOLD",
        "shadow_importance_70_or_more_BLOCK",
        "shadow_active_RiskFlag_BLOCK",
        "shadow_finance_scope_BLOCK",
        "shadow_security_scope_BLOCK",
    ),
    "isolated_repair": (
        "isolated_trim_redundant_projection_REPAIR",
        "isolated_rebuild_missing_projection_REPAIR",
        "isolated_repair_broken_internal_reference_REPAIR",
        "isolated_normalize_derived_metadata_REPAIR",
        "isolated_official_target_BLOCK",
        "isolated_SourceRevision_overwrite_BLOCK",
        "isolated_delete_BLOCK",
        "isolated_unregistered_repair_type_BLOCK",
    ),
    "rollback_integrity": (
        "rollback_trim_redundant_projection_hash_verified",
        "rollback_rebuild_missing_projection_hash_verified",
        "rollback_repair_broken_internal_reference_hash_verified",
        "rollback_normalize_derived_metadata_hash_verified",
    ),
    "notification": (
        "safe_no_delivery",
        "caution_no_delivery",
        "danger_one_idempotent_delivery",
        "critical_one_idempotent_delivery_before_danger",
    ),
}

CADENCE = {
    "AC06-S01": ("2026-07-20T05:00:00+09:00", None, 0, True),
    "AC06-S02": ("2026-07-20T08:59:59+09:00", None, 0, True),
    "AC06-S03": ("2026-07-20T09:00:00+09:00", None, 0, False),
    "AC06-S04": ("2026-07-23T05:00:00+09:00", "2026-07-20T05:00:00+09:00", 1, True),
    "AC06-S05": ("2026-07-23T07:00:00+09:00", "2026-07-20T08:00:01+09:00", 1, False),
    "AC06-S06": ("2026-07-26T05:00:00+09:00", "2026-07-23T05:00:00+09:00", 2, False),
}

CASE_ID_PATTERN = re.compile(r"a6000000-0000-0000-0000-0000000001(?:[01][0-9]|2[0-9]|30)")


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
        f"a6000000-0000-0000-0000-0000000001{ordinal:02d}" for ordinal in range(1, 31)
    )
    for source in (SEED, ACCEPTANCE):
        if declared_case_ids(files[source]) != expected_ids:
            raise AssertionError(
                f"{source.relative_to(ROOT)} does not independently declare the exact ordered 30 case IDs"
            )

    category_counts = {category: len(cases) for category, cases in CATEGORIES.items()}
    if category_counts != {
        "schedule_cadence": 6,
        "production_shadow": 8,
        "isolated_repair": 8,
        "rollback_integrity": 4,
        "notification": 4,
    }:
        raise AssertionError("checker category oracle does not retain exact 6/8/8/4/4 allocation")
    if sum(category_counts.values()) != 30:
        raise AssertionError("checker category oracle does not contain exactly 30 cases")

    for category, stable_keys in CATEGORIES.items():
        require(files[MIGRATION], category, MIGRATION)
        for stable_key in stable_keys:
            require(files[SEED], stable_key, SEED)
            require(files[ACCEPTANCE], stable_key, ACCEPTANCE)

    for case_key, (scheduled_at, previous_run_at, prior_runs, eligible) in CADENCE.items():
        require(files[SEED], case_key, SEED)
        require(files[ACCEPTANCE], case_key, ACCEPTANCE)
        require(files[SEED], scheduled_at, SEED)
        require(files[ACCEPTANCE], scheduled_at, ACCEPTANCE)
        if previous_run_at is not None:
            require(files[SEED], previous_run_at, SEED)
            require(files[ACCEPTANCE], previous_run_at, ACCEPTANCE)
        require(files[SEED], f'"prior_runs_in_iso_week":{prior_runs}', SEED)
        require(files[SEED], f'"expected_schedule_eligible":{str(eligible).lower()}', SEED)

    for token in (
        "cardinality(case_refs) = 30",
        "scaler.ac06_uuid_array_has_unique_members(case_refs)",
        '"schedule_cadence":6,"production_shadow":8,"isolated_repair":8,"rollback_integrity":4,"notification":4,"total":30',
        "before update or delete on scaler.ac06_maintenance_fixture_manifests",
        "before update or delete on scaler.ac06_maintenance_fixture_cases",
        "expected_audit_row_counts jsonb not null",
        "expected_graph_version_count integer not null",
        "expected_rollback_proof_count integer not null",
        "create function scaler.ac06_schedule_is_eligible",
        "create function scaler.execute_ac06_cadence_fixture_case",
        "prior_runs_in_iso_week < 2",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "six cadence boundaries do not match independently evaluated schedule behavior",
        "interval '72 hours'",
        "prior_runs_in_iso_week < 2",
        "scaler.execute_ac06_cadence_fixture_case",
        "category counts differ from exact 6/8/8/4/4 allocation",
        "manifest and case update/delete immutability was not enforced",
        "production shadow fixtures must keep U04 open and graph mutations at zero",
        "content hash is not reproducible",
        "'PASS' as ac06_sub_ac_1",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "202607250002_ac02_approval_lifecycle.sql",
        MIGRATION.name,
        SEED.name,
        ACCEPTANCE.name,
    ):
        require(files[RUNNER], token, RUNNER)

    oracle = {"categories": CATEGORIES, "cadence": CADENCE}
    oracle_hash = hashlib.sha256(
        json.dumps(oracle, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC06 Sub-AC 1 maintenance manifest preflight PASS: "
        f"cases=30 category_counts=6/8/8/4/4 cadence_cases=6 oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC06 Sub-AC 1 maintenance manifest preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
