#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.13"
# dependencies = []
# ///

# ─── How to run ───
# 1. Install uv (if not installed):
#      curl -LsSf https://astral.sh/uv/install.sh | sh
# 2. Run directly (no venv, no pip install needed):
#      uv run scripts/check_ac03_risk_inheritance_contract.py
# 3. Or make executable and run:
#      chmod +x scripts/check_ac03_risk_inheritance_contract.py && ./scripts/check_ac03_risk_inheritance_contract.py
# ─────────────────

from __future__ import annotations

from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250019_ac03_risk_inheritance.sql"
SEED = ROOT / "supabase/seed_ac03_risk_inheritance.sql"
ACCEPTANCE = ROOT / "tests/ac03_risk_inheritance_acceptance.sql"


def require(source: Path, token: str) -> None:
    text = source.read_text(encoding="utf-8")
    if token.casefold() not in text.casefold():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> None:
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if not source.is_file():
            raise AssertionError(f"missing {source.relative_to(ROOT)}")
        if source.read_text(encoding="utf-8").count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for token in (
        "create type scaler.risk_flag_type",
        "create table scaler.risk_flags",
        "create table scaler.review_requirements",
        "create function scaler.evaluate_risk_inheritance",
        "with recursive reachable",
        "contains",
        "part_of",
        "derived_from",
        "legal_review_required",
    ):
        require(MIGRATION, token)

    for token in (
        "direct-contains-confidentiality",
        "direct-contains-edit-restriction",
        "direct-part-of-confidentiality",
        "direct-part-of-edit-restriction",
        "direct-derived-from-confidentiality",
        "direct-derived-from-edit-restriction",
        "two-hop-transitive",
        "terminating-cycle",
        "inactive-edge-as-of",
        "alternate-path-clearing",
        "legal-conclusion-non-inheritance",
        "legal-review-required-propagation",
    ):
        require(SEED, token)

    for token in (
        "actual <> 12",
        "result_matches",
        "risk inheritance fixtures passed",
        "legal conclusions never inherit",
        "inactive edges do not propagate",
    ):
        require(ACCEPTANCE, token)

    print("AC03 risk-inheritance contract preflight PASS: fixtures=12")


if __name__ == "__main__":
    main()
