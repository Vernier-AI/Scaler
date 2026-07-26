set search_path = scaler, public, extensions;

do $$
declare
  actual integer;
  decision_count_before integer;
  blocked boolean := false;
begin
  select count(*) into actual from scaler.identity_evolution_fixture_cases;
  if actual <> 6 then
    raise exception 'identity evolution registry contains % fixtures, expected every one of 6 GraphVersions', actual;
  end if;

  if exists (
    (select graph_version_id from scaler.graph_versions
     except
     select graph_version_id from scaler.identity_evolution_fixture_cases)
    union all
    (select graph_version_id from scaler.identity_evolution_fixture_cases
     except
     select graph_version_id from scaler.graph_versions)
  ) then
    raise exception 'identity evolution fixture GraphVersion identities are not exact';
  end if;

  select count(*) into actual
  from scaler.identity_evolution_fixture_cases fixture
  cross join lateral (select scaler.temporal_snapshot(fixture.graph_version_id) as snapshot) observed
  where observed.snapshot -> 'identity_map' = fixture.expected_identity_map
    and observed.snapshot -> 'aliases' = fixture.expected_alias_history
    and observed.snapshot -> 'resolution_history' = fixture.expected_resolution_history
    and fixture.expected_state_hash = encode(extensions.digest(convert_to(jsonb_build_object(
      'identity_map', observed.snapshot -> 'identity_map',
      'aliases', observed.snapshot -> 'aliases',
      'resolution_history', observed.snapshot -> 'resolution_history'
    )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 6 then
    raise exception 'only % of 6 GraphVersions reproduced the exact expected identity state', actual;
  end if;

  if (select expected_identity_map from scaler.identity_evolution_fixture_cases where ordinal = 3)
       is distinct from (select expected_identity_map from scaler.identity_evolution_fixture_cases where ordinal = 4)
     or (select expected_identity_map from scaler.identity_evolution_fixture_cases where ordinal = 4)
       = (select expected_identity_map from scaler.identity_evolution_fixture_cases where ordinal = 5)
     or (select expected_identity_map from scaler.identity_evolution_fixture_cases where ordinal = 3)
       is distinct from (select expected_identity_map from scaler.identity_evolution_fixture_cases where ordinal = 6) then
    raise exception 'split did not restore the exact pre-merge identity map';
  end if;

  if exists (
    select 1
    from scaler.merge_split_decisions decision
    left join scaler.actors resolver on resolver.actor_id = decision.decided_by_actor_id
    left join scaler.governance_transitions transition
      on transition.transition_id = decision.governance_transition_id
    where resolver.actor_kind is distinct from 'human'::scaler.actor_kind
       or transition.operation_outcome is distinct from 'PASS'::scaler.operation_outcome
       or transition.effective_at is distinct from decision.decided_at
       or not (decision.source_revision_refs <@ (
         select array_agg(source_revision_id) from scaler.source_revisions
       ))
  ) then
    raise exception 'an identity decision lacks human authority, effective governance, or source provenance';
  end if;

  if exists (
    select 1
    from scaler.alias_assertions alias
    where not exists (
      select 1
      from scaler.source_spans span
      where span.source_revision_id = alias.source_revision_id
        and span.source_span_id = any(alias.source_span_refs)
    )
  ) then
    raise exception 'an alias lacks a bounded span in its immutable SourceRevision';
  end if;

  select count(*) into decision_count_before from scaler.merge_split_decisions;
  begin
    insert into scaler.merge_split_decisions values (
      'aa520000-0000-0000-0000-000000000099',
      'aa500000-0000-0000-0000-000000000001',
      'merge',
      array['entity:customer-alpha', 'entity:customer-beta'],
      array['entity:customer-alpha'],
      '00000000-0000-0000-0000-000000000010',
      '2026-07-25T04:00:00Z',
      'Agent-authored merge must fail closed.',
      array['20000000-0000-0000-0000-000000000012'::uuid],
      'aa410000-0000-0000-0000-000000000005',
      'a0000000-0000-0000-0000-000000000006'
    );
  exception when others then
    blocked := true;
  end;
  if not blocked or (select count(*) from scaler.merge_split_decisions) <> decision_count_before then
    raise exception 'agent-authored identity decision was not rejected without side effects';
  end if;

  blocked := false;
  begin
    update scaler.identity_evolution_fixture_cases
    set expected_identity_map = '[]'::jsonb
    where ordinal = 5;
  exception when sqlstate '55000' then
    blocked := true;
  end;
  if not blocked then raise exception 'identity fixture accepted an overwrite'; end if;

  blocked := false;
  begin
    update scaler.graph_entity_identities
    set canonical_entity_ref = 'entity:customer-beta'
    where graph_version_id = 'a0000000-0000-0000-0000-000000000005'
      and entity_ref = 'entity:customer-beta';
  exception when sqlstate '55000' then
    blocked := true;
  end;
  if not blocked then raise exception 'historical identity map accepted an overwrite'; end if;

  blocked := false;
  begin
    delete from scaler.alias_assertions
    where alias_assertion_id = 'aa510000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    blocked := true;
  end;
  if not blocked then raise exception 'alias history accepted deletion'; end if;

  blocked := false;
  begin
    delete from scaler.merge_split_decisions
    where resolution_decision_id = 'aa520000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    blocked := true;
  end;
  if not blocked then raise exception 'merge history accepted deletion'; end if;
end;
$$;

select
  count(*) as graph_versions_verified,
  count(*) filter (where ordinal in (5, 6)) as reversible_transition_versions,
  (select count(*) from scaler.alias_assertions) as preserved_aliases,
  (select count(*) from scaler.merge_split_decisions) as preserved_resolution_decisions,
  bool_and(expected_state_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'identity_map', scaler.temporal_snapshot(graph_version_id) -> 'identity_map',
    'aliases', scaler.temporal_snapshot(graph_version_id) -> 'aliases',
    'resolution_history', scaler.temporal_snapshot(graph_version_id) -> 'resolution_history'
  )::text, 'UTF8'), 'sha256'), 'hex')) as exact_state_hashes
from scaler.identity_evolution_fixture_cases;
