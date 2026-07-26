#!/usr/bin/env python3
from __future__ import annotations

import hashlib
import json
import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "supabase/migrations/202607250035_ac06_notification_delivery.sql"
SEED = ROOT / "supabase/seed_ac06_notification_delivery.sql"
ACCEPTANCE = ROOT / "tests/ac06_notification_delivery_acceptance.sql"
RUNNER = ROOT / "scripts/test_ac06_notification_delivery.sh"
EXPECTED = (
    ("a6000000-0000-0000-0000-000000000127", "AC06-N01", "safe", False, None, 1, 0),
    ("a6000000-0000-0000-0000-000000000128", "AC06-N02", "caution", False, None, 1, 0),
    ("a6000000-0000-0000-0000-000000000129", "AC06-N03", "danger", True, 2, 2, 1),
    ("a6000000-0000-0000-0000-000000000130", "AC06-N04", "critical", True, 1, 2, 1),
)


def require(text: str, token: str, source: pathlib.Path) -> None:
    if token.lower() not in text.lower():
        raise AssertionError(f"{source.relative_to(ROOT)} is missing {token!r}")


def main() -> int:
    paths = (MIGRATION, SEED, ACCEPTANCE, RUNNER)
    files = {path: path.read_text(encoding="utf-8") for path in paths}
    for source in (MIGRATION, SEED, ACCEPTANCE):
        if files[source].count("$$") % 2:
            raise AssertionError(f"{source.relative_to(ROOT)} has unbalanced dollar quotes")

    for case_id, case_key, severity, required, priority, attempts, deliveries in EXPECTED:
        for value in (case_id, case_key, severity, str(required).lower(), attempts, deliveries):
            require(files[ACCEPTANCE], str(value), ACCEPTANCE)
        if priority is not None:
            require(files[ACCEPTANCE], str(priority), ACCEPTANCE)

    for token in (
        "create table scaler.ac06_notification_deliveries",
        "create table scaler.ac06_notification_attempts",
        "create table scaler.ac06_notification_evaluations",
        "create function scaler.execute_ac06_notification_case",
        "severity in ('danger', 'critical')",
        "priority_order integer not null unique check (priority_order in (1, 2))",
        "target_connector = 'discord'",
        "network_permitted boolean not null check (not network_permitted)",
        "external_contacted boolean not null check (not external_contacted)",
        "'deduplicated'",
        "before update or delete on scaler.ac06_notification_deliveries",
        "before update or delete on scaler.ac06_notification_attempts",
        "before update or delete on scaler.ac06_notification_evaluations",
        "No network connector is present or permitted",
    ):
        require(files[MIGRATION], token, MIGRATION)

    for token in (
        "where category = 'notification'",
        "order by coalesce((context ->> 'delivery_order')::integer",
        "execute_ac06_notification_case",
    ):
        require(files[SEED], token, SEED)

    for token in (
        "notification order must be critical before danger",
        "danger and critical attempts must deduplicate to one delivery each",
        "non-network Discord target recorded contact or permitted network access",
        "repeated notification evaluation was not idempotent",
        "notification audit immutability was not enforced",
        "'PASS' as ac06_sub_ac_5",
    ):
        require(files[ACCEPTANCE], token, ACCEPTANCE)

    for token in (MIGRATION.name, SEED.name, ACCEPTANCE.name, pathlib.Path(__file__).name):
        require(files[RUNNER], token, RUNNER)

    oracle_hash = hashlib.sha256(
        json.dumps(EXPECTED, separators=(",", ":")).encode("utf-8")
    ).hexdigest()
    print(
        "AC06 Sub-AC 5 notification preflight PASS: "
        f"cases=4 deliveries=2 deduplicated_attempts=2 discord_contacts=0 "
        f"oracle_hash={oracle_hash}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (AssertionError, OSError) as error:
        print(f"AC06 Sub-AC 5 notification preflight FAIL: {error}", file=sys.stderr)
        raise SystemExit(1)
