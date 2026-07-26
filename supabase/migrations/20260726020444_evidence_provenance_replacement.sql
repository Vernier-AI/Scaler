set search_path = scaler, public, extensions;

create table scaler.evidence_records (
  evidence_record_id uuid primary key,
  evidence_kind text not null check (evidence_kind in (
    'u02_backup_readiness',
    'u03_recovery_readiness',
    'u04_dreaming_readiness',
    'production_restore_execution'
  )),
  evidence_class text not null check (evidence_class in (
    'synthetic_acceptance', 'observed'
  )),
  evidence_environment text not null check (evidence_environment in (
    'acceptance', 'supabase_project', 'isolated_recovery', 'production'
  )),
  source_relation text not null check (source_relation in (
    'acceptance_fixture',
    'u02_closure_evidence',
    'recovery_closure_evidence',
    'dreaming_metric_windows',
    'production_restore_executions'
  )),
  source_record_id uuid,
  artifact_hash text not null check (artifact_hash ~ '^[0-9a-f]{64}$'),
  source_commit_sha text not null check (source_commit_sha ~ '^[0-9a-f]{40}$'),
  governance_eligible boolean not null,
  supersedes_evidence_record_id uuid unique
    references scaler.evidence_records (evidence_record_id),
  recorded_by_actor_id uuid not null references scaler.actors (actor_id),
  recorded_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> ''),
  unique (source_relation, source_record_id),
  check (
    (evidence_class = 'synthetic_acceptance'
      and evidence_environment = 'acceptance'
      and source_relation = 'acceptance_fixture'
      and source_record_id is null
      and not governance_eligible
      and supersedes_evidence_record_id is null)
    or
    (evidence_class = 'observed'
      and source_relation <> 'acceptance_fixture'
      and source_record_id is not null)
  )
);

create index evidence_records_kind_recorded_idx
on scaler.evidence_records (evidence_kind, recorded_at desc);

create index evidence_records_recorder_idx
on scaler.evidence_records (recorded_by_actor_id);

create view scaler.current_evidence_records
with (security_invoker = true)
as
select evidence.*
from scaler.evidence_records evidence
where not exists (
  select 1
  from scaler.evidence_records successor
  where successor.supersedes_evidence_record_id = evidence.evidence_record_id
);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('evidence_records', 'authoritative', array['evidence_record_id'],
   'Append-only provenance separating ineligible synthetic acceptance evidence from observed governance evidence and its replacements.'),
  ('current_evidence_records', 'projection', '{}'::text[],
   'Rebuildable leaf projection over append-only evidence replacement lineages.');

create function scaler.validate_evidence_record() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  predecessor scaler.evidence_records%rowtype;
  source_exists boolean := false;
begin
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.recorded_by_actor_id
      and actor.actor_kind = 'human'
  ) then
    raise exception 'evidence records require a human recorder' using errcode = '42501';
  end if;

  if new.evidence_class = 'synthetic_acceptance' then
    return new;
  end if;

  if new.evidence_kind = 'u02_backup_readiness'
     and new.source_relation = 'u02_closure_evidence' then
    select exists (
      select 1 from scaler.u02_closure_evidence source
      where source.u02_closure_evidence_id = new.source_record_id
        and source.evidence_hash = new.artifact_hash
    ) into source_exists;
  elsif new.evidence_kind = 'u03_recovery_readiness'
        and new.source_relation = 'recovery_closure_evidence' then
    select exists (
      select 1 from scaler.recovery_closure_evidence source
      where source.recovery_closure_evidence_id = new.source_record_id
        and source.evidence_hash = new.artifact_hash
    ) into source_exists;
  elsif new.evidence_kind = 'u04_dreaming_readiness'
        and new.source_relation = 'dreaming_metric_windows' then
    select exists (
      select 1 from scaler.dreaming_metric_windows source
      where source.dreaming_metric_window_id = new.source_record_id
        and new.artifact_hash = scaler.dreaming_metric_window_evidence_hash(
          source.dreaming_metric_window_id
        )
    ) into source_exists;
  elsif new.evidence_kind = 'production_restore_execution'
        and new.source_relation = 'production_restore_executions' then
    select exists (
      select 1 from scaler.production_restore_executions source
      where source.restore_execution_id = new.source_record_id
        and source.canonical_package_hash = new.artifact_hash
    ) into source_exists;
  end if;

  if not source_exists then
    raise exception 'observed evidence does not resolve to its typed source record and hash'
      using errcode = '22000';
  end if;

  if new.governance_eligible and new.evidence_environment = 'acceptance' then
    raise exception 'acceptance evidence cannot be governance eligible'
      using errcode = '42501';
  end if;

  if new.supersedes_evidence_record_id is not null then
    select * into strict predecessor
    from scaler.evidence_records
    where evidence_record_id = new.supersedes_evidence_record_id;
    if predecessor.evidence_kind <> new.evidence_kind
       or predecessor.recorded_at >= new.recorded_at
       or exists (
         select 1 from scaler.evidence_records successor
         where successor.supersedes_evidence_record_id = predecessor.evidence_record_id
       ) then
      raise exception 'evidence replacement must preserve kind and supersede the current earlier leaf'
        using errcode = '55000';
    end if;
  end if;
  return new;
end;
$$;

create function scaler.dreaming_metric_window_evidence_hash(
  p_dreaming_metric_window_id uuid
) returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.digest(convert_to(concat_ws('|',
    metric.dreaming_metric_window_id::text,
    metric.dreaming_policy_version_id::text,
    metric.window_started_at::text,
    metric.window_ended_at::text,
    metric.observed_shadow_weeks::text,
    metric.shadow_run_count::text,
    metric.proposed_action_count::text,
    metric.reviewed_action_count::text,
    metric.false_correction_count::text,
    metric.false_correction_rate::text,
    metric.dangerous_false_correction_count::text,
    metric.rollback_attempt_count::text,
    metric.rollback_success_count::text,
    metric.rollback_success_rate::text
  ), 'UTF8'), 'sha256'), 'hex')
  from scaler.dreaming_metric_windows metric
  where metric.dreaming_metric_window_id = p_dreaming_metric_window_id
$$;

create function scaler.current_governance_evidence_exists(
  p_evidence_kind text,
  p_source_relation text,
  p_source_record_id uuid,
  p_as_of timestamptz
) returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from scaler.current_evidence_records evidence
    where evidence.evidence_kind = p_evidence_kind
      and evidence.evidence_class = 'observed'
      and evidence.source_relation = p_source_relation
      and evidence.source_record_id = p_source_record_id
      and evidence.governance_eligible
      and evidence.recorded_at <= p_as_of
  )
$$;

create function scaler.require_unknown_slot_governance_evidence() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.slot_status = 'closed' and not scaler.current_governance_evidence_exists(
    case new.unknown_slot_key
      when 'U02' then 'u02_backup_readiness'
      when 'U03' then 'u03_recovery_readiness'
    end,
    case new.unknown_slot_key
      when 'U02' then 'u02_closure_evidence'
      when 'U03' then 'recovery_closure_evidence'
    end,
    new.evidence_id,
    new.effective_at
  ) then
    raise exception '% closure requires current observed governance evidence', new.unknown_slot_key
      using errcode = '42501';
  end if;
  return null;
end;
$$;

create function scaler.require_dreaming_stage_governance_evidence() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not scaler.current_governance_evidence_exists(
    'u04_dreaming_readiness',
    'dreaming_metric_windows',
    new.dreaming_metric_window_id,
    new.effective_at
  ) then
    raise exception 'D1 requires current observed Dreaming governance evidence'
      using errcode = '42501';
  end if;
  return null;
end;
$$;

create trigger evidence_records_validate
before insert on scaler.evidence_records
for each row execute function scaler.validate_evidence_record();

create trigger evidence_records_reject_mutation
before update or delete on scaler.evidence_records
for each row execute function scaler.reject_mutation();

create trigger production_restore_unknown_slot_governance_evidence
after insert on scaler.production_restore_unknown_slot_decisions
for each row execute function scaler.require_unknown_slot_governance_evidence();

create trigger dreaming_stage_governance_evidence
after insert on scaler.dreaming_stage_transitions
for each row execute function scaler.require_dreaming_stage_governance_evidence();

alter table scaler.evidence_records enable row level security;

revoke all on scaler.evidence_records from public;
revoke all on scaler.current_evidence_records from public;
revoke all on function scaler.validate_evidence_record() from public;
revoke all on function scaler.dreaming_metric_window_evidence_hash(uuid) from public;
revoke all on function scaler.current_governance_evidence_exists(text, text, uuid, timestamptz) from public;
revoke all on function scaler.require_unknown_slot_governance_evidence() from public;
revoke all on function scaler.require_dreaming_stage_governance_evidence() from public;

comment on table scaler.evidence_records is
  'Synthetic acceptance evidence is permanently ineligible. Observed evidence replaces it through append-only supersedes links and alone may satisfy governance gates.';
comment on view scaler.current_evidence_records is
  'Current leaf evidence only; historical synthetic and replaced observations remain immutable and queryable.';
