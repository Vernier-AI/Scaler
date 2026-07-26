# Runtime governance runbook

This runbook separates implemented controls from production evidence. The acceptance suite proves that the database gates behave correctly inside a rolled-back isolated PostgreSQL transaction. Its two drills and four-week window are not Vernier production evidence and must never close U03 or promote Dreaming in a deployed ledger.

## Evidence replacement lineage

`evidence_records` keeps acceptance and observed evidence in one append-only lineage without treating them as equivalent:

- `synthetic_acceptance` records are permanently `governance_eligible=false`;
- an observed record resolves to a typed source row and a matching artifact hash;
- observed evidence can replace the current earlier leaf only through `supersedes_evidence_record_id`;
- governance-eligible observed evidence must reference an exact external environment attestation with a provider locator and receipt hash, owned by security and approved by the CEO, CTO, and security lead;
- U02/U03 closure and Dreaming D1 require a current observed, governance-eligible record created no later than the transition's effective time;
- `current_evidence_records` shows the active leaf while preserving every replaced virtual or observed record.

The checked-in `seed_runtime_governance_evidence.sql` records the initial U02, U03, and U04 acceptance results as ineligible virtual evidence. Actual backup, recovery, and four-week Dreaming observations replace those three records later; they are never edited or relabeled in place.

Production initialization uses `seed_production_bootstrap.sql` first. `supabase/config.toml` selects that file as the only standard CLI seed path. It creates only the three confirmed human role identities (CEO, CTO, and security lead) and contains no approval vote, governance transition, closure, promotion, or fixture result. The general `seed.sql` and every `seed_ac*.sql` file are acceptance fixtures and must not be applied to the production project.

## Deployment boundary

The runtime-governance migrations are reviewed artifacts on `ai-development`. Applying them to the linked Supabase project, creating or restoring projects, enabling paid PITR, configuring external Storage backup, and starting production Dreaming remain explicit operator actions.

Before deployment:

1. Review the migration diff and run `./scripts/test_runtime_governance.sh`.
2. Apply migrations through the Supabase CLI migration workflow from a reviewed commit.
3. Run Supabase database security and performance advisors against the deployed schema.
4. Confirm that every new table has RLS enabled and that no client role has direct writes. Application writes must use narrowly granted server-side functions or a controlled backend role.
5. Record the deployed migration version and commit SHA as an operational artifact.
6. Apply `seed_production_bootstrap.sql` once, then apply `seed_runtime_governance_evidence.sql` once to retain the initial acceptance evidence as explicitly ineligible lineage roots.

## U02 retention and backup

U02 remains open until all of the following are observed in the deployed ledger:

1. The CEO owns a `RetentionPolicy` transition approved by both CEO and CTO.
2. The policy contains explicit rules for the knowledge ledger, audit evidence, security records, and financial records. Legal holds override every deletion path.
3. The CEO owns a `StorageBackupPolicy` transition approved by both CEO and CTO.
4. Database backup and Supabase Storage object backup run independently. A database backup alone is insufficient because it contains Storage metadata, not the stored objects.
5. A successful `storage_backup_runs` record binds the database backup hash, Storage manifest hash, object count, byte count, and encrypted off-site location reference. Credentials are never stored in Scaler.
6. `u02_closure_evidence` validates those policy versions and a backup completed within the preceding 24 hours.
7. The CEO closes `UnknownSlot:U02`; the CTO supplies the cross-approval. A legal expert is added as a domain approver when Vernier appoints one.

## U03 recovery drills

Use a separate recovery project or isolated PostgreSQL environment. A Supabase preview branch without production data is not sufficient recovery evidence.

For each drill:

1. Select a documented recovery point and backup reference. The two qualifying drills must use different recovery points and isolated environment references.
2. Restore the database and independently restore Storage objects.
3. Compare expected and restored ledger hash, manifest hash, Storage manifest hash, and Storage object count.
4. Verify schema, RLS, triggers, and authentication behavior.
5. Measure RPO and RTO against the approved `RecoveryObjective` version.
6. Save the external evidence artifact and record only its hash and non-secret reference in `recovery_drill_runs`.

U03 closes only when the latest two consecutive drills both succeed, fall within 90 days, satisfy the approved RPO/RTO, and have distinct recovery points. The CTO owns `UnknownSlot:U03`; the CEO cross-approves it.

## Production restore

Every production restore has a fresh request. Scaler never tries to replace its own live schema from inside the database. The legacy self-restore entry points are permanently disabled.

1. Generate the canonical export package and capture its package, ledger, and manifest hashes.
2. Create one `production_restore_requests` row for one isolated staging schema. The approval window is at most 30 minutes.
3. CEO and CTO each approve that exact request. A security approval cannot substitute for either representative.
4. A human CEO or CTO calls `stage_production_restore_request` with the exact approved package. This only validates and materializes an immutable isolated snapshot; it does not restore production.
5. Security records the external staging attestation. The CEO, CTO, and security lead approve that exact attestation.
6. Create a `production_restore_cutover_authorizations` row. It binds the staged execution, target project, cutover method, and a maximum 15-minute window.
7. An authorized human executes the actual restore through the Supabase control plane or a PostgreSQL cluster replacement workflow. Scaler database code cannot perform this external operation.
8. In one transaction, record the external operation in `production_restore_cutover_executions` and attach a post-operation environment attestation approved by the CEO, CTO, and security lead. The restored package, ledger, and manifest hashes must equal the approved request.

Every approval, restore request, stage attestation, cutover authorization, and cutover completion is additionally bound to the authenticated Supabase user through `actor_auth_bindings`. The ledger rejects a caller-supplied actor UUID when it differs from the JWT subject. Production creates no inferred or synthetic identity bindings: the security lead must verify each real `auth.users.id` and a database owner must provision the append-only binding before that person can approve. The only fixture bypass requires both the isolated database name `scaler_acceptance` and the PostgreSQL database-owner role; it cannot activate in the Supabase production database.

Environment attestations are append-only. Once the CEO, CTO, and security lead approve the attestation UUID and it is recorded, its provider, receipt reference, receipt hash, source record, artifact hash, environment, timestamps, and rationale cannot be updated or deleted.
9. Request staging and cutover authorization are each consumed once. Expiry, hash drift, missing U02/U03 closure, missing attestation, missing approval, or reuse blocks the workflow.

## Dreaming D1

Dreaming starts in `shadow`. Schedule at least two production shadow runs per week and preserve every proposal, human review, and rollback attempt.

D1 `candidate_write` requires one database-recomputed window with:

- at least 4 observed weeks;
- at least 8 shadow runs;
- at least 50 proposals, all human-reviewed;
- false-correction rate no greater than 2%;
- zero dangerous false corrections;
- at least 4 rollback tests with 100% success;
- CEO, CTO, and security-lead approval.

D1 can write only allowlisted repairs to `derived_candidate` targets with importance 30–69 and no confidentiality, legal, edit-restriction, finance, or security flags. It cannot mutate official knowledge. Official promotion continues through the human governance transition and approval-vote path.

After D1, publish rolling metric windows continuously. If the newest window misses any threshold, `current_dreaming_stage()` immediately returns `shadow`, and new candidate-write runs are rejected. No authoritative-write Dreaming stage exists.

## Evidence commands

Run the static contract suite:

```sh
for checker in scripts/check_*.py; do python3 "$checker"; done
```

Run the new end-to-end PostgreSQL gate:

```sh
./scripts/test_runtime_governance.sh
```

Run all PostgreSQL acceptance scripts before a reviewed release:

```sh
for test_script in scripts/test_*.sh; do "$test_script"; done
```
