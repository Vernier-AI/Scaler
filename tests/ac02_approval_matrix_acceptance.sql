\set ON_ERROR_STOP on

create temporary table ac02_independent_expected as
with requirements as (
  select fc.fixture_case_id, 1 as requirement_order, 'base:owner'::text requirement_key, fc.owner_actor_id required_actor_id
  from scaler.approval_matrix_fixture_cases fc
  union all
  select fc.fixture_case_id, case fc.importance_band when 'core' then 4 else 6 end,
         'base:representative',
         case fc.owner_kind when 'ceo' then '00000000-0000-0000-0000-000000000002'::uuid
                            else '00000000-0000-0000-0000-000000000001'::uuid end
  from scaler.approval_matrix_fixture_cases fc where fc.importance_band in ('core', 'major')
  union all
  select fc.fixture_case_id, 8, 'base:ceo', '00000000-0000-0000-0000-000000000001'
  from scaler.approval_matrix_fixture_cases fc where fc.importance_band = 'critical'
  union all
  select fc.fixture_case_id, 9, 'base:cto', '00000000-0000-0000-0000-000000000002'
  from scaler.approval_matrix_fixture_cases fc where fc.importance_band = 'critical'
  union all
  select fc.fixture_case_id, 10, 'confidentiality:cross_review',
         case fc.owner_kind when 'ceo' then '00000000-0000-0000-0000-000000000002'::uuid
                            else '00000000-0000-0000-0000-000000000001'::uuid end
  from scaler.approval_matrix_fixture_cases fc where fc.confidentiality_active
  union all
  select fc.fixture_case_id, 11, 'edit_restriction:cross_review',
         case fc.owner_kind when 'ceo' then '00000000-0000-0000-0000-000000000002'::uuid
                            else '00000000-0000-0000-0000-000000000001'::uuid end
  from scaler.approval_matrix_fixture_cases fc where fc.edit_restriction_active
  union all
  select fc.fixture_case_id, case fc.legal_state when 'risk' then 20 else 22 end, 'legal:risk_review',
         case fc.owner_kind when 'ceo' then '00000000-0000-0000-0000-000000000002'::uuid
                            else '00000000-0000-0000-0000-000000000001'::uuid end
  from scaler.approval_matrix_fixture_cases fc where fc.legal_state in ('risk', 'risk_and_domain')
  union all
  select fc.fixture_case_id, case fc.legal_state when 'domain' then 21 else 23 end, 'legal:domain_review',
         '00000000-0000-0000-0000-000000000001'
  from scaler.approval_matrix_fixture_cases fc where fc.legal_state in ('domain', 'risk_and_domain')
  union all
  select fc.fixture_case_id, case fc.security_state when 'risk' then 30 else 32 end, 'security:risk_review',
         case fc.owner_kind when 'ceo' then '00000000-0000-0000-0000-000000000002'::uuid
                            else '00000000-0000-0000-0000-000000000001'::uuid end
  from scaler.approval_matrix_fixture_cases fc where fc.security_state in ('risk', 'risk_and_domain')
  union all
  select fc.fixture_case_id, case fc.security_state when 'domain' then 31 else 33 end, 'security:domain_review',
         '00000000-0000-0000-0000-000000000002'
  from scaler.approval_matrix_fixture_cases fc where fc.security_state in ('domain', 'risk_and_domain')
  union all
  select fc.fixture_case_id, case fc.finance_state when 'risk' then 40 else 42 end, 'finance:risk_review',
         case fc.owner_kind when 'ceo' then '00000000-0000-0000-0000-000000000002'::uuid
                            else '00000000-0000-0000-0000-000000000001'::uuid end
  from scaler.approval_matrix_fixture_cases fc where fc.finance_state in ('risk', 'risk_and_domain')
  union all
  select fc.fixture_case_id, case fc.finance_state when 'domain' then 41 else 43 end, 'finance:domain_review',
         '00000000-0000-0000-0000-000000000001'
  from scaler.approval_matrix_fixture_cases fc where fc.finance_state in ('domain', 'risk_and_domain')
), actors as (
  select fixture_case_id, required_actor_id, min(requirement_order) first_order,
         array_agg(requirement_key order by requirement_order, requirement_key) keys
  from requirements group by fixture_case_id, required_actor_id
), aggregated as (
  select fc.fixture_case_id,
    (select array_agg(r.requirement_key order by r.requirement_order, r.requirement_key)
     from requirements r where r.fixture_case_id = fc.fixture_case_id) requirement_keys,
    (select array_agg(a.required_actor_id order by a.first_order, a.required_actor_id)
     from actors a where a.fixture_case_id = fc.fixture_case_id) actor_ids,
    (select jsonb_object_agg(a.required_actor_id::text, to_jsonb(a.keys) order by a.first_order, a.required_actor_id)
     from actors a where a.fixture_case_id = fc.fixture_case_id) actor_map,
    (select jsonb_object_agg(r.requirement_key, jsonb_build_array(r.required_actor_id::text) order by r.requirement_order, r.requirement_key)
     from requirements r where r.fixture_case_id = fc.fixture_case_id) eligible_sets
  from scaler.approval_matrix_fixture_cases fc
)
select fc.fixture_case_id, aggregated.requirement_keys, aggregated.actor_ids,
       aggregated.actor_map, aggregated.eligible_sets,
       array_remove(array[
         case when fc.confidentiality_active then 'confidentiality' end,
         case when fc.edit_restriction_active then 'edit_restriction' end,
         case when fc.legal_state in ('risk', 'risk_and_domain') then 'legal' end,
         case when fc.security_state in ('risk', 'risk_and_domain') then 'security' end,
         case when fc.finance_state in ('risk', 'risk_and_domain') then 'finance' end
       ], null) risk_keys,
       array_remove(array[
         case when fc.legal_state in ('domain', 'risk_and_domain') then 'legal' end,
         case when fc.security_state in ('domain', 'risk_and_domain') then 'security' end,
         case when fc.finance_state in ('domain', 'risk_and_domain') then 'finance' end
       ], null) domain_scopes
from scaler.approval_matrix_fixture_cases fc
join aggregated using (fixture_case_id);

do $$
declare
  actual integer;
  expected_hash text;
  mutation_blocked boolean := false;
begin
  select count(*) into actual from scaler.approval_matrix_fixture_cases;
  if actual <> 3840 then raise exception 'expected exactly 3,840 approval configurations, got %', actual; end if;

  select count(*) into actual from (
    select importance_band, owner_kind, confidentiality_active, edit_restriction_active,
           legal_state, security_state, finance_state
    from scaler.approval_matrix_fixture_cases group by 1,2,3,4,5,6,7
  ) configurations;
  if actual <> 3840 then raise exception 'approval dimensions do not form exactly 3,840 unique configurations'; end if;

  if (select dimension_cardinalities from scaler.approval_matrix_fixture_manifests
      where fixture_manifest_id = 'a2200000-0000-0000-0000-000000000001')
     <> '{"importance_bands":5,"owner_kinds":3,"confidentiality":2,"edit_restriction":2,"legal":4,"security":4,"finance":4}'::jsonb
  then raise exception 'registered dimension cardinalities differ from the matrix contract'; end if;
  if exists (select 1 from scaler.approval_matrix_fixture_cases group by importance_band having count(*) <> 768)
    or exists (select 1 from scaler.approval_matrix_fixture_cases group by owner_kind having count(*) <> 1280)
    or exists (select 1 from scaler.approval_matrix_fixture_cases group by confidentiality_active having count(*) <> 1920)
    or exists (select 1 from scaler.approval_matrix_fixture_cases group by edit_restriction_active having count(*) <> 1920)
    or exists (select 1 from scaler.approval_matrix_fixture_cases group by legal_state having count(*) <> 960)
    or exists (select 1 from scaler.approval_matrix_fixture_cases group by security_state having count(*) <> 960)
    or exists (select 1 from scaler.approval_matrix_fixture_cases group by finance_state having count(*) <> 960)
  then raise exception 'one or more approval dimensions is not independently balanced'; end if;

  select count(*) into actual from scaler.approval_matrix_decisions;
  if actual <> 7680 then raise exception 'expected exactly 7,680 deterministic decisions, got %', actual; end if;

  select count(*) into actual from scaler.approval_matrix_decisions where fixture_mode = 'complete' and decision = 'ALLOW';
  if actual <> 3840 then raise exception 'complete votes did not yield exactly 3,840 ALLOW decisions'; end if;
  select count(*) into actual from scaler.approval_matrix_decisions where fixture_mode = 'first_actor_omitted' and decision = 'DENY';
  if actual <> 3840 then raise exception 'first-actor omissions did not yield exactly 3,840 DENY decisions'; end if;

  select count(*) into actual
  from scaler.approval_matrix_fixture_cases fc
  join ac02_independent_expected expected using (fixture_case_id)
  where fc.expected_requirement_keys = expected.requirement_keys
    and fc.expected_required_actor_ids = expected.actor_ids
    and fc.expected_actor_requirement_map = expected.actor_map
    and fc.expected_omitted_actor_id = expected.actor_ids[1];
  if actual <> 3840 then raise exception 'registered requirement expectations differ from independent policy derivation'; end if;

  select count(*) into actual
  from scaler.approval_matrix_decisions decision
  join scaler.approval_matrix_fixture_cases fc using (fixture_case_id)
  join scaler.approval_requirement_snapshots snapshot
    on snapshot.approval_requirement_snapshot_id = decision.approval_requirement_snapshot_id
  join ac02_independent_expected expected using (fixture_case_id)
  where snapshot.requirement_keys = expected.requirement_keys
    and snapshot.actor_requirement_map = expected.actor_map
    and snapshot.eligible_actor_sets = expected.eligible_sets
    and snapshot.active_risk_keys = expected.risk_keys
    and snapshot.active_domain_scopes = expected.domain_scopes
    and snapshot.snapshot_hash = fc.expected_snapshot_hash
    and snapshot.snapshot_hash = encode(extensions.digest(convert_to(jsonb_build_object(
      'importance_band', fc.importance_band,
      'active_risk_keys', expected.risk_keys,
      'active_domain_scopes', expected.domain_scopes,
      'requirement_keys', expected.requirement_keys,
      'eligible_actor_sets', expected.eligible_sets,
      'actor_requirement_map', expected.actor_map,
      'distinctness_rules', jsonb_build_object('deduplicate_by', 'actor_identity', 'cross_review_must_differ_from_owner', true),
      'policy_version_id', 'a2000000-0000-0000-0000-000000000001'
    )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 7680 then raise exception 'requirement snapshots or registered snapshot hashes differ from independent expectations'; end if;

  select count(*) into actual
  from scaler.approval_matrix_decisions decision
  join ac02_independent_expected expected using (fixture_case_id)
  where decision.fixture_mode = 'complete'
    and (select count(*) from scaler.approval_votes vote where vote.transition_id = decision.transition_id) = cardinality(expected.actor_ids)
    and not exists (
      select 1 from unnest(expected.actor_ids) actor_id
      where not exists (
        select 1 from scaler.approval_votes vote
        where vote.transition_id = decision.transition_id
          and vote.approver_actor_id = actor_id
          and vote.satisfies_requirement_keys = array(
            select value from jsonb_array_elements_text(expected.actor_map -> actor_id::text) with ordinality mapped(value, ordinal)
            order by ordinal
          )
      )
    );
  if actual <> 3840 then raise exception 'complete transitions lack one actor-deduplicated vote with exact requirement-key mappings'; end if;

  select count(*) into actual
  from scaler.approval_matrix_decisions decision
  join scaler.approval_matrix_fixture_cases fc using (fixture_case_id)
  join ac02_independent_expected expected using (fixture_case_id)
  where decision.fixture_mode = 'first_actor_omitted'
    and decision.omitted_actor_id = expected.actor_ids[1]
    and not exists (
      select 1 from scaler.approval_votes vote
      where vote.transition_id = decision.transition_id and vote.approver_actor_id = decision.omitted_actor_id
    )
    and (select count(*) from scaler.approval_votes vote where vote.transition_id = decision.transition_id) = cardinality(expected.actor_ids) - 1
    and not exists (
      select 1 from unnest(expected.actor_ids) actor_id
      where actor_id <> decision.omitted_actor_id and not exists (
        select 1 from scaler.approval_votes vote
        where vote.transition_id = decision.transition_id
          and vote.approver_actor_id = actor_id
          and vote.satisfies_requirement_keys = array(
            select value from jsonb_array_elements_text(expected.actor_map -> actor_id::text) with ordinality mapped(value, ordinal)
            order by ordinal
          )
      )
    );
  if actual <> 3840 then raise exception 'DENY transitions did not omit exactly the first distinct required actor'; end if;

  select count(*) into actual
  from scaler.approval_matrix_decisions decision
  join scaler.approval_targets target using (fixture_case_id, fixture_mode)
  join scaler.governance_transitions transition using (transition_id)
  where decision.fixture_mode = 'first_actor_omitted'
    and decision.state_before = 'candidate' and decision.state_after = 'candidate'
    and target.governance_status = 'candidate'
    and transition.operation_outcome = 'BLOCK' and transition.effective_at is null;
  if actual <> 3840 then raise exception 'a denied transition changed authoritative target state'; end if;

  select count(*) into actual
  from scaler.approval_matrix_decisions decision
  join scaler.approval_targets target using (fixture_case_id, fixture_mode)
  join scaler.governance_transitions transition using (transition_id)
  where decision.fixture_mode = 'complete'
    and decision.state_before = 'candidate' and decision.state_after = 'approved'
    and target.governance_status = 'approved'
    and transition.operation_outcome = 'PASS' and transition.effective_at is not null;
  if actual <> 3840 then raise exception 'an allowed transition failed to change authoritative target state'; end if;

  select count(*) into actual
  from scaler.approval_matrix_fixture_cases fc
  join ac02_independent_expected expected using (fixture_case_id)
  where fc.owner_kind in ('ceo', 'cto') and fc.importance_band in ('core', 'major')
    and expected.actor_map ? (case fc.owner_kind
      when 'ceo' then '00000000-0000-0000-0000-000000000002'
      else '00000000-0000-0000-0000-000000000001' end);
  if actual <> 1024 then raise exception 'CEO/CTO ownership did not pin all core/major cross-review to the other representative'; end if;

  if exists (
    select 1
    from scaler.approval_matrix_fixture_cases fc
    join ac02_independent_expected expected using (fixture_case_id)
    cross join lateral jsonb_each(expected.eligible_sets) requirement(key, actors)
    where (requirement.key like '%cross_review' or requirement.key like '%risk_review')
      and requirement.actors @> jsonb_build_array(fc.owner_actor_id::text)
  ) then raise exception 'a required cross-review was assigned to the owner actor'; end if;

  if exists (
    select 1 from scaler.approval_votes
    group by transition_id, approver_actor_id having count(*) > 1
  ) then raise exception 'a human cast more than one vote for a transition'; end if;

  select encode(extensions.digest(convert_to(string_agg(fc.stable_key || ':' || fc.expected_snapshot_hash, E'\n' order by fc.stable_key), 'UTF8'), 'sha256'), 'hex')
  into expected_hash from scaler.approval_matrix_fixture_cases fc;
  if expected_hash is distinct from (
    select expected_values_hash from scaler.approval_matrix_fixture_manifests
    where fixture_manifest_id = 'a2200000-0000-0000-0000-000000000001'
  ) then raise exception 'registered expected-values manifest hash differs from all 3,840 cases'; end if;

  select count(*) into actual
  from scaler.approval_matrix_decisions decision
  join scaler.approval_matrix_fixture_cases fc using (fixture_case_id)
  where decision.decision_hash = encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', decision.fixture_case_id, 'mode', decision.fixture_mode,
    'snapshot_hash', fc.expected_snapshot_hash, 'omitted_actor_id', decision.omitted_actor_id,
    'decision', decision.decision, 'state_before', decision.state_before, 'state_after', decision.state_after
  )::text, 'UTF8'), 'sha256'), 'hex');
  if actual <> 7680 then raise exception 'one or more registered decision hashes is not reproducible'; end if;

  begin
    update scaler.approval_requirement_snapshots set requirement_keys = '{}' where true;
  exception when sqlstate '55000' then mutation_blocked := true;
  end;
  if not mutation_blocked then raise exception 'requirement snapshots are not append-only'; end if;
end;
$$;

select
  manifest.acceptance_criterion_id,
  count(distinct fixture.fixture_case_id) configurations,
  count(distinct decision.approval_matrix_decision_id) decisions,
  count(*) filter (where decision.decision = 'ALLOW') allow_count,
  count(*) filter (where decision.decision = 'DENY') deny_count,
  count(distinct snapshot.snapshot_hash) distinct_requirement_snapshots,
  manifest.expected_values_hash
from scaler.approval_matrix_fixture_manifests manifest
join scaler.approval_matrix_fixture_cases fixture using (fixture_manifest_id)
join scaler.approval_matrix_decisions decision using (fixture_case_id)
join scaler.approval_requirement_snapshots snapshot
  on snapshot.approval_requirement_snapshot_id = decision.approval_requirement_snapshot_id
group by manifest.acceptance_criterion_id, manifest.expected_values_hash;
