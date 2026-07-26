set search_path = scaler, public, extensions;

create table scaler.retention_policy_versions (
  retention_policy_version_id uuid primary key,
  version_label text not null unique check (btrim(version_label) <> ''),
  governance_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  policy_document_hash text not null unique check (policy_document_hash ~ '^[0-9a-f]{64}$'),
  effective_at timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  supersedes_policy_version_id uuid unique
    references scaler.retention_policy_versions (retention_policy_version_id)
);

create index retention_policy_versions_creator_idx
on scaler.retention_policy_versions (created_by_actor_id);

create table scaler.retention_rules (
  retention_rule_id uuid primary key,
  retention_policy_version_id uuid not null
    references scaler.retention_policy_versions (retention_policy_version_id),
  data_class text not null check (
    data_class in (
      'knowledge_ledger', 'audit_evidence', 'security_records', 'financial_records',
      'source_artifacts', 'runtime_telemetry'
    )
  ),
  retention_days integer check (retention_days is null or retention_days >= 30),
  retain_indefinitely boolean not null,
  deletion_mode text not null check (deletion_mode in ('cryptographic_erase', 'verified_delete', 'archive_then_delete')),
  legal_hold_overrides_deletion boolean not null check (legal_hold_overrides_deletion),
  rationale text not null check (btrim(rationale) <> ''),
  unique (retention_policy_version_id, data_class),
  check (retain_indefinitely = (retention_days is null))
);

create index retention_rules_policy_idx
on scaler.retention_rules (retention_policy_version_id);

create table scaler.legal_holds (
  legal_hold_id uuid primary key,
  subject_ref text not null check (btrim(subject_ref) <> ''),
  hold_status text not null check (hold_status in ('active', 'released')),
  predecessor_hold_id uuid unique references scaler.legal_holds (legal_hold_id),
  evidence_hash text not null check (evidence_hash ~ '^[0-9a-f]{64}$'),
  decided_by_actor_id uuid not null references scaler.actors (actor_id),
  decided_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> ''),
  check (
    (hold_status = 'active' and predecessor_hold_id is null)
    or (hold_status = 'released' and predecessor_hold_id is not null)
  )
);

create index legal_holds_subject_idx on scaler.legal_holds (subject_ref, decided_at);
create index legal_holds_decider_idx on scaler.legal_holds (decided_by_actor_id);

create table scaler.storage_backup_policy_versions (
  storage_backup_policy_version_id uuid primary key,
  version_label text not null unique check (btrim(version_label) <> ''),
  governance_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  policy_document_hash text not null unique check (policy_document_hash ~ '^[0-9a-f]{64}$'),
  database_backup_interval_hours integer not null check (database_backup_interval_hours between 1 and 24),
  storage_backup_interval_hours integer not null check (storage_backup_interval_hours between 1 and 24),
  offsite_copy_required boolean not null check (offsite_copy_required),
  encryption_required boolean not null check (encryption_required),
  restore_test_interval_days integer not null check (restore_test_interval_days between 7 and 90),
  effective_at timestamptz not null,
  created_by_actor_id uuid not null references scaler.actors (actor_id),
  supersedes_policy_version_id uuid unique
    references scaler.storage_backup_policy_versions (storage_backup_policy_version_id)
);

create index storage_backup_policy_versions_creator_idx
on scaler.storage_backup_policy_versions (created_by_actor_id);

create table scaler.storage_backup_runs (
  storage_backup_run_id uuid primary key,
  storage_backup_policy_version_id uuid not null
    references scaler.storage_backup_policy_versions (storage_backup_policy_version_id),
  started_at timestamptz not null,
  completed_at timestamptz not null check (completed_at >= started_at),
  status scaler.run_status not null,
  database_backup_hash text not null check (database_backup_hash ~ '^[0-9a-f]{64}$'),
  storage_manifest_hash text not null check (storage_manifest_hash ~ '^[0-9a-f]{64}$'),
  storage_object_count bigint not null check (storage_object_count >= 0),
  storage_total_bytes bigint not null check (storage_total_bytes >= 0),
  encrypted_offsite_location_ref text not null check (
    btrim(encrypted_offsite_location_ref) <> ''
    and encrypted_offsite_location_ref !~* '(password|secret|token|access_key)='
  ),
  initiated_by_actor_id uuid not null references scaler.actors (actor_id),
  check (status in ('succeeded', 'failed'))
);

create index storage_backup_runs_policy_completed_idx
on scaler.storage_backup_runs (storage_backup_policy_version_id, completed_at desc);
create index storage_backup_runs_initiator_idx
on scaler.storage_backup_runs (initiated_by_actor_id);

create table scaler.u02_closure_evidence (
  u02_closure_evidence_id uuid primary key,
  retention_policy_version_id uuid not null
    references scaler.retention_policy_versions (retention_policy_version_id),
  storage_backup_policy_version_id uuid not null
    references scaler.storage_backup_policy_versions (storage_backup_policy_version_id),
  storage_backup_run_id uuid not null unique
    references scaler.storage_backup_runs (storage_backup_run_id),
  evaluated_at timestamptz not null,
  evidence_hash text not null unique check (evidence_hash ~ '^[0-9a-f]{64}$'),
  evaluated_by_actor_id uuid not null references scaler.actors (actor_id),
  unique (retention_policy_version_id, storage_backup_policy_version_id)
);

create index u02_closure_evidence_evaluator_idx
on scaler.u02_closure_evidence (evaluated_by_actor_id);
create index u02_closure_evidence_storage_policy_idx
on scaler.u02_closure_evidence (storage_backup_policy_version_id);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('retention_policy_versions', 'authoritative', array['retention_policy_version_id'],
   'Human-governed immutable retention and deletion policy versions.'),
  ('retention_rules', 'authoritative', array['retention_rule_id'],
   'Per-data-class retention, deletion, and legal-hold behavior.'),
  ('legal_holds', 'authoritative', array['legal_hold_id'],
   'Append-only legal-hold and release decisions; holds override deletion.'),
  ('storage_backup_policy_versions', 'authoritative', array['storage_backup_policy_version_id'],
   'Human-governed database plus Storage backup requirements.'),
  ('storage_backup_runs', 'authoritative', array['storage_backup_run_id'],
   'Observed database and Storage backup manifest evidence without credentials.'),
  ('u02_closure_evidence', 'authoritative', array['u02_closure_evidence_id'],
   'Validated U02 evidence binding approved retention and backup policies to a successful backup.');

create function scaler.validate_retention_policy_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.created_by_actor_id <> '00000000-0000-0000-0000-000000000001'::uuid
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'RetentionPolicy:' || new.retention_policy_version_id::text,
       '00000000-0000-0000-0000-000000000001'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid
       ]
     ) then
    raise exception 'retention policy requires CEO ownership and distinct CEO/CTO approval'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_storage_backup_policy_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.created_by_actor_id <> '00000000-0000-0000-0000-000000000001'::uuid
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'StorageBackupPolicy:' || new.storage_backup_policy_version_id::text,
       '00000000-0000-0000-0000-000000000001'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid
       ]
     ) then
    raise exception 'storage backup policy requires CEO ownership and distinct CEO/CTO approval'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_legal_hold() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  predecessor scaler.legal_holds%rowtype;
begin
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.decided_by_actor_id and actor.actor_kind = 'human'
  ) then
    raise exception 'legal hold decisions require a human actor' using errcode = '42501';
  end if;
  if new.hold_status = 'released' then
    select * into strict predecessor
    from scaler.legal_holds where legal_hold_id = new.predecessor_hold_id;
    if predecessor.subject_ref <> new.subject_ref
       or predecessor.hold_status <> 'active'
       or predecessor.decided_at >= new.decided_at then
      raise exception 'legal hold release must succeed the active hold for the same subject'
        using errcode = '55000';
    end if;
  end if;
  return new;
end;
$$;

create function scaler.u02_closure_evidence_hash(
  p_retention_policy_version_id uuid,
  p_storage_backup_policy_version_id uuid,
  p_storage_backup_run_id uuid
) returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.digest(convert_to(concat_ws('|',
    retention.retention_policy_version_id::text,
    retention.policy_document_hash,
    backup_policy.storage_backup_policy_version_id::text,
    backup_policy.policy_document_hash,
    backup_run.storage_backup_run_id::text,
    backup_run.database_backup_hash,
    backup_run.storage_manifest_hash,
    backup_run.storage_object_count::text,
    backup_run.storage_total_bytes::text
  ), 'UTF8'), 'sha256'), 'hex')
  from scaler.retention_policy_versions retention
  join scaler.storage_backup_policy_versions backup_policy
    on backup_policy.storage_backup_policy_version_id = p_storage_backup_policy_version_id
  join scaler.storage_backup_runs backup_run
    on backup_run.storage_backup_run_id = p_storage_backup_run_id
   and backup_run.storage_backup_policy_version_id = backup_policy.storage_backup_policy_version_id
  where retention.retention_policy_version_id = p_retention_policy_version_id
$$;

create function scaler.validate_u02_closure_evidence() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  backup_run scaler.storage_backup_runs%rowtype;
  required_rule_count integer;
begin
  select * into strict backup_run
  from scaler.storage_backup_runs
  where storage_backup_run_id = new.storage_backup_run_id
    and storage_backup_policy_version_id = new.storage_backup_policy_version_id;
  select count(*) into required_rule_count
  from scaler.retention_rules rule
  where rule.retention_policy_version_id = new.retention_policy_version_id
    and rule.data_class in (
      'knowledge_ledger', 'audit_evidence', 'security_records', 'financial_records'
    );
  if required_rule_count <> 4 then
    raise exception 'U02 requires retention rules for ledger, audit, security, and finance data'
      using errcode = '55000';
  end if;
  if backup_run.status <> 'succeeded'
     or backup_run.completed_at > new.evaluated_at
     or backup_run.completed_at < new.evaluated_at - interval '24 hours' then
    raise exception 'U02 requires a successful database and Storage backup within twenty-four hours'
      using errcode = '55000';
  end if;
  if new.evidence_hash <> scaler.u02_closure_evidence_hash(
    new.retention_policy_version_id,
    new.storage_backup_policy_version_id,
    new.storage_backup_run_id
  ) then
    raise exception 'U02 evidence hash does not bind the approved policies and backup manifest'
      using errcode = '22000';
  end if;
  if new.evaluated_by_actor_id not in (
    '00000000-0000-0000-0000-000000000001'::uuid,
    '00000000-0000-0000-0000-000000000002'::uuid
  ) then
    raise exception 'U02 evidence evaluation requires the CEO or CTO' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger retention_policy_versions_validate
before insert on scaler.retention_policy_versions
for each row execute function scaler.validate_retention_policy_version();

create trigger storage_backup_policy_versions_validate
before insert on scaler.storage_backup_policy_versions
for each row execute function scaler.validate_storage_backup_policy_version();

create trigger legal_holds_validate
before insert on scaler.legal_holds
for each row execute function scaler.validate_legal_hold();

create trigger u02_closure_evidence_validate
before insert on scaler.u02_closure_evidence
for each row execute function scaler.validate_u02_closure_evidence();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'retention_policy_versions', 'retention_rules', 'legal_holds',
    'storage_backup_policy_versions', 'storage_backup_runs', 'u02_closure_evidence'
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

revoke all on function scaler.u02_closure_evidence_hash(uuid, uuid, uuid) from public;
revoke all on function scaler.validate_retention_policy_version() from public;
revoke all on function scaler.validate_storage_backup_policy_version() from public;
revoke all on function scaler.validate_legal_hold() from public;
revoke all on function scaler.validate_u02_closure_evidence() from public;

comment on table scaler.retention_rules is
  'Legal holds always override deletion. A null retention_days value is explicit indefinite retention.';
comment on table scaler.storage_backup_runs is
  'Backup evidence includes database and Storage hashes because Supabase database backups do not contain Storage objects.';
