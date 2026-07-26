#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATIONS = (
    ROOT / "supabase/migrations/20260726012615_production_approval_gates.sql",
    ROOT / "supabase/migrations/20260726012629_retention_and_storage_backup_policy.sql",
    ROOT / "supabase/migrations/20260726012630_recovery_drill_evidence.sql",
    ROOT / "supabase/migrations/20260726012631_dreaming_runtime_policy.sql",
)
EVIDENCE_MIGRATION = ROOT / "supabase/migrations/20260726020444_evidence_provenance_replacement.sql"
ATTESTATION_MIGRATION = ROOT / "supabase/migrations/20260726042552_observed_environment_attestation.sql"
CUTOVER_MIGRATION = ROOT / "supabase/migrations/20260726042604_production_restore_cutover.sql"
AUTH_IDENTITY_MIGRATION = ROOT / "supabase/migrations/20260726043000_authenticated_approval_identities.sql"
AUTH_OVERLAP_MIGRATION = ROOT / "supabase/migrations/20260726043100_actor_auth_binding_overlap_constraints.sql"
ATTESTATION_BINDING_MIGRATION = ROOT / "supabase/migrations/20260726043200_attestation_approval_payload_binding.sql"
ATTESTATION_TIMESTAMP_MIGRATION = ROOT / "supabase/migrations/20260726043300_attestation_timestamp_canonicalization.sql"
ACCEPTANCE = ROOT / "tests/runtime_governance_acceptance.sql"
PRODUCTION_BOOTSTRAP = ROOT / "supabase/seed_production_bootstrap.sql"
EVIDENCE_SEED = ROOT / "supabase/seed_runtime_governance_evidence.sql"
SUPABASE_CONFIG = ROOT / "supabase/config.toml"
RUNNER = ROOT / "scripts/test_runtime_governance.sh"
AUTH_CONCURRENCY_RUNNER = ROOT / "scripts/test_auth_binding_concurrency.sh"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (
        *MIGRATIONS,
        EVIDENCE_MIGRATION,
        ATTESTATION_MIGRATION,
        CUTOVER_MIGRATION,
        AUTH_IDENTITY_MIGRATION,
        AUTH_OVERLAP_MIGRATION,
        ATTESTATION_BINDING_MIGRATION,
        ATTESTATION_TIMESTAMP_MIGRATION,
        ACCEPTANCE,
        PRODUCTION_BOOTSTRAP,
        EVIDENCE_SEED,
        SUPABASE_CONFIG,
        RUNNER,
        AUTH_CONCURRENCY_RUNNER,
    )
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (
        *MIGRATIONS,
        EVIDENCE_MIGRATION,
        ATTESTATION_MIGRATION,
        CUTOVER_MIGRATION,
        AUTH_IDENTITY_MIGRATION,
        AUTH_OVERLAP_MIGRATION,
        ATTESTATION_BINDING_MIGRATION,
        ATTESTATION_TIMESTAMP_MIGRATION,
        ACCEPTANCE,
    ):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    production, retention, recovery, dreaming = (files[path] for path in MIGRATIONS)
    for token in (
        "create function scaler.governed_transition_approved",
        "create table scaler.production_restore_requests",
        "create table scaler.production_restore_request_approvals",
        "create table scaler.production_restore_executions",
        "expires_at <= requested_at + interval '30 minutes'",
        "production_restore_request_approved",
        "request has already been consumed",
        "legacy production restore path is disabled",
    ):
        require(production, token, MIGRATIONS[0])

    for token in (
        "create table scaler.retention_policy_versions",
        "create table scaler.retention_rules",
        "create table scaler.legal_holds",
        "create table scaler.storage_backup_policy_versions",
        "create table scaler.storage_backup_runs",
        "create table scaler.u02_closure_evidence",
        "legal_hold_overrides_deletion boolean not null check (legal_hold_overrides_deletion)",
        "database and Storage backup within twenty-four hours",
    ):
        require(retention, token, MIGRATIONS[1])

    for token in (
        "create table scaler.recovery_objective_versions",
        "create table scaler.recovery_drill_runs",
        "create table scaler.recovery_closure_evidence",
        "latest two consecutive, distinct, successful drills within ninety days",
        "expected_storage_manifest_hash = new.restored_storage_manifest_hash",
        "schema_validation_passed",
        "rls_validation_passed",
        "trigger_validation_passed",
        "auth_validation_passed",
        "U02ClosureEvidence",
        "RecoveryClosureEvidence",
    ):
        require(recovery, token, MIGRATIONS[2])

    for token in (
        "create table scaler.dreaming_policy_versions",
        "minimum_shadow_weeks >= 4",
        "minimum_shadow_runs >= 8",
        "minimum_reviewed_actions >= 50",
        "maximum_false_correction_rate between 0 and 0.02",
        "create table scaler.dreaming_metric_windows",
        "create table scaler.dreaming_stage_transitions",
        "create function scaler.current_dreaming_stage",
        "official_knowledge_mutation_count = 0",
        "DreamingStage:candidate_write",
        "CEO, CTO, and security approval",
        "automatically fails down to shadow",
    ):
        require(dreaming, token, MIGRATIONS[3])
    if "authoritative_write" in dreaming.lower():
        raise AssertionError("Dreaming migration must not define an authoritative-write stage")

    for token in (
        "create table scaler.evidence_records",
        "create view scaler.current_evidence_records",
        "security_invoker = true",
        "synthetic_acceptance",
        "governance_eligible",
        "supersedes_evidence_record_id",
        "current_governance_evidence_exists",
        "dreaming_metric_window_evidence_hash",
        "require_unknown_slot_governance_evidence",
        "require_dreaming_stage_governance_evidence",
        "Synthetic acceptance evidence is permanently ineligible",
    ):
        require(files[EVIDENCE_MIGRATION], token, EVIDENCE_MIGRATION)

    for token in (
        "create table scaler.evidence_environment_attestations",
        "EvidenceEnvironmentAttestation:",
        "CEO, CTO, and security approval",
        "add column environment_attestation_id",
        "governance-eligible observed evidence requires an exact approved external environment attestation",
        "join scaler.evidence_environment_attestations",
    ):
        require(files[ATTESTATION_MIGRATION], token, ATTESTATION_MIGRATION)

    for token in (
        "stage_production_restore_request",
        "database self-restore is disabled",
        "create table scaler.production_restore_cutover_authorizations",
        "create table scaler.production_restore_cutover_executions",
        "production restore request must bind the target project reference",
        "cutover target project differs from the approved restore request",
        "supabase_platform_restore",
        "postgres_cluster_replace",
        "post-operation approved external attestation",
        "deferrable initially deferred",
    ):
        require(files[CUTOVER_MIGRATION], token, CUTOVER_MIGRATION)

    for token in (
        "create table scaler.actor_auth_bindings",
        "references auth.users (id) on delete restrict",
        "create function scaler.current_request_auth_subject",
        "create function scaler.require_request_actor_binding",
        "approval actor does not match the authenticated Supabase user",
        "approval_votes_authenticated_actor_validate",
        "production_restore_request_approvals_authenticated_actor_validate",
        "evidence_environment_attestations_authenticated_actor_validate",
        "production_restore_cutover_authorizations_authenticated_actor_validate",
        "production_restore_cutover_executions_authenticated_actor_validate",
        "current_database() = 'scaler_acceptance'",
        "pg_has_role(session_user, 'pg_database_owner', 'member')",
        "revoke all on scaler.actor_auth_bindings from public",
    ):
        require(files[AUTH_IDENTITY_MIGRATION], token, AUTH_IDENTITY_MIGRATION)

    for token in (
        "create extension if not exists btree_gist",
        "alter table scaler.actor_auth_bindings",
        "actor_auth_bindings_actor_window_excl exclude using gist",
        "actor_auth_bindings_auth_user_window_excl exclude using gist",
        "Forward migration: serializes concurrent binding windows",
    ):
        require(files[AUTH_OVERLAP_MIGRATION], token, AUTH_OVERLAP_MIGRATION)

    for token in (
        "create function scaler.evidence_environment_attestation_payload_hash",
        "create function scaler.evidence_environment_attestation_target_ref",
        "create or replace function scaler.validate_evidence_environment_attestation",
        "approval of its complete payload hash",
        "post-vote initial-insert substitution is rejected",
    ):
        require(
            files[ATTESTATION_BINDING_MIGRATION],
            token,
            ATTESTATION_BINDING_MIGRATION,
        )

    for token in (
        "create or replace function scaler.evidence_environment_attestation_payload_hash",
        "pg_catalog.timestamptz_send(p_observed_at)",
        "pg_catalog.timestamptz_send(p_recorded_at)",
        "TimeZone-independent attestation hash",
    ):
        require(
            files[ATTESTATION_TIMESTAMP_MIGRATION],
            token,
            ATTESTATION_TIMESTAMP_MIGRATION,
        )

    for token in (
        "one representative approval incorrectly satisfied a restore request",
        "one-time restore staging approval was reusable",
        "expired production restore request was executable",
        "validated U02 and U03 closures did not open the restore policy gate",
        "isolated_recovery_drills",
        "observed_shadow_weeks",
        "official_knowledge_mutations",
        "failed latest Dreaming metric window did not automatically fail down to shadow",
        "unattested observed evidence became governance eligible",
        "cutover target project was not bound to the approved restore request",
        "external environment attestation or production cutover ledger is not exact",
        "approved external attestation content was mutable",
        "post-vote initial attestation substitution was accepted",
        "attestation payload hash changed across TimeZone",
        "caller-supplied approval actor bypassed Supabase Auth binding",
        "externally_attested_cutovers",
        "'PASS' as runtime_governance",
        "rollback;",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (
        "'Vernier CEO', 'ceo'",
        "'Vernier CTO', 'cto'",
        "'Vernier Security Lead', 'security_lead'",
    ):
        require(files[PRODUCTION_BOOTSTRAP], token, PRODUCTION_BOOTSTRAP)
    for forbidden_token in (
        "approval_votes",
        "governance_transitions",
        "production_restore_unknown_slot_decisions",
        "dreaming_stage_transitions",
        "fixture",
    ):
        if forbidden_token in files[PRODUCTION_BOOTSTRAP].lower():
            raise AssertionError(
                f"{PRODUCTION_BOOTSTRAP.relative_to(ROOT)} must not contain "
                f"{forbidden_token!r}"
            )

    for token in (
        "[db.seed]",
        "enabled = true",
        'sql_paths = ["./seed_production_bootstrap.sql"]',
    ):
        require(files[SUPABASE_CONFIG], token, SUPABASE_CONFIG)
    if './seed.sql' in files[SUPABASE_CONFIG]:
        raise AssertionError("supabase/config.toml must not select acceptance seed.sql")

    for token in (
        "synthetic_acceptance",
        "governance_eligible",
        "e1000000-0000-0000-0000-000000000001",
        "e1000000-0000-0000-0000-000000000002",
        "e1000000-0000-0000-0000-000000000003",
        "cannot close U02",
        "cannot close U03",
        "cannot promote Dreaming",
    ):
        require(files[EVIDENCE_SEED], token, EVIDENCE_SEED)
    for slot, expected_hash in (
        ("U02", "e6c8d3732814a66388c7f2d82ff5ac1f44b2e7315b001152d3d2d69bc7456a9d"),
        ("U03", "5fd942417599a0a82180ea22799bea3f1f0a5868395101456d72f897a88c885f"),
        ("U04", "b654bf1bbbf031b2c0641751369ba2d9fb6eeabb50111a9043892030e0a6d94a"),
    ):
        payload = (
            f"Scaler runtime governance synthetic acceptance {slot} at "
            "292860d3ca69983d72aa3010d309d6d67c1d5b99"
        )
        actual_hash = hashlib.sha256(payload.encode("utf-8")).hexdigest()
        if actual_hash != expected_hash:
            raise AssertionError(f"{slot} synthetic evidence hash vector drifted")
        require(files[EVIDENCE_SEED], expected_hash, EVIDENCE_SEED)

    for token in (
        "supabase/migrations/*.sql",
        "seed_ac07_production_restore_policy.sql",
        EVIDENCE_SEED.name,
        ACCEPTANCE.name,
        pathlib.Path(__file__).name,
    ):
        require(files[RUNNER], token, RUNNER)

    for token in (
        "first transaction did not reach its uncommitted insert",
        "kill -0",
        "copy (select '') to program",
        "Forward auth-binding overlap migration PASS",
        "actor_auth_bindings_actor_window_excl",
        "actor_auth_bindings_auth_user_window_excl",
        "overlapping concurrent binding was accepted",
        "Authentication binding concurrency acceptance PASS",
    ):
        require(files[AUTH_CONCURRENCY_RUNNER], token, AUTH_CONCURRENCY_RUNNER)

    print(
        "Runtime governance preflight PASS: restore=CEO+CTO+one-time "
        "U02=retention+storage U03=two-drills U04=4-week-D1 official-write=blocked"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"Runtime governance preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
