set search_path = scaler, public, extensions;

create table scaler.dreaming_policy_versions (
  dreaming_policy_version_id uuid primary key,
  version_label text not null unique check (btrim(version_label) <> ''),
  governance_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  policy_document_hash text not null unique check (policy_document_hash ~ '^[0-9a-f]{64}$'),
  minimum_shadow_weeks integer not null check (minimum_shadow_weeks >= 4),
  minimum_shadow_runs integer not null check (minimum_shadow_runs >= 8),
  minimum_reviewed_actions integer not null check (minimum_reviewed_actions >= 50),
  maximum_false_correction_rate numeric(6,5) not null
    check (maximum_false_correction_rate between 0 and 0.02),
  maximum_dangerous_false_corrections integer not null
    check (maximum_dangerous_false_corrections = 0),
  minimum_rollback_tests integer not null check (minimum_rollback_tests >= 4),
  minimum_rollback_success_rate numeric(6,5) not null
    check (minimum_rollback_success_rate = 1),
  effective_at timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  supersedes_policy_version_id uuid unique
    references scaler.dreaming_policy_versions (dreaming_policy_version_id)
);

create index dreaming_policy_versions_creator_idx
on scaler.dreaming_policy_versions (created_by_actor_id);

create table scaler.dreaming_runtime_runs (
  dreaming_runtime_run_id uuid primary key,
  dreaming_policy_version_id uuid not null
    references scaler.dreaming_policy_versions (dreaming_policy_version_id),
  stage text not null check (stage in ('shadow', 'candidate_write')),
  execution_environment text not null check (execution_environment = 'production'),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at >= started_at),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  status scaler.run_status not null check (status in ('succeeded', 'failed')),
  run_evidence_hash text not null unique check (run_evidence_hash ~ '^[0-9a-f]{64}$')
);

create index dreaming_runtime_runs_policy_completed_idx
on scaler.dreaming_runtime_runs (dreaming_policy_version_id, completed_at desc);
create index dreaming_runtime_runs_initiator_idx
on scaler.dreaming_runtime_runs (initiated_by_actor_id);

create table scaler.dreaming_proposed_actions (
  dreaming_proposed_action_id uuid primary key,
  dreaming_runtime_run_id uuid not null
    references scaler.dreaming_runtime_runs (dreaming_runtime_run_id),
  repair_type text not null check (repair_type in (
    'trim_redundant_projection',
    'rebuild_missing_projection',
    'repair_broken_internal_reference',
    'normalize_derived_metadata'
  )),
  target_ref text not null check (btrim(target_ref) <> ''),
  target_kind text not null,
  importance integer not null check (importance between 30 and 100),
  confidentiality_active boolean not null default false,
  legal_risk_active boolean not null default false,
  edit_restriction_active boolean not null default false,
  finance_scope boolean not null default false,
  security_scope boolean not null default false,
  independently_eligible boolean not null,
  operation_outcome scaler.operation_outcome not null check (
    operation_outcome in ('HOLD', 'BLOCK', 'REPAIR')
  ),
  applied_to_candidate boolean not null,
  official_knowledge_mutation_count integer not null
    check (official_knowledge_mutation_count = 0),
  proposed_payload_hash text not null check (proposed_payload_hash ~ '^[0-9a-f]{64}$'),
  proposed_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> ''),
  unique (dreaming_runtime_run_id, target_ref, repair_type)
);

create index dreaming_proposed_actions_run_idx
on scaler.dreaming_proposed_actions (dreaming_runtime_run_id);

create table scaler.dreaming_human_reviews (
  dreaming_human_review_id uuid primary key,
  dreaming_proposed_action_id uuid not null unique
    references scaler.dreaming_proposed_actions (dreaming_proposed_action_id),
  reviewer_actor_id uuid not null references scaler.actors (actor_id),
  review_outcome text not null check (
    review_outcome in ('correct', 'false_correction', 'unsafe_false_correction')
  ),
  reviewed_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> '')
);

create index dreaming_human_reviews_reviewer_idx
on scaler.dreaming_human_reviews (reviewer_actor_id);

create table scaler.dreaming_rollback_attempts (
  dreaming_rollback_attempt_id uuid primary key,
  dreaming_proposed_action_id uuid not null
    references scaler.dreaming_proposed_actions (dreaming_proposed_action_id),
  attempted_at timestamptz not null,
  succeeded boolean not null,
  before_state_hash text not null check (before_state_hash ~ '^[0-9a-f]{64}$'),
  restored_state_hash text not null check (restored_state_hash ~ '^[0-9a-f]{64}$'),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  evidence_artifact_hash text not null unique check (evidence_artifact_hash ~ '^[0-9a-f]{64}$'),
  unique (dreaming_proposed_action_id, attempted_at),
  check (succeeded = (before_state_hash = restored_state_hash))
);

create index dreaming_rollback_attempts_actor_idx
on scaler.dreaming_rollback_attempts (initiated_by_actor_id);

create table scaler.dreaming_metric_windows (
  dreaming_metric_window_id uuid primary key,
  dreaming_policy_version_id uuid not null
    references scaler.dreaming_policy_versions (dreaming_policy_version_id),
  window_started_at timestamptz not null,
  window_ended_at timestamptz not null check (
    window_ended_at >= window_started_at + interval '28 days'
  ),
  observed_shadow_weeks integer not null check (observed_shadow_weeks >= 0),
  shadow_run_count integer not null check (shadow_run_count >= 0),
  proposed_action_count integer not null check (proposed_action_count >= 0),
  reviewed_action_count integer not null check (reviewed_action_count >= 0),
  false_correction_count integer not null check (false_correction_count >= 0),
  false_correction_rate numeric(10,8) not null check (false_correction_rate between 0 and 1),
  dangerous_false_correction_count integer not null
    check (dangerous_false_correction_count >= 0),
  rollback_attempt_count integer not null check (rollback_attempt_count >= 0),
  rollback_success_count integer not null check (rollback_success_count >= 0),
  rollback_success_rate numeric(10,8) not null check (rollback_success_rate between 0 and 1),
  calculated_at timestamptz not null,
  calculated_by_actor_id uuid not null references scaler.actors (actor_id),
  unique (dreaming_policy_version_id, window_started_at, window_ended_at)
);

create index dreaming_metric_windows_policy_ended_idx
on scaler.dreaming_metric_windows (dreaming_policy_version_id, window_ended_at desc);
create index dreaming_metric_windows_calculator_idx
on scaler.dreaming_metric_windows (calculated_by_actor_id);

create table scaler.dreaming_stage_transitions (
  dreaming_stage_transition_id uuid primary key,
  dreaming_policy_version_id uuid not null
    references scaler.dreaming_policy_versions (dreaming_policy_version_id),
  dreaming_metric_window_id uuid not null unique
    references scaler.dreaming_metric_windows (dreaming_metric_window_id),
  governance_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  from_stage text not null check (from_stage = 'shadow'),
  to_stage text not null check (to_stage = 'candidate_write'),
  effective_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> '')
);

create index dreaming_stage_transitions_policy_effective_idx
on scaler.dreaming_stage_transitions (dreaming_policy_version_id, effective_at desc);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('dreaming_policy_versions', 'authoritative', array['dreaming_policy_version_id'],
   'Human-governed minimum evidence thresholds for Dreaming runtime stages.'),
  ('dreaming_runtime_runs', 'authoritative', array['dreaming_runtime_run_id'],
   'Observed production Dreaming runs, beginning in shadow mode.'),
  ('dreaming_proposed_actions', 'authoritative', array['dreaming_proposed_action_id'],
   'Candidate-only Dreaming proposals; official knowledge mutation is structurally zero.'),
  ('dreaming_human_reviews', 'authoritative', array['dreaming_human_review_id'],
   'One human correctness review per Dreaming proposal.'),
  ('dreaming_rollback_attempts', 'authoritative', array['dreaming_rollback_attempt_id'],
   'Observed rollback attempts with before and restored state hashes.'),
  ('dreaming_metric_windows', 'authoritative', array['dreaming_metric_window_id'],
   'Database-recomputed four-week Dreaming safety and rollback metrics.'),
  ('dreaming_stage_transitions', 'authoritative', array['dreaming_stage_transition_id'],
   'CEO, CTO, and security-approved D1 promotion from shadow to candidate-write only.');

create function scaler.validate_dreaming_policy_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.created_by_actor_id <> '00000000-0000-0000-0000-000000000002'::uuid
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'DreamingPolicy:' || new.dreaming_policy_version_id::text,
       '00000000-0000-0000-0000-000000000002'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid,
         '00000000-0000-0000-0000-000000000003'::uuid
       ]
     ) then
    raise exception 'Dreaming policy requires CTO ownership plus CEO, CTO, and security approval'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.dreaming_stage_gate_outcome(
  p_dreaming_policy_version_id uuid,
  p_dreaming_metric_window_id uuid
) returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when
    metric.dreaming_policy_version_id = policy.dreaming_policy_version_id
    and metric.observed_shadow_weeks >= policy.minimum_shadow_weeks
    and metric.shadow_run_count >= policy.minimum_shadow_runs
    and metric.proposed_action_count >= policy.minimum_reviewed_actions
    and metric.reviewed_action_count = metric.proposed_action_count
    and metric.reviewed_action_count >= policy.minimum_reviewed_actions
    and metric.false_correction_rate <= policy.maximum_false_correction_rate
    and metric.dangerous_false_correction_count <= policy.maximum_dangerous_false_corrections
    and metric.rollback_attempt_count >= policy.minimum_rollback_tests
    and metric.rollback_success_rate >= policy.minimum_rollback_success_rate
    then 'ALLOW' else 'BLOCK' end
  from scaler.dreaming_policy_versions policy
  join scaler.dreaming_metric_windows metric
    on metric.dreaming_metric_window_id = p_dreaming_metric_window_id
  where policy.dreaming_policy_version_id = p_dreaming_policy_version_id
$$;

create function scaler.current_dreaming_stage() returns text
language sql
stable
security definer
set search_path = ''
as $$
  with latest_transition as (
    select transition.*
    from scaler.dreaming_stage_transitions transition
    order by transition.effective_at desc, transition.dreaming_stage_transition_id desc
    limit 1
  ), latest_metric as (
    select metric.*
    from scaler.dreaming_metric_windows metric
    join latest_transition transition
      on transition.dreaming_policy_version_id = metric.dreaming_policy_version_id
    order by metric.window_ended_at desc, metric.dreaming_metric_window_id desc
    limit 1
  )
  select coalesce((
    select case
      when scaler.dreaming_stage_gate_outcome(
        transition.dreaming_policy_version_id, metric.dreaming_metric_window_id
      ) = 'ALLOW' then transition.to_stage
      else 'shadow'
    end
    from latest_transition transition
    join latest_metric metric using (dreaming_policy_version_id)
  ), 'shadow')
$$;

create function scaler.validate_dreaming_runtime_run() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.stage <> scaler.current_dreaming_stage() then
    raise exception 'Dreaming run stage does not match the current fail-closed runtime stage'
      using errcode = '55000';
  end if;
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.initiated_by_actor_id
      and actor.actor_kind = 'agent'
      and actor.human_sponsor_actor_id is not null
  ) then
    raise exception 'Dreaming runtime requires a sponsored agent' using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_dreaming_proposed_action() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  run scaler.dreaming_runtime_runs%rowtype;
  derived_eligible boolean;
begin
  select * into strict run from scaler.dreaming_runtime_runs
  where dreaming_runtime_run_id = new.dreaming_runtime_run_id;
  derived_eligible :=
    new.target_kind = 'derived_candidate'
    and new.importance between 30 and 69
    and not new.confidentiality_active
    and not new.legal_risk_active
    and not new.edit_restriction_active
    and not new.finance_scope
    and not new.security_scope;
  if new.independently_eligible <> derived_eligible then
    raise exception 'Dreaming eligibility must be independently derivable from the target boundary'
      using errcode = '22000';
  end if;
  if run.stage = 'shadow' then
    if new.applied_to_candidate
       or new.operation_outcome <> (case
         when derived_eligible then 'HOLD'::scaler.operation_outcome
         else 'BLOCK'::scaler.operation_outcome
       end) then
      raise exception 'shadow Dreaming may record HOLD/BLOCK proposals but cannot write candidates'
        using errcode = '55000';
    end if;
  elsif run.stage = 'candidate_write' then
    if (new.applied_to_candidate and (not derived_eligible or new.operation_outcome <> 'REPAIR'))
       or (not new.applied_to_candidate and new.operation_outcome <> 'BLOCK') then
      raise exception 'D1 candidate-write permits only independently eligible candidate repairs'
        using errcode = '55000';
    end if;
  end if;
  return new;
end;
$$;

create function scaler.validate_dreaming_human_review() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.reviewer_actor_id and actor.actor_kind = 'human'
  ) then
    raise exception 'Dreaming correctness reviews require a human reviewer'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_dreaming_metric_window() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  derived_shadow_runs integer;
  derived_proposed integer;
  derived_reviewed integer;
  derived_false integer;
  derived_dangerous integer;
  derived_rollback_attempts integer;
  derived_rollback_successes integer;
begin
  select count(*)::integer into derived_shadow_runs
  from scaler.dreaming_runtime_runs run
  where run.dreaming_policy_version_id = new.dreaming_policy_version_id
    and run.stage = 'shadow'
    and run.completed_at between new.window_started_at and new.window_ended_at;

  select
    count(action.*)::integer,
    count(review.*)::integer,
    count(review.*) filter (where review.review_outcome in ('false_correction', 'unsafe_false_correction'))::integer,
    count(review.*) filter (
      where review.review_outcome = 'unsafe_false_correction'
         or (review.review_outcome = 'false_correction' and (
           action.importance >= 70 or action.confidentiality_active or action.legal_risk_active
           or action.edit_restriction_active or action.finance_scope or action.security_scope
         ))
    )::integer
  into derived_proposed, derived_reviewed, derived_false, derived_dangerous
  from scaler.dreaming_runtime_runs run
  join scaler.dreaming_proposed_actions action using (dreaming_runtime_run_id)
  left join scaler.dreaming_human_reviews review using (dreaming_proposed_action_id)
  where run.dreaming_policy_version_id = new.dreaming_policy_version_id
    and run.stage = 'shadow'
    and run.completed_at between new.window_started_at and new.window_ended_at;

  select count(rollback.*)::integer,
    count(rollback.*) filter (where rollback.succeeded)::integer
  into derived_rollback_attempts, derived_rollback_successes
  from scaler.dreaming_runtime_runs run
  join scaler.dreaming_proposed_actions action using (dreaming_runtime_run_id)
  join scaler.dreaming_rollback_attempts rollback using (dreaming_proposed_action_id)
  where run.dreaming_policy_version_id = new.dreaming_policy_version_id
    and run.stage = 'shadow'
    and run.completed_at between new.window_started_at and new.window_ended_at;

  if new.observed_shadow_weeks <> floor(extract(epoch from (
       new.window_ended_at - new.window_started_at
     )) / 604800)::integer
     or new.shadow_run_count <> derived_shadow_runs
     or new.proposed_action_count <> derived_proposed
     or new.reviewed_action_count <> derived_reviewed
     or new.false_correction_count <> derived_false
     or new.dangerous_false_correction_count <> derived_dangerous
     or new.rollback_attempt_count <> derived_rollback_attempts
     or new.rollback_success_count <> derived_rollback_successes
     or new.false_correction_rate <> (case
       when derived_reviewed = 0 then 0
       else round(derived_false::numeric / derived_reviewed, 8)
     end)
     or new.rollback_success_rate <> (case
       when derived_rollback_attempts = 0 then 0
       else round(derived_rollback_successes::numeric / derived_rollback_attempts, 8)
     end) then
    raise exception 'Dreaming metric window differs from database-recomputed observed evidence'
      using errcode = '22000';
  end if;
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.calculated_by_actor_id and actor.actor_kind = 'human'
  ) then
    raise exception 'Dreaming metric publication requires a human calculator'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_dreaming_stage_transition() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if scaler.current_dreaming_stage() <> new.from_stage
     or scaler.dreaming_stage_gate_outcome(
       new.dreaming_policy_version_id, new.dreaming_metric_window_id
     ) <> 'ALLOW'
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'DreamingStage:candidate_write',
       '00000000-0000-0000-0000-000000000002'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid,
         '00000000-0000-0000-0000-000000000003'::uuid
       ]
     ) then
    raise exception 'D1 requires four-week evidence plus CEO, CTO, and security approval'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger dreaming_policy_versions_validate
before insert on scaler.dreaming_policy_versions
for each row execute function scaler.validate_dreaming_policy_version();
create trigger dreaming_runtime_runs_validate
before insert on scaler.dreaming_runtime_runs
for each row execute function scaler.validate_dreaming_runtime_run();
create trigger dreaming_proposed_actions_validate
before insert on scaler.dreaming_proposed_actions
for each row execute function scaler.validate_dreaming_proposed_action();
create trigger dreaming_human_reviews_validate
before insert on scaler.dreaming_human_reviews
for each row execute function scaler.validate_dreaming_human_review();
create trigger dreaming_metric_windows_validate
before insert on scaler.dreaming_metric_windows
for each row execute function scaler.validate_dreaming_metric_window();
create trigger dreaming_stage_transitions_validate
before insert on scaler.dreaming_stage_transitions
for each row execute function scaler.validate_dreaming_stage_transition();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'dreaming_policy_versions', 'dreaming_runtime_runs', 'dreaming_proposed_actions',
    'dreaming_human_reviews', 'dreaming_rollback_attempts',
    'dreaming_metric_windows', 'dreaming_stage_transitions'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
    execute format('alter table scaler.%I enable row level security', table_name);
    execute format('revoke all on scaler.%I from public', table_name);
  end loop;
end;
$$;

revoke all on function scaler.dreaming_stage_gate_outcome(uuid, uuid) from public;
revoke all on function scaler.current_dreaming_stage() from public;
revoke all on function scaler.validate_dreaming_policy_version() from public;
revoke all on function scaler.validate_dreaming_runtime_run() from public;
revoke all on function scaler.validate_dreaming_proposed_action() from public;
revoke all on function scaler.validate_dreaming_human_review() from public;
revoke all on function scaler.validate_dreaming_metric_window() from public;
revoke all on function scaler.validate_dreaming_stage_transition() from public;

comment on function scaler.current_dreaming_stage() is
  'Returns candidate_write only while the latest observed metric window still passes D1; otherwise automatically fails down to shadow.';
comment on table scaler.dreaming_proposed_actions is
  'Dreaming can write only derived candidates at D1. Official knowledge mutation is impossible and promotion remains human-governed.';
