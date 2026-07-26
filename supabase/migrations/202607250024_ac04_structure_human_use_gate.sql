create function scaler.require_human_structure_qualified_use() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (
    select 1
    from scaler.actors actor
    where actor.actor_id = new.human_actor_id
      and actor.actor_kind = 'human'
  ) then
    raise exception 'Structure qualified use requires a human Actor'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger structure_qualified_uses_require_human
before insert on scaler.structure_qualified_uses
for each row execute function scaler.require_human_structure_qualified_use();

revoke all on function scaler.require_human_structure_qualified_use() from public;

comment on function scaler.require_human_structure_qualified_use is
  'Closes the two-human promotion gate against agent identities stored in human_actor_id.';
