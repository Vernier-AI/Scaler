set search_path = scaler, public, extensions;

create table scaler.recovery_objective_versions (
  recovery_objective_version_id uuid primary key,
  version_label text not null unique check (btrim(version_label) <> ''),
  governance_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  target_rpo_minutes integer not null check (target_rpo_minutes between 1 and 1440),
  target_rto_minutes integer not null check (target_rto_minutes between 1 and 1440),
  objective_document_hash text not null unique check (objective_document_hash ~ '^[0-9a-f]{64}$'),
  effective_at timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  supersedes_objective_version_id uuid unique
    references scaler.recovery_objective_versions (recovery_objective_version_id)
);

create index recovery_objective_versions_creator_idx
on scaler.recovery_objective_versions (created_by_actor_id);

create table scaler.recovery_drill_runs (
  recovery_drill_run_id uuid primary key,
  recovery_objective_version_id uuid not null
    references scaler.recovery_objective_versions (recovery_objective_version_id),
  isolated_environment_ref text not null check (
    btrim(isolated_environment_ref) <> '' and isolated_environment_ref !~* 'production'
  ),
  source_backup_ref text not null check (
    btrim(source_backup_ref) <> '' and source_backup_ref !~* '(password|secret|token|access_key)='
  ),
  recovery_point_at timestamptz not null,
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at >= started_at),
  measured_rpo_minutes integer not null check (measured_rpo_minutes >= 0),
  measured_rto_minutes integer not null check (measured_rto_minutes >= 0),
  expected_ledger_hash text not null check (expected_ledger_hash ~ '^[0-9a-f]{64}$'),
  restored_ledger_hash text not null check (restored_ledger_hash ~ '^[0-9a-f]{64}$'),
  expected_manifest_hash text not null check (expected_manifest_hash ~ '^[0-9a-f]{64}$'),
  restored_manifest_hash text not null check (restored_manifest_hash ~ '^[0-9a-f]{64}$'),
  expected_storage_manifest_hash text not null check (expected_storage_manifest_hash ~ '^[0-9a-f]{64}$'),
  restored_storage_manifest_hash text not null check (restored_storage_manifest_hash ~ '^[0-9a-f]{64}$'),
  expected_storage_object_count bigint not null check (expected_storage_object_count >= 0),
  restored_storage_object_count bigint not null check (restored_storage_object_count >= 0),
  schema_validation_passed boolean not null,
  rls_validation_passed boolean not null,
  trigger_validation_passed boolean not null,
  auth_validation_passed boolean not null,
  status scaler.run_status not null check (status in ('succeeded', 'failed')),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  evidence_artifact_hash text not null unique check (evidence_artifact_hash ~ '^[0-9a-f]{64}$'),
  unique (isolated_environment_ref, recovery_point_at),
  check (recovery_point_at <= started_at)
);

create index recovery_drill_runs_objective_completed_idx
on scaler.recovery_drill_runs (recovery_objective_version_id, completed_at desc);
create index recovery_drill_runs_initiator_idx
on scaler.recovery_drill_runs (initiated_by_actor_id);

create table scaler.recovery_closure_evidence (
  recovery_closure_evidence_id uuid primary key,
  recovery_objective_version_id uuid not null
    references scaler.recovery_objective_versions (recovery_objective_version_id),
  first_recovery_drill_run_id uuid not null unique
    references scaler.recovery_drill_runs (recovery_drill_run_id),
  second_recovery_drill_run_id uuid not null unique
    references scaler.recovery_drill_runs (recovery_drill_run_id),
  evaluated_at timestamptz not null,
  evidence_hash text not null unique check (evidence_hash ~ '^[0-9a-f]{64}$'),
  evaluated_by_actor_id uuid not null references scaler.actors (actor_id),
  check (first_recovery_drill_run_id <> second_recovery_drill_run_id)
);

create index recovery_closure_evidence_objective_idx
on scaler.recovery_closure_evidence (recovery_objective_version_id);
create index recovery_closure_evidence_evaluator_idx
on scaler.recovery_closure_evidence (evaluated_by_actor_id);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('recovery_objective_versions', 'authoritative', array['recovery_objective_version_id'],
   'Human-governed production RPO and RTO objective versions.'),
  ('recovery_drill_runs', 'authoritative', array['recovery_drill_run_id'],
   'Observed isolated full-stack restore drills with exact database and Storage evidence.'),
  ('recovery_closure_evidence', 'authoritative', array['recovery_closure_evidence_id'],
   'Validated binding of the two latest successful distinct recovery drills for U03.');

create function scaler.validate_recovery_objective_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.created_by_actor_id <> '00000000-0000-0000-0000-000000000002'::uuid
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'RecoveryObjective:' || new.recovery_objective_version_id::text,
       '00000000-0000-0000-0000-000000000002'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid
       ]
     ) then
    raise exception 'recovery objectives require CTO ownership and distinct CEO/CTO approval'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_recovery_drill_run() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  objective scaler.recovery_objective_versions%rowtype;
  derived_success boolean;
begin
  select * into strict objective
  from scaler.recovery_objective_versions
  where recovery_objective_version_id = new.recovery_objective_version_id;
  derived_success :=
    new.measured_rpo_minutes <= objective.target_rpo_minutes
    and new.measured_rto_minutes <= objective.target_rto_minutes
    and new.expected_ledger_hash = new.restored_ledger_hash
    and new.expected_manifest_hash = new.restored_manifest_hash
    and new.expected_storage_manifest_hash = new.restored_storage_manifest_hash
    and new.expected_storage_object_count = new.restored_storage_object_count
    and new.schema_validation_passed
    and new.rls_validation_passed
    and new.trigger_validation_passed
    and new.auth_validation_passed;
  if (new.status = 'succeeded') is distinct from derived_success then
    raise exception 'recovery drill status does not match measured full-stack evidence'
      using errcode = '22000';
  end if;
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.initiated_by_actor_id and actor.actor_kind = 'human'
  ) then
    raise exception 'recovery drill evidence requires a human initiator' using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.recovery_closure_evidence_hash(
  p_recovery_objective_version_id uuid,
  p_first_recovery_drill_run_id uuid,
  p_second_recovery_drill_run_id uuid
) returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.digest(convert_to(concat_ws('|',
    objective.recovery_objective_version_id::text,
    objective.objective_document_hash,
    first_run.recovery_drill_run_id::text,
    first_run.evidence_artifact_hash,
    second_run.recovery_drill_run_id::text,
    second_run.evidence_artifact_hash
  ), 'UTF8'), 'sha256'), 'hex')
  from scaler.recovery_objective_versions objective
  join scaler.recovery_drill_runs first_run
    on first_run.recovery_drill_run_id = p_first_recovery_drill_run_id
   and first_run.recovery_objective_version_id = objective.recovery_objective_version_id
  join scaler.recovery_drill_runs second_run
    on second_run.recovery_drill_run_id = p_second_recovery_drill_run_id
   and second_run.recovery_objective_version_id = objective.recovery_objective_version_id
  where objective.recovery_objective_version_id = p_recovery_objective_version_id
$$;

create function scaler.validate_recovery_closure_evidence() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  first_run scaler.recovery_drill_runs%rowtype;
  second_run scaler.recovery_drill_runs%rowtype;
  latest_ids uuid[];
begin
  select * into strict first_run from scaler.recovery_drill_runs
  where recovery_drill_run_id = new.first_recovery_drill_run_id
    and recovery_objective_version_id = new.recovery_objective_version_id;
  select * into strict second_run from scaler.recovery_drill_runs
  where recovery_drill_run_id = new.second_recovery_drill_run_id
    and recovery_objective_version_id = new.recovery_objective_version_id;

  select array_agg(run.recovery_drill_run_id order by run.completed_at)
  into latest_ids
  from (
    select recovery_drill_run_id, completed_at
    from scaler.recovery_drill_runs
    where recovery_objective_version_id = new.recovery_objective_version_id
    order by completed_at desc, recovery_drill_run_id desc
    limit 2
  ) run;
  if first_run.status <> 'succeeded'
     or second_run.status <> 'succeeded'
     or first_run.completed_at >= second_run.completed_at
     or first_run.recovery_point_at = second_run.recovery_point_at
     or latest_ids <> array[new.first_recovery_drill_run_id, new.second_recovery_drill_run_id]
     or first_run.completed_at < new.evaluated_at - interval '90 days'
     or second_run.completed_at > new.evaluated_at then
    raise exception 'U03 requires the latest two consecutive, distinct, successful drills within ninety days'
      using errcode = '55000';
  end if;
  if new.evidence_hash <> scaler.recovery_closure_evidence_hash(
    new.recovery_objective_version_id,
    new.first_recovery_drill_run_id,
    new.second_recovery_drill_run_id
  ) then
    raise exception 'U03 evidence hash does not bind the objective and both drills'
      using errcode = '22000';
  end if;
  if new.evaluated_by_actor_id not in (
    '00000000-0000-0000-0000-000000000001'::uuid,
    '00000000-0000-0000-0000-000000000002'::uuid
  ) then
    raise exception 'U03 evidence evaluation requires the CEO or CTO' using errcode = '42501';
  end if;
  return new;
end;
$$;

create or replace function scaler.validate_production_restore_unknown_slot_decision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  required_owner uuid;
  expected_evidence_ref text;
  predecessor scaler.production_restore_unknown_slot_decisions%rowtype;
  evidence_is_valid boolean := false;
begin
  required_owner := case new.unknown_slot_key
    when 'U02' then '00000000-0000-0000-0000-000000000001'::uuid
    when 'U03' then '00000000-0000-0000-0000-000000000002'::uuid
  end;
  expected_evidence_ref := case new.unknown_slot_key
    when 'U02' then 'U02ClosureEvidence'
    when 'U03' then 'RecoveryClosureEvidence'
  end;
  if new.owner_actor_id <> required_owner or new.decided_by_actor_id <> required_owner then
    raise exception '% decision requires its canonical owner', new.unknown_slot_key
      using errcode = '42501';
  end if;
  if new.slot_status = 'open' then
    if new.decision_evidence_hash <> encode(
      extensions.digest(convert_to(new.rationale, 'UTF8'), 'sha256'), 'hex'
    ) then
      raise exception 'open decision evidence hash does not match rationale'
        using errcode = '22000';
    end if;
    if exists (
      select 1 from scaler.production_restore_unknown_slot_decisions
      where unknown_slot_key = new.unknown_slot_key
    ) then
      raise exception '% already has an initial open decision', new.unknown_slot_key
        using errcode = '23505';
    end if;
    return new;
  end if;
  if new.evidence_ref <> expected_evidence_ref
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'UnknownSlot:' || new.unknown_slot_key,
       required_owner,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid
       ]
     ) then
    raise exception '% closure requires its evidence and distinct CEO/CTO approval', new.unknown_slot_key
      using errcode = '42501';
  end if;
  if new.unknown_slot_key = 'U02' then
    select exists (
      select 1 from scaler.u02_closure_evidence evidence
      where evidence.u02_closure_evidence_id = new.evidence_id
        and evidence.evidence_hash = new.decision_evidence_hash
    ) into evidence_is_valid;
  else
    select exists (
      select 1 from scaler.recovery_closure_evidence evidence
      where evidence.recovery_closure_evidence_id = new.evidence_id
        and evidence.evidence_hash = new.decision_evidence_hash
    ) into evidence_is_valid;
  end if;
  if not evidence_is_valid then
    raise exception '% closure evidence is missing or hash-mismatched', new.unknown_slot_key
      using errcode = '22000';
  end if;
  select * into predecessor
  from scaler.production_restore_unknown_slot_decisions
  where unknown_slot_decision_id = new.predecessor_decision_id;
  if not found
     or predecessor.unknown_slot_key <> new.unknown_slot_key
     or predecessor.slot_status <> 'open'
     or predecessor.effective_at >= new.effective_at
     or predecessor.unknown_slot_decision_id <> (
       select decision.unknown_slot_decision_id
       from scaler.production_restore_unknown_slot_decisions decision
       where decision.unknown_slot_key = new.unknown_slot_key
       order by decision.effective_at desc, decision.unknown_slot_decision_id desc
       limit 1
     ) then
    raise exception '% closure must succeed its latest open decision', new.unknown_slot_key
      using errcode = '55000';
  end if;
  return new;
end;
$$;

create trigger recovery_objective_versions_validate
before insert on scaler.recovery_objective_versions
for each row execute function scaler.validate_recovery_objective_version();

create trigger recovery_drill_runs_validate
before insert on scaler.recovery_drill_runs
for each row execute function scaler.validate_recovery_drill_run();

create trigger recovery_closure_evidence_validate
before insert on scaler.recovery_closure_evidence
for each row execute function scaler.validate_recovery_closure_evidence();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'recovery_objective_versions', 'recovery_drill_runs', 'recovery_closure_evidence'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
    execute format('alter table scaler.%I enable row level security', table_name);
    execute format('revoke all on scaler.%I from public', table_name);
  end loop;
end;
$$;

revoke all on function scaler.recovery_closure_evidence_hash(uuid, uuid, uuid) from public;
revoke all on function scaler.validate_recovery_objective_version() from public;
revoke all on function scaler.validate_recovery_drill_run() from public;
revoke all on function scaler.validate_recovery_closure_evidence() from public;
revoke all on function scaler.validate_production_restore_unknown_slot_decision() from public;

comment on table scaler.recovery_drill_runs is
  'A drill is successful only when RPO/RTO, ledger, manifest, Storage, schema, RLS, trigger, and auth checks all pass.';
comment on table scaler.recovery_closure_evidence is
  'U03 closure requires the latest two consecutive successful drills at different recovery points within ninety days.';
