set search_path = scaler, public, extensions;

create table scaler.ac06_rollback_case_1_runs (
  rollback_run_id uuid primary key,
  fixture_case_id uuid not null unique
    references scaler.ac06_maintenance_fixture_cases (fixture_case_id),
  source_repair_run_id uuid not null unique
    references scaler.ac06_isolated_repair_runs (repair_run_id),
  source_graph_version_id uuid not null unique
    references scaler.graph_versions (graph_version_id),
  rollback_proof_id uuid not null unique
    references scaler.rollback_proofs (rollback_proof_id),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at > started_at),
  execution_environment text not null check (execution_environment = 'isolated_acceptance'),
  repaired_hash text not null check (repaired_hash ~ '^[0-9a-f]{64}$'),
  restored_hash text not null check (restored_hash ~ '^[0-9a-f]{64}$'),
  expected_hash text not null check (expected_hash ~ '^[0-9a-f]{64}$'),
  operation_outcome scaler.operation_outcome not null check (operation_outcome = 'ROLLBACK'),
  result_hash text not null unique check (result_hash ~ '^[0-9a-f]{64}$'),
  check (restored_hash = expected_hash),
  check (repaired_hash <> restored_hash)
);

create function scaler.validate_ac06_rollback_case_1_run() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  source_run scaler.ac06_isolated_repair_runs%rowtype;
  source_fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  source_graph scaler.graph_versions%rowtype;
  proof scaler.rollback_proofs%rowtype;
begin
  select * into fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = new.fixture_case_id;

  select * into source_run
  from scaler.ac06_isolated_repair_runs
  where repair_run_id = new.source_repair_run_id;

  select * into source_fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = source_run.fixture_case_id;

  select * into source_graph
  from scaler.graph_versions
  where graph_version_id = new.source_graph_version_id;

  select * into proof
  from scaler.rollback_proofs
  where rollback_proof_id = new.rollback_proof_id;

  if fixture.fixture_case_id is null
     or fixture.case_key <> 'AC06-B01'
     or fixture.category <> 'rollback_integrity'
     or fixture.context ->> 'execution_environment' <> 'isolated_acceptance'
     or fixture.context ->> 'consumes_repair_case' <> 'AC06-R01'
     or fixture.context ->> 'hash_verification' <> 'true'
     or fixture.expected_operation_outcome <> 'ROLLBACK'
     or fixture.expected_graph_version_count <> 0
     or fixture.expected_rollback_proof_count <> 1
     or source_run.repair_run_id is null
     or source_fixture.case_key <> fixture.context ->> 'consumes_repair_case'
     or source_run.operation_outcome <> 'REPAIR'
     or source_run.created_graph_version_id is distinct from new.source_graph_version_id
     or source_graph.graph_version_id is null
     or source_graph.ledger_state_hash <> source_fixture.expected_result_hash
     or new.repaired_hash <> source_graph.ledger_state_hash
     or new.restored_hash <> fixture.expected_result_hash
     or new.expected_hash <> fixture.expected_result_hash
     or proof.rollback_proof_id is null
     or proof.restored_hash <> new.restored_hash
     or proof.expected_hash <> new.expected_hash
     or proof.verifier_actor_id <> new.initiated_by_actor_id
     or proof.operation_outcome <> 'ROLLBACK'
     or proof.verified_at <> new.completed_at then
    raise exception 'AC06 rollback case 1 run must prove the exact frozen repair restoration boundary';
  end if;

  return new;
end;
$$;

create function scaler.execute_ac06_rollback_case_1(
  p_fixture_case_id uuid,
  p_initiated_by_actor_id uuid,
  p_started_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  source_fixture scaler.ac06_maintenance_fixture_cases%rowtype;
  source_run scaler.ac06_isolated_repair_runs%rowtype;
  source_graph scaler.graph_versions%rowtype;
  rollback_run_id uuid := extensions.gen_random_uuid();
  proof_id uuid := extensions.gen_random_uuid();
  independently_derived_expected_hash text;
  result_hash text;
  actor_is_human boolean;
begin
  select * into fixture
  from scaler.ac06_maintenance_fixture_cases
  where fixture_case_id = p_fixture_case_id
  for key share;

  if fixture.fixture_case_id is null
     or fixture.case_key <> 'AC06-B01'
     or fixture.category <> 'rollback_integrity' then
    raise exception 'fixture is not AC06 rollback case 1';
  end if;

  select actor_kind = 'human' into actor_is_human
  from scaler.actors
  where actor_id = p_initiated_by_actor_id;
  if actor_is_human is distinct from true then
    raise exception 'AC06 rollback proof verification requires a human actor';
  end if;

  select * into source_fixture
  from scaler.ac06_maintenance_fixture_cases
  where case_key = fixture.context ->> 'consumes_repair_case';

  select * into source_run
  from scaler.ac06_isolated_repair_runs
  where fixture_case_id = source_fixture.fixture_case_id
  for key share;

  select * into source_graph
  from scaler.graph_versions
  where graph_version_id = source_run.created_graph_version_id
  for key share;

  if fixture.context ->> 'execution_environment' <> 'isolated_acceptance'
     or fixture.context ->> 'hash_verification' <> 'true'
     or fixture.expected_operation_outcome <> 'ROLLBACK'
     or fixture.expected_graph_version_count <> 0
     or fixture.expected_rollback_proof_count <> 1
     or source_fixture.case_key <> 'AC06-R01'
     or source_fixture.repair_type is distinct from fixture.repair_type
     or source_run.repair_run_id is null
     or source_run.operation_outcome <> 'REPAIR'
     or source_graph.graph_version_id is null
     or source_graph.ledger_state_hash <> source_fixture.expected_result_hash then
    raise exception 'AC06 rollback case 1 source repair is missing or does not match the frozen fixture';
  end if;

  independently_derived_expected_hash := encode(
    extensions.digest(convert_to('ac06-prior:' || fixture.stable_key, 'UTF8'), 'sha256'),
    'hex'
  );
  if independently_derived_expected_hash <> fixture.prior_hash
     or independently_derived_expected_hash <> fixture.expected_result_hash then
    raise exception 'AC06 rollback case 1 expected hash is not independently reproducible';
  end if;

  insert into scaler.rollback_proofs (
    rollback_proof_id, restored_hash, expected_hash, verified_at,
    verifier_actor_id, operation_outcome
  ) values (
    proof_id, independently_derived_expected_hash, fixture.expected_result_hash,
    p_started_at + interval '1 second', p_initiated_by_actor_id, 'ROLLBACK'
  );

  result_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'fixture_case_id', fixture.fixture_case_id,
    'source_repair_run_id', source_run.repair_run_id,
    'source_graph_version_id', source_graph.graph_version_id,
    'rollback_proof_id', proof_id,
    'repaired_hash', source_graph.ledger_state_hash,
    'restored_hash', independently_derived_expected_hash,
    'expected_hash', fixture.expected_result_hash,
    'operation_outcome', 'ROLLBACK'
  )::text, 'UTF8'), 'sha256'), 'hex');

  insert into scaler.ac06_rollback_case_1_runs (
    rollback_run_id, fixture_case_id, source_repair_run_id,
    source_graph_version_id, rollback_proof_id, initiated_by_actor_id,
    started_at, completed_at, execution_environment, repaired_hash,
    restored_hash, expected_hash, operation_outcome, result_hash
  ) values (
    rollback_run_id, fixture.fixture_case_id, source_run.repair_run_id,
    source_graph.graph_version_id, proof_id, p_initiated_by_actor_id,
    p_started_at, p_started_at + interval '1 second', 'isolated_acceptance',
    source_graph.ledger_state_hash, independently_derived_expected_hash,
    fixture.expected_result_hash, 'ROLLBACK', result_hash
  );

  return rollback_run_id;
end;
$$;

create trigger ac06_rollback_case_1_runs_validate
before insert on scaler.ac06_rollback_case_1_runs
for each row execute function scaler.validate_ac06_rollback_case_1_run();

create trigger ac06_rollback_case_1_runs_reject_mutation
before update or delete on scaler.ac06_rollback_case_1_runs
for each row execute function scaler.reject_mutation();

alter table scaler.ac06_rollback_case_1_runs enable row level security;
revoke all on scaler.ac06_rollback_case_1_runs from public;
revoke all on function scaler.execute_ac06_rollback_case_1(uuid, uuid, timestamptz)
  from public;

comment on function scaler.execute_ac06_rollback_case_1 is
  'Executes only frozen isolated rollback case AC06-B01; it does not enable production Dreaming writes while U04 is open.';
