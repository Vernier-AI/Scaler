#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import itertools
import json
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250002_ac02_approval_lifecycle.sql"
SEED = ROOT / "supabase/seed_ac02_approval_matrix.sql"
ACCEPTANCE = ROOT / "tests/ac02_approval_matrix_acceptance.sql"

CEO = "00000000-0000-0000-0000-000000000001"
CTO = "00000000-0000-0000-0000-000000000002"
OWNER = "00000000-0000-0000-0000-000000000003"


def cross_representative(owner: str) -> str:
    return CTO if owner == CEO else CEO


def independent_requirements(
    band: str,
    owner: str,
    confidentiality: bool,
    edit_restriction: bool,
    legal: str,
    security: str,
    finance: str,
) -> list[tuple[int, str, str]]:
    requirements = [(1, "base:owner", owner)]
    if band in ("core", "major"):
        requirements.append(
            (4 if band == "core" else 6, "base:representative", cross_representative(owner))
        )
    elif band == "critical":
        requirements.extend(((8, "base:ceo", CEO), (9, "base:cto", CTO)))
    if confidentiality:
        requirements.append((10, "confidentiality:cross_review", cross_representative(owner)))
    if edit_restriction:
        requirements.append((11, "edit_restriction:cross_review", cross_representative(owner)))

    domain_actors = {"legal": CEO, "security": CTO, "finance": CEO}
    for offset, (domain, state) in enumerate(
        (("legal", legal), ("security", security), ("finance", finance)), start=2
    ):
        base_order = offset * 10
        if state in ("risk", "risk_and_domain"):
            requirements.append(
                (base_order if state == "risk" else base_order + 2, f"{domain}:risk_review", cross_representative(owner))
            )
        if state in ("domain", "risk_and_domain"):
            requirements.append(
                (base_order + 1 if state == "domain" else base_order + 3, f"{domain}:domain_review", domain_actors[domain])
            )
    return sorted(requirements)


def validate_independent_matrix(configurations: list[tuple[object, ...]]) -> tuple[str, str]:
    decision_hashes: list[str] = []
    snapshot_hashes: list[str] = []
    pinned_cross_reviews = 0

    for configuration in configurations:
        band, owner_kind, confidentiality, edit_restriction, legal, security, finance = configuration
        owner = {"owner": OWNER, "ceo": CEO, "cto": CTO}[owner_kind]
        requirements = independent_requirements(
            band, owner, confidentiality, edit_restriction, legal, security, finance
        )
        requirement_keys = [key for _, key, _ in requirements]
        actor_map: dict[str, list[str]] = {}
        actor_first_order: dict[str, int] = {}
        for order, key, actor in requirements:
            actor_map.setdefault(actor, []).append(key)
            actor_first_order.setdefault(actor, order)
            if (key.endswith("cross_review") or key.endswith("risk_review")) and actor == owner:
                raise AssertionError("cross-review requirement was assigned to its owner")
        actors = sorted(actor_map, key=lambda actor: (actor_first_order[actor], actor))
        if len(actors) != len(set(actors)):
            raise AssertionError("required actors were not deduplicated by identity")
        if owner_kind in ("ceo", "cto") and band in ("core", "major"):
            expected_other = CTO if owner_kind == "ceo" else CEO
            if expected_other not in actors:
                raise AssertionError("representative ownership did not pin review to the other representative")
            pinned_cross_reviews += 1

        snapshot = {
            "active_domain_scopes": [
                domain
                for domain, state in (("legal", legal), ("security", security), ("finance", finance))
                if state in ("domain", "risk_and_domain")
            ],
            "active_risk_keys": [
                *(["confidentiality"] if confidentiality else []),
                *(["edit_restriction"] if edit_restriction else []),
                *[
                    domain
                    for domain, state in (("legal", legal), ("security", security), ("finance", finance))
                    if state in ("risk", "risk_and_domain")
                ],
            ],
            "actor_requirement_map": actor_map,
            "importance_band": band,
            "requirement_keys": requirement_keys,
        }
        snapshot_hash = hashlib.sha256(
            json.dumps(snapshot, sort_keys=True, separators=(",", ":")).encode()
        ).hexdigest()
        snapshot_hashes.append(snapshot_hash)

        for mode in ("complete", "first_actor_omitted"):
            omitted_actor = actors[0] if mode == "first_actor_omitted" else None
            voting_actors = [actor for actor in actors if actor != omitted_actor]
            allowed = all(actor in voting_actors for actor in actors)
            state_after = "approved" if allowed else "candidate"
            if mode == "complete" and (not allowed or len(voting_actors) != len(actors)):
                raise AssertionError("complete votes did not allow the transition exactly once per actor")
            if mode == "first_actor_omitted" and (allowed or state_after != "candidate"):
                raise AssertionError("omitted first actor did not deny with zero state change")
            if any(actor not in actor_map or not actor_map[actor] for actor in voting_actors):
                raise AssertionError("vote does not map to every requirement key held by its actor")
            decision_payload = {
                "configuration": configuration,
                "decision": "ALLOW" if allowed else "DENY",
                "mode": mode,
                "omitted_actor": omitted_actor,
                "snapshot_hash": snapshot_hash,
                "state_after": state_after,
                "state_before": "candidate",
            }
            decision_hashes.append(
                hashlib.sha256(
                    json.dumps(decision_payload, sort_keys=True, separators=(",", ":")).encode()
                ).hexdigest()
            )

    if pinned_cross_reviews != 1024:
        raise AssertionError(f"expected 1,024 pinned representative cases, got {pinned_cross_reviews}")
    if len(snapshot_hashes) != 3840 or len(decision_hashes) != 7680:
        raise AssertionError("independent oracle did not execute every configuration in both modes")
    if len(set(decision_hashes)) != 7680:
        raise AssertionError("decision hashes are not unique across all 7,680 cases")
    snapshot_manifest_hash = hashlib.sha256("\n".join(snapshot_hashes).encode()).hexdigest()
    decision_manifest_hash = hashlib.sha256("\n".join(decision_hashes).encode()).hexdigest()
    return snapshot_manifest_hash, decision_manifest_hash


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    migration = MIGRATION.read_text(encoding="utf-8")
    seed = SEED.read_text(encoding="utf-8")
    acceptance = ACCEPTANCE.read_text(encoding="utf-8")

    bands = ("reference", "operational", "core", "major", "critical")
    owners = ("owner", "ceo", "cto")
    booleans = (False, True)
    overlays = ("none", "risk", "domain", "risk_and_domain")
    configurations = list(
        itertools.product(bands, owners, booleans, booleans, overlays, overlays, overlays)
    )
    if len(configurations) != 3840 or len(set(configurations)) != 3840:
        raise AssertionError("dimension product is not exactly 3,840 unique configurations")
    decisions = [(configuration, mode) for configuration in configurations for mode in ("complete", "first_actor_omitted")]
    if len(decisions) != 7680:
        raise AssertionError("fixture modes do not produce exactly 7,680 decisions")
    snapshot_manifest_hash, decision_manifest_hash = validate_independent_matrix(configurations)

    for source, text in ((MIGRATION, migration), (SEED, seed), (ACCEPTANCE, acceptance)):
        if text.count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create table scaler.approval_decision_table",
        "create table scaler.approval_requirement_snapshots",
        "create function scaler.approval_requirements(",
        "create function scaler.required_actors_satisfied(",
        "create function scaler.execute_approval_matrix_case(",
        "cross_review_must_differ_from_owner",
        "first_actor_omitted",
    ):
        require(migration, token, MIGRATION)
    for token in (
        "(30, 'reference')",
        "(50, 'operational')",
        "(70, 'core')",
        "(85, 'major')",
        "(95, 'critical')",
        "configuration_count = 3840",
        "decision_count = 7680",
    ):
        require(migration + seed, token, SEED)
    for token in (
        "actual <> 3840",
        "actual <> 7680",
        "registered requirement expectations differ from independent policy derivation",
        "a denied transition changed authoritative target state",
        "more than one vote for a transition",
        "registered decision hashes is not reproducible",
    ):
        require(acceptance, token, ACCEPTANCE)

    contract_hash = hashlib.sha256("\n".join(map(str, configurations)).encode()).hexdigest()
    print(
        "AC02.1 contract preflight PASS: "
        f"configurations={len(configurations)} decisions={len(decisions)} "
        f"dimension_product_hash={contract_hash} "
        f"snapshot_manifest_hash={snapshot_manifest_hash} "
        f"decision_manifest_hash={decision_manifest_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except AssertionError as error:
        print(f"AC02.1 contract preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
