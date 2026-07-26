set search_path = scaler, public, extensions;

do $$
declare
  actual integer;
  mutation_blocked boolean;
  invalid_revision_blocked boolean := false;
begin
  select count(*) into actual from scaler.temporal_evolution_fixture_cases;
  if actual <> 10 then
    raise exception 'temporal evolution registry contains % fixtures, expected exactly 10', actual;
  end if;

  select count(*) into actual
  from scaler.temporal_evolution_fixture_cases fixture
  where fixture.expected_fragment_hash = encode(
    extensions.digest(convert_to(fixture.expected_snapshot_fragment::text, 'UTF8'), 'sha256'), 'hex'
  )
    and scaler.temporal_snapshot(fixture.graph_version_id) @> fixture.expected_snapshot_fragment;
  if actual <> 10 then
    raise exception 'only % of 10 temporal snapshots reproduced their registered historical graph fragments', actual;
  end if;

  select count(*) into actual
  from scaler.graph_versions
  where parent_graph_version_id is null and trigger_type = 'genesis';
  if actual <> 1 then raise exception 'GraphVersion history must contain exactly one null-parent genesis'; end if;

  if exists (
    with recursive ancestry as (
      select graph_version_id, parent_graph_version_id, 1 as depth
      from scaler.graph_versions where parent_graph_version_id is null
      union all
      select child.graph_version_id, child.parent_graph_version_id, ancestry.depth + 1
      from scaler.graph_versions child
      join ancestry on child.parent_graph_version_id = ancestry.graph_version_id
    )
    select 1
    where (select count(*) from ancestry) <> (select count(*) from scaler.graph_versions)
  ) then raise exception 'one or more GraphVersions is not reachable from the sole genesis'; end if;

  select count(*) into actual
  from scaler.claim_revision_history
  where valid_to is null;
  if actual <> (select count(*) from scaler.claims) then
    raise exception 'ClaimRevision history does not expose exactly one null-valid_to current item per lineage';
  end if;

  if exists (
    select 1 from scaler.claim_revision_history current_revision
    join scaler.claim_revision_history other_revision
      on other_revision.claim_id = current_revision.claim_id
     and other_revision.claim_revision_id <> current_revision.claim_revision_id
     and tstzrange(current_revision.valid_from, current_revision.valid_to, '[)')
         && tstzrange(other_revision.valid_from, other_revision.valid_to, '[)')
  ) then raise exception 'ClaimRevision half-open validity intervals overlap'; end if;

  select count(*) into actual
  from scaler.relationship_assertion_history
  where valid_to is null;
  if actual <> (select count(distinct relationship_lineage_id) from scaler.relationship_assertions) then
    raise exception 'RelationshipAssertion history does not expose one current item per lineage';
  end if;

  if exists (
    select 1 from scaler.relationship_assertion_history current_assertion
    join scaler.relationship_assertion_history other_assertion
      on other_assertion.relationship_lineage_id = current_assertion.relationship_lineage_id
     and other_assertion.relationship_assertion_id <> current_assertion.relationship_assertion_id
     and tstzrange(current_assertion.valid_from, current_assertion.valid_to, '[)')
         && tstzrange(other_assertion.valid_from, other_assertion.valid_to, '[)')
  ) then raise exception 'RelationshipAssertion half-open validity intervals overlap'; end if;

  if (select valid_to from scaler.relationship_assertion_history where relationship_assertion_id = 'aa450000-0000-0000-0000-000000000001')
     is distinct from '2026-07-25T02:00:00Z'::timestamptz then
    raise exception 'RelationshipAssertion successor did not derive the prior half-open valid_to boundary';
  end if;

  select count(*) into actual
  from scaler.plan_option_revision_history
  where valid_to is null;
  if actual <> (select count(*) from scaler.plan_options) then
    raise exception 'PlanOptionRevision history does not expose exactly one null-valid_to current item per lineage';
  end if;

  if exists (
    select 1 from scaler.plan_option_revision_history current_revision
    join scaler.plan_option_revision_history other_revision
      on other_revision.option_id = current_revision.option_id
     and other_revision.option_revision_id <> current_revision.option_revision_id
     and tstzrange(current_revision.valid_from, current_revision.valid_to, '[)')
         && tstzrange(other_revision.valid_from, other_revision.valid_to, '[)')
  ) then raise exception 'PlanOptionRevision half-open validity intervals overlap'; end if;

  if (select valid_to from scaler.claim_revision_history where claim_revision_id = 'aa440000-0000-0000-0000-000000000001')
     is distinct from '2026-07-25T02:00:00Z'::timestamptz then
    raise exception 'ClaimRevision successor did not derive the prior half-open valid_to boundary';
  end if;

  if (select valid_to from scaler.plan_option_revision_history where option_revision_id = 'aa480000-0000-0000-0000-000000000001')
     is distinct from '2026-07-25T02:00:00Z'::timestamptz then
    raise exception 'PlanOptionRevision successor did not derive the prior half-open valid_to boundary';
  end if;

  begin
    insert into scaler.claim_revisions values (
      'aa440000-0000-0000-0000-000000000099', 'aa430000-0000-0000-0000-000000000001', 3,
      '{"statement":"invalid backdated revision"}', 'observed', 'candidate',
      array['20000000-0000-0000-0000-000000000001'::uuid], array['60000000-0000-0000-0000-000000000001'::uuid],
      '2026-07-25T00:03:01Z', '2026-07-25T01:30:00Z', '00000000-0000-0000-0000-000000000003',
      'aa440000-0000-0000-0000-000000000002'
    );
  exception when others then
    invalid_revision_blocked := true;
  end;
  if not invalid_revision_blocked then raise exception 'backdated ClaimRevision was not rejected'; end if;

  mutation_blocked := false;
  begin update scaler.source_revisions set captured_at = captured_at + interval '1 second' where source_revision_id = '20000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true; end;
  if not mutation_blocked then raise exception 'SourceRevision append-only guard did not reject overwrite'; end if;

  mutation_blocked := false;
  begin update scaler.claim_revisions set content = '{"overwritten":true}' where claim_revision_id = 'aa440000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true; end;
  if not mutation_blocked then raise exception 'ClaimRevision append-only guard did not reject overwrite'; end if;

  mutation_blocked := false;
  begin update scaler.plan_option_revisions set thesis = 'overwritten' where option_revision_id = 'aa480000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true; end;
  if not mutation_blocked then raise exception 'PlanOptionRevision append-only guard did not reject overwrite'; end if;

  mutation_blocked := false;
  begin update scaler.decision_selections set minority_rationale = 'overwritten' where decision_selection_id = 'aa490000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true; end;
  if not mutation_blocked then raise exception 'decision append-only guard did not reject overwrite'; end if;

  mutation_blocked := false;
  begin update scaler.approval_votes set rationale = 'overwritten' where approval_vote_id = 'aa420000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then mutation_blocked := true; end;
  if not mutation_blocked then raise exception 'ApprovalVote append-only guard did not reject overwrite'; end if;

  if (select count(*) from scaler.plan_options where decision_set_id = 'aa460000-0000-0000-0000-000000000001') <> 2
     or (select count(*) from scaler.plan_option_revisions) <> 3
     or (select count(*) from scaler.decision_selections) <> 3
     or exists (select 1 from scaler.decision_selections where btrim(minority_rationale) = '') then
    raise exception 'A, B, and A+B history did not retain every option revision, selection, and minority rationale';
  end if;

  if (select selected_option_revision_refs from scaler.decision_selections where decision_selection_id = 'aa490000-0000-0000-0000-000000000003')
     is distinct from array['aa480000-0000-0000-0000-000000000002'::uuid, 'aa480000-0000-0000-0000-000000000003'::uuid] then
    raise exception 'A+B composition does not retain its exact A and B revision identities';
  end if;

  if (select count(*) from scaler.alias_assertions) <> 2
     or (select count(*) from scaler.merge_split_decisions where operation = 'merge') <> 1
     or (select count(*) from scaler.merge_split_decisions where operation = 'split') <> 1
     or (select count(*) from scaler.graph_entity_identities where graph_version_id in (
       'a0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000004',
       'a0000000-0000-0000-0000-000000000005', 'a0000000-0000-0000-0000-000000000006'
     )) <> 8 then
    raise exception 'alias, merge/split, or historical identity map is incomplete';
  end if;
end;
$$;

select
  count(*) as temporal_fixtures,
  count(*) filter (where scaler.temporal_snapshot(graph_version_id) @> expected_snapshot_fragment) as reproduced_snapshots,
  (select count(*) from scaler.graph_versions where parent_graph_version_id is null) as genesis_versions,
  (select count(*) from scaler.decision_selections) as retained_decisions,
  (select count(*) from scaler.merge_split_decisions) as reversible_identity_decisions
from scaler.temporal_evolution_fixture_cases;
