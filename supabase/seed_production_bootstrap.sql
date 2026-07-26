set search_path = scaler, public, extensions;

begin;

insert into scaler.actors (
  actor_id, actor_kind, display_name, actor_role, human_sponsor_actor_id
) values
  ('00000000-0000-0000-0000-000000000001', 'human', 'Vernier CEO', 'ceo', null),
  ('00000000-0000-0000-0000-000000000002', 'human', 'Vernier CTO', 'cto', null),
  ('00000000-0000-0000-0000-000000000003', 'human', 'Vernier Security Lead', 'security_lead', null);

commit;
