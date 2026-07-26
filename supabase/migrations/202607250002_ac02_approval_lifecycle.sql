create type scaler.approval_overlay_state as enum ('none', 'risk', 'domain', 'risk_and_domain');
create type scaler.approval_decision_outcome as enum ('ALLOW', 'DENY');
create type scaler.approval_fixture_mode as enum ('complete', 'first_actor_omitted');

create table scaler.approval_decision_table (
  approval_rule_id uuid primary key,
  policy_version_id uuid not null,
  rule_order integer not null check (rule_order > 0),
  dimension text not null check (dimension in ('base', 'confidentiality', 'edit_restriction', 'legal', 'security', 'finance')),
  importance_band text,
  overlay_state scaler.approval_overlay_state,
  requirement_key text not null,
  actor_selector text not null check (actor_selector in ('owner', 'cross_representative', 'ceo', 'cto', 'domain_reviewer')),
  unique (policy_version_id, rule_order),
  check ((dimension = 'base') = (importance_band is not null)),
  check ((dimension in ('legal', 'security', 'finance')) = (overlay_state is not null))
);

create table scaler.approval_matrix_fixture_manifests (
  fixture_manifest_id uuid primary key,
  acceptance_criterion_id text not null check (acceptance_criterion_id = 'AC02.1'),
  version text not null unique,
  configuration_count integer not null check (configuration_count = 3840),
  decision_count integer not null check (decision_count = 7680),
  dimension_cardinalities jsonb not null,
  expected_values_hash text not null check (expected_values_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz not null,
  policy_version_id uuid not null,
  approved_transition_id uuid not null references scaler.governance_transitions (transition_id)
);

create table scaler.approval_matrix_fixture_cases (
  fixture_case_id uuid primary key,
  fixture_manifest_id uuid not null references scaler.approval_matrix_fixture_manifests (fixture_manifest_id),
  stable_key text not null unique,
  importance integer not null check (importance between 30 and 100),
  importance_band text not null check (importance_band in ('reference', 'operational', 'core', 'major', 'critical')),
  owner_actor_id uuid not null references scaler.actors (actor_id),
  owner_kind text not null check (owner_kind in ('owner', 'ceo', 'cto')),
  confidentiality_active boolean not null,
  edit_restriction_active boolean not null,
  legal_state scaler.approval_overlay_state not null,
  security_state scaler.approval_overlay_state not null,
  finance_state scaler.approval_overlay_state not null,
  expected_requirement_keys text[] not null,
  expected_required_actor_ids uuid[] not null,
  expected_actor_requirement_map jsonb not null,
  expected_omitted_actor_id uuid not null references scaler.actors (actor_id),
  expected_snapshot_hash text not null check (expected_snapshot_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.approval_targets (
  approval_target_id uuid primary key,
  fixture_case_id uuid not null references scaler.approval_matrix_fixture_cases (fixture_case_id),
  fixture_mode scaler.approval_fixture_mode not null,
  governance_status scaler.governance_status not null,
  unique (fixture_case_id, fixture_mode)
);

create table scaler.approval_requirement_snapshots (
  approval_requirement_snapshot_id uuid primary key,
  transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  evaluated_at timestamptz not null,
  importance_band text not null,
  active_risk_keys text[] not null,
  active_domain_scopes text[] not null,
  requirement_keys text[] not null,
  eligible_actor_sets jsonb not null,
  actor_requirement_map jsonb not null,
  distinctness_rules jsonb not null,
  policy_version_id uuid not null,
  snapshot_hash text not null check (snapshot_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.approval_matrix_decisions (
  approval_matrix_decision_id uuid primary key,
  fixture_case_id uuid not null references scaler.approval_matrix_fixture_cases (fixture_case_id),
  fixture_mode scaler.approval_fixture_mode not null,
  transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  approval_requirement_snapshot_id uuid not null unique references scaler.approval_requirement_snapshots (approval_requirement_snapshot_id),
  omitted_actor_id uuid references scaler.actors (actor_id),
  decision scaler.approval_decision_outcome not null,
  state_before scaler.governance_status not null,
  state_after scaler.governance_status not null,
  decision_hash text not null check (decision_hash ~ '^[0-9a-f]{64}$'),
  decided_at timestamptz not null,
  unique (fixture_case_id, fixture_mode),
  check ((decision = 'DENY') = (state_before = state_after)),
  check ((fixture_mode = 'first_actor_omitted') = (omitted_actor_id is not null))
);

create function scaler.fixture_uuid(seed text) returns uuid
language sql immutable strict
set search_path = ''
as $$
  select (substr(pg_catalog.md5(seed), 1, 8) || '-' || substr(pg_catalog.md5(seed), 9, 4) || '-' ||
          substr(pg_catalog.md5(seed), 13, 4) || '-' || substr(pg_catalog.md5(seed), 17, 4) || '-' ||
          substr(pg_catalog.md5(seed), 21, 12))::uuid
$$;

create function scaler.importance_band(value integer) returns text
language sql immutable strict
set search_path = ''
as $$
  select case
    when value between 30 and 49 then 'reference'
    when value between 50 and 69 then 'operational'
    when value between 70 and 84 then 'core'
    when value between 85 and 94 then 'major'
    when value between 95 and 100 then 'critical'
    else null
  end
$$;

create function scaler.cross_representative(owner_actor_id uuid) returns uuid
language sql immutable strict
set search_path = ''
as $$
  select case owner_actor_id
    when '00000000-0000-0000-0000-000000000001'::uuid then '00000000-0000-0000-0000-000000000002'::uuid
    when '00000000-0000-0000-0000-000000000002'::uuid then '00000000-0000-0000-0000-000000000001'::uuid
    else '00000000-0000-0000-0000-000000000001'::uuid
  end
$$;

create function scaler.approval_requirements(
  requested_importance integer,
  requested_owner_actor_id uuid,
  confidentiality_active boolean,
  edit_restriction_active boolean,
  legal_state scaler.approval_overlay_state,
  security_state scaler.approval_overlay_state,
  finance_state scaler.approval_overlay_state
) returns table (requirement_order integer, requirement_key text, required_actor_id uuid)
language sql stable
security definer
set search_path = ''
as $$
  with applicable as (
    select rule.rule_order, rule.dimension, rule.requirement_key, rule.actor_selector
    from scaler.approval_decision_table rule
    where rule.policy_version_id = 'a2000000-0000-0000-0000-000000000001'::uuid
      and (
        (rule.dimension = 'base' and rule.importance_band = scaler.importance_band(requested_importance))
        or (rule.dimension = 'confidentiality' and confidentiality_active)
        or (rule.dimension = 'edit_restriction' and edit_restriction_active)
        or (rule.dimension = 'legal' and rule.overlay_state = legal_state)
        or (rule.dimension = 'security' and rule.overlay_state = security_state)
        or (rule.dimension = 'finance' and rule.overlay_state = finance_state)
      )
  )
  select
    rule_order,
    dimension || ':' || requirement_key,
    case actor_selector
      when 'owner' then requested_owner_actor_id
      when 'cross_representative' then scaler.cross_representative(requested_owner_actor_id)
      when 'ceo' then '00000000-0000-0000-0000-000000000001'::uuid
      when 'cto' then '00000000-0000-0000-0000-000000000002'::uuid
      when 'domain_reviewer' then case dimension
        when 'security' then '00000000-0000-0000-0000-000000000002'::uuid
        else '00000000-0000-0000-0000-000000000001'::uuid
      end
    end
  from applicable
  order by rule_order, dimension, requirement_key
$$;

create function scaler.required_actors_satisfied(required_actor_ids uuid[], voting_actor_ids uuid[]) returns boolean
language sql immutable strict
set search_path = ''
as $$
  select not exists (
    select 1 from unnest(required_actor_ids) required(actor_id)
    where not (required.actor_id = any(voting_actor_ids))
  )
$$;

create function scaler.execute_approval_matrix_case(requested_case_id uuid, requested_mode scaler.approval_fixture_mode)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.approval_matrix_fixture_cases%rowtype;
  target_id uuid := scaler.fixture_uuid('target:' || requested_case_id::text || ':' || requested_mode::text);
  transition_id uuid := scaler.fixture_uuid('transition:' || requested_case_id::text || ':' || requested_mode::text);
  snapshot_id uuid := scaler.fixture_uuid('snapshot:' || requested_case_id::text || ':' || requested_mode::text);
  decision_id uuid := scaler.fixture_uuid('decision:' || requested_case_id::text || ':' || requested_mode::text);
  omitted_id uuid;
  actor_ids uuid[];
  voting_actor_ids uuid[];
  requirement_keys text[];
  actor_map jsonb;
  eligible_sets jsonb;
  risk_keys text[];
  domain_scopes text[];
  snapshot_payload jsonb;
  snapshot_hash text;
  resulting_decision scaler.approval_decision_outcome;
  current_actor_id uuid;
  actor_keys text[];
begin
  select * into strict fixture from scaler.approval_matrix_fixture_cases where fixture_case_id = requested_case_id;

  with requirements as (
    select * from scaler.approval_requirements(
      fixture.importance, fixture.owner_actor_id, fixture.confidentiality_active,
      fixture.edit_restriction_active, fixture.legal_state, fixture.security_state, fixture.finance_state
    )
  ), actors as (
    select required_actor_id, min(requirement_order) as first_order,
           array_agg(requirement_key order by requirement_order, requirement_key) as keys
    from requirements group by required_actor_id
  )
  select
    (select array_agg(requirement_key order by requirement_order, requirement_key) from requirements),
    (select array_agg(required_actor_id order by first_order, required_actor_id) from actors),
    (select jsonb_object_agg(required_actor_id::text, to_jsonb(keys) order by first_order, required_actor_id) from actors),
    (select jsonb_object_agg(requirement_key, jsonb_build_array(required_actor_id::text) order by requirement_order, requirement_key) from requirements)
  into requirement_keys, actor_ids, actor_map, eligible_sets;

  omitted_id := case when requested_mode = 'first_actor_omitted' then actor_ids[1] end;
  voting_actor_ids := case when omitted_id is null then actor_ids else array_remove(actor_ids, omitted_id) end;
  resulting_decision := case
    when scaler.required_actors_satisfied(actor_ids, voting_actor_ids) then 'ALLOW'
    else 'DENY'
  end;
  risk_keys := array_remove(array[
    case when fixture.confidentiality_active then 'confidentiality' end,
    case when fixture.edit_restriction_active then 'edit_restriction' end,
    case when fixture.legal_state in ('risk', 'risk_and_domain') then 'legal' end,
    case when fixture.security_state in ('risk', 'risk_and_domain') then 'security' end,
    case when fixture.finance_state in ('risk', 'risk_and_domain') then 'finance' end
  ], null);
  domain_scopes := array_remove(array[
    case when fixture.legal_state in ('domain', 'risk_and_domain') then 'legal' end,
    case when fixture.security_state in ('domain', 'risk_and_domain') then 'security' end,
    case when fixture.finance_state in ('domain', 'risk_and_domain') then 'finance' end
  ], null);
  snapshot_payload := jsonb_build_object(
    'importance_band', fixture.importance_band,
    'active_risk_keys', risk_keys,
    'active_domain_scopes', domain_scopes,
    'requirement_keys', requirement_keys,
    'eligible_actor_sets', eligible_sets,
    'actor_requirement_map', actor_map,
    'distinctness_rules', jsonb_build_object('deduplicate_by', 'actor_identity', 'cross_review_must_differ_from_owner', true),
    'policy_version_id', 'a2000000-0000-0000-0000-000000000001'
  );
  snapshot_hash := encode(extensions.digest(convert_to(snapshot_payload::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.approval_targets values (target_id, requested_case_id, requested_mode, 'candidate');
  insert into scaler.governance_transitions values (
    transition_id, 'ApprovalTarget:' || target_id::text, 'candidate', 'approved',
    fixture.owner_actor_id, fixture.owner_actor_id, 'a2000000-0000-0000-0000-000000000001',
    '2026-07-25T01:00:00Z',
    case when resulting_decision = 'ALLOW' then '2026-07-25T01:01:00Z'::timestamptz end,
    'Deterministic AC02.1 approval matrix fixture.',
    case when resulting_decision = 'ALLOW' then 'PASS'::scaler.operation_outcome else 'BLOCK'::scaler.operation_outcome end
  );
  insert into scaler.approval_requirement_snapshots values (
    snapshot_id, transition_id, '2026-07-25T01:00:30Z', fixture.importance_band,
    risk_keys, domain_scopes, requirement_keys, eligible_sets, actor_map,
    '{"deduplicate_by":"actor_identity","cross_review_must_differ_from_owner":true}',
    'a2000000-0000-0000-0000-000000000001', snapshot_hash
  );

  foreach current_actor_id in array actor_ids loop
    if current_actor_id = any(voting_actor_ids) then
      select array_agg(value order by ordinal) into actor_keys
      from jsonb_array_elements_text(actor_map -> current_actor_id::text) with ordinality as mapped(value, ordinal);
      insert into scaler.approval_votes values (
        scaler.fixture_uuid('vote:' || transition_id::text || ':' || current_actor_id::text), transition_id, current_actor_id,
        (select actor_role from scaler.actors where actors.actor_id = current_actor_id), 'approve', actor_keys,
        '2026-07-25T01:00:45Z', 'Fixture vote satisfies every requirement held by this actor.'
      );
    end if;
  end loop;

  if resulting_decision = 'ALLOW' then
    update scaler.approval_targets set governance_status = 'approved' where approval_target_id = target_id;
  end if;

  insert into scaler.approval_matrix_decisions values (
    decision_id, requested_case_id, requested_mode, transition_id, snapshot_id, omitted_id,
    resulting_decision,
    'candidate',
    (case when resulting_decision = 'ALLOW' then 'approved' else 'candidate' end)::scaler.governance_status,
    encode(extensions.digest(convert_to(jsonb_build_object(
      'fixture_case_id', requested_case_id, 'mode', requested_mode, 'snapshot_hash', snapshot_hash,
      'omitted_actor_id', omitted_id, 'decision', resulting_decision,
      'state_before', 'candidate', 'state_after', case when resulting_decision = 'ALLOW' then 'approved' else 'candidate' end
    )::text, 'UTF8'), 'sha256'), 'hex'),
    '2026-07-25T01:01:00Z'
  );
end;
$$;

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'approval_decision_table', 'approval_matrix_fixture_manifests', 'approval_matrix_fixture_cases',
    'approval_requirement_snapshots', 'approval_matrix_decisions'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
  end loop;
end;
$$;

alter table scaler.approval_decision_table enable row level security;
alter table scaler.approval_matrix_fixture_manifests enable row level security;
alter table scaler.approval_matrix_fixture_cases enable row level security;
alter table scaler.approval_targets enable row level security;
alter table scaler.approval_requirement_snapshots enable row level security;
alter table scaler.approval_matrix_decisions enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.approval_decision_table is 'Versioned base, risk, and domain approval requirements; applicable rows are unioned before votes are evaluated.';
comment on table scaler.approval_requirement_snapshots is 'Immutable per-transition requirements and actor-deduplicated vote mappings.';
