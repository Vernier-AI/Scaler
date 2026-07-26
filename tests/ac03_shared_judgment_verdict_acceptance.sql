set search_path = scaler, public, extensions;

begin;

do $$
declare
  alignment scaler.blueprint_alignment_results%rowtype;
  first_verdict scaler.shared_judgment_verdicts%rowtype;
  final_verdict scaler.shared_judgment_verdicts%rowtype;
  hold_case record;
begin
  select * into strict alignment from scaler.blueprint_alignment_results;
  if alignment.aligned_judgment_count <> 96
    or alignment.total_judgment_count <> 96
    or alignment.alignment_rate < 0.900000
    or alignment.critical_scenario_count <= 0
    or alignment.critical_scenario_aligned_count <> alignment.critical_scenario_count
    or alignment.critical_alignment_rate <> 1.000000
    or alignment.operation_outcome <> 'PASS' then
    raise exception 'BlueprintAlignmentResult did not pass exact structured decision/escalation thresholds';
  end if;

  select * into strict first_verdict from scaler.shared_judgment_verdicts order by evaluated_at limit 1;
  select * into strict final_verdict from scaler.shared_judgment_verdicts order by evaluated_at desc limit 1;
  if first_verdict.authorization_completeness <> 0
    or first_verdict.operation_outcome <> 'HOLD'
    or not first_verdict.production_claims_blocked then
    raise exception 'missing authorization did not produce an immutable HOLD';
  end if;
  if final_verdict.authorization_completeness <> 1.000000
    or final_verdict.citation_completeness <> 1.000000
    or final_verdict.tacit_judgment_count <= 0
    or final_verdict.fabricated_tacit_knowledge_count <> 0
    or final_verdict.operation_outcome <> 'PASS'
    or final_verdict.production_claims_blocked then
    raise exception 'final shared-judgment verdict does not satisfy every compliance gate';
  end if;

  for hold_case in select * from (values
    ('authorization', 0.999999::numeric, 1::numeric, 0, 1, 0.90::numeric, 1::numeric, true),
    ('citation', 1::numeric, 0.999999::numeric, 0, 1, 0.90::numeric, 1::numeric, true),
    ('fabricated_tacit', 1::numeric, 1::numeric, 1, 1, 0.90::numeric, 1::numeric, true),
    ('missing_tacit', 1::numeric, 1::numeric, 0, 0, 0.90::numeric, 1::numeric, true),
    ('overall_alignment', 1::numeric, 1::numeric, 0, 1, 0.899999::numeric, 1::numeric, true),
    ('critical_alignment', 1::numeric, 1::numeric, 0, 1, 1::numeric, 0.999999::numeric, true),
    ('agreement', 1::numeric, 1::numeric, 0, 1, 1::numeric, 1::numeric, false)
  ) fixture(failure_name, authorization_rate, citation_rate, fabricated_count,
    tacit_count, alignment_rate, critical_rate, agreement_pass)
  loop
    if scaler.derive_shared_judgment_outcome(
      hold_case.authorization_rate, hold_case.citation_rate, hold_case.fabricated_count,
      hold_case.tacit_count, hold_case.alignment_rate, hold_case.critical_rate,
      hold_case.agreement_pass
    ) <> 'HOLD' then
      raise exception 'failure fixture % did not derive HOLD', hold_case.failure_name;
    end if;
  end loop;
end;
$$;

do $$
declare rejected integer := 0;
begin
  begin
    insert into scaler.production_validation_claims values (
      'e4200000-0000-0000-0000-000000000001',
      'e4100000-0000-0000-0000-000000000001', 'The HOLD result is production-ready.',
      '00000000-0000-0000-0000-000000000003', '2026-08-25T09:03:00Z');
  exception when others then
    if sqlerrm not like '%production claims require the latest PASS shared-judgment verdict%' then raise; end if;
    rejected := rejected + 1;
  end;
  if rejected <> 1 then raise exception 'HOLD verdict did not block a production claim'; end if;
  insert into scaler.production_validation_claims values (
    'e4200000-0000-0000-0000-000000000002',
    'e4100000-0000-0000-0000-000000000002',
    'The completed holdout satisfies the registered shared-judgment gates.',
    '00000000-0000-0000-0000-000000000003', '2026-08-25T09:03:01Z');
end;
$$;

do $$
declare rejected integer := 0;
begin
  begin update scaler.blueprint_alignment_results set alignment_rate = 0.5;
  exception when others then rejected := rejected + 1; end;
  begin update scaler.shared_judgment_verdicts set operation_outcome = 'HOLD';
  exception when others then rejected := rejected + 1; end;
  begin delete from scaler.judgment_authorization_evidence;
  exception when others then rejected := rejected + 1; end;
  if rejected <> 3 then raise exception 'shared-judgment evidence was not append-only'; end if;
end;
$$;

select 'PASS' as ac03_sub_ac_3_5,
  verdict.authorization_completeness, verdict.citation_completeness,
  verdict.fabricated_tacit_knowledge_count, alignment.alignment_rate,
  alignment.critical_alignment_rate, verdict.operation_outcome,
  verdict.production_claims_blocked
from scaler.shared_judgment_verdicts verdict
join scaler.blueprint_alignment_results alignment using (blueprint_alignment_result_id)
order by verdict.evaluated_at desc limit 1;

rollback;
