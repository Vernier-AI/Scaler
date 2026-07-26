set search_path = scaler, public, extensions;

begin;

create temporary table expected_alternative_decisions (
  ordinal integer primary key,
  stable_label text not null unique,
  graph_version_id uuid not null unique,
  decision_selection_id uuid not null unique,
  selection_kind text not null,
  selected_option_revision_refs uuid[] not null,
  governance_transition_id uuid not null unique,
  transition_target_ref text not null,
  approval_vote_id uuid not null unique,
  vote_rationale text not null,
  minority_rationale text not null
) on commit drop;

insert into expected_alternative_decisions values
  (1, 'A', 'a0000000-0000-0000-0000-000000000004', 'aa490000-0000-0000-0000-000000000001',
   'selected', array['aa480000-0000-0000-0000-000000000002'::uuid],
   'aa410000-0000-0000-0000-000000000001', 'DecisionSet:architecture-path:selection:A',
   'aa420000-0000-0000-0000-000000000001', 'Plan A revision 2 is the selected current path.',
   'Minority view: broad evidence ingestion should precede commitment.'),
  (2, 'B', 'a0000000-0000-0000-0000-000000000005', 'aa490000-0000-0000-0000-000000000002',
   'selected', array['aa480000-0000-0000-0000-000000000003'::uuid],
   'aa410000-0000-0000-0000-000000000002', 'DecisionSet:architecture-path:selection:B',
   'aa420000-0000-0000-0000-000000000002', 'Plan B is selected for this graph version.',
   'Minority view: blueprint-first remains useful for constraining ingestion.'),
  (3, 'A+B', 'a0000000-0000-0000-0000-000000000006', 'aa490000-0000-0000-0000-000000000003',
   'composed', array[
     'aa480000-0000-0000-0000-000000000002'::uuid,
     'aa480000-0000-0000-0000-000000000003'::uuid
   ],
   'aa410000-0000-0000-0000-000000000003', 'DecisionSet:architecture-path:composition:A+B',
   'aa420000-0000-0000-0000-000000000003', 'The exact A plus B composition is authorized.',
   'Minority rationale retained: neither exact revision should be silently absorbed by the composition.');

do $$
declare
  actual integer;
  mutation_blocked boolean;
begin
  select count(*) into actual
  from expected_alternative_decisions expected
  join scaler.decision_selections selection
    on selection.decision_selection_id = expected.decision_selection_id
   and selection.decision_set_id = 'aa460000-0000-0000-0000-000000000001'
   and selection.graph_version_id = expected.graph_version_id
   and selection.selection_kind = expected.selection_kind
   and selection.selected_option_revision_refs = expected.selected_option_revision_refs
   and selection.governance_transition_id = expected.governance_transition_id
   and selection.minority_rationale = expected.minority_rationale
  join scaler.governance_transitions transition
    on transition.transition_id = expected.governance_transition_id
   and transition.target_ref = expected.transition_target_ref
   and transition.operation_outcome = 'PASS'
  join scaler.approval_votes vote
    on vote.approval_vote_id = expected.approval_vote_id
   and vote.transition_id = expected.governance_transition_id
   and vote.outcome = 'approve'
   and vote.rationale = expected.vote_rationale;
  if actual <> 3 then
    raise exception 'A, B, and A+B exact decisions, transitions, votes, or minority rationales differ: % matched', actual;
  end if;

  if (select count(*) from scaler.decision_selections
      where decision_set_id = 'aa460000-0000-0000-0000-000000000001') <> 3
     or (select count(*) from scaler.approval_votes
         where transition_id = any(array[
           'aa410000-0000-0000-0000-000000000001'::uuid,
           'aa410000-0000-0000-0000-000000000002'::uuid,
           'aa410000-0000-0000-0000-000000000003'::uuid
         ])) <> 3 then
    raise exception 'alternative decision or approval-vote history contains missing or unexpected rows';
  end if;

  if (select count(*) from scaler.plan_options
      where decision_set_id = 'aa460000-0000-0000-0000-000000000001'
        and (stable_label, option_id) in (
          ('A', 'aa470000-0000-0000-0000-000000000001'::uuid),
          ('B', 'aa470000-0000-0000-0000-000000000002'::uuid)
        )) <> 2
     or (select count(*) from scaler.plan_option_revisions
         where option_revision_id = any(array[
           'aa480000-0000-0000-0000-000000000001'::uuid,
           'aa480000-0000-0000-0000-000000000002'::uuid,
           'aa480000-0000-0000-0000-000000000003'::uuid
         ])) <> 3 then
    raise exception 'A or B stable identity or append-only revision lineage was not preserved';
  end if;

  if exists (
    select 1
    from expected_alternative_decisions current_decision
    where jsonb_array_length(
      scaler.temporal_snapshot(current_decision.graph_version_id) -> 'selection_history'
    ) <> current_decision.ordinal
       or jsonb_array_length(
         scaler.temporal_snapshot(current_decision.graph_version_id) -> 'options'
       ) <> 2
  ) then
    raise exception 'historical GraphVersion contains an incomplete or unexpected alternative-selection history';
  end if;

  if exists (
    select 1
    from expected_alternative_decisions current_decision
    join expected_alternative_decisions prior_decision
      on prior_decision.ordinal <= current_decision.ordinal
    where not (
      scaler.temporal_snapshot(current_decision.graph_version_id) -> 'selection_history'
      @> jsonb_build_array(jsonb_build_object(
        'decision_selection_id', prior_decision.decision_selection_id,
        'selection_kind', prior_decision.selection_kind,
        'selected_option_revision_refs', to_jsonb(prior_decision.selected_option_revision_refs),
        'minority_rationale', prior_decision.minority_rationale
      ))
    )
  ) then
    raise exception 'a historical GraphVersion overwrote an earlier decision or minority rationale';
  end if;

  if exists (
    select 1
    from expected_alternative_decisions expected
    where not (
      scaler.temporal_snapshot(expected.graph_version_id) -> 'options'
      @> '[{"stable_label":"A","option_revision_id":"aa480000-0000-0000-0000-000000000002","revision":2},
           {"stable_label":"B","option_revision_id":"aa480000-0000-0000-0000-000000000003","revision":1}]'::jsonb
    )
  ) then
    raise exception 'a historical GraphVersion failed to preserve both A and B alternatives';
  end if;

  mutation_blocked := false;
  begin
    update scaler.decision_selections
    set minority_rationale = 'overwritten'
    where decision_selection_id = 'aa490000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'decision overwrite was not rejected'; end if;

  mutation_blocked := false;
  begin
    delete from scaler.decision_selections
    where decision_selection_id = 'aa490000-0000-0000-0000-000000000002';
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'decision deletion was not rejected'; end if;

  mutation_blocked := false;
  begin
    update scaler.approval_votes
    set rationale = 'overwritten'
    where approval_vote_id = 'aa420000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'approval vote overwrite was not rejected'; end if;

  mutation_blocked := false;
  begin
    delete from scaler.approval_votes
    where approval_vote_id = 'aa420000-0000-0000-0000-000000000002';
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'approval vote deletion was not rejected'; end if;

  mutation_blocked := false;
  begin
    update scaler.governance_transitions
    set rationale = 'overwritten'
    where transition_id = 'aa410000-0000-0000-0000-000000000003';
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'governance decision overwrite was not rejected'; end if;
end;
$$;

select
  'PASS' as ac04_sub_ac_2,
  count(*) as preserved_decisions,
  count(*) filter (where selection_kind = 'selected') as selections,
  count(*) filter (where selection_kind = 'composed') as compositions,
  count(*) filter (where btrim(minority_rationale) <> '') as preserved_minority_rationales
from expected_alternative_decisions;

rollback;
