#!/usr/bin/env python3
from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250006_ac03_governed_evaluation_versions.sql"
SEED = ROOT / "supabase/seed_ac03_governed_evaluation_versions.sql"
ACCEPTANCE = ROOT / "tests/ac03_governed_evaluation_versions_acceptance.sql"


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")
    scenario_migration = (
        ROOT / "supabase/migrations/202607250007_ac03_scenario_set_versions.sql"
    ).read_text(encoding="utf-8")

    for source, text in ((MIGRATION, migration), (SEED, seed), (ACCEPTANCE, acceptance)):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.blueprint_versions",
        "create table scaler.decision_taxonomy_versions",
        "create table scaler.threshold_selection_rule_versions",
        "'confidence_level', 'lower_quantile', 'resample_algorithm', 'resample_count'",
        "'resample_unit', 'rounding', 'statistic'",
        "sha256_counter_v1",
        "create table scaler.evaluation_policy_versions",
        "create function scaler.require_joint_executive_approval(",
        "actor.actor_role in ('ceo', 'cto')",
        "executive_role_count <> 2",
        "version requires distinct human CEO and CTO approval votes",
        "threshold_selection_rule_v1 policy_range is invalid or not closed",
        "'fleiss_kappa', 'raw_agreement', 'relation'",
        "'{raw_agreement,minimum}'",
        "'{fleiss_kappa,minimum}'",
        "thresholds are outside threshold_selection_rule_v1 policy_range",
        "threshold changes require a chronological direct successor version",
        "evaluation_policy_versions_one_root_per_scope",
        "'threshold_selection_rule_versions', 'evaluation_policy_versions'",
        "execute function scaler.reject_mutation()",
    ):
        require(migration, token, MIGRATION)

    for token in (
        "BlueprintVersion:b3000000-0000-0000-0000-000000000001",
        "DecisionTaxonomyVersion:d3000000-0000-0000-0000-000000000001",
        "ThresholdSelectionRuleVersion:e3000000-0000-0000-0000-000000000021",
        "EvaluationPolicyVersion:e3000000-0000-0000-0000-000000000001",
        "array['ceo']",
        "array['cto']",
        "'frozen'::scaler.evaluation_threshold_status",
        "'threshold_selection_rule_v1'::text as version",
        "\"resample_count\":10000",
        '"raw_agreement":{"minimum":0.800,"maximum":0.950}',
        '"fleiss_kappa":{"minimum":0.600,"maximum":0.850}',
        "0.900::numeric(4,3) as blueprint_alignment_threshold",
        "1.000::numeric(4,3) as critical_blueprint_alignment_threshold",
        "jsonb_build_object(",
    ):
        require(seed, token, SEED)

    for token in (
        "all four lifecycle records require exact joint CEO/CTO approval",
        "a CEO-only BlueprintVersion was accepted",
        "a DecisionTaxonomyVersion with a false hash was accepted",
        "an EvaluationPolicyVersion outside the registered range was accepted",
        "a changed threshold was accepted as a second root policy",
        "an EvaluationPolicyVersion skipped its direct successor",
        "approved direct threshold successor was not recorded",
        "all scenarios and expected pairs must share the policy blueprint and taxonomy versions",
        "expected eight append-only mutation rejections",
        "'PASS' as ac03_sub_ac_3_1",
    ):
        require(acceptance, token, ACCEPTANCE)

    require(
        scenario_migration,
        "policy-referenced ScenarioSetVersion must use the policy blueprint and decision taxonomy versions",
        ROOT / "supabase/migrations/202607250007_ac03_scenario_set_versions.sql",
    )

    print(
        "AC03 Sub-AC 3.1 contract preflight PASS: "
        "immutable_version_types=4 required_executive_roles=2 "
        "agreement_ranges=2 common_version_reference_checks=1 "
        "range_rejections=1 successor_rejections=1 mutation_rejections=8"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC03 Sub-AC 3.1 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
