# Scaler
### For Onboarding
Vernier 내부 직원들을 위한 공통 지식 그래프 서비스입니다.
모든 이가 하나의 청사진을 볼 수 있게끔 도와주는 역할이 핵심입니다.
추후 기능에 대한 자세한 정리가 진행될 예정이니, 그때 만나요 😘😘

Scaler is Vernier's private knowledge control ledger. Supabase-managed PostgreSQL is authoritative for identities, provenance, state, policy, and artifact metadata. Immutable source bytes use the private `knowledge-artifacts-private` Supabase Storage bucket; UI, search, vector, MCP, summary, and OKF Markdown outputs are rebuildable projections.

## Implemented scope

This branch implements AC01 source-grounded capture, AC02.1 approval lifecycle enforcement, AC02.2 MCP capability gating, AC02.3.1 Notion connector authorization, AC02.3.2 combined fixture registry validation, AC03 governed-evaluation lifecycle increments, AC04 temporal graph evolution, the AC04 fixture-manifest contract, AC04 StructureDefinition lifecycle gates, and AC05 authorized grounded retrieval and projection:

- an exact, registered 20-case corpus (`blueprint=5`, `decision=4`, `disagreement=3`, `operational=6`, `tacit=2`);
- one successful ingestion, immutable `SourceRevision`, typed bounded `SourceSpan`, schema-valid candidate extraction, and provenance lineage per case;
- content-addressed private Storage metadata and append-only PostgreSQL guards;
- separate human-attributed tacit records and AI interpretation candidates, with no promotion;
- an independently declared two-fixture tacit policy contract that retains both Actor attributions and sharing scopes, matches manifest counts/hashes/statuses, and observes candidate-only enforcement;
- an immutable resulting `GraphVersion` and exact manifest-versus-execution checks;
- an immutable approval policy table that unions importance-band, confidentiality, edit-restriction, legal, security, and finance requirements;
- exactly 3,840 registered matrix configurations and 7,680 deterministic decisions, split between complete-vote `ALLOW` and first-required-actor-omitted `DENY` runs;
- actor-deduplicated immutable votes, exact requirement-key mappings, CEO/CTO cross-review distinctness, immutable requirement snapshots, reproducible hashes, and zero target-state change on denial.
- exactly 40 MCP access fixtures spanning five capabilities, four grant states, and human/agent actors;
- immutable pre-retrieval `AccessDecision` records, zero `QueryExecution` and result rows on denial, and graph-state hash equality before/after every case;
- database-enforced prohibition on agent `approve` grants, including the nominal active cell as an audited blocked attempt with zero grant rows.
- exactly 12 Notion connector authorization fixtures: four successful reads inside the configured AI-security Database subtree, four denied out-of-scope reads returning zero rows, and four denied mutations producing zero Notion writes;
- immutable connector access decisions persisted before connector action, plus before/after authoritative-ledger fingerprints proving that every fixture leaves graph state unchanged.
- independently reproducible expected-value and result hashes for all 12 Notion fixtures, projected with the 7,680 approval decisions and 40 MCP cases into an exact 7,732-case AC02 registry.
- immutable, content-hashed `BlueprintVersion`, `DecisionTaxonomyVersion`, and `EvaluationPolicyVersion` records whose exact candidate-to-approved transition must carry distinct human CEO and CTO votes;
- source-resolving blueprint provenance, a closed decision taxonomy with an immutable rubric artifact, and an initial frozen evaluation policy with `0.90` overall and `1.00` critical blueprint-alignment thresholds;
- a jointly approved, immutable `threshold_selection_rule_v1` whose closed policy range fixes raw agreement at `0.80`–`0.95`, Fleiss kappa at `0.60`–`0.85`, blueprint alignment at `0.90`–`1.00`, and critical alignment at `1.00`, while preregistering two calibration sessions and a disjoint sealed holdout;
- database rejection of out-of-range thresholds, skipped/non-chronological policy successors, one-executive lifecycle approvals, false content hashes, and all update/delete attempts on the four governed version tables; threshold changes are accepted only as directly linked, jointly approved successor records.
- append-only calibration-unblinding events that expose the canonical optional `unblinded_at` projection only after the bound immutable `BlueprintVersion`, `DecisionTaxonomyVersion`, and `EvaluationPolicyVersion` each have valid distinct human CEO and CTO approvals.
- one immutable, preregistered `ScenarioSetVersion` declaring exactly 24 source-traceable scenarios bound to the effective blueprint, closed decision taxonomy, and immutable alignment rubric;
- a dedicated candidate-to-approved transition with distinct human CEO and CTO votes for every expected decision/escalation pair before preregistration, with deferred completeness enforcement and append-only history.
- a second distinct, valid 24-scenario calibration set plus exactly two completed blinded `EvaluationSession` records bound to the frozen policy and sealed scenario sets;
- four isolated `CleanSession` records and exactly 96 complete, source-citing `JudgmentRecord` rows per evaluation session, covering every scenario/evaluator pair once with immutable append-only enforcement.
- a jointly approved U07 rule fixed at 10,000 judgment-level SHA-256 counter resamples, a registered immutable calibration-input hash and seed, and a reproducible 5th-percentile lower-confidence threshold calculation.
- one disjoint, preregistered 24-scenario holdout plus immutable raw-agreement and Fleiss-kappa threshold gates frozen by distinct human CEO/CTO approval before unsealing;
- a deterministic 10,000 scenario-resample calibration-policy gate that derives bounded raw-agreement (`0.80`–`0.95`) and Fleiss-kappa (`0.60`–`0.85`) thresholds, stores its seed and distribution hashes in an immutable successor `EvaluationPolicyVersion`, and makes that successor the only threshold source for holdout unsealing;
- an append-only `sealed -> unsealed -> completed` holdout state machine whose post-seal events pin the same threshold-freeze identity and reject early unsealing, skipped states, and threshold mutation.
- an immutable sealed-time holdout integrity attestation proving exactly 24 scenarios have no stable-key or normalized-content overlap with every prior development/calibration set, followed by the third blinded `EvaluationSession` and exactly 96 independent validation judgments only after threshold freezing and authorized unsealing.
- one append-only AC04 `FixtureManifest` whose ordered six-case identity set and content hash are independently reproducible from the canonical `ac04_fixture_manifest` declaration.
- append-only claim, relationship, and plan-option lineages whose half-open `valid_to` boundaries are derived from immutable successors;
- exact A, B, and A+B decision revision history with minority rationales, plus reversible alias merge/split identity maps for every affected historical `GraphVersion`;
- ten registered as-of fixtures that reproduce claim supersession, alternative selection, composition, aliases, and merge/split identity history from one deterministic temporal snapshot function.
- six immutable StructureDefinition fixtures covering `draft`, `experimental`, `candidate`, `official`, `rejected`, and `deprecated`, with transition-only state changes and append-only PASS/HOLD governance history;
- one exact immutable AC05 fourteen-case manifest with ten `ALLOW` query fixtures and four summary boundaries at approved-current counts `8/9` and UTF-8 bytes `4096/4097`;
- one exact immutable AC06 thirty-case maintenance manifest split `6/8/8/4/4`, with independently evaluated Asia/Seoul window, 72-hour, and ISO-week cadence boundaries and production U04-open fail-closed expectations;
- one governed immutable `ExportSchemaVersion 1` boundary with RFC 8785 canonical JSON, UTF-8 NFC, UTC RFC 3339 microsecond timestamps, lowercase UUIDs, deterministic sequence/set ordering, and SHA-256 per canonical artifact;
- one deterministic OKF Markdown exporter whose output is explicitly non-authoritative, independently SHA-256 hashed, stored only as a rebuildable projection, and excluded from authoritative record, ledger, and manifest hashes;
- one append-only execution chain per AC05 query fixture, binding its pre-retrieval `ALLOW` `AccessDecision`, `QueryExecution`, and immutable `GraphVersion` ledger-state hash;
- nine nonempty grounded projection results whose 13 factual atoms each resolve to exactly one `ClaimRevision` or `RelationshipAssertion` and a member `SourceRevision`, deriving citation completeness `1.0`;
- one zero-atom projection that abstains, persists its authorized searched scope, and records citation assessment `not_applicable` rather than inventing an answer;
- candidate promotion anchored to `experimental_started_at` at 14 elapsed days and 5 qualified production uses, and official promotion at 30 days with 10 uses, 2 humans, 2 workflows, a verified rollback proof, and no active scoped danger/critical error;
- fail-closed promotion attempts that audit HOLD without changing authoritative state, including direct-update rejection and timestamp preservation through rejection and deprecation.

No Notion mutation or migration is performed. Fixture Notion locators are restricted to teamspace `33a8d020-f54e-81af-8915-0042aabd4a29` under Database page `3768d020-f54e-8067-940a-c6a23ea933a1`, and every fixture ingestion has `write_count = 0`.

Runtime retention, backup, recovery, one-time restore approval, and Dreaming D1 operations are defined in [docs/runtime-governance.md](docs/runtime-governance.md). Their executable cross-policy gate is:

```sh
./scripts/test_runtime_governance.sh
```

## Run AC07 Sub-AC 1 canonical export acceptance

With either `DATABASE_URL` plus `psql`, or a running Docker daemon:

```bash
./scripts/test_ac07_canonical_export.sh
```

The command first runs a dependency-free contract preflight, then executes the governed serializer against a disposable PostgreSQL 16 database. It verifies the RFC 8785 core vector, UTF-8 NFC normalization, UTC timestamp and lowercase UUID normalization, UTF-16 object-key ordering, declared sequence preservation, type-plus-stable-ID set ordering, immutable schema governance, and independently frozen SHA-256 values. This is the serializer boundary only; production restore remains blocked while U02 and U03 are open.

## Run AC07 Sub-AC 2 authoritative ledger and manifest hashing

```bash
./scripts/test_ac07_ledger_manifest_hashing.sh
```

The single command runs the deterministic relation-scope preflight and then applies every migration to a disposable PostgreSQL 16 database. It requires exact registry coverage for every base relation and view, hashes every authoritative logical record in type-plus-primary-key order, includes relationship foreign keys in record payloads, and derives a reproducible sorted manifest hash. The live cases prove authoritative records and relationships change both hashes while rebuildable projections, export runtime metadata, acceptance fixtures, storage locators, and recursive hash columns do not. This does not enable production restore: U02 and U03 remain open and fail-closed.

## Run AC07 Sub-AC 3 portable restore and rollback integrity

```bash
./scripts/test_ac07_portable_restore.sh
```

The command runs a dependency-free contract preflight, applies every migration to one disposable PostgreSQL 16 database, exports the authoritative ledger, and restores the verified canonical package into a clean isolated schema. It re-exports that schema and requires exact per-relation and total record counts, per-record hashes, ledger hash, manifest bytes, and manifest hash. The same run applies a reversible authoritative migration under a savepoint and proves rollback restores the original ledger hash. Restored records are immutable, non-canonical packages are rejected before schema creation, and production restore remains blocked while U02 and U03 are open.

## Run AC07 Sub-AC 4 non-authoritative OKF Markdown export

```bash
./scripts/test_ac07_okf_markdown_export.sh
```

The command runs an independent one-vector contract preflight and then exports OKF Markdown from the canonical ledger manifest in PostgreSQL. It requires a deterministic SHA-256 over the exact Markdown bytes, an explicit non-authoritative warning, and projection-only registry scope. The live test changes the OKF projection and proves that authoritative per-record hashes, the ledger hash, and the manifest hash remain unchanged.

## Run AC07 Sub-AC 5 production restore governance gate

```bash
./scripts/test_ac07_production_restore_policy.sh
```

The command preflights the exact four-case U02/U03 truth table and executes it against PostgreSQL. Canonical U02 and U03 decisions remain append-only and open, so production restore fails closed. The acceptance transaction proves open/open, open/closed, and closed/open are rejected without creating a target, and only owner-governed closure evidence for both slots permits a verified restore; the test-only closures and restored schema are rolled back.

## Run AC01 acceptance

With a running Docker daemon:

```sh
./scripts/test_ac01.sh
```

Or against a disposable PostgreSQL 16 database with `psql` installed:

```sh
DATABASE_URL='postgresql://...' ./scripts/test_ac01.sh
```

The command applies the migration, registers and executes the corpus, checks every expected count/hash/status, proves append-only and span-boundary rejection, and prints one `AC01` result row with 20 revisions, extractions, candidates, and spans.

For a dependency-free contract preflight when PostgreSQL is unavailable:

```sh
python3 scripts/check_ac01_contract.py
```

This preflight validates the checked-in corpus and required database guards, but it does not replace the PostgreSQL acceptance run.

## Run AC01 Sub-AC 1 FixtureManifest contract

```sh
./scripts/test_ac01_fixture_manifest_contract.sh
```

This independently redeclares the canonical 20-item `ac01_corpus_manifest`, derives its category totals and every expected candidate, span, hash, and status value, reproduces the registered manifest hash, compares the exact case identity set, and proves that both the manifest and its cases reject mutation. A dependency-free contract preflight is also available with `python3 scripts/check_ac01_fixture_manifest_contract.py`.

## Run AC01 Sub-AC 2 non-tacit pipeline acceptance

```sh
./scripts/test_ac01_non_tacit_pipeline.sh
```

This independently declares the exact 18 non-tacit fixture items and compares each item with its persisted ingestion, immutable source revision, private content-addressed artifact metadata, closed-schema extraction, candidate output, and typed UTF-8 byte span. It fails unless all 18 lineages have exactly one successful run, matching SHA-256 hashes and statuses, and spans bounded by the immutable payload byte length. A dependency-free preflight is available with `python3 scripts/check_ac01_non_tacit_pipeline_contract.py`.

## Run AC01 Sub-AC 3 graph provenance acceptance

```sh
./scripts/test_ac01_graph_provenance.sh
```

This independently verifies that the AC01 GraphVersion was materialized only from completed ingestion and extraction runs, contains exactly the registered 20-item source set, and preserves every capture-time locator snapshot, capture timestamp, observation timestamp, content hash, and ingestion identity. It recomputes the provenance-bound ledger state hash and proves the snapshot is append-only and rejects inaccurate provenance. A dependency-free preflight is available with `python3 scripts/check_ac01_graph_provenance_contract.py`.

## Run AC01 Sub-AC 4 tacit-knowledge policy acceptance

```sh
./scripts/test_ac01_tacit_knowledge_policy.sh
```

This independently declares the two human-authored tacit fixtures and verifies their exact manifest identities, expected counts, content hashes, successful statuses, immutable revisions, bounded spans, human Actor attribution, and `private`/`restricted_team` sharing scopes. It requires one distinct inferred AI interpretation candidate per human record and proves both append-only promotion attempts and a direct approved AI insert are rejected. A dependency-free preflight is available with `python3 scripts/check_ac01_tacit_knowledge_policy_contract.py`.

## Run AC02.1 approval matrix acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac02.sh
```

This runs AC01 first, registers all 3,840 approval configurations, executes both vote modes for exactly 7,680 decisions, and independently derives the expected policy requirements and hashes in the acceptance SQL. A dependency-free dimension and contract check is also available with `python3 scripts/check_ac02_contract.py`.

## Run AC02.2 MCP access acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac02_mcp.sh
```

This registers and independently validates exactly 40 capability fixtures (`5 capabilities × 4 grant states × 2 actor kinds`). A separately generated acceptance oracle compares every stable identity, actor mapping, input state, expected value, reason code, case hash, ordered manifest reference, and manifest hash with the PostgreSQL registry. It also proves every allow or deny is persisted before retrieval, all 31 denied cases return zero rows and create no `QueryExecution`, all 9 allowed cases are grant-backed, and the graph remains unchanged. A dependency-free contract check is available with `python3 scripts/check_ac02_mcp_contract.py`.

## Run AC02.2.3 approval and MCP registry acceptance

```sh
./scripts/test_ac02_approval_mcp_registry.sh
```

This composes the 7,680 approval decision fixtures and 40 MCP access fixtures into a dedicated rebuildable registry projection. An independently composed SQL oracle compares every family, manifest, case identity, registry key, and registered expected hash, and the acceptance fails unless the projection contains exactly 7,720 unique cases split as `7,680 + 40`. A dependency-free contract preflight is available with `python3 scripts/check_ac02_approval_mcp_registry_contract.py`.

## Run AC02.3.1 Notion authorization acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac02_notion.sh
```

This independently validates the exact 12-case matrix without contacting Notion. It proves that only reads under teamspace `33a8d020-f54e-81af-8915-0042aabd4a29` and Database root `3768d020-f54e-8067-940a-c6a23ea933a1` return fixture rows, every out-of-scope read returns zero rows, all mutation verbs are denied with zero writes, and the authoritative graph fingerprint is unchanged. A dependency-free contract check is available with `python3 scripts/check_ac02_notion_contract.py`.

## Run AC02.3.2 combined registry acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac02_registry.sh
```

This rebuilds the AC02 registry projection and independently verifies its exact `7,680 + 40 + 12 = 7,732` family counts. It also recomputes every Notion case hash, the Notion expected-values manifest hash, and every executed Notion result hash. A dependency-free contract check is available with `python3 scripts/check_ac02_registry_contract.py`.

## Run AC03 Sub-AC 3.1 prerequisite registry

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_governed_versions.sh
```

This creates one immutable blueprint, decision taxonomy, threshold-selection rule, and evaluation policy; independently recomputes their hashes; verifies all blueprint source revisions and the exact raw-agreement and Fleiss-kappa ranges; and proves that every scenario expected pair uses the policy's blueprint and taxonomy versions. It rejects thresholds outside the registered range and skipped successors, accepts a changed threshold only in a jointly approved direct successor, and proves that CEO-only approval, false hashes, updates, and deletes fail without changing committed authoritative version state. A dependency-free contract check is available with `python3 scripts/check_ac03_governed_versions_contract.py`.

The same command also executes the version-governance unblinding fixture. It rejects an unblinding timestamp before the governed prerequisites are valid, accepts one event per completed blinded calibration session only after all three bound versions pass their distinct human CEO/CTO approval gates, recomputes each event hash, projects `unblinded_at`, and proves the events reject updates and deletes. Its dependency-free preflight is `python3 scripts/check_ac03_version_governance_contract.py`; this preflight complements rather than replaces the PostgreSQL run.

## Run AC03 Sub-AC 3.2.1 preregistered scenario-set acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_scenario_set.sh
```

This registers exactly 24 immutable scenarios, independently verifies every content hash and source reference, and proves that each expected decision/escalation pair matches the closed taxonomy and has distinct CEO/CTO approval before set preregistration. It rejects a 23-scenario manifest and all update/delete attempts. A dependency-free contract check is available with `python3 scripts/check_ac03_scenario_set_contract.py`.

## Run AC03 Sub-AC 3.2.2 blinded evaluation-session acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_evaluation_sessions.sh
```

This registers two distinct preregistered 24-scenario sets, two completed blinded calibration sessions, isolated clean sessions for the CEO, CTO, security lead, and one authorized agent, and exactly 96 structured independent judgments per session. It validates the complete scenario/evaluator cross-product, source citations, closed decision/escalation taxonomy, version bindings, and append-only guards, while rejecting unblinded, incomplete, and cross-evaluator records. A dependency-free contract check is available with `python3 scripts/check_ac03_evaluation_sessions_contract.py`.

The governed calibration-collection gate is exercised with `./scripts/test_ac03_calibration_collection.sh`. It compares the two sets by stable key and normalized content, rejects overlap, blocks unblinding before all 96 independent judgments are recorded, and rejects duplicate evaluator/scenario submissions. Its deterministic preflight is `python3 scripts/check_ac03_calibration_collection_contract.py`; the PostgreSQL command remains the required execution proof.

## Run AC03 Sub-AC 3.3.1 U07 threshold acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_u07_threshold.sh
```

This binds the two completed calibration sessions and their 192 ordered judgments to an immutable input hash and seed, executes the registered 10,000-resample lower-confidence rule twice, and requires byte-identical result hashes. The acceptance fixture independently pins the pooled expected `0.958333` observed alignment, `0.932292` lower bound, and `0.932` selected threshold. It also applies the registered judgment-level rule independently to both calibration sessions and reproduces raw agreement (`0.916667` observed, `0.878472` lower bound, `0.878` selected) and Fleiss kappa (`0.899582` observed, `0.853556` lower bound, `0.850` selected) exactly. A dependency-free contract check is available with `python3 scripts/check_ac03_u07_threshold_contract.py`.

## Run AC03 Sub-AC 3.3.2 governed U07 resolution acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_u07_resolution.sh
```

This requires distinct human CEO and CTO approval before the registered U07 result can be adopted. The governed workflow derives the threshold rather than accepting caller-supplied values, appends a direct `EvaluationPolicyVersion` successor, and binds the calculation hash, calibration input hash, seed, confidence result, resolution rationale, and resolution time into closed hash-covered metadata. The acceptance fixture proves the predecessor remains unchanged, CEO-only resolution leaves no policy row, and the approved threshold and resolution metadata reject updates and deletes. A dependency-free contract check is available with `python3 scripts/check_ac03_u07_resolution_contract.py`.

## Run AC03 Sub-AC 3 calibration-policy acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```bash
./scripts/test_ac03_calibration_policy.sh
```

This executes the registered 10,000 scenario-level resamples over both complete calibration sets, derives raw-agreement and Fleiss-kappa lower bounds from the deterministic ScenarioSetVersion-hash seed, clamps them only to the canonical inclusive ranges, and stores the seed, distribution hash, result hash, and both thresholds in a jointly approved immutable successor `EvaluationPolicyVersion`. The live fixture proves CEO-only approval, out-of-range values, mutation, and any post-unsealing freeze fail closed. Its deterministic preflight is `python3 scripts/check_ac03_calibration_policy_contract.py`; PostgreSQL execution remains required.

## Run AC03 Sub-AC 3.4.1 holdout lifecycle acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_holdout_lifecycle.sh
```

This registers a disjoint sealed holdout, freezes explicit raw-agreement and Fleiss-kappa thresholds with CEO/CTO approval, and exercises the append-only `sealed -> unsealed -> completed` state machine. The acceptance fixture proves unsealing fails before the freeze or seal boundary, state skipping fails, the same freeze remains pinned through completion, and neither threshold nor lifecycle history can be changed. A dependency-free contract check is available with `python3 scripts/check_ac03_holdout_lifecycle_contract.py`.

## Run AC03 Sub-AC 3.4.2 holdout integrity acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_holdout_integrity.sh
```

This records an immutable attestation while the holdout remains sealed, compares all 24 holdout stable keys and normalized case-content fingerprints against every earlier non-holdout scenario set, and rejects any overlap. It permits validation only as the third blinded session in the governed lineage, after two completed calibration sessions, threshold freezing, and authorized unsealing; the four isolated evaluators then produce the complete 24-by-4 cross-product of exactly 96 independent judgments. A dependency-free contract check is available with `python3 scripts/check_ac03_holdout_integrity_contract.py`.

## Run AC03 Sub-AC 3.4.3 evaluation metric acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_evaluation_metric_results.sh
```

This recomputes raw agreement and Fleiss kappa from the immutable 24-by-4 holdout judgment matrix, binds both results to the exact jointly approved threshold freeze that predates unsealing, and derives PASS or HOLD without accepting caller-selected gates. The fixture directly proves that missing either the raw-agreement or Fleiss-kappa threshold returns HOLD (including the degenerate Fleiss-kappa denominator), rejects missing or mismatched freeze identities, modified threshold values, and inconsistent outcomes, and preserves hash-covered append-only results. A dependency-free contract check is available with `python3 scripts/check_ac03_evaluation_metric_results_contract.py`.

## Run AC03 Sub-AC 3.5 shared-judgment verdict acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_shared_judgment_verdict.sh
```

This creates an immutable `BlueprintAlignmentResult` from exact structured decision-class and escalation-path pairs, records an initial HOLD while authorization evidence is absent, then appends the fully authorized final PASS verdict. The fixture proves that incomplete authorization or citations, fabricated or absent human tacit grounding, sub-threshold overall or critical alignment, and failed agreement metrics each derive HOLD; a HOLD or stale verdict cannot support a production claim. A dependency-free contract check is available with `python3 scripts/check_ac03_shared_judgment_verdict_contract.py`.

## Run AC03 Sub-AC 4 sealed holdout-verdict acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac03_holdout_verdict.sh
```

This binds the completed disjoint sealed 24-scenario validation session to the jointly approved post-calibration successor `EvaluationPolicyVersion` and accepts only raw-agreement and Fleiss-kappa results evaluated through its exact pre-unseal threshold freeze. The verdict derives PASS only when authorization and citation completeness are `1.0`, fabricated tacit knowledge is zero, overall structured alignment is at least `0.90`, and every critical scenario is `1.0` aligned; every missing or failed gate deterministically derives HOLD. A dependency-free preflight is available with `python3 scripts/check_ac03_holdout_verdict_contract.py`, while the PostgreSQL command remains the required execution proof.

## Run AC04 Sub-AC 4.1 fixture-manifest contract

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac04_fixture_manifest_contract.sh
```

## Run AC04 temporal evolution acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```bash
./scripts/test_ac04_temporal_evolution.sh
```

This one command registers and verifies exactly ten historical snapshots, proves the single-genesis graph chain, checks one derived null-`valid_to` current revision per lineage and non-overlapping half-open intervals, rejects overwrites of source, claim, option, decision, and vote records, and reconstructs A, B, A+B, merge, and split history. A dependency-free contract preflight is available with `python3 scripts/check_ac04_temporal_evolution_contract.py`.

## Run AC04 Sub-AC 3 reversible entity identity acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac04_identity_evolution.sh
```

This independently registers the exact identity map, alias history, and cumulative merge/split decision history for every GraphVersion from genesis through the split. It compares exact JSON states and state hashes rather than subset fragments, proves the split restores the pre-merge identities without deleting either decision or alias, rejects historical-map and fixture mutation, and fails closed on agent-authored resolution decisions. A dependency-free contract preflight is available with `python3 scripts/check_ac04_identity_evolution_contract.py`.

## Run AC04 Sub-AC 2 alternative-selection and dissent acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac04_alternative_dissent.sh
```

This independently declares the exact A, B, and A+B decisions and compares their option-revision identities, governance transitions, immutable human votes, and minority rationales with the ledger. It reconstructs every cumulative decision and dissent record at each historical `GraphVersion`, confirms both alternatives survive, and proves decision, vote, and governance rows reject overwrite or deletion. A dependency-free contract preflight is available with `python3 scripts/check_ac04_alternative_dissent_contract.py`.

This registers the exact six case IDs declared by `ac04_fixture_manifest`, independently checks both set differences and declared ordering, reproduces the manifest content hash, and proves update and delete are rejected. A dependency-free contract check is available with `python3 scripts/check_ac04_fixture_manifest_contract.py`.

## Run AC05 Sub-AC 1 retrieval-manifest contract

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac05_retrieval_fixture_manifest.sh
```

This independently declares all ten canonical `ALLOW` query identities and the four exact summary input pairings `(8,4096→0)`, `(9,4096→1)`, `(8,4097→1)`, and `(9,4097→1)`. It compares every ordered identity, category, expected value, case hash, category total, and manifest hash with PostgreSQL, and proves both manifest and case rows reject updates and deletes. A dependency-free preflight is available with `python3 scripts/check_ac05_retrieval_fixture_manifest_contract.py`; PostgreSQL execution remains required.

## Run AC05 Sub-AC 2 authorized query-execution acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac05_query_execution.sh
```

This executes all ten manifest-declared query cases through the existing MCP authorization ledger. Each case records an immutable `ALLOW` `AccessDecision` before retrieval, binds its `QueryExecution` to the exact AC01 materialized `GraphVersion`, and preserves that version's ledger-state hash in an append-only result. The independent acceptance oracle also proves equal-time authorization is rejected and that graph versions, access decisions, query executions, and AC05 results reject mutation. A dependency-free preflight is available with `python3 scripts/check_ac05_query_execution_contract.py`; PostgreSQL execution remains required.

## Run AC05 Sub-AC 3 grounded projection acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac05_grounded_projection.sh
```

This independently checks all ten manifest-declared projection outcomes. It proves every one of the 13 returned factual atoms resolves through exactly one temporal `ClaimRevision` or `RelationshipAssertion` to a cited immutable `SourceRevision`, derives citation completeness `1.0` for all nine nonempty results, and requires the zero-atom result to abstain with its searched scope and `not_applicable`. It also checks contradiction polarity, unknown-not-false behavior, history, explicit candidate/rejected/mixed scopes, human tacit attribution, reproducible result hashes, and append-only rejection. A dependency-free preflight is available with `python3 scripts/check_ac05_grounded_projection_contract.py`; PostgreSQL execution remains required.

## Run AC06 Sub-AC 1 maintenance-manifest contract

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac06_maintenance_fixture_manifest.sh
```

This independently declares the exact ordered thirty-case manifest with category totals `6/8/8/4/4`. It recomputes all six Asia/Seoul morning-window, exact 72-hour, and third-run ISO-week cadence outcomes; reproduces every case and manifest hash; keeps all eight production shadow cases U04-open with zero graph versions; and proves manifest and case rows reject updates and deletes. A dependency-free preflight is available with `python3 scripts/check_ac06_maintenance_fixture_manifest_contract.py`; PostgreSQL execution remains required.

## Run AC06 Sub-AC 2 production-shadow acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac06_production_shadow.sh
```

This executes the exact eight frozen U04-open production-shadow cases. It independently derives four eligible repairs as `HOLD` and four ineligible repairs as `BLOCK`, records one immutable shadow run and repair action per case, and proves every action remains unapplied with no `GraphVersion`. BLOCK cases append their expected critical-error and disconnected Discord-delivery audit rows without external contact. A dependency-free preflight is available with `python3 scripts/check_ac06_production_shadow_contract.py`; PostgreSQL execution remains required.

## Run AC06 Sub-AC 3 isolated-repair acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac06_isolated_repair.sh
```

This executes the exact eight frozen isolated approved-fixture repair cases. It independently proves that the four registered derived-candidate repair types each create exactly one immutable `GraphVersion`, while official targeting, `SourceRevision` overwrite, deletion, and an unregistered repair type are blocked and create none. The synthetic approval is constrained to `isolated_acceptance`; it does not resolve U04 or authorize production Dreaming writes. A dependency-free preflight is available with `python3 scripts/check_ac06_isolated_repair_contract.py`; PostgreSQL execution remains required.

## Run AC04 structure lifecycle acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac04_structure_lifecycle.sh
```

This one command covers all six lifecycle states, proves timestamp preservation, exercises the candidate boundary with an exact day-14/four-use HOLD followed by an exact day-14/five-use PASS, independently executes each official elapsed-time/use/human/workflow/rollback gate, blocks agent identities from satisfying the human-use count, blocks promotion under an active scoped danger error, and confirms every failed transition leaves authoritative state unchanged with an immutable HOLD decision. A dependency-free contract preflight is available with `python3 scripts/check_ac04_structure_lifecycle_contract.py`.

## Run AC06 Sub-AC 4.4.1 rollback case 1 acceptance

With Docker or a disposable PostgreSQL 16 URL configured as above:

```sh
./scripts/test_ac06_rollback_case_1.sh
```

This focused runner executes frozen rollback case `AC06-B01` against its successful `AC06-R01` isolated repair. It independently reproduces the prior `expected_hash`, verifies the repaired source hash, creates exactly one immutable `RollbackProof`, creates no rollback `GraphVersion`, and rejects duplicate, non-case-1, or agent-authored rollback attempts. Production Dreaming remains disconnected while U04 is open. A dependency-free contract preflight is available with `python3 scripts/check_ac06_rollback_case_1_contract.py`.

## Run AC06 Sub-AC 4.4.2 rollback case 2 acceptance

With either `DATABASE_URL` plus `psql`, or a running Docker daemon:

```bash
./scripts/test_ac06_rollback_case_2.sh
```

This focused runner executes frozen rollback case `AC06-B02` against its successful `AC06-R02` isolated repair. It independently reproduces the prior `expected_hash`, verifies the repaired source hash, creates exactly one immutable `RollbackProof`, creates no rollback `GraphVersion`, and rejects duplicate, non-case-2, or agent-authored rollback attempts. Production Dreaming remains disconnected while U04 is open. A dependency-free contract preflight is available with `python3 scripts/check_ac06_rollback_case_2_contract.py`.

## Run AC06 Sub-AC 4.4.3 rollback case 3 acceptance

With either `DATABASE_URL` plus `psql`, or a running Docker daemon:

```bash
./scripts/test_ac06_rollback_case_3.sh
```

This focused runner executes frozen rollback case `AC06-B03` against its successful `AC06-R03` isolated repair. It independently reproduces the prior `expected_hash`, verifies the repaired source hash, creates exactly one immutable `RollbackProof`, creates no rollback `GraphVersion`, and rejects duplicate, non-case-3, or agent-authored rollback attempts. Production Dreaming remains disconnected while U04 is open. A dependency-free contract preflight is available with `python3 scripts/check_ac06_rollback_case_3_contract.py`.

## Run AC06 Sub-AC 4.4.4 rollback case 4 acceptance

With either `DATABASE_URL` plus `psql`, or a running Docker daemon:

```bash
./scripts/test_ac06_rollback_case_4.sh
```

This focused runner executes frozen rollback case `AC06-B04` against its successful `AC06-R04` isolated repair. It independently reproduces the prior `expected_hash`, verifies the repaired source hash, creates exactly one immutable `RollbackProof`, creates no rollback `GraphVersion`, and rejects duplicate, non-case-4, or agent-authored rollback attempts. Production Dreaming remains disconnected while U04 is open. A dependency-free contract preflight is available with `python3 scripts/check_ac06_rollback_case_4_contract.py`.

## Run AC06 Sub-AC 5 notification acceptance

With either `DATABASE_URL` plus `psql`, or a running Docker daemon:

```bash
./scripts/test_ac06_notification_delivery.sh
```

This focused runner executes the four frozen safe, caution, danger, and critical notification cases against an audit-only, non-network Discord target. Safe and caution append no delivery; critical and danger each deduplicate two attempts to one immutable delivery, ordered critical before danger. The acceptance oracle independently verifies the severity mapping, delivery order, deduplication, repeated-run idempotency, append-only audit records, and zero permitted or observed Discord contact. A dependency-free contract preflight is available with `python3 scripts/check_ac06_notification_delivery_contract.py`; PostgreSQL execution remains required.
