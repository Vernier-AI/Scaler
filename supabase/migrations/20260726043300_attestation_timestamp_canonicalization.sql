set search_path = scaler, public, extensions;

create or replace function scaler.evidence_environment_attestation_payload_hash(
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
    'observed_at_utc_binary', encode(
      pg_catalog.timestamptz_send(p_observed_at), 'hex'
    ),
    'governance_transition_id', p_governance_transition_id,
    'attested_by_actor_id', p_attested_by_actor_id,
    'recorded_at_utc_binary', encode(
      pg_catalog.timestamptz_send(p_recorded_at), 'hex'
    ),
    'rationale', p_rationale
  )::text, 'UTF8'), 'sha256'), 'hex')
$$;

revoke all on function scaler.evidence_environment_attestation_payload_hash(
  uuid, text, text, text, uuid, text, text, text, text,
  timestamptz, uuid, uuid, timestamptz, text
) from public;

comment on function scaler.evidence_environment_attestation_payload_hash(
  uuid, text, text, text, uuid, text, text, text, text,
  timestamptz, uuid, uuid, timestamptz, text
) is
  'TimeZone-independent attestation hash; timestamptz values use canonical UTC binary encoding.';
