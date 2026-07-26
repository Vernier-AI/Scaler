set search_path = scaler, public, extensions;

begin;

do $$
declare
  actual integer;
begin
  select count(*) into actual from scaler.evaluation_sessions
  where purpose = 'calibration' and blinded and status = 'completed';
  if actual <> 2 then raise exception 'expected exactly two completed blinded calibration sessions, got %', actual; end if;

  select count(distinct scenario_set_version_id) into actual from scaler.evaluation_sessions;
  if actual <> 2 then raise exception 'the two sessions must use distinct valid ScenarioSetVersions'; end if;

  select count(*) into actual
  from scaler.evaluation_sessions evaluation
  join scaler.scenario_set_versions scenario_set using (scenario_set_version_id)
  join scaler.evaluation_policy_versions policy using (evaluation_policy_version_id)
  where evaluation.scenario_set_version_id = any(policy.scenario_set_version_refs)
    and evaluation.blueprint_version_id = scenario_set.blueprint_version_id
    and evaluation.blueprint_version_id = policy.blueprint_version_id
    and evaluation.decision_taxonomy_version_id = scenario_set.decision_taxonomy_version_id
    and evaluation.decision_taxonomy_version_id = policy.decision_taxonomy_version_id
    and scenario_set.preregistered_at <= evaluation.started_at
    and evaluation.completed_at < scenario_set.sealed_until;
  if actual <> 2 then raise exception 'both EvaluationSessions must bind valid preregistered version bundles'; end if;

  select count(*) into actual from scaler.clean_sessions;
  if actual <> 8 then raise exception 'expected four clean sessions per EvaluationSession, got %', actual; end if;

  select count(*) into actual from (
    select evaluation_session_id
    from scaler.clean_sessions
    group by evaluation_session_id
    having count(*) = 4 and count(distinct evaluator_actor_id) = 4
  ) complete_clean_sets;
  if actual <> 2 then raise exception 'each EvaluationSession requires four distinct evaluator clean sessions'; end if;

  select count(*) into actual from (
    select evaluation.evaluation_session_id
    from scaler.evaluation_sessions evaluation
    cross join lateral unnest(evaluation.participant_actor_ids) participant(actor_id)
    join scaler.actors actor using (actor_id)
    group by evaluation.evaluation_session_id
    having array_agg(
      case
        when actor.actor_kind = 'agent' and actor.human_sponsor_actor_id is not null
          then 'authorized_agent'
        else actor.actor_role
      end
      order by case
        when actor.actor_kind = 'agent' and actor.human_sponsor_actor_id is not null
          then 'authorized_agent'
        else actor.actor_role
      end
    ) = array['authorized_agent', 'ceo', 'cto', 'security_lead']::text[]
  ) required_role_sets;
  if actual <> 2 then raise exception 'each EvaluationSession requires CEO, CTO, security lead, and one authorized agent'; end if;

  select count(*) into actual from scaler.judgment_records;
  if actual <> 192 then raise exception 'expected 192 total independent judgments, got %', actual; end if;

  select count(*) into actual from (
    select evaluation_session_id
    from scaler.judgment_records
    group by evaluation_session_id
    having count(*) = 96
      and count(distinct scenario_id) = 24
      and count(distinct evaluator_actor_id) = 4
  ) complete_judgment_sets;
  if actual <> 2 then raise exception 'each session must contain exactly 96 independent judgments from four required actors'; end if;

  select count(*) into actual
  from scaler.judgment_records judgment
  join scaler.evaluation_sessions evaluation using (evaluation_session_id)
  join scaler.clean_sessions clean using (clean_session_id, evaluation_session_id)
  join scaler.scenarios scenario
    on scenario.scenario_id = judgment.scenario_id
   and scenario.scenario_set_version_id = evaluation.scenario_set_version_id
  join scaler.decision_taxonomy_versions taxonomy
    on taxonomy.decision_taxonomy_version_id = evaluation.decision_taxonomy_version_id
  where judgment.evaluator_actor_id = clean.evaluator_actor_id
    and judgment.graph_version_id = evaluation.graph_version_id
    and btrim(judgment.rationale) <> ''
    and judgment.uncertainty in ('low', 'medium', 'high')
    and cardinality(judgment.cited_edge_refs) > 0
    and cardinality(judgment.cited_source_revision_refs) > 0
    and judgment.decision_class = any(scenario.allowed_decision_classes)
    and taxonomy.escalation_paths ->> judgment.decision_class = judgment.escalation_path
    and not exists (
      select 1 from unnest(judgment.cited_source_revision_refs) source_ref(source_revision_id)
      left join scaler.source_revisions source_revision using (source_revision_id)
      where source_revision.source_revision_id is null
    );
  if actual <> 192 then raise exception 'all 192 judgments require complete structured fields and valid source citations'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  evaluation scaler.evaluation_sessions%rowtype;
begin
  select * into strict evaluation from scaler.evaluation_sessions order by evaluation_session_id limit 1;
  begin
    evaluation.evaluation_session_id := 'e3100000-0000-0000-0000-000000000099';
    evaluation.scenario_set_version_id := 'e3000000-0000-0000-0000-000000000012';
    evaluation.result_artifact_id := 'f3000000-0000-0000-0000-000000000010';
    evaluation.result_manifest_hash := repeat('9', 64);
    evaluation.blinded := false;
    insert into scaler.evaluation_sessions select evaluation.*;
  exception when check_violation then
    rejected := true;
  end;
  if not rejected then raise exception 'an unblinded EvaluationSession was accepted'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  template scaler.judgment_records%rowtype;
begin
  select * into strict template from scaler.judgment_records order by judgment_record_id limit 1;
  begin
    template.judgment_record_id := 'e3300000-0000-0000-0000-000000000999';
    template.rationale := '';
    insert into scaler.judgment_records select template.*;
  exception when check_violation then
    rejected := true;
  end;
  if not rejected then raise exception 'a JudgmentRecord with an incomplete structured rationale was accepted'; end if;
end;
$$;

do $$
declare
  rejected boolean := false;
  template scaler.judgment_records%rowtype;
begin
  select * into strict template from scaler.judgment_records order by judgment_record_id limit 1;
  begin
    template.judgment_record_id := 'e3300000-0000-0000-0000-000000000998';
    select clean_session_id into template.clean_session_id
    from scaler.clean_sessions
    where evaluation_session_id = template.evaluation_session_id
      and evaluator_actor_id <> template.evaluator_actor_id
    order by clean_session_id limit 1;
    insert into scaler.judgment_records select template.*;
  exception when others then
    if sqlerrm not like '%must bind one evaluator clean session%' then raise; end if;
    rejected := true;
  end;
  if not rejected then raise exception 'a cross-evaluator JudgmentRecord was accepted'; end if;
end;
$$;

do $$
declare
  mutation_rejections integer := 0;
begin
  begin update scaler.evaluation_sessions set purpose = purpose; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin delete from scaler.evaluation_sessions; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin update scaler.clean_sessions set status = status; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin delete from scaler.clean_sessions; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin update scaler.judgment_records set rationale = rationale; exception when others then mutation_rejections := mutation_rejections + 1; end;
  begin delete from scaler.judgment_records; exception when others then mutation_rejections := mutation_rejections + 1; end;
  if mutation_rejections <> 6 then raise exception 'expected six append-only mutation rejections, got %', mutation_rejections; end if;
end;
$$;

select
  'PASS' as ac03_sub_ac_3_2_2,
  (select count(*) from scaler.evaluation_sessions) as blinded_sessions,
  (select count(distinct scenario_set_version_id) from scaler.evaluation_sessions) as distinct_scenario_sets,
  (select count(*) from scaler.clean_sessions) as clean_sessions,
  (select count(*) from scaler.judgment_records) as independent_judgments;

rollback;
