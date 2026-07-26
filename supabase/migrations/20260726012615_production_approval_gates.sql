set search_path = scaler, public, extensions;

create function scaler.governed_transition_approved(
  p_transition_id uuid,
  p_target_ref text,
  p_owner_actor_id uuid,
  p_required_actor_ids uuid[]
) returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from scaler.governance_transitions transition
    where transition.transition_id = p_transition_id
      and transition.target_ref = p_target_ref
      and transition.responsible_owner_actor_id = p_owner_actor_id
      and transition.operation_outcome = 'PASS'
      and transition.effective_at is not null
      and not exists (
        select 1
        from scaler.approval_votes rejected
        where rejected.transition_id = transition.transition_id
          and rejected.outcome = 'reject'
      )
      and not exists (
        select 1
        from unnest(p_required_actor_ids) required(actor_id)
        where not exists (
          select 1
          from scaler.approval_votes vote
          join scaler.actors actor on actor.actor_id = vote.approver_actor_id
          where vote.transition_id = transition.transition_id
            and vote.approver_actor_id = required.actor_id
            and vote.outcome = 'approve'
            and actor.actor_kind = 'human'
        )
      )
  )
$$;

alter table scaler.production_restore_unknown_slot_decisions
  add column governance_transition_id uuid unique
    references scaler.governance_transitions (transition_id),
  add column evidence_ref text,
  add column evidence_id uuid,
  add constraint production_restore_unknown_slot_closure_shape check (
    (slot_status = 'open'
      and governance_transition_id is null
      and evidence_ref is null
      and evidence_id is null)
    or
    (slot_status = 'closed'
      and governance_transition_id is not null
      and evidence_ref is not null
      and evidence_id is not null)
  );

create table scaler.production_restore_requests (
  restore_request_id uuid primary key,
  canonical_package_hash text not null check (canonical_package_hash ~ '^[0-9a-f]{64}$'),
  ledger_hash text not null check (ledger_hash ~ '^[0-9a-f]{64}$'),
  manifest_hash text not null check (manifest_hash ~ '^[0-9a-f]{64}$'),
  target_schema text not null check (
    target_schema ~ '^[a-z][a-z0-9_]*$' and target_schema <> 'scaler'
  ),
  target_environment text not null check (target_environment = 'production'),
  requested_by_actor_id uuid not null references scaler.actors (actor_id),
  requested_at timestamptz not null,
  expires_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> ''),
  unique (target_schema, requested_at),
  check (expires_at > requested_at and expires_at <= requested_at + interval '30 minutes')
);

create index production_restore_requests_requested_by_idx
on scaler.production_restore_requests (requested_by_actor_id);

create table scaler.production_restore_request_approvals (
  restore_request_approval_id uuid primary key,
  restore_request_id uuid not null references scaler.production_restore_requests (restore_request_id),
  approver_actor_id uuid not null references scaler.actors (actor_id),
  approved_at timestamptz not null,
  rationale text not null check (btrim(rationale) <> ''),
  unique (restore_request_id, approver_actor_id)
);

create index production_restore_request_approvals_approver_idx
on scaler.production_restore_request_approvals (approver_actor_id);

create table scaler.production_restore_executions (
  restore_execution_id uuid primary key,
  restore_request_id uuid not null unique
    references scaler.production_restore_requests (restore_request_id),
  executed_by_actor_id uuid not null references scaler.actors (actor_id),
  executed_at timestamptz not null,
  restored_schema text not null,
  canonical_package_hash text not null check (canonical_package_hash ~ '^[0-9a-f]{64}$'),
  operation_outcome scaler.operation_outcome not null check (operation_outcome = 'PASS')
);

create index production_restore_executions_actor_idx
on scaler.production_restore_executions (executed_by_actor_id);

insert into scaler.export_relation_registry (
  relation_name, relation_scope, primary_key_columns, rationale
) values
  ('production_restore_requests', 'authoritative', array['restore_request_id'],
   'Immutable restore intent bound to one package hash, target, and thirty-minute approval window.'),
  ('production_restore_request_approvals', 'authoritative', array['restore_request_approval_id'],
   'Distinct human CEO and CTO approvals scoped to one immutable restore request.'),
  ('production_restore_executions', 'authoritative', array['restore_execution_id'],
   'One-time consumption evidence for an approved production restore request.');

create or replace function scaler.validate_production_restore_unknown_slot_decision()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  required_owner uuid;
  expected_evidence_ref text;
  predecessor scaler.production_restore_unknown_slot_decisions%rowtype;
begin
  required_owner := case new.unknown_slot_key
    when 'U02' then '00000000-0000-0000-0000-000000000001'::uuid
    when 'U03' then '00000000-0000-0000-0000-000000000002'::uuid
  end;
  expected_evidence_ref := case new.unknown_slot_key
    when 'U02' then 'U02ClosureEvidence'
    when 'U03' then 'RecoveryClosureEvidence'
  end;

  if new.owner_actor_id <> required_owner or new.decided_by_actor_id <> required_owner then
    raise exception '% decision requires its canonical owner', new.unknown_slot_key
      using errcode = '42501';
  end if;

  if new.slot_status = 'open' then
    if new.decision_evidence_hash <> encode(
      extensions.digest(convert_to(new.rationale, 'UTF8'), 'sha256'), 'hex'
    ) then
      raise exception 'open decision evidence hash does not match rationale'
        using errcode = '22000';
    end if;
    if exists (
      select 1 from scaler.production_restore_unknown_slot_decisions
      where unknown_slot_key = new.unknown_slot_key
    ) then
      raise exception '% already has an initial open decision', new.unknown_slot_key
        using errcode = '23505';
    end if;
    return new;
  end if;

  if new.evidence_ref <> expected_evidence_ref then
    raise exception '% closure requires % evidence', new.unknown_slot_key, expected_evidence_ref
      using errcode = '22000';
  end if;
  if not scaler.governed_transition_approved(
    new.governance_transition_id,
    'UnknownSlot:' || new.unknown_slot_key,
    required_owner,
    array[
      '00000000-0000-0000-0000-000000000001'::uuid,
      '00000000-0000-0000-0000-000000000002'::uuid
    ]
  ) then
    raise exception '% closure requires distinct CEO and CTO approvals', new.unknown_slot_key
      using errcode = '42501';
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

create function scaler.validate_production_restore_request() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = new.requested_by_actor_id
      and actor.actor_kind = 'human'
      and actor.actor_role in ('ceo', 'cto')
  ) then
    raise exception 'production restore request requires a human CEO or CTO'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create function scaler.validate_production_restore_request_approval() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  request scaler.production_restore_requests%rowtype;
begin
  select * into strict request
  from scaler.production_restore_requests
  where restore_request_id = new.restore_request_id;
  if new.approver_actor_id not in (
    '00000000-0000-0000-0000-000000000001'::uuid,
    '00000000-0000-0000-0000-000000000002'::uuid
  ) then
    raise exception 'restore approval is limited to the human CEO and CTO'
      using errcode = '42501';
  end if;
  if new.approved_at < request.requested_at or new.approved_at > request.expires_at then
    raise exception 'restore approval is outside the request approval window'
      using errcode = '22000';
  end if;
  return new;
end;
$$;

create function scaler.production_restore_request_approved(p_restore_request_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
    select 1
    from unnest(array[
      '00000000-0000-0000-0000-000000000001'::uuid,
      '00000000-0000-0000-0000-000000000002'::uuid
    ]) required(actor_id)
    where not exists (
      select 1
      from scaler.production_restore_request_approvals approval
      join scaler.actors actor on actor.actor_id = approval.approver_actor_id
      where approval.restore_request_id = p_restore_request_id
        and approval.approver_actor_id = required.actor_id
        and actor.actor_kind = 'human'
    )
  )
$$;

create function scaler.execute_production_restore_request(
  p_restore_request_id uuid,
  p_canonical_package text,
  p_executed_by_actor_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  request scaler.production_restore_requests%rowtype;
  package jsonb;
  execution_id uuid := extensions.gen_random_uuid();
  execution_time timestamptz := clock_timestamp();
begin
  perform scaler.assert_production_restore_policy();
  select * into strict request
  from scaler.production_restore_requests
  where restore_request_id = p_restore_request_id
  for update;

  if execution_time > request.expires_at or execution_time < request.requested_at then
    raise exception 'production restore request is expired or not yet active'
      using errcode = '55000';
  end if;
  if not scaler.production_restore_request_approved(request.restore_request_id) then
    raise exception 'production restore requires distinct CEO and CTO request approvals'
      using errcode = '42501';
  end if;
  if exists (
    select 1 from scaler.production_restore_request_approvals approval
    where approval.restore_request_id = request.restore_request_id
      and approval.approved_at > execution_time
  ) then
    raise exception 'production restore approval cannot be future-dated at execution'
      using errcode = '55000';
  end if;
  if exists (
    select 1 from scaler.production_restore_executions execution
    where execution.restore_request_id = request.restore_request_id
  ) then
    raise exception 'production restore request has already been consumed'
      using errcode = '55000';
  end if;
  if scaler.canonical_export_sha256(p_canonical_package) <> request.canonical_package_hash then
    raise exception 'production restore package differs from the approved package hash'
      using errcode = '22000';
  end if;
  begin
    package := p_canonical_package::jsonb;
  exception when others then
    raise exception 'production restore package is not valid JSON' using errcode = '22023';
  end;
  if package -> 'manifest' ->> 'ledger_hash' <> request.ledger_hash
     or package ->> 'manifest_hash' <> request.manifest_hash then
    raise exception 'production restore ledger or manifest hash differs from approval'
      using errcode = '22000';
  end if;
  if not exists (
    select 1 from scaler.actors actor
    where actor.actor_id = p_executed_by_actor_id
      and actor.actor_kind = 'human'
      and actor.actor_role in ('ceo', 'cto')
  ) then
    raise exception 'production restore execution requires a human CEO or CTO'
      using errcode = '42501';
  end if;

  insert into scaler.production_restore_executions (
    restore_execution_id, restore_request_id, executed_by_actor_id, executed_at,
    restored_schema, canonical_package_hash, operation_outcome
  ) values (
    execution_id, request.restore_request_id, p_executed_by_actor_id, execution_time,
    request.target_schema, request.canonical_package_hash, 'PASS'
  );
  perform scaler.restore_canonical_export(p_canonical_package, request.target_schema, false);
  return execution_id;
end;
$$;

create or replace function scaler.restore_production_canonical_export(
  p_canonical_package text,
  p_target_schema text
) returns void
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'legacy production restore path is disabled; use an approved one-time restore request'
    using errcode = '55000';
end;
$$;

create trigger production_restore_requests_validate
before insert on scaler.production_restore_requests
for each row execute function scaler.validate_production_restore_request();

create trigger production_restore_request_approvals_validate
before insert on scaler.production_restore_request_approvals
for each row execute function scaler.validate_production_restore_request_approval();

create trigger production_restore_requests_reject_mutation
before update or delete on scaler.production_restore_requests
for each row execute function scaler.reject_mutation();

create trigger production_restore_request_approvals_reject_mutation
before update or delete on scaler.production_restore_request_approvals
for each row execute function scaler.reject_mutation();

create trigger production_restore_executions_reject_mutation
before update or delete on scaler.production_restore_executions
for each row execute function scaler.reject_mutation();

alter table scaler.production_restore_requests enable row level security;
alter table scaler.production_restore_request_approvals enable row level security;
alter table scaler.production_restore_executions enable row level security;

revoke all on scaler.production_restore_requests from public;
revoke all on scaler.production_restore_request_approvals from public;
revoke all on scaler.production_restore_executions from public;
revoke all on function scaler.governed_transition_approved(uuid, text, uuid, uuid[]) from public;
revoke all on function scaler.validate_production_restore_unknown_slot_decision() from public;
revoke all on function scaler.validate_production_restore_request() from public;
revoke all on function scaler.validate_production_restore_request_approval() from public;
revoke all on function scaler.production_restore_request_approved(uuid) from public;
revoke all on function scaler.execute_production_restore_request(uuid, text, uuid) from public;

comment on table scaler.production_restore_requests is
  'Immutable thirty-minute production restore intent bound to one canonical package and one target schema.';
comment on table scaler.production_restore_request_approvals is
  'Per-execution approvals; both the human CEO and human CTO must approve the exact restore request.';
comment on function scaler.restore_production_canonical_export(text, text) is
  'Disabled legacy entry point. Production restore requires execute_production_restore_request and cannot reuse an approval.';
