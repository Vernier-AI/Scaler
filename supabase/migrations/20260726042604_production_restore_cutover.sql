set search_path = scaler, public, extensions;

alter table scaler.production_restore_requests
  add column target_project_ref text,
  add constraint production_restore_requests_target_project_ref_check check (
    target_project_ref is null or btrim(target_project_ref) <> ''
  ) not valid;

create or replace function scaler.validate_production_restore_request() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.requested_by_actor_id
      and actor.actor_kind = 'human'
      and actor.actor_role in ('ceo', 'cto')
  ) then
    raise exception 'production restore request requires a human CEO or CTO'
      using errcode = '42501';
  end if;
  if nullif(btrim(new.target_project_ref), '') is null then
    raise exception 'production restore request must bind the target project reference'
      using errcode = '22000';
  end if;
  return new;
end;
$$;

alter function scaler.execute_production_restore_request(uuid, text, uuid)
rename to stage_production_restore_request;

create function scaler.execute_production_restore_request(
  p_restore_request_id uuid,
  p_canonical_package text,
  p_executed_by_actor_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  raise exception 'database self-restore is disabled; stage the package, authorize cutover, execute through the external platform, then record verified completion'
    using errcode = '55000';
end;
$$;

create table scaler.production_restore_cutover_authorizations (
  cutover_authorization_id uuid primary key,
  restore_execution_id uuid not null unique
    references scaler.production_restore_executions (restore_execution_id),
  target_project_ref text not null check (btrim(target_project_ref) <> ''),
  target_environment text not null check (target_environment = 'production'),
  cutover_method text not null check (cutover_method in (
    'supabase_platform_restore', 'postgres_cluster_replace'
  )),
  stage_attestation_id uuid not null unique
    references scaler.evidence_environment_attestations (environment_attestation_id),
  authorized_by_actor_id uuid not null references scaler.actors (actor_id),
  authorized_at timestamptz not null,
  expires_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> ''),
  unique (target_project_ref, authorized_at),
  check (
    expires_at > authorized_at
    and expires_at <= authorized_at + interval '15 minutes'
  )
);

create index production_restore_cutover_authorizations_actor_idx
on scaler.production_restore_cutover_authorizations (authorized_by_actor_id);

alter table scaler.evidence_environment_attestations
  drop constraint evidence_environment_attestations_source_relation_check,
  add constraint evidence_environment_attestations_source_relation_check check (
    source_relation in (
      'u02_closure_evidence',
      'recovery_closure_evidence',
      'dreaming_metric_windows',
      'production_restore_executions',
      'production_restore_cutover_executions'
    )
  );

create table scaler.production_restore_cutover_executions (
  cutover_execution_id uuid primary key,
  cutover_authorization_id uuid not null unique
    references scaler.production_restore_cutover_authorizations (cutover_authorization_id),
  external_operation_ref text not null unique check (btrim(external_operation_ref) <> ''),
  performed_by_actor_id uuid not null references scaler.actors (actor_id),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at >= started_at),
  canonical_package_hash text not null check (canonical_package_hash ~ '^[0-9a-f]{64}$'),
  restored_ledger_hash text not null check (restored_ledger_hash ~ '^[0-9a-f]{64}$'),
  restored_manifest_hash text not null check (restored_manifest_hash ~ '^[0-9a-f]{64}$'),
  verification_attestation_id uuid not null unique,
  operation_outcome scaler.operation_outcome not null check (operation_outcome = 'PASS'),
  constraint production_restore_cutover_verification_attestation_fk
    foreign key (verification_attestation_id)
    references scaler.evidence_environment_attestations (environment_attestation_id)
    deferrable initially deferred
);

create index production_restore_cutover_executions_actor_idx
on scaler.production_restore_cutover_executions (performed_by_actor_id);

create function scaler.validate_production_restore_cutover_authorization() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  staged scaler.production_restore_executions%rowtype;
  request scaler.production_restore_requests%rowtype;
begin
  perform scaler.assert_production_restore_policy();
  select * into strict staged
  from scaler.production_restore_executions execution
  where execution.restore_execution_id = new.restore_execution_id;
  select * into strict request
  from scaler.production_restore_requests restore_request
  where restore_request.restore_request_id = staged.restore_request_id;

  if not scaler.production_restore_request_approved(request.restore_request_id) then
    raise exception 'cutover authorization requires the exact CEO and CTO approved restore request'
      using errcode = '42501';
  end if;
  if new.authorized_by_actor_id not in (
    '00000000-0000-0000-0000-000000000001'::uuid,
    '00000000-0000-0000-0000-000000000002'::uuid
  ) then
    raise exception 'cutover authorization requires a human CEO or CTO'
      using errcode = '42501';
  end if;
  if request.target_project_ref is null
     or new.target_project_ref <> request.target_project_ref then
    raise exception 'cutover target project differs from the approved restore request'
      using errcode = '22000';
  end if;
  if new.authorized_at < staged.executed_at then
    raise exception 'cutover authorization must follow isolated package staging'
      using errcode = '22000';
  end if;
  if not exists (
    select 1
    from scaler.evidence_environment_attestations attestation
    where attestation.environment_attestation_id = new.stage_attestation_id
      and attestation.evidence_kind = 'production_restore_execution'
      and attestation.evidence_environment = 'production'
      and attestation.source_relation = 'production_restore_executions'
      and attestation.source_record_id = staged.restore_execution_id
      and attestation.artifact_hash = staged.canonical_package_hash
      and attestation.recorded_at <= new.authorized_at
  ) then
    raise exception 'cutover authorization requires an approved external attestation of the staged package'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_production_restore_cutover_execution() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  cutover_authorization scaler.production_restore_cutover_authorizations%rowtype;
  staged scaler.production_restore_executions%rowtype;
  request scaler.production_restore_requests%rowtype;
begin
  select * into strict cutover_authorization
  from scaler.production_restore_cutover_authorizations candidate
  where candidate.cutover_authorization_id = new.cutover_authorization_id;
  select * into strict staged
  from scaler.production_restore_executions execution
  where execution.restore_execution_id = cutover_authorization.restore_execution_id;
  select * into strict request
  from scaler.production_restore_requests restore_request
  where restore_request.restore_request_id = staged.restore_request_id;

  if new.started_at < cutover_authorization.authorized_at
     or new.started_at > cutover_authorization.expires_at then
    raise exception 'external cutover must start inside its one-time authorization window'
      using errcode = '55000';
  end if;
  if new.performed_by_actor_id not in (
    '00000000-0000-0000-0000-000000000001'::uuid,
    '00000000-0000-0000-0000-000000000002'::uuid
  ) then
    raise exception 'external cutover completion requires a human CEO or CTO operator'
      using errcode = '42501';
  end if;
  if new.canonical_package_hash <> request.canonical_package_hash
     or new.restored_ledger_hash <> request.ledger_hash
     or new.restored_manifest_hash <> request.manifest_hash then
    raise exception 'external cutover completion hashes differ from the approved restore request'
      using errcode = '22000';
  end if;
  if not exists (
    select 1
    from scaler.evidence_environment_attestations attestation
    where attestation.environment_attestation_id = new.verification_attestation_id
      and attestation.evidence_kind = 'production_restore_execution'
      and attestation.evidence_environment = 'production'
      and attestation.source_relation = 'production_restore_cutover_executions'
      and attestation.source_record_id = new.cutover_execution_id
      and attestation.artifact_hash = new.canonical_package_hash
      and attestation.observed_at >= new.completed_at
  ) then
    raise exception 'cutover completion requires a post-operation approved external attestation'
      using errcode = '42501';
  end if;
  return null;
end;
$$;

create trigger production_restore_cutover_authorizations_validate
before insert on scaler.production_restore_cutover_authorizations
for each row execute function scaler.validate_production_restore_cutover_authorization();

create constraint trigger production_restore_cutover_executions_validate
after insert on scaler.production_restore_cutover_executions
deferrable initially deferred
for each row execute function scaler.validate_production_restore_cutover_execution();

create trigger production_restore_cutover_authorizations_reject_mutation
before update or delete on scaler.production_restore_cutover_authorizations
for each row execute function scaler.reject_mutation();

create trigger production_restore_cutover_executions_reject_mutation
before update or delete on scaler.production_restore_cutover_executions
for each row execute function scaler.reject_mutation();

alter table scaler.production_restore_cutover_authorizations enable row level security;
alter table scaler.production_restore_cutover_executions enable row level security;

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('production_restore_cutover_authorizations', 'authoritative', array['cutover_authorization_id'],
   'Short-lived authorization for one externally executed production cutover after isolated staging.'),
  ('production_restore_cutover_executions', 'authoritative', array['cutover_execution_id'],
   'Externally executed production cutover bound to exact hashes and a post-operation environment attestation.');

revoke all on scaler.production_restore_cutover_authorizations from public;
revoke all on scaler.production_restore_cutover_executions from public;
revoke all on function scaler.stage_production_restore_request(uuid, text, uuid) from public;
revoke all on function scaler.execute_production_restore_request(uuid, text, uuid) from public;
revoke all on function scaler.validate_production_restore_cutover_authorization() from public;
revoke all on function scaler.validate_production_restore_cutover_execution() from public;

comment on table scaler.production_restore_executions is
  'Immutable isolated staging evidence for an approved package; it is not a production cutover.';
comment on function scaler.stage_production_restore_request(uuid, text, uuid) is
  'Validates and materializes an approved package in an isolated schema before external cutover.';
comment on function scaler.execute_production_restore_request(uuid, text, uuid) is
  'Disabled self-restore entry point. Production cutover must run through the external platform and be attested afterward.';
