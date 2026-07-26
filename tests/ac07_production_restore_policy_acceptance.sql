set search_path = scaler, public, extensions;

begin;

do $$
declare
  fixture_count integer;
  mismatch_count integer;
  blocked boolean := false;
  mutation_rejections integer := 0;
begin
  select count(*), count(*) filter (
    where scaler.production_restore_policy_outcome(u02_status, u03_status) <> expected_outcome
  ) into fixture_count, mismatch_count
  from scaler.ac07_production_restore_policy_fixture_cases;
  if fixture_count <> 4 or mismatch_count <> 0 then
    raise exception 'restore-policy fixture truth table is not exact';
  end if;
  if scaler.current_production_restore_policy_outcome() <> 'BLOCK' then
    raise exception 'canonical U02/U03 seed state did not remain fail-closed';
  end if;
  begin
    perform scaler.restore_production_canonical_export(
      scaler.canonical_export_package(), 'scaler_restore_policy_legacy_probe'
    );
  exception when sqlstate '55000' then blocked := true;
  end;
  if not blocked or to_regnamespace('scaler_restore_policy_legacy_probe') is not null then
    raise exception 'legacy production restore path was not disabled';
  end if;
  begin
    update scaler.production_restore_unknown_slot_decisions
    set rationale = 'forbidden mutation';
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  begin
    delete from scaler.ac07_production_restore_policy_fixture_cases;
  exception when sqlstate '55000' then mutation_rejections := mutation_rejections + 1;
  end;
  if mutation_rejections <> 2 then
    raise exception 'restore-policy decisions or fixtures were mutable';
  end if;
end;
$$;

select 'PASS' as ac07_sub_ac_5,
  4 as fixture_cases,
  'BLOCK' as canonical_open_outcome,
  scaler.current_production_restore_policy_outcome() as current_outcome,
  true as legacy_path_disabled,
  true as governed_request_path_required;

rollback;
