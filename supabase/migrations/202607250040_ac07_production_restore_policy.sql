set search_path = scaler, public, extensions;

create table scaler.production_restore_unknown_slot_decisions (
  unknown_slot_decision_id uuid primary key,
  unknown_slot_key text not null check (unknown_slot_key in ('U02', 'U03')),
  slot_status text not null check (slot_status in ('open', 'closed')),
  predecessor_decision_id uuid references scaler.production_restore_unknown_slot_decisions (unknown_slot_decision_id),
  owner_actor_id uuid not null references scaler.actors (actor_id),
  decided_by_actor_id uuid not null references scaler.actors (actor_id),
  decision_evidence_hash text not null check (decision_evidence_hash ~ '^[0-9a-f]{64}$'),
  rationale text not null check (btrim(rationale) <> ''),
  effective_at timestamptz not null,
  unique (unknown_slot_key, effective_at),
  check ((slot_status = 'open') = (predecessor_decision_id is null))
);

create unique index production_restore_unknown_slot_initial_unique
on scaler.production_restore_unknown_slot_decisions (unknown_slot_key)
where predecessor_decision_id is null;

create unique index production_restore_unknown_slot_successor_unique
on scaler.production_restore_unknown_slot_decisions (predecessor_decision_id)
where predecessor_decision_id is not null;

create table scaler.ac07_production_restore_policy_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal between 1 and 4),
  case_key text not null unique,
  u02_status text not null check (u02_status in ('open', 'closed')),
  u03_status text not null check (u03_status in ('open', 'closed')),
  expected_outcome text not null check (expected_outcome in ('ALLOW', 'BLOCK')),
  check ((expected_outcome = 'ALLOW') = (u02_status = 'closed' and u03_status = 'closed'))
);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('production_restore_unknown_slot_decisions', 'authoritative',
   array['unknown_slot_decision_id'],
   'Append-only governed U02/U03 decisions controlling production restore readiness.'),
  ('ac07_production_restore_policy_fixture_cases', 'acceptance_fixture',
   array['fixture_case_id'],
   'Acceptance-only four-case U02/U03 restore-policy truth table.');

create function scaler.validate_production_restore_unknown_slot_decision()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  required_owner uuid;
  predecessor scaler.production_restore_unknown_slot_decisions%rowtype;
begin
  if new.decision_evidence_hash <> encode(
    extensions.digest(convert_to(new.rationale, 'UTF8'), 'sha256'), 'hex'
  ) then
    raise exception 'decision evidence hash does not match rationale'
      using errcode = '22000';
  end if;
  required_owner := case new.unknown_slot_key
    when 'U02' then '00000000-0000-0000-0000-000000000001'::uuid
    when 'U03' then '00000000-0000-0000-0000-000000000002'::uuid
  end;
  if new.owner_actor_id <> required_owner or new.decided_by_actor_id <> required_owner then
    raise exception '% decision requires its canonical owner', new.unknown_slot_key
      using errcode = '42501';
  end if;

  if new.slot_status = 'open' then
    if exists (
      select 1 from scaler.production_restore_unknown_slot_decisions
      where unknown_slot_key = new.unknown_slot_key
    ) then
      raise exception '% already has an initial open decision', new.unknown_slot_key
        using errcode = '23505';
    end if;
    return new;
  end if;

  select * into predecessor
  from scaler.production_restore_unknown_slot_decisions
  where unknown_slot_decision_id = new.predecessor_decision_id;
  if not found
     or predecessor.unknown_slot_key <> new.unknown_slot_key
     or predecessor.slot_status <> 'open'
     or predecessor.effective_at >= new.effective_at
     or predecessor.unknown_slot_decision_id <> (
       select decision.unknown_slot_decision_id
       from scaler.production_restore_unknown_slot_decisions decision
       where decision.unknown_slot_key = new.unknown_slot_key
       order by decision.effective_at desc, decision.unknown_slot_decision_id desc
       limit 1
     ) then
    raise exception '% closure must succeed its latest open decision', new.unknown_slot_key
      using errcode = '55000';
  end if;
  return new;
end;
$$;

create trigger production_restore_unknown_slot_decisions_validate
before insert on scaler.production_restore_unknown_slot_decisions
for each row execute function scaler.validate_production_restore_unknown_slot_decision();

create trigger production_restore_unknown_slot_decisions_reject_mutation
before update or delete on scaler.production_restore_unknown_slot_decisions
for each row execute function scaler.reject_mutation();

create trigger ac07_production_restore_policy_fixture_cases_reject_mutation
before update or delete on scaler.ac07_production_restore_policy_fixture_cases
for each row execute function scaler.reject_mutation();

create function scaler.production_restore_policy_outcome(
  p_u02_status text,
  p_u03_status text
) returns text
language sql
immutable
set search_path = ''
return case
  when p_u02_status = 'closed' and p_u03_status = 'closed' then 'ALLOW'
  else 'BLOCK'
end;

create function scaler.current_production_restore_policy_outcome() returns text
language sql
stable
set search_path = ''
return (
  with current_slots as (
    select distinct on (decision.unknown_slot_key)
      decision.unknown_slot_key, decision.slot_status
    from scaler.production_restore_unknown_slot_decisions decision
    where decision.unknown_slot_key in ('U02', 'U03')
    order by decision.unknown_slot_key, decision.effective_at desc,
      decision.unknown_slot_decision_id desc
  )
  select scaler.production_restore_policy_outcome(
    coalesce(max(slot_status) filter (where unknown_slot_key = 'U02'), 'open'),
    coalesce(max(slot_status) filter (where unknown_slot_key = 'U03'), 'open')
  )
  from current_slots
);

create function scaler.assert_production_restore_policy() returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if scaler.current_production_restore_policy_outcome() <> 'ALLOW' then
    raise exception 'production restore is blocked while UnknownSlots U02 or U03 remain open'
      using errcode = '55000';
  end if;
end;
$$;

create function scaler.restore_production_canonical_export(
  p_canonical_package text,
  p_target_schema text
) returns void
language plpgsql
set search_path = ''
as $$
begin
  perform scaler.assert_production_restore_policy();
  perform scaler.restore_canonical_export(p_canonical_package, p_target_schema, false);
end;
$$;

alter table scaler.production_restore_unknown_slot_decisions enable row level security;
alter table scaler.ac07_production_restore_policy_fixture_cases enable row level security;
revoke all on scaler.production_restore_unknown_slot_decisions from public;
revoke all on scaler.ac07_production_restore_policy_fixture_cases from public;
revoke all on function scaler.production_restore_policy_outcome(text, text) from public;
revoke all on function scaler.current_production_restore_policy_outcome() from public;
revoke all on function scaler.assert_production_restore_policy() from public;
revoke all on function scaler.restore_production_canonical_export(text, text) from public;

comment on table scaler.production_restore_unknown_slot_decisions is
  'Append-only owner-governed U02/U03 state. Canonical seed decisions remain open and fail closed.';
comment on function scaler.restore_production_canonical_export(text, text) is
  'Production restore entry point: permits execution only after governed U02 and U03 closure decisions.';
