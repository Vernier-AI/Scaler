set search_path = scaler, public, extensions;

do $$
declare
  actual integer;
  result_matches integer;
  mutation_blocked boolean := false;
begin
  select count(*) into actual from scaler.risk_inheritance_fixture_cases;
  if actual <> 12 then
    raise exception 'risk inheritance registry contains % fixtures, expected exactly 12', actual;
  end if;

  select count(*) into result_matches
  from scaler.risk_inheritance_fixture_cases fixture
  where scaler.risk_inheritance_snapshot(fixture.entity_scope, fixture.evaluated_at) = fixture.expected_result;
  if result_matches <> 12 then
    raise exception 'only % of 12 risk inheritance fixtures passed', result_matches;
  end if;

  if exists (
    select 1
    from scaler.evaluate_risk_inheritance('2026-07-25T10:30:00Z') inherited
    where inherited.target_ref = 'risk:09:leaf'
  ) then
    raise exception 'inactive edges do not propagate as of the requested time';
  end if;

  if not exists (
    select 1
    from scaler.evaluate_risk_inheritance('2026-07-25T09:30:00Z') inherited
    where inherited.target_ref = 'risk:10:target'
      and inherited.risk_flag_type = 'confidentiality'
  ) or exists (
    select 1
    from scaler.evaluate_risk_inheritance('2026-07-25T10:30:00Z') inherited
    where inherited.target_ref = 'risk:10:target'
  ) then
    raise exception 'alternate paths did not preserve then clear inherited risk at their half-open boundaries';
  end if;

  if not exists (
    select 1 from scaler.risk_flags
    where target_ref = 'risk:11:root' and risk_flag_type = 'legal'
  ) or exists (
    select 1
    from scaler.evaluate_risk_inheritance('2026-07-25T10:30:00Z') inherited
    where inherited.target_ref = 'risk:11:leaf'
  ) then
    raise exception 'legal conclusions never inherit downstream';
  end if;

  if not exists (
    select 1
    from scaler.evaluate_legal_review_requirements('2026-07-25T10:30:00Z') inherited
    where inherited.target_ref = 'risk:12:leaf'
  ) then
    raise exception 'legal_review_required did not propagate independently to the dependent candidate';
  end if;

  begin
    update scaler.risk_flags
    set target_ref = 'risk:01:overwritten'
    where risk_flag_id = 'ad000000-0000-0000-0000-000000000001';
  exception when sqlstate '55000' then
    mutation_blocked := true;
  end;
  if not mutation_blocked then
    raise exception 'RiskFlag append-only guard did not reject overwrite';
  end if;
end;
$$;

select
  count(*) as fixture_count,
  count(*) filter (
    where scaler.risk_inheritance_snapshot(entity_scope, evaluated_at) = expected_result
  ) as result_matches,
  'risk inheritance fixtures passed' as verdict
from scaler.risk_inheritance_fixture_cases;
