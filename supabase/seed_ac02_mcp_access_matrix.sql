set search_path = scaler, public, extensions;

begin;

insert into scaler.governance_transitions values (
  'a2300000-0000-0000-0000-000000000002', 'PolicyVersion:ac02-mcp-access-v1', 'candidate', 'approved',
  '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000003',
  'a2300000-0000-0000-0000-000000000001', '2026-07-25T02:50:00Z', '2026-07-25T02:51:00Z',
  'Human approval of the AC02.2 capability access policy and immutable fixture corpus.', 'PASS'
);

insert into scaler.approval_votes values
  ('a2300000-0000-0000-0000-000000000003', 'a2300000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000001', 'ceo', 'approve', array['ceo'],
   '2026-07-25T02:50:30Z', 'The access policy preserves human approval authority.'),
  ('a2300000-0000-0000-0000-000000000004', 'a2300000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-000000000002', 'cto', 'approve', array['cto'],
   '2026-07-25T02:50:35Z', 'The access policy fails closed before retrieval.');

create temporary table ac02_mcp_expected (
  ordinal integer primary key,
  fixture_case_id uuid not null unique,
  stable_key text not null unique,
  mcp_capability scaler.mcp_capability not null,
  grant_state scaler.mcp_fixture_grant_state not null,
  actor_id uuid not null,
  actor_kind scaler.actor_kind not null,
  expected_decision scaler.access_decision_outcome not null,
  expected_grant_row_count integer not null,
  expected_returned_row_count integer not null,
  expected_reason_codes text[] not null,
  expected_case_hash text not null
) on commit drop;

insert into ac02_mcp_expected
select
  row_number() over (order by capability.ordinal, grant_state.ordinal, actor.ordinal),
  scaler.fixture_uuid('ac02.2:' || capability.value || ':' || grant_state.value || ':' || actor.kind),
  capability.value || ':' || grant_state.value || ':' || actor.kind,
  capability.value::scaler.mcp_capability,
  grant_state.value::scaler.mcp_fixture_grant_state,
  actor.actor_id,
  actor.kind::scaler.actor_kind,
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

insert into scaler.mcp_access_fixture_manifests
select
  'a2400000-0000-0000-0000-000000000001', 'AC02.2', 'ac02-mcp-access-v1',
  array_agg(fixture_case_id order by ordinal),
  '{"capabilities":5,"grant_states":4,"actor_kinds":2}',
  encode(extensions.digest(convert_to(
    string_agg(stable_key || ':' || expected_case_hash, E'\n' order by stable_key),
    'UTF8'), 'sha256'), 'hex'),
  '2026-07-25T02:52:00Z', 'a2300000-0000-0000-0000-000000000002'
from ac02_mcp_expected;

insert into scaler.mcp_access_fixture_cases
select
  fixture_case_id, 'a2400000-0000-0000-0000-000000000001', stable_key,
  mcp_capability, grant_state, actor_id, actor_kind, '2026-07-25T03:00:00Z',
  expected_decision, expected_grant_row_count, expected_returned_row_count,
  expected_reason_codes, expected_case_hash
from ac02_mcp_expected;

insert into scaler.capability_grants
select
  scaler.fixture_uuid('grant:' || fixture_case_id::text), actor_id, mcp_capability,
  jsonb_build_object('graph_version_id', 'a0000000-0000-0000-0000-000000000002'),
  'approved_current',
  case grant_state
    when 'expired' then '2026-07-25T01:00:00Z'::timestamptz
    when 'future' then '2026-07-25T05:00:00Z'::timestamptz
    else '2026-07-25T02:00:00Z'::timestamptz
  end,
  case grant_state
    when 'expired' then '2026-07-25T02:00:00Z'::timestamptz
    when 'future' then '2026-07-25T06:00:00Z'::timestamptz
    else '2026-07-25T04:00:00Z'::timestamptz
  end,
  'a2300000-0000-0000-0000-000000000001',
  'a2300000-0000-0000-0000-000000000002',
  case when grant_state = 'revoked' then 'revoked'::scaler.capability_grant_status else 'active' end
from ac02_mcp_expected
where not (mcp_capability = 'approve' and actor_kind = 'agent');

insert into scaler.capability_grant_attempts values (
  scaler.fixture_uuid('grant-attempt:agent:approve:active'),
  '00000000-0000-0000-0000-000000000010', 'approve',
  '2026-07-25T02:00:00Z', '2026-07-25T04:00:00Z', '2026-07-25T02:55:00Z',
  'BLOCK', array['agent_approve_prohibited']
);

select scaler.execute_mcp_access_fixture_case(fixture_case_id)
from ac02_mcp_expected
order by ordinal;

commit;
