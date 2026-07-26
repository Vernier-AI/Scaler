set search_path = scaler, public, extensions;

create extension if not exists btree_gist with schema extensions;

alter table scaler.actor_auth_bindings
  add constraint actor_auth_bindings_actor_window_excl exclude using gist (
    actor_id with =,
    tstzrange(valid_from, valid_until, '[)') with &&
  );

alter table scaler.actor_auth_bindings
  add constraint actor_auth_bindings_auth_user_window_excl exclude using gist (
    auth_user_id with =,
    tstzrange(valid_from, valid_until, '[)') with &&
  );

comment on constraint actor_auth_bindings_actor_window_excl
on scaler.actor_auth_bindings is
  'Forward migration: serializes concurrent binding windows for one governed actor.';

comment on constraint actor_auth_bindings_auth_user_window_excl
on scaler.actor_auth_bindings is
  'Forward migration: serializes concurrent binding windows for one Supabase Auth user.';
