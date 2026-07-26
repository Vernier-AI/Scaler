set search_path = scaler, public, extensions;

create function scaler.evidence_environment_attestation_payload_hash(
  p_environment_attestation_id uuid,
  p_evidence_kind text,
  p_evidence_environment text,
  p_source_relation text,
  p_source_record_id uuid,
  p_artifact_hash text,
  p_external_provider text,
  p_external_attestation_ref text,
  p_external_attestation_hash text,
  p_observed_at timestamptz,
  p_governance_transition_id uuid,
  p_attested_by_actor_id uuid,
  p_recorded_at timestamptz,
  p_rationale text
) returns text
language sql
immutable
strict
set search_path = ''
as $$
  select encode(extensions.digest(convert_to(jsonb_build_object(
    'environment_attestation_id', p_environment_attestation_id,
    'evidence_kind', p_evidence_kind,
    'evidence_environment', p_evidence_environment,
    'source_relation', p_source_relation,
    'source_record_id', p_source_record_id,
    'artifact_hash', p_artifact_hash,
    'external_provider', p_external_provider,
    'external_attestation_ref', p_external_attestation_ref,
    'external_attestation_hash', p_external_attestation_hash,
    'observed_at', p_observed_at,
    'governance_transition_id', p_governance_transition_id,
    'attested_by_actor_id', p_attested_by_actor_id,
    'recorded_at', p_recorded_at,
    'rationale', p_rationale
  )::text, 'UTF8'), 'sha256'), 'hex')
$$;

create function scaler.evidence_environment_attestation_target_ref(
  p_environment_attestation_id uuid,
  p_evidence_kind text,
  p_evidence_environment text,
  p_source_relation text,
  p_source_record_id uuid,
  p_artifact_hash text,
  p_external_provider text,
  p_external_attestation_ref text,
  p_external_attestation_hash text,
  p_observed_at timestamptz,
  p_governance_transition_id uuid,
  p_attested_by_actor_id uuid,
  p_recorded_at timestamptz,
  p_rationale text
) returns text
language sql
immutable
strict
set search_path = ''
as $$
  select 'EvidenceEnvironmentAttestation:'
    || p_environment_attestation_id::text
    || ':sha256:'
    || scaler.evidence_environment_attestation_payload_hash(
      p_environment_attestation_id,
      p_evidence_kind,
      p_evidence_environment,
      p_source_relation,
      p_source_record_id,
      p_artifact_hash,
      p_external_provider,
      p_external_attestation_ref,
      p_external_attestation_hash,
      p_observed_at,
      p_governance_transition_id,
      p_attested_by_actor_id,
      p_recorded_at,
      p_rationale
    )
$$;

create or replace function scaler.validate_evidence_environment_attestation() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  transition_effective_at timestamptz;
  approval_target_ref text;
begin
  approval_target_ref := scaler.evidence_environment_attestation_target_ref(
    new.environment_attestation_id,
    new.evidence_kind,
    new.evidence_environment,
    new.source_relation,
    new.source_record_id,
    new.artifact_hash,
    new.external_provider,
    new.external_attestation_ref,
    new.external_attestation_hash,
    new.observed_at,
    new.governance_transition_id,
    new.attested_by_actor_id,
    new.recorded_at,
    new.rationale
  );

  if new.attested_by_actor_id <> '00000000-0000-0000-0000-000000000003'::uuid
     or not scaler.governed_transition_approved(
       new.governance_transition_id,
       approval_target_ref,
       '00000000-0000-0000-0000-000000000003'::uuid,
       array[
         '00000000-0000-0000-0000-000000000001'::uuid,
         '00000000-0000-0000-0000-000000000002'::uuid,
         '00000000-0000-0000-0000-000000000003'::uuid
       ]
     ) then
    raise exception 'environment attestation requires security ownership and CEO, CTO, and security approval of its complete payload hash'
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

revoke all on function scaler.evidence_environment_attestation_payload_hash(
  uuid, text, text, text, uuid, text, text, text, text,
  timestamptz, uuid, uuid, timestamptz, text
) from public;
revoke all on function scaler.evidence_environment_attestation_target_ref(
  uuid, text, text, text, uuid, text, text, text, text,
  timestamptz, uuid, uuid, timestamptz, text
) from public;
revoke all on function scaler.validate_evidence_environment_attestation() from public;

comment on function scaler.evidence_environment_attestation_target_ref(
  uuid, text, text, text, uuid, text, text, text, text,
  timestamptz, uuid, uuid, timestamptz, text
) is
  'Approval target containing the SHA-256 of every attestation field; post-vote initial-insert substitution is rejected.';
