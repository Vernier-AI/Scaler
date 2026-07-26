set search_path = scaler, public, extensions;

begin;

with unblinding as (
  select
    'e3400000-0000-0000-0000-000000000001'::uuid as calibration_unblinding_event_id,
    'e3100000-0000-0000-0000-000000000001'::uuid as evaluation_session_id,
    'b3000000-0000-0000-0000-000000000001'::uuid as blueprint_version_id,
    'd3000000-0000-0000-0000-000000000001'::uuid as decision_taxonomy_version_id,
    'e3000000-0000-0000-0000-000000000001'::uuid as evaluation_policy_version_id,
    '00000000-0000-0000-0000-000000000001'::uuid as requested_by_actor_id,
    '2026-07-25T06:51:00Z'::timestamptz as unblinded_at
)
insert into scaler.calibration_unblinding_events
select unblinding.*,
  encode(extensions.digest(convert_to(jsonb_build_object(
    'calibration_unblinding_event_id', calibration_unblinding_event_id,
    'evaluation_session_id', evaluation_session_id,
    'blueprint_version_id', blueprint_version_id,
    'decision_taxonomy_version_id', decision_taxonomy_version_id,
    'evaluation_policy_version_id', evaluation_policy_version_id,
    'requested_by_actor_id', requested_by_actor_id,
    'unblinded_at', unblinded_at
  )::text, 'UTF8'), 'sha256'), 'hex')
from unblinding;

commit;
