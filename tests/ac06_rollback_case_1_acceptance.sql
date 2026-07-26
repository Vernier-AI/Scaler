\set ON_ERROR_STOP on
set search_path = scaler, public, extensions;

do $$
declare
  run scaler.ac06_rollback_case_1_runs%rowtype;
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  source_fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  proof scaler.rollback_proofs%rowtype;
  expected_hash text;
  proof_count_before integer;
  graph_count_before integer;
  mutation_rejections integer := 0;
  boundary_rejections integer := 0;
begin
  select * into fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = 'a6000000-0000-0000-0000-000000000123';

  select * into source_fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = 'a6000000-0000-0000-0000-000000000115';

  if fixture.case_key <> 'AC06-B01'
     or fixture.stable_key <> 'rollback_trim_redundant_projection_hash_verified'
     or fixture.context <> '{"execution_environment":"isolated_acceptance","consumes_repair_case":"AC06-R01","hash_verification":true}'::jsonb
     or fixture.repair_type <> 'trim_redundant_projection'
     or fixture.expected_operation_outcome <> 'ROLLBACK'
     or fixture.expected_graph_version_count <> 0
     or fixture.expected_rollback_proof_count <> 1
     or source_fixture.case_key <> 'AC06-R01' then
    raise exception 'focused rollback oracle does not match exact frozen AC06-B01 and AC06-R01 fixtures';
  end if;

  expected_hash := encode(
    extensions.digest(convert_to('ac06-prior:rollback_trim_redundant_projection_hash_verified', 'UTF8'), 'sha256'),
    'hex'
  );
  if fixture.prior_hash <> expected_hash or fixture.expected_result_hash <> expected_hash then
    raise exception 'AC06-B01 expected_hash is not independently reproducible';
  end if;

  select * into run from scaler.ac06_rollback_case_1_runs;
  select * into proof from scaler.rollback_proofs
  where rollback_proof_id = run.rollback_proof_id;

  if (select count(*) from scaler.ac06_rollback_case_1_runs) <> 1
     or (select count(*) from scaler.rollback_proofs) <> 1
     or run.fixture_case_id <> fixture.fixture_case_id
     or run.operation_outcome <> 'ROLLBACK'
     or run.execution_environment <> 'isolated_acceptance'
     or run.restored_hash <> expected_hash
     or run.expected_hash <> expected_hash
     or proof.rollback_proof_id is null
     or proof.restored_hash <> expected_hash
     or proof.expected_hash <> expected_hash
     or proof.verifier_actor_id <> '00000000-0000-0000-0000-000000000003'
     or proof.operation_outcome <> 'ROLLBACK' then
    raise exception 'AC06-B01 did not restore expected_hash with exactly one RollbackProof';
  end if;

  if not exists (
    select 1
    from scaler.ac06_isolated_repair_runs source_run
    join scaler.graph_versions graph
      on graph.graph_version_id = source_run.created_graph_version_id
    where source_run.repair_run_id = run.source_repair_run_id
      and source_run.fixture_case_id = source_fixture.fixture_case_id
      and source_run.operation_outcome = 'REPAIR'
      and graph.graph_version_id = run.source_graph_version_id
      and graph.ledger_state_hash = source_fixture.expected_result_hash
      and run.repaired_hash = graph.ledger_state_hash
      and run.repaired_hash <> run.restored_hash
  ) then
    raise exception 'AC06-B01 proof is not linked to the successful AC06-R01 repaired hash';
  end if;

  if run.result_hash <> encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', run.fixture_case_id,
    'source_repair_run_id', run.source_repair_run_id,
    'source_graph_version_id', run.source_graph_version_id,
    'rollback_proof_id', run.rollback_proof_id,
    'repaired_hash', run.repaired_hash,
    'restored_hash', run.restored_hash,
    'expected_hash', run.expected_hash,
    'operation_outcome', 'ROLLBACK'
  )::text, 'UTF8'), 'sha256'), 'hex') then
    raise exception 'AC06-B01 rollback result_hash is not independently reproducible';
  end if;

  proof_count_before := (select count(*) from scaler.rollback_proofs);
  graph_count_before := (select count(*) from scaler.graph_versions);

  begin
    perform scaler.execute_ac06_rollback_case_1(
      fixture.fixture_case_id,
      '00000000-0000-0000-0000-000000000003',
      '2026-07-25T08:01:00Z'
    );
  exception when unique_violation then
    boundary_rejections := boundary_rejections + 1;
  end;

  begin
    perform scaler.execute_ac06_rollback_case_1(
      'a6000000-0000-0000-0000-000000000124',
      '00000000-0000-0000-0000-000000000003',
      '2026-07-25T08:02:00Z'
    );
  exception when raise_exception then
    boundary_rejections := boundary_rejections + 1;
  end;

  begin
    perform scaler.execute_ac06_rollback_case_1(
      fixture.fixture_case_id,
      '00000000-0000-0000-0000-000000000010',
      '2026-07-25T08:03:00Z'
    );
  exception when raise_exception then
    boundary_rejections := boundary_rejections + 1;
  end;

  if boundary_rejections <> 3
     or (select count(*) from scaler.ac06_rollback_case_1_runs) <> 1
     or (select count(*) from scaler.rollback_proofs) <> proof_count_before
     or (select count(*) from scaler.graph_versions) <> graph_count_before then
    raise exception 'duplicate, non-case-1, or agent-authored rollback did not fail closed without extra proof or graph mutation';
  end if;

  begin
    update scaler.ac06_rollback_case_1_runs
    set restored_hash = repeat('0', 64)
    where rollback_run_id = run.rollback_run_id;
  exception when object_not_in_prerequisite_state then
    mutation_rejections := mutation_rejections + 1;
  end;

  begin
    delete from scaler.rollback_proofs where rollback_proof_id = proof.rollback_proof_id;
  exception when object_not_in_prerequisite_state then
    mutation_rejections := mutation_rejections + 1;
  end;

  if mutation_rejections <> 2
     or (select count(*) from scaler.ac06_rollback_case_1_runs) <> 1
     or (select count(*) from scaler.rollback_proofs where rollback_proof_id = proof.rollback_proof_id) <> 1 then
    raise exception 'AC06-B01 run and RollbackProof immutability was not enforced';
  end if;

end;
$$;

select
  'PASS' as ac06_sub_ac_4_4_1,
  count(*) as rollback_runs,
  count(distinct rollback_proof_id) as immutable_rollback_proofs,
  min(restored_hash) as restored_expected_hash
from scaler.ac06_rollback_case_1_runs;
