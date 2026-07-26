set search_path = scaler, public, extensions;

create table scaler.evidence_environment_attestations (
  environment_attestation_id uuid primary key,
  evidence_kind text not null check (evidence_kind in (
    'u02_backup_readiness',
    'u03_recovery_readiness',
    'u04_dreaming_readiness',
    'production_restore_execution'
  )),
  evidence_environment text not null check (evidence_environment in (
    'supabase_project', 'isolated_recovery', 'production'
  )),
  source_relation text not null check (source_relation in (
    'u02_closure_evidence',
    'recovery_closure_evidence',
    'dreaming_metric_windows',
    'production_restore_executions'
  )),
  source_record_id uuid not null,
  artifact_hash text not null check (artifact_hash ~ '^[0-9a-f]{64}$'),
  external_provider text not null check (
    btrim(external_provider) <> ''
    and lower(external_provider) not in ('scaler', 'acceptance', 'fixture')
  ),
  external_attestation_ref text not null unique check (
    btrim(external_attestation_ref) <> ''
  ),
  external_attestation_hash text not null unique check (
    external_attestation_hash ~ '^[0-9a-f]{64}$'
  ),
  observed_at timestamptz not null,
  governance_transition_id uuid not null unique
    references scaler.governance_transitions (transition_id),
  attested_by_actor_id uuid not null references scaler.actors (actor_id),
  recorded_at timestamptz not null check (recorded_at >= observed_at),
  rationale text not null check (btrim(rationale) <> ''),
  unique (evidence_kind, source_relation, source_record_id, artifact_hash)
);

create index evidence_environment_attestations_attestor_idx
on scaler.evidence_environment_attestations (attested_by_actor_id);

create function scaler.validate_evidence_environment_attestation() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  transition_effective_at timestamptz;
begin
  if new.attested_by_actor_id <> '00000000-0000-0000-0000-000000000003'::uuid
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       'EvidenceEnvironmentAttestation:' || new.environment_attestation_id::text,
       '00000000-0000-0000-0000-000000000003'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid,
         '00000000-0000-0000-0000-000000000003'::uuid
       ]
     ) then
    raise exception 'environment attestation requires security ownership plus CEO, CTO, and security approval'
      using errcode = '42501';
  end if;

  select transition.effective_at into strict transition_effective_at
  from scaler.governance_transitions transition
  where transition.transition_id = new.governance_transition_id;
  if new.observed_at > transition_effective_at
     or transition_effective_at > new.recorded_at then
    raise exception 'environment attestation timing must be observation, approval, then recording'
      using errcode = '22000';
  end if;
  return new;
end;
$$;

create trigger evidence_environment_attestations_validate
before insert on scaler.evidence_environment_attestations
for each row execute function scaler.validate_evidence_environment_attestation();

create trigger evidence_environment_attestations_reject_mutation
before update or delete on scaler.evidence_environment_attestations
for each row execute function scaler.reject_mutation();

alter table scaler.evidence_environment_attestations enable row level security;

alter table scaler.evidence_records
  add column environment_attestation_id uuid
    references scaler.evidence_environment_attestations (environment_attestation_id),
  add constraint evidence_records_environment_attestation_shape check (
    (evidence_class = 'synthetic_acceptance' and environment_attestation_id is null)
    or
    (evidence_class = 'observed' and (
      not governance_eligible or environment_attestation_id is not null
    ))
  ) not valid;

do $$
begin
  if not exists (
    select 1
    from scaler.evidence_records evidence
    where not (
      (evidence.evidence_class = 'synthetic_acceptance'
        and evidence.environment_attestation_id is null)
      or
      (evidence.evidence_class = 'observed' and (
        not evidence.governance_eligible
        or evidence.environment_attestation_id is not null
      ))
    )
  ) then
    execute 'alter table scaler.evidence_records validate constraint evidence_records_environment_attestation_shape';
  end if;
end;
$$;

create index evidence_records_environment_attestation_idx
on scaler.evidence_records (environment_attestation_id);

create or replace view scaler.current_evidence_records
with (security_invoker = true)
as
select evidence.*
from scaler.evidence_records evidence
where not exists (
  select 1
  from scaler.evidence_records successor
  where successor.supersedes_evidence_record_id = evidence.evidence_record_id
);

create function scaler.require_evidence_environment_attestation() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.evidence_class = 'synthetic_acceptance' then
    if new.environment_attestation_id is not null then
      raise exception 'synthetic acceptance evidence cannot carry an environment attestation'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.governance_eligible and not exists (
    select 1
    from scaler.evidence_environment_attestations attestation
    where attestation.environment_attestation_id = new.environment_attestation_id
      and attestation.evidence_kind = new.evidence_kind
      and attestation.evidence_environment = new.evidence_environment
      and attestation.source_relation = new.source_relation
      and attestation.source_record_id = new.source_record_id
      and attestation.artifact_hash = new.artifact_hash
      and attestation.recorded_at <= new.recorded_at
  ) then
    raise exception 'governance-eligible observed evidence requires an exact approved external environment attestation'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger evidence_records_environment_attestation_guard
before insert on scaler.evidence_records
for each row execute function scaler.require_evidence_environment_attestation();

create or replace function scaler.current_governance_evidence_exists(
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
    join scaler.evidence_environment_attestations attestation
      on attestation.environment_attestation_id = evidence.environment_attestation_id
    where evidence.evidence_kind = p_evidence_kind
      and evidence.evidence_class = 'observed'
      and evidence.source_relation = p_source_relation
      and evidence.source_record_id = p_source_record_id
      and evidence.governance_eligible
      and evidence.recorded_at <= p_as_of
      and attestation.evidence_kind = evidence.evidence_kind
      and attestation.evidence_environment = evidence.evidence_environment
      and attestation.source_relation = evidence.source_relation
      and attestation.source_record_id = evidence.source_record_id
      and attestation.artifact_hash = evidence.artifact_hash
      and attestation.recorded_at <= evidence.recorded_at
  )
$$;

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values (
  'evidence_environment_attestations', 'authoritative', array['environment_attestation_id'],
  'Security-owned external environment attestations approved by CEO, CTO, and security for exact observed evidence.'
);

revoke all on scaler.evidence_environment_attestations from public;
revoke all on function scaler.validate_evidence_environment_attestation() from public;
revoke all on function scaler.require_evidence_environment_attestation() from public;

comment on table scaler.evidence_environment_attestations is
  'Immutable external environment attestations binding exact evidence to a provider reference and three human approvals.';
