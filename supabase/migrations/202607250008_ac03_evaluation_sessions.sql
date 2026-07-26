create type scaler.evaluation_session_status as enum ('in_progress', 'completed', 'failed');
create type scaler.clean_session_status as enum ('in_progress', 'completed', 'failed');

create table scaler.evaluation_sessions (
  evaluation_session_id uuid primary key,
  purpose text not null check (purpose = 'calibration'),
  scenario_set_version_id uuid not null unique
    references scaler.scenario_set_versions (scenario_set_version_id),
  evaluation_policy_version_id uuid not null
    references scaler.evaluation_policy_versions (evaluation_policy_version_id),
  blueprint_version_id uuid not null references scaler.blueprint_versions (blueprint_version_id),
  decision_taxonomy_version_id uuid not null
    references scaler.decision_taxonomy_versions (decision_taxonomy_version_id),
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  model_route_version_id uuid not null references scaler.model_route_versions (model_route_version_id),
  participant_actor_ids uuid[] not null,
  blinded boolean not null check (blinded),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at > started_at),
  status scaler.evaluation_session_status not null check (status = 'completed'),
  result_schema_version text not null check (result_schema_version = 'ac03-evaluation-session-v1'),
  result_artifact_id uuid not null unique references scaler.artifact_objects (artifact_object_id),
  result_manifest_hash text not null unique check (result_manifest_hash ~ '^[0-9a-f]{64}$'),
  check (cardinality(participant_actor_ids) = 4),
  check (scaler.uuid_array_is_unique(participant_actor_ids))
);

create table scaler.clean_sessions (
  clean_session_id uuid primary key,
  evaluation_session_id uuid not null references scaler.evaluation_sessions (evaluation_session_id),
  evaluator_actor_id uuid not null references scaler.actors (actor_id),
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  model_route_version_id uuid not null references scaler.model_route_versions (model_route_version_id),
  policy_version_refs uuid[] not null check (cardinality(policy_version_refs) > 0),
  context_reset_at timestamptz not null,
  started_at timestamptz not null check (started_at >= context_reset_at),
  transcript_artifact_id uuid not null unique references scaler.artifact_objects (artifact_object_id),
  status scaler.clean_session_status not null check (status = 'completed'),
  unique (evaluation_session_id, evaluator_actor_id),
  check (scaler.uuid_array_is_unique(policy_version_refs))
);

create table scaler.judgment_records (
  judgment_record_id uuid primary key,
  evaluation_session_id uuid not null references scaler.evaluation_sessions (evaluation_session_id),
  scenario_id uuid not null references scaler.scenarios (scenario_id),
  evaluator_actor_id uuid not null references scaler.actors (actor_id),
  clean_session_id uuid not null references scaler.clean_sessions (clean_session_id),
  decision_class text not null check (btrim(decision_class) <> ''),
  escalation_path text not null check (btrim(escalation_path) <> ''),
  rationale text not null check (btrim(rationale) <> ''),
  uncertainty text not null check (uncertainty in ('low', 'medium', 'high')),
  cited_edge_refs text[] not null check (cardinality(cited_edge_refs) > 0),
  cited_source_revision_refs uuid[] not null check (cardinality(cited_source_revision_refs) > 0),
  graph_version_id uuid not null references scaler.graph_versions (graph_version_id),
  recorded_at timestamptz not null,
  unique (evaluation_session_id, scenario_id, evaluator_actor_id),
  check (scaler.text_array_is_unique(cited_edge_refs)),
  check (scaler.uuid_array_is_unique(cited_source_revision_refs))
);

create function scaler.validate_evaluation_session() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  policy scaler.evaluation_policy_versions%rowtype;
  scenario_set scaler.scenario_set_versions%rowtype;
  required_actor_count integer;
begin
  select * into strict policy from scaler.evaluation_policy_versions
  where evaluation_policy_version_id = new.evaluation_policy_version_id;
  select * into strict scenario_set from scaler.scenario_set_versions
  where scenario_set_version_id = new.scenario_set_version_id;

  if not new.scenario_set_version_id = any(policy.scenario_set_version_refs)
    or new.blueprint_version_id <> policy.blueprint_version_id
    or new.blueprint_version_id <> scenario_set.blueprint_version_id
    or new.decision_taxonomy_version_id <> policy.decision_taxonomy_version_id
    or new.decision_taxonomy_version_id <> scenario_set.decision_taxonomy_version_id
    or policy.effective_from > new.started_at
    or scenario_set.preregistered_at > new.started_at
    or scenario_set.sealed_until <= new.completed_at then
    raise exception 'EvaluationSession versions are not a valid preregistered blinded evaluation bundle';
  end if;

  select count(distinct required_role) into required_actor_count
  from (
    select case
      when actor.actor_kind = 'human' and actor.actor_role in ('ceo', 'cto', 'security_lead')
        then actor.actor_role
      when actor.actor_kind = 'agent' and actor.human_sponsor_actor_id is not null
        then 'authorized_agent'
    end required_role
    from scaler.actors actor
    where actor.actor_id = any(new.participant_actor_ids)
  ) participant_roles
  where required_role is not null;
  if required_actor_count <> 4
    or not policy.participant_roles @> array['ceo', 'cto', 'security_lead', 'authorized_agent']::text[] then
    raise exception 'EvaluationSession requires the four required actors: CEO, CTO, security lead, and authorized agent';
  end if;
  return new;
end;
$$;

create function scaler.validate_clean_session() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
begin
  select * into strict evaluation from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  if not new.evaluator_actor_id = any(evaluation.participant_actor_ids)
    or new.graph_version_id <> evaluation.graph_version_id
    or new.model_route_version_id <> evaluation.model_route_version_id
    or new.started_at < evaluation.started_at
    or new.started_at >= evaluation.completed_at
    or not new.policy_version_refs @> array[evaluation.evaluation_policy_version_id] then
    raise exception 'CleanSession must be isolated and bound to its evaluator and EvaluationSession versions';
  end if;
  return new;
end;
$$;

create function scaler.validate_judgment_record() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  evaluation scaler.evaluation_sessions%rowtype;
  clean scaler.clean_sessions%rowtype;
  scenario scaler.scenarios%rowtype;
  taxonomy scaler.decision_taxonomy_versions%rowtype;
begin
  select * into strict evaluation from scaler.evaluation_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select * into strict clean from scaler.clean_sessions
  where clean_session_id = new.clean_session_id;
  select * into strict scenario from scaler.scenarios where scenario_id = new.scenario_id;
  select * into strict taxonomy from scaler.decision_taxonomy_versions
  where decision_taxonomy_version_id = evaluation.decision_taxonomy_version_id;

  if scenario.scenario_set_version_id <> evaluation.scenario_set_version_id
    or clean.evaluation_session_id <> new.evaluation_session_id
    or clean.evaluator_actor_id <> new.evaluator_actor_id
    or new.graph_version_id <> evaluation.graph_version_id
    or new.recorded_at < clean.started_at
    or new.recorded_at > evaluation.completed_at then
    raise exception 'JudgmentRecord must bind one evaluator clean session to one scenario in its EvaluationSession';
  end if;
  if not new.decision_class = any(scenario.allowed_decision_classes)
    or taxonomy.escalation_paths ->> new.decision_class is distinct from new.escalation_path then
    raise exception 'JudgmentRecord decision_class and escalation_path must match the closed taxonomy';
  end if;
  if (select count(*) from scaler.source_revisions
      where source_revision_id = any(new.cited_source_revision_refs))
     <> cardinality(new.cited_source_revision_refs) then
    raise exception 'JudgmentRecord cited_source_revision_refs must all resolve';
  end if;
  return new;
end;
$$;

create function scaler.require_two_complete_evaluation_sessions() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  session_count integer;
  scenario_set_count integer;
  clean_count integer;
  judgment_count integer;
begin
  select count(*), count(distinct scenario_set_version_id)
  into session_count, scenario_set_count
  from scaler.evaluation_sessions
  where purpose = 'calibration' and blinded and status = 'completed';
  if session_count <> 2 or scenario_set_count <> 2 then
    raise exception 'AC03 validation requires exactly two blinded sessions using distinct valid ScenarioSetVersions';
  end if;

  select count(*) into clean_count from scaler.clean_sessions
  where evaluation_session_id = new.evaluation_session_id;
  select count(*) into judgment_count from scaler.judgment_records
  where evaluation_session_id = new.evaluation_session_id;
  if clean_count <> 4 or judgment_count <> 96 then
    raise exception 'EvaluationSession requires four clean sessions and exactly 96 independent judgments';
  end if;
  if exists (
    select 1
    from unnest(new.participant_actor_ids) evaluator_actor_id
    cross join scaler.scenarios scenario
    where scenario.scenario_set_version_id = new.scenario_set_version_id
      and not exists (
        select 1 from scaler.judgment_records judgment
        where judgment.evaluation_session_id = new.evaluation_session_id
          and judgment.scenario_id = scenario.scenario_id
          and judgment.evaluator_actor_id = evaluator_actor_id
      )
  ) then
    raise exception 'EvaluationSession is missing an independent judgment for a required actor and scenario';
  end if;
  return null;
end;
$$;

create trigger evaluation_sessions_validate
before insert on scaler.evaluation_sessions
for each row execute function scaler.validate_evaluation_session();

create trigger clean_sessions_validate
before insert on scaler.clean_sessions
for each row execute function scaler.validate_clean_session();

create trigger judgment_records_validate
before insert on scaler.judgment_records
for each row execute function scaler.validate_judgment_record();

create constraint trigger evaluation_sessions_require_complete
after insert on scaler.evaluation_sessions
deferrable initially deferred
for each row execute function scaler.require_two_complete_evaluation_sessions();

create trigger evaluation_sessions_reject_mutation
before update or delete on scaler.evaluation_sessions
for each row execute function scaler.reject_mutation();
create trigger clean_sessions_reject_mutation
before update or delete on scaler.clean_sessions
for each row execute function scaler.reject_mutation();
create trigger judgment_records_reject_mutation
before update or delete on scaler.judgment_records
for each row execute function scaler.reject_mutation();

alter table scaler.evaluation_sessions enable row level security;
alter table scaler.clean_sessions enable row level security;
alter table scaler.judgment_records enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.evaluation_sessions is 'Immutable blinded AC03 calibration sessions; the deferred gate requires two distinct valid ScenarioSetVersions.';
comment on table scaler.clean_sessions is 'One immutable context-reset transcript session per evaluator and EvaluationSession.';
comment on table scaler.judgment_records is 'Complete structured independent judgments with graph and source citations.';
