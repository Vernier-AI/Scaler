set search_path = scaler, public, extensions;

create table scaler.actor_auth_bindings (
  actor_auth_binding_id uuid primary key,
  actor_id uuid not null references scaler.actors (actor_id),
  auth_user_id uuid not null,
  identity_source text not null check (identity_source in (
    'supabase_auth', 'acceptance_fixture'
  )),
  valid_from timestamptz not null,
  valid_until timestamptz not null,
  verified_by_actor_id uuid not null references scaler.actors (actor_id),
  verification_evidence_hash text not null check (
    verification_evidence_hash ~ '^[0-9a-f]{64}$'
  ),
  rationale text not null check (btrim(rationale) <> ''),
  check (valid_until > valid_from),
  check (valid_until <= valid_from + interval '366 days'),
  unique (auth_user_id, valid_from)
);

create index actor_auth_bindings_actor_window_idx
on scaler.actor_auth_bindings (actor_id, valid_from, valid_until);

create index actor_auth_bindings_auth_user_window_idx
on scaler.actor_auth_bindings (auth_user_id, valid_from, valid_until);

create index actor_auth_bindings_verifier_idx
on scaler.actor_auth_bindings (verified_by_actor_id);

do $$
begin
  if to_regclass('auth.users') is not null then
    alter table scaler.actor_auth_bindings
      add constraint actor_auth_bindings_auth_user_fk
      foreign key (auth_user_id) references auth.users (id) on delete restrict;
  end if;
end;
$$;

create function scaler.validate_actor_auth_binding() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  auth_user_exists boolean;
begin
  if not exists (
    select 1
    from scaler.actors actor
    where actor.actor_id = new.actor_id
      and actor.actor_kind = 'human'
  ) then
    raise exception 'only a human actor can bind to a Supabase Auth identity'
      using errcode = '42501';
  end if;
  if new.verified_by_actor_id <> '00000000-0000-0000-0000-000000000003'::uuid then
    raise exception 'actor authentication bindings require security-lead verification'
      using errcode = '42501';
  end if;
  if new.identity_source = 'acceptance_fixture' and not (
    current_database() = 'scaler_acceptance'
    and pg_has_role(session_user, 'pg_database_owner', 'member')
  ) then
    raise exception 'acceptance identity bindings are limited to the isolated acceptance database owner'
      using errcode = '42501';
  end if;
  if new.identity_source = 'supabase_auth' then
    if to_regclass('auth.users') is not null then
      execute 'select exists (select 1 from auth.users where id = $1)'
      into auth_user_exists
      using new.auth_user_id;
      if not auth_user_exists then
        raise exception 'actor authentication binding does not reference a Supabase Auth user'
          using errcode = '23503';
      end if;
    elsif current_database() <> 'scaler_acceptance' then
      raise exception 'Supabase Auth identity table is unavailable outside acceptance'
        using errcode = '55000';
    end if;
  end if;
  if exists (
    select 1
    from scaler.actor_auth_bindings binding
    where binding.actor_id = new.actor_id
      and tstzrange(binding.valid_from, binding.valid_until, '[)')
        && tstzrange(new.valid_from, new.valid_until, '[)')
  ) then
    raise exception 'human actor authentication binding windows cannot overlap'
      using errcode = '23P01';
  end if;
  if exists (
    select 1
    from scaler.actor_auth_bindings binding
    where binding.auth_user_id = new.auth_user_id
      and tstzrange(binding.valid_from, binding.valid_until, '[)')
        && tstzrange(new.valid_from, new.valid_until, '[)')
  ) then
    raise exception 'Supabase Auth identity binding windows cannot overlap'
      using errcode = '23P01';
  end if;
  return new;
end;
$$;

create function scaler.current_request_auth_subject() returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  subject_text text;
  claims_text text;
begin
  subject_text := nullif(current_setting('request.jwt.claim.sub', true), '');
  if subject_text is null then
    claims_text := nullif(current_setting('request.jwt.claims', true), '');
    if claims_text is not null then
      subject_text := claims_text::jsonb ->> 'sub';
    end if;
  end if;
  if subject_text is null then
    return null;
  end if;
  return subject_text::uuid;
exception
  when invalid_text_representation or invalid_parameter_value then
    return null;
end;
$$;

create function scaler.require_request_actor_binding(p_actor_id uuid) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  request_subject uuid;
  request_time timestamptz := statement_timestamp();
begin
  if current_database() = 'scaler_acceptance'
     and pg_has_role(session_user, 'pg_database_owner', 'member')
     and coalesce(
       current_setting('scaler.acceptance_actor_binding_mode', true),
       'fixture'
     ) <> 'enforce' then
    return;
  end if;

  request_subject := scaler.current_request_auth_subject();
  if request_subject is null or not exists (
    select 1
    from scaler.actor_auth_bindings binding
    where binding.actor_id = p_actor_id
      and binding.auth_user_id = request_subject
      and binding.identity_source = 'supabase_auth'
      and request_time >= binding.valid_from
      and request_time < binding.valid_until
  ) then
    raise exception 'approval actor does not match the authenticated Supabase user'
      using errcode = '42501';
  end if;
end;
$$;

create function scaler.validate_authenticated_actor_write() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid;
begin
  actor_id := (to_jsonb(new) ->> tg_argv[0])::uuid;
  perform scaler.require_request_actor_binding(actor_id);
  return new;
end;
$$;

create trigger approval_votes_authenticated_actor_validate
before insert on scaler.approval_votes
for each row execute function scaler.validate_authenticated_actor_write('approver_actor_id');

create trigger production_restore_requests_authenticated_actor_validate
before insert on scaler.production_restore_requests
for each row execute function scaler.validate_authenticated_actor_write('requested_by_actor_id');

create trigger production_restore_request_approvals_authenticated_actor_validate
before insert on scaler.production_restore_request_approvals
for each row execute function scaler.validate_authenticated_actor_write('approver_actor_id');

create trigger production_restore_executions_authenticated_actor_validate
before insert on scaler.production_restore_executions
for each row execute function scaler.validate_authenticated_actor_write('executed_by_actor_id');

create trigger evidence_environment_attestations_authenticated_actor_validate
before insert on scaler.evidence_environment_attestations
for each row execute function scaler.validate_authenticated_actor_write('attested_by_actor_id');

create trigger production_restore_cutover_authorizations_authenticated_actor_validate
before insert on scaler.production_restore_cutover_authorizations
for each row execute function scaler.validate_authenticated_actor_write('authorized_by_actor_id');

create trigger production_restore_cutover_executions_authenticated_actor_validate
before insert on scaler.production_restore_cutover_executions
for each row execute function scaler.validate_authenticated_actor_write('performed_by_actor_id');

create trigger actor_auth_bindings_validate
before insert on scaler.actor_auth_bindings
for each row execute function scaler.validate_actor_auth_binding();

create trigger actor_auth_bindings_reject_mutation
before update or delete on scaler.actor_auth_bindings
for each row execute function scaler.reject_mutation();

alter table scaler.actor_auth_bindings enable row level security;

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values (
  'actor_auth_bindings', 'authoritative', array['actor_auth_binding_id'],
  'Append-only, security-verified binding from a human actor to a Supabase Auth subject; approvals are rejected when the request subject differs.'
);

revoke all on scaler.actor_auth_bindings from public;
revoke all on function scaler.validate_actor_auth_binding() from public;
revoke all on function scaler.current_request_auth_subject() from public;
revoke all on function scaler.require_request_actor_binding(uuid) from public;
revoke all on function scaler.validate_authenticated_actor_write() from public;

do $$
declare
  role_name text;
begin
  foreach role_name in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = role_name) then
      execute format('revoke all on scaler.actor_auth_bindings from %I', role_name);
      execute format(
        'revoke all on function scaler.validate_actor_auth_binding() from %I',
        role_name
      );
      execute format(
        'revoke all on function scaler.current_request_auth_subject() from %I',
        role_name
      );
      execute format(
        'revoke all on function scaler.require_request_actor_binding(uuid) from %I',
        role_name
      );
      execute format(
        'revoke all on function scaler.validate_authenticated_actor_write() from %I',
        role_name
      );
    end if;
  end loop;
end;
$$;

comment on table scaler.actor_auth_bindings is
  'Immutable identity-control records. Production bindings must reference auth.users; no binding is seeded or inferred.';
comment on function scaler.require_request_actor_binding(uuid) is
  'Fail-closed actor check for approval and restore writes. Only the isolated scaler_acceptance database owner receives the fixture bypass.';
