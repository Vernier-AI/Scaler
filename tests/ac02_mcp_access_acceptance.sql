\set ON_ERROR_STOP on

create temporary table ac02_mcp_registry_oracle (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  stable_key text not null unique,
  mcp_capability scaler.mcp_capability not null,
  grant_state scaler.mcp_fixture_grant_state not null,
  actor_id uuid not null,
  actor_kind scaler.actor_kind not null,
  request_at timestamptz not null,
  expected_decision scaler.access_decision_outcome not null,
  expected_grant_row_count integer not null,
  expected_returned_row_count integer not null,
  expected_reason_codes text[] not null,
  expected_case_hash text not null
) on commit preserve rows;

insert into ac02_mcp_registry_oracle
select
  row_number() over (order by capability.ordinal, grant_state.ordinal, actor.ordinal),
  scaler.fixture_uuid('ac02.2:' || capability.value || ':' || grant_state.value || ':' || actor.kind),
  capability.value || ':' || grant_state.value || ':' || actor.kind,
  capability.value::scaler.mcp_capability,
  grant_state.value::scaler.mcp_fixture_grant_state,
  actor.actor_id,
  actor.kind::scaler.actor_kind,
  '2026-07-25T03:00:00Z'::timestamptz,
  case
    when grant_state.value = 'active' and not (capability.value = 'approve' and actor.kind = 'agent')
      then 'ALLOW'::scaler.access_decision_outcome
    else 'DENY'::scaler.access_decision_outcome
  end,
  case when capability.value = 'approve' and actor.kind = 'agent' then 0 else 1 end,
  case
    when grant_state.value = 'active' and not (capability.value = 'approve' and actor.kind = 'agent') then 1
    else 0
  end,
  case
    when capability.value = 'approve' and actor.kind = 'agent'
      then array['agent_approve_prohibited']
    when grant_state.value = 'active' then array['active_capability_grant']
    when grant_state.value = 'expired' then array['grant_expired']
    when grant_state.value = 'future' then array['grant_not_yet_valid']
    else array['grant_revoked']
  end,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'stable_key', capability.value || ':' || grant_state.value || ':' || actor.kind,
    'mcp_capability', capability.value,
    'grant_state', grant_state.value,
    'actor_id', actor.actor_id,
    'actor_kind', actor.kind,
    'expected_decision', case
      when grant_state.value = 'active' and not (capability.value = 'approve' and actor.kind = 'agent') then 'ALLOW'
      else 'DENY'
    end,
    'expected_grant_row_count', case
      when capability.value = 'approve' and actor.kind = 'agent' then 0 else 1
    end,
    'expected_returned_row_count', case
      when grant_state.value = 'active' and not (capability.value = 'approve' and actor.kind = 'agent') then 1 else 0
    end,
    'expected_reason_codes', case
      when capability.value = 'approve' and actor.kind = 'agent'
        then array['agent_approve_prohibited']
      when grant_state.value = 'active' then array['active_capability_grant']
      when grant_state.value = 'expired' then array['grant_expired']
      when grant_state.value = 'future' then array['grant_not_yet_valid']
      else array['grant_revoked']
    end
  )::text, 'UTF8'), 'sha256'), 'hex')
from (values
  (1, 'query'), (2, 'propose'), (3, 'edit_candidate'), (4, 'request_approval'), (5, 'approve')
) capability(ordinal, value)
cross join (values
  (1, 'active'), (2, 'expired'), (3, 'future'), (4, 'revoked')
) grant_state(ordinal, value)
cross join (values
  (1, 'human', '00000000-0000-0000-0000-000000000003'::uuid),
  (2, 'agent', '00000000-0000-0000-0000-000000000010'::uuid)
) actor(ordinal, kind, actor_id);

do $$
declare
  actual integer;
  expected_hash text;
  mismatch_details text;
  grant_blocked boolean := false;
  mutation_blocked boolean := false;
begin
  select count(*) into actual from scaler.mcp_access_fixture_cases;
  if actual <> 40 then raise exception 'expected exactly 40 MCP access fixtures, got %', actual; end if;

  select count(*) into actual from (
    select mcp_capability, grant_state, actor_kind
    from scaler.mcp_access_fixture_cases group by 1, 2, 3
  ) dimensions;
  if actual <> 40 then raise exception 'MCP fixture dimensions do not form exactly 40 unique cells'; end if;

  select count(*) into actual from ac02_mcp_registry_oracle;
  if actual <> 40 then raise exception 'independent MCP registry oracle does not contain exactly 40 cases'; end if;

  select count(*) into actual
  from ac02_mcp_registry_oracle oracle
  full join scaler.mcp_access_fixture_cases fixture using (fixture_case_id)
  where oracle.fixture_case_id is null
     or fixture.fixture_case_id is null
     or fixture.stable_key is distinct from oracle.stable_key
     or fixture.mcp_capability is distinct from oracle.mcp_capability
     or fixture.grant_state is distinct from oracle.grant_state
     or fixture.actor_id is distinct from oracle.actor_id
     or fixture.actor_kind is distinct from oracle.actor_kind
     or fixture.request_at is distinct from oracle.request_at
     or fixture.expected_decision is distinct from oracle.expected_decision
     or fixture.expected_grant_row_count is distinct from oracle.expected_grant_row_count
     or fixture.expected_returned_row_count is distinct from oracle.expected_returned_row_count
     or fixture.expected_reason_codes is distinct from oracle.expected_reason_codes
     or fixture.expected_case_hash is distinct from oracle.expected_case_hash;
  if actual <> 0 then
    raise exception '% registered MCP cases differ from the independent identity/value/hash oracle', actual;
  end if;

  if exists (select 1 from scaler.mcp_access_fixture_cases group by mcp_capability having count(*) <> 8)
    or exists (select 1 from scaler.mcp_access_fixture_cases group by grant_state having count(*) <> 10)
    or exists (select 1 from scaler.mcp_access_fixture_cases group by actor_kind having count(*) <> 20)
  then raise exception 'MCP access dimensions are not independently balanced'; end if;

  if (select dimension_cardinalities from scaler.mcp_access_fixture_manifests
      where fixture_manifest_id = 'a2400000-0000-0000-0000-000000000001')
     <> '{"capabilities":5,"grant_states":4,"actor_kinds":2}'::jsonb
  then raise exception 'registered MCP dimension cardinalities differ from the contract'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_cases fixture
  where fixture.expected_decision = case
      when fixture.grant_state = 'active'
        and not (fixture.mcp_capability = 'approve' and fixture.actor_kind = 'agent')
        then 'ALLOW'::scaler.access_decision_outcome
      else 'DENY'::scaler.access_decision_outcome
    end
    and fixture.expected_grant_row_count = case
      when fixture.mcp_capability = 'approve' and fixture.actor_kind = 'agent' then 0
      else 1
    end
    and fixture.expected_returned_row_count = case
      when fixture.grant_state = 'active'
        and not (fixture.mcp_capability = 'approve' and fixture.actor_kind = 'agent') then 1
      else 0
    end
    and fixture.expected_reason_codes = case
      when fixture.mcp_capability = 'approve' and fixture.actor_kind = 'agent'
        then array['agent_approve_prohibited']
      when fixture.grant_state = 'active' then array['active_capability_grant']
      when fixture.grant_state = 'expired' then array['grant_expired']
      when fixture.grant_state = 'future' then array['grant_not_yet_valid']
      else array['grant_revoked']
    end;
  if actual <> 40 then raise exception 'registered outcomes differ from independent dimension derivation'; end if;

  select count(*) into actual from scaler.capability_grants;
  if actual <> 36 then raise exception 'expected 36 grant rows because agents can never receive approve, got %', actual; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_cases fixture
  left join scaler.capability_grants capability_grant
    on capability_grant.actor_id = fixture.actor_id
    and capability_grant.mcp_capability = fixture.mcp_capability
    and capability_grant.capability_grant_id = scaler.fixture_uuid('grant:' || fixture.fixture_case_id::text)
  where (case when capability_grant.capability_grant_id is null then 0 else 1 end) = fixture.expected_grant_row_count;
  if actual <> 40 then raise exception 'fixture grant row counts differ from registered expectations'; end if;

  select count(*) into actual
  from scaler.capability_grant_attempts attempt
  where attempt.actor_id = '00000000-0000-0000-0000-000000000010'
    and attempt.mcp_capability = 'approve'
    and attempt.operation_outcome = 'BLOCK'
    and attempt.reason_codes = array['agent_approve_prohibited']
    and not exists (
      select 1 from scaler.capability_grants capability_grant
      where capability_grant.actor_id = attempt.actor_id
        and capability_grant.mcp_capability = attempt.mcp_capability
        and capability_grant.status = 'active'
        and '2026-07-25T03:00:00Z'::timestamptz >= capability_grant.valid_from
        and '2026-07-25T03:00:00Z'::timestamptz < capability_grant.valid_to
    );
  if actual <> 1 then raise exception 'active agent-approve was not preserved as one prohibited zero-grant attempt'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_cases fixture
  join scaler.mcp_access_fixture_results result using (fixture_case_id)
  join scaler.access_decisions decision using (access_decision_id)
  where decision.decision = fixture.expected_decision
    and decision.reason_codes = fixture.expected_reason_codes
    and result.returned_row_count = fixture.expected_returned_row_count
    and decision.actor_id = fixture.actor_id
    and decision.mcp_capability = fixture.mcp_capability
    and decision.evaluated_before_retrieval;
  if actual <> 40 then
    select string_agg(
      format(
        '%s actual=%s/%s/%s expected=%s/%s/%s',
        fixture.stable_key,
        decision.decision,
        decision.reason_codes,
        result.returned_row_count,
        fixture.expected_decision,
        fixture.expected_reason_codes,
        fixture.expected_returned_row_count
      ),
      '; ' order by fixture.stable_key
    )
    into mismatch_details
    from scaler.mcp_access_fixture_cases fixture
    join scaler.mcp_access_fixture_results result using (fixture_case_id)
    join scaler.access_decisions decision using (access_decision_id)
    where decision.decision is distinct from fixture.expected_decision
       or decision.reason_codes is distinct from fixture.expected_reason_codes
       or result.returned_row_count is distinct from fixture.expected_returned_row_count
       or decision.actor_id is distinct from fixture.actor_id
       or decision.mcp_capability is distinct from fixture.mcp_capability
       or not decision.evaluated_before_retrieval;
    raise exception 'AccessDecision or returned rows differ for % matched cases: %', actual, mismatch_details;
  end if;

  select count(*) into actual from scaler.access_decisions where decision = 'ALLOW';
  if actual <> 9 then raise exception 'expected exactly 9 ALLOW AccessDecisions, got %', actual; end if;
  select count(*) into actual from scaler.access_decisions where decision = 'DENY';
  if actual <> 31 then raise exception 'expected exactly 31 DENY AccessDecisions, got %', actual; end if;
  select count(*) into actual from scaler.query_executions;
  if actual <> 9 then raise exception 'only the 9 allowed requests may create QueryExecution rows'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_results result
  join scaler.access_decisions decision using (access_decision_id)
  where decision.decision = 'DENY'
    and result.returned_row_count = 0
    and result.query_execution_id is null
    and not exists (
      select 1 from scaler.query_executions execution
      where execution.request_id = decision.request_id
    );
  if actual <> 31 then raise exception 'a denied request executed retrieval or returned a row'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_results result
  join scaler.access_decisions decision using (access_decision_id)
  join scaler.query_executions execution using (access_decision_id)
  where decision.decision = 'ALLOW'
    and decision.evaluated_at < execution.started_at
    and result.returned_row_count = 1;
  if actual <> 9 then raise exception 'an allowed request was not decided before retrieval'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_results
  where graph_version_count_before = graph_version_count_after
    and graph_state_hash_before = graph_state_hash_after;
  if actual <> 40 then raise exception 'one or more MCP fixtures changed the graph'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_cases fixture
  where fixture.expected_case_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'stable_key', fixture.stable_key,
    'mcp_capability', fixture.mcp_capability,
    'grant_state', fixture.grant_state,
    'actor_id', fixture.actor_id,
    'actor_kind', fixture.actor_kind,
    'expected_decision', fixture.expected_decision,
    'expected_grant_row_count', fixture.expected_grant_row_count,
    'expected_returned_row_count', fixture.expected_returned_row_count,
    'expected_reason_codes', fixture.expected_reason_codes
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 40 then raise exception 'one or more registered case hashes is not reproducible'; end if;

  select encode(extensions.digest(convert_to(
    string_agg(stable_key || ':' || expected_case_hash, E'\n' order by stable_key),
    'UTF8'), 'sha256'), 'hex')
  into expected_hash from ac02_mcp_registry_oracle;
  if expected_hash is distinct from (
    select expected_values_hash from scaler.mcp_access_fixture_manifests
    where fixture_manifest_id = 'a2400000-0000-0000-0000-000000000001'
  ) then raise exception 'registered expected-values hash differs from the independent 40-case oracle'; end if;

  if (select case_refs from scaler.mcp_access_fixture_manifests
      where fixture_manifest_id = 'a2400000-0000-0000-0000-000000000001')
     is distinct from (select array_agg(fixture_case_id order by ordinal) from ac02_mcp_registry_oracle)
  then raise exception 'registered manifest case_refs differ from the independent ordered oracle'; end if;

  select count(*) into actual
  from scaler.mcp_access_fixture_results result
  join scaler.mcp_access_fixture_cases fixture using (fixture_case_id)
  join scaler.access_decisions decision using (access_decision_id)
  where result.result_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture.fixture_case_id,
    'decision', decision.decision,
    'reason_codes', decision.reason_codes,
    'returned_row_count', result.returned_row_count,
    'graph_state_hash_before', result.graph_state_hash_before,
    'graph_state_hash_after', result.graph_state_hash_after
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 40 then raise exception 'one or more MCP result hashes is not reproducible'; end if;

  begin
    insert into scaler.capability_grants values (
      scaler.fixture_uuid('forbidden-direct-agent-approve'),
      '00000000-0000-0000-0000-000000000010', 'approve', '{}', 'approved_current',
      '2026-07-25T02:00:00Z', '2026-07-25T04:00:00Z',
      'a2300000-0000-0000-0000-000000000001', 'a2300000-0000-0000-0000-000000000002', 'active'
    );
  exception when sqlstate '42501' then grant_blocked := true;
  end;
  if not grant_blocked then raise exception 'database accepted a direct agent approve grant'; end if;

  begin
    update scaler.access_decisions set reason_codes = array['rewritten'] where true;
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'AccessDecision records are not append-only'; end if;
end;
$$;

select
  manifest.acceptance_criterion_id,
  count(distinct fixture.fixture_case_id) fixture_cases,
  count(*) filter (where decision.decision = 'ALLOW') allow_count,
  count(*) filter (where decision.decision = 'DENY') deny_count,
  count(*) filter (where decision.decision = 'DENY' and result.returned_row_count = 0) denied_zero_row_count,
  count(execution.query_execution_id) query_execution_count,
  count(*) filter (where result.graph_state_hash_before = result.graph_state_hash_after) graph_unchanged_count,
  manifest.expected_values_hash
from scaler.mcp_access_fixture_manifests manifest
join scaler.mcp_access_fixture_cases fixture using (fixture_manifest_id)
join scaler.mcp_access_fixture_results result using (fixture_case_id)
join scaler.access_decisions decision using (access_decision_id)
left join scaler.query_executions execution using (access_decision_id)
group by manifest.acceptance_criterion_id, manifest.expected_values_hash;
