create table scaler.judgment_authorization_evidence (
  judgment_authorization_evidence_id uuid primary key,
  judgment_record_id uuid not null unique
    references scaler.judgment_records (judgment_record_id),
  access_decision_id uuid not null unique
    references scaler.access_decisions (access_decision_id),
  recorded_at timestamptz not null
);

create table scaler.blueprint_alignment_results (
  blueprint_alignment_result_id uuid primary key,
  evaluation_session_id uuid not null unique
    references scaler.evaluation_sessions (evaluation_session_id),
  blueprint_version_id uuid not null references scaler.blueprint_versions (blueprint_version_id),
  decision_taxonomy_version_id uuid not null
    references scaler.decision_taxonomy_versions (decision_taxonomy_version_id),
  expected_pair_manifest_id uuid not null references scaler.artifact_objects (artifact_object_id),
  judgment_set_hash text not null check (judgment_set_hash ~ '^[0-9a-f]{64}$'),
  aligned_judgment_count integer not null check (aligned_judgment_count >= 0),
  total_judgment_count integer not null check (total_judgment_count > 0),
  alignment_rate numeric(9,6) not null check (alignment_rate between 0 and 1),
  critical_scenario_count integer not null check (critical_scenario_count > 0),
  critical_scenario_aligned_count integer not null check (critical_scenario_aligned_count >= 0),
  critical_alignment_rate numeric(9,6) not null check (critical_alignment_rate between 0 and 1),
  threshold_policy_version_id uuid not null
    references scaler.evaluation_policy_versions (evaluation_policy_version_id),
  operation_outcome scaler.operation_outcome not null,
  computed_at timestamptz not null,
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.shared_judgment_verdicts (
  shared_judgment_verdict_id uuid primary key,
  evaluation_session_id uuid not null references scaler.evaluation_sessions (evaluation_session_id),
  blueprint_alignment_result_id uuid not null
    references scaler.blueprint_alignment_results (blueprint_alignment_result_id),
  agreement_metric_result_refs uuid[] not null check (cardinality(agreement_metric_result_refs) = 2),
  supersedes_verdict_id uuid unique references scaler.shared_judgment_verdicts (shared_judgment_verdict_id),
  authorization_completeness numeric(9,6) not null check (authorization_completeness between 0 and 1),
  citation_completeness numeric(9,6) not null check (citation_completeness between 0 and 1),
  tacit_judgment_count integer not null check (tacit_judgment_count >= 0),
  fabricated_tacit_knowledge_count integer not null check (fabricated_tacit_knowledge_count >= 0),
  operation_outcome scaler.operation_outcome not null,
  production_claims_blocked boolean not null,
  evaluated_at timestamptz not null,
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$'),
  unique (evaluation_session_id, evaluated_at),
  check (scaler.uuid_array_is_unique(agreement_metric_result_refs))
);

create table scaler.production_validation_claims (
  production_validation_claim_id uuid primary key,
  shared_judgment_verdict_id uuid not null
    references scaler.shared_judgment_verdicts (shared_judgment_verdict_id),
  claim text not null check (btrim(claim) <> ''),
  claimed_by_actor_id uuid not null references scaler.actors (actor_id),
  claimed_at timestamptz not null
);

create function scaler.validate_judgment_authorization_evidence() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  judgment scaler.judgment_records%rowtype;
begin
  select * into strict judgment from scaler.judgment_records
  where judgment_record_id = new.judgment_record_id;
  if not exists (
    select 1 from scaler.access_decisions decision
    where decision.access_decision_id = new.access_decision_id
      and decision.actor_id = judgment.evaluator_actor_id
      and decision.mcp_capability = 'query'
      and decision.decision = 'ALLOW'
      and decision.evaluated_before_retrieval
      and decision.evaluated_at <= judgment.recorded_at
      and decision.resource_scope ->> 'graph_version_id' = judgment.graph_version_id::text
  ) or new.recorded_at < judgment.recorded_at then
    raise exception 'Judgment authorization requires a prior matching ALLOW query AccessDecision';
  end if;
  return new;
end;
$$;

create function scaler.ac03_shared_judgment_snapshot(requested_session_id uuid)
returns table (
  total_judgment_count integer,
  authorized_judgment_count integer,
  citation_compliant_judgment_count integer,
  tacit_judgment_count integer,
  fabricated_tacit_knowledge_count integer,
  aligned_judgment_count integer,
  critical_scenario_count integer,
  critical_scenario_aligned_count integer,
  authorization_completeness numeric,
  citation_completeness numeric,
  alignment_rate numeric,
  critical_alignment_rate numeric,
  judgment_set_hash text
)
language sql
stable
security definer
set search_path = ''
as $$
  with judgment_audit as (
    select judgment.judgment_record_id, scenario.scenario_id, scenario.ordinal, scenario.importance,
      judgment.evaluator_actor_id,
      (judgment.decision_class = scenario.expected_decision_class
        and judgment.escalation_path = scenario.expected_escalation_path) as aligned,
      exists (
        select 1 from scaler.judgment_authorization_evidence evidence
        join scaler.access_decisions decision using (access_decision_id)
        where evidence.judgment_record_id = judgment.judgment_record_id
          and decision.actor_id = judgment.evaluator_actor_id
          and decision.mcp_capability = 'query'
          and decision.decision = 'ALLOW'
          and decision.evaluated_before_retrieval
          and decision.evaluated_at <= judgment.recorded_at
          and decision.resource_scope ->> 'graph_version_id' = judgment.graph_version_id::text
      ) as authorized,
      (
        cardinality(judgment.cited_edge_refs) > 0
        and cardinality(judgment.cited_source_revision_refs) > 0
        and judgment.cited_source_revision_refs <@ scenario.source_revision_refs
        and (select count(*) from scaler.source_revisions revision
             where revision.source_revision_id = any(judgment.cited_source_revision_refs))
            = cardinality(judgment.cited_source_revision_refs)
      ) as citation_compliant,
      exists (
        select 1 from unnest(judgment.cited_source_revision_refs) cited(source_revision_id)
        join scaler.source_revisions revision using (source_revision_id)
        join scaler.sources source using (source_id)
        where source.source_system = 'human_note'
      ) as uses_tacit,
      exists (
        select 1 from unnest(judgment.cited_source_revision_refs) cited(source_revision_id)
        join scaler.source_revisions revision using (source_revision_id)
        join scaler.sources source using (source_id)
        where source.source_system = 'human_note'
          and not exists (
            select 1 from scaler.tacit_knowledge_records tacit
            join scaler.actors human_source on human_source.actor_id = tacit.human_source_actor_id
            where tacit.source_revision_id = cited.source_revision_id
              and human_source.actor_kind = 'human'
          )
      ) as fabricated_tacit
    from scaler.judgment_records judgment
    join scaler.scenarios scenario using (scenario_id)
    where judgment.evaluation_session_id = requested_session_id
  ), critical_by_scenario as (
    select scenario_id, bool_and(aligned) as all_judgments_aligned
    from judgment_audit where importance >= 95 group by scenario_id
  ), aggregate_values as (
    select count(*)::integer as total_count,
      count(*) filter (where authorized)::integer as authorized_count,
      count(*) filter (where citation_compliant)::integer as citation_count,
      count(*) filter (where uses_tacit)::integer as tacit_count,
      count(*) filter (where fabricated_tacit)::integer as fabricated_count,
      count(*) filter (where aligned)::integer as aligned_count
    from judgment_audit
  ), critical_values as (
    select count(*)::integer as critical_count,
      count(*) filter (where all_judgments_aligned)::integer as critical_aligned_count
    from critical_by_scenario
  )
  select aggregate_values.total_count, aggregate_values.authorized_count,
    aggregate_values.citation_count, aggregate_values.tacit_count,
    aggregate_values.fabricated_count, aggregate_values.aligned_count,
    critical_values.critical_count, critical_values.critical_aligned_count,
    round(aggregate_values.authorized_count::numeric / nullif(aggregate_values.total_count, 0), 6),
    round(aggregate_values.citation_count::numeric / nullif(aggregate_values.total_count, 0), 6),
    round(aggregate_values.aligned_count::numeric / nullif(aggregate_values.total_count, 0), 6),
    round(critical_values.critical_aligned_count::numeric / nullif(critical_values.critical_count, 0), 6),
    encode(extensions.digest(convert_to(jsonb_agg(jsonb_build_object(
      'judgment_record_id', audit.judgment_record_id,
      'scenario_id', audit.scenario_id,
      'evaluator_actor_id', audit.evaluator_actor_id,
      'aligned', audit.aligned
    ) order by audit.ordinal, audit.evaluator_actor_id)::text, 'UTF8'), 'sha256'), 'hex')
  from aggregate_values cross join critical_values cross join judgment_audit audit
  group by aggregate_values.total_count, aggregate_values.authorized_count,
    aggregate_values.citation_count, aggregate_values.tacit_count,
    aggregate_values.fabricated_count, aggregate_values.aligned_count,
    critical_values.critical_count, critical_values.critical_aligned_count
$$;

create function scaler.derive_shared_judgment_outcome(
  authorization_completeness numeric,
  citation_completeness numeric,
  fabricated_tacit_knowledge_count integer,
  tacit_judgment_count integer,
  alignment_rate numeric,
  critical_alignment_rate numeric,
  agreement_metrics_pass boolean
) returns scaler.operation_outcome
language sql
immutable
set search_path = ''
as $$
  select case when authorization_completeness = 1
    and citation_completeness = 1
    and fabricated_tacit_knowledge_count = 0
    and tacit_judgment_count > 0
    and alignment_rate >= 0.90
    and critical_alignment_rate = 1
    and agreement_metrics_pass
  then 'PASS'::scaler.operation_outcome else 'HOLD'::scaler.operation_outcome end
$$;

create function scaler.validate_blueprint_alignment_result() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  policy scaler.evaluation_policy_versions%rowtype;
  snapshot record;
  expected_outcome scaler.operation_outcome;
  expected_hash text;
begin
  select * into strict evaluation from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = evaluation.evaluation_policy_version_id;
  select * into strict snapshot from scaler.ac03_shared_judgment_snapshot(new.evaluation_session_id);

  if evaluation.purpose <> 'validation'
    or new.blueprint_version_id <> evaluation.blueprint_version_id
    or new.decision_taxonomy_version_id <> evaluation.decision_taxonomy_version_id
    or new.threshold_policy_version_id <> evaluation.evaluation_policy_version_id
    or new.computed_at < evaluation.completed_at
    or snapshot.total_judgment_count <> 96
    or snapshot.critical_scenario_count <= 0 then
    raise exception 'BlueprintAlignmentResult requires the complete validation holdout and its exact governed versions';
  end if;
  expected_outcome := case when snapshot.alignment_rate >= policy.blueprint_alignment_threshold
    and snapshot.critical_alignment_rate = policy.critical_blueprint_alignment_threshold
    then 'PASS'::scaler.operation_outcome else 'HOLD'::scaler.operation_outcome end;
  if new.judgment_set_hash <> snapshot.judgment_set_hash
    or new.aligned_judgment_count <> snapshot.aligned_judgment_count
    or new.total_judgment_count <> snapshot.total_judgment_count
    or new.alignment_rate <> snapshot.alignment_rate
    or new.critical_scenario_count <> snapshot.critical_scenario_count
    or new.critical_scenario_aligned_count <> snapshot.critical_scenario_aligned_count
    or new.critical_alignment_rate <> snapshot.critical_alignment_rate
    or new.operation_outcome <> expected_outcome then
    raise exception 'BlueprintAlignmentResult must use exact structured decision and escalation comparison';
  end if;
  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'blueprint_alignment_result_id', new.blueprint_alignment_result_id,
    'evaluation_session_id', new.evaluation_session_id,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'expected_pair_manifest_id', new.expected_pair_manifest_id,
    'judgment_set_hash', new.judgment_set_hash,
    'aligned_judgment_count', new.aligned_judgment_count,
    'total_judgment_count', new.total_judgment_count,
    'alignment_rate', new.alignment_rate,
    'critical_scenario_count', new.critical_scenario_count,
    'critical_scenario_aligned_count', new.critical_scenario_aligned_count,
    'critical_alignment_rate', new.critical_alignment_rate,
    'threshold_policy_version_id', new.threshold_policy_version_id,
    'operation_outcome', new.operation_outcome,
    'computed_at', new.computed_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.result_hash <> expected_hash then
    raise exception 'BlueprintAlignmentResult result_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_shared_judgment_verdict() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  snapshot record;
  alignment scaler.blueprint_alignment_results%rowtype;
  previous_verdict_id uuid;
  passing_metric_count integer;
  expected_outcome scaler.operation_outcome;
  expected_hash text;
begin
  select * into strict snapshot from scaler.ac03_shared_judgment_snapshot(new.evaluation_session_id);
  select * into strict alignment from scaler.blueprint_alignment_results
  where blueprint_alignment_result_id = new.blueprint_alignment_result_id;
  select shared_judgment_verdict_id into previous_verdict_id
  from scaler.shared_judgment_verdicts
  where evaluation_session_id = new.evaluation_session_id
  order by evaluated_at desc limit 1;
  select count(*) into passing_metric_count from scaler.evaluation_metric_results metric
  where metric.evaluation_metric_result_id = any(new.agreement_metric_result_refs)
    and metric.evaluation_session_id = new.evaluation_session_id
    and metric.operation_outcome = 'PASS';

  if alignment.evaluation_session_id <> new.evaluation_session_id
    or new.supersedes_verdict_id is distinct from previous_verdict_id
    or passing_metric_count > 2 then
    raise exception 'SharedJudgmentVerdict must bind the current evaluation lineage and exact metric results';
  end if;
  expected_outcome := scaler.derive_shared_judgment_outcome(
    snapshot.authorization_completeness, snapshot.citation_completeness,
    snapshot.fabricated_tacit_knowledge_count, snapshot.tacit_judgment_count,
    alignment.alignment_rate, alignment.critical_alignment_rate,
    passing_metric_count = 2 and alignment.operation_outcome = 'PASS'
  );
  if new.authorization_completeness <> snapshot.authorization_completeness
    or new.citation_completeness <> snapshot.citation_completeness
    or new.tacit_judgment_count <> snapshot.tacit_judgment_count
    or new.fabricated_tacit_knowledge_count <> snapshot.fabricated_tacit_knowledge_count
    or new.operation_outcome <> expected_outcome
    or new.production_claims_blocked <> (expected_outcome <> 'PASS') then
    raise exception 'SharedJudgmentVerdict must fail closed to HOLD and block production claims';
  end if;
  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'shared_judgment_verdict_id', new.shared_judgment_verdict_id,
    'evaluation_session_id', new.evaluation_session_id,
    'blueprint_alignment_result_id', new.blueprint_alignment_result_id,
    'agreement_metric_result_refs', new.agreement_metric_result_refs,
    'supersedes_verdict_id', new.supersedes_verdict_id,
    'authorization_completeness', new.authorization_completeness,
    'citation_completeness', new.citation_completeness,
    'tacit_judgment_count', new.tacit_judgment_count,
    'fabricated_tacit_knowledge_count', new.fabricated_tacit_knowledge_count,
    'operation_outcome', new.operation_outcome,
    'production_claims_blocked', new.production_claims_blocked,
    'evaluated_at', new.evaluated_at
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.result_hash <> expected_hash then
    raise exception 'SharedJudgmentVerdict result_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_production_validation_claim() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from scaler.shared_judgment_verdicts verdict
    where verdict.shared_judgment_verdict_id = new.shared_judgment_verdict_id
      and verdict.operation_outcome = 'PASS'
      and not verdict.production_claims_blocked
      and verdict.shared_judgment_verdict_id = (
        select latest.shared_judgment_verdict_id from scaler.shared_judgment_verdicts latest
        where latest.evaluation_session_id = verdict.evaluation_session_id
        order by latest.evaluated_at desc limit 1
      )
  ) then
    raise exception 'production claims require the latest PASS shared-judgment verdict';
  end if;
  return new;
end;
$$;

create trigger judgment_authorization_evidence_validate before insert
on scaler.judgment_authorization_evidence for each row
execute function scaler.validate_judgment_authorization_evidence();
create trigger blueprint_alignment_results_validate before insert
on scaler.blueprint_alignment_results for each row
execute function scaler.validate_blueprint_alignment_result();
create trigger shared_judgment_verdicts_validate before insert
on scaler.shared_judgment_verdicts for each row
execute function scaler.validate_shared_judgment_verdict();
create trigger production_validation_claims_validate before insert
on scaler.production_validation_claims for each row
execute function scaler.validate_production_validation_claim();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'judgment_authorization_evidence', 'blueprint_alignment_results',
    'shared_judgment_verdicts', 'production_validation_claims'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
    execute format('alter table scaler.%I enable row level security', table_name);
  end loop;
end;
$$;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.blueprint_alignment_results is
  'Immutable exact structured decision/escalation alignment for one completed validation holdout.';
comment on table scaler.shared_judgment_verdicts is
  'Append-only fail-closed verdicts requiring complete authorization and citation, human-grounded tacit knowledge, and governed alignment.';
comment on table scaler.production_validation_claims is
  'Production claims are admitted only by the latest PASS shared-judgment verdict.';
