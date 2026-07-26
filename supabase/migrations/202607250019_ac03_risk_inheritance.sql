create type scaler.risk_flag_type as enum ('confidentiality', 'legal', 'edit_restriction');
create type scaler.risk_flag_origin as enum ('local', 'inherited');

create table scaler.risk_flags (
  risk_flag_id uuid primary key,
  target_ref text not null,
  risk_flag_type scaler.risk_flag_type not null,
  origin scaler.risk_flag_origin not null,
  activated_at timestamptz not null,
  deactivated_at timestamptz,
  activated_by_actor_id uuid not null references scaler.actors (actor_id),
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  source_flag_id uuid references scaler.risk_flags (risk_flag_id),
  inheritance_path text[],
  check (deactivated_at is null or deactivated_at > activated_at),
  check (
    (origin = 'local' and source_flag_id is null and inheritance_path is null)
    or (origin = 'inherited' and source_flag_id is not null and cardinality(inheritance_path) >= 2)
  )
);

create table scaler.review_requirements (
  review_requirement_id uuid primary key,
  target_ref text not null,
  requirement_type text not null check (requirement_type = 'legal_review_required'),
  source_ref text not null,
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  activated_at timestamptz not null,
  deactivated_at timestamptz,
  policy_version_id uuid not null,
  check (deactivated_at is null or deactivated_at > activated_at)
);

create table scaler.risk_inheritance_fixture_cases (
  fixture_case_id uuid primary key,
  ordinal integer not null unique check (ordinal between 1 and 12),
  stable_key text not null unique,
  entity_scope text not null unique,
  evaluated_at timestamptz not null,
  expected_result jsonb not null
);

create function scaler.validate_risk_provenance() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(distinct revision_id)
      from unnest(new.source_revision_refs) revision_id
      join scaler.source_revisions on source_revision_id = revision_id)
     <> cardinality(new.source_revision_refs) then
    raise exception '% source revision references must be unique and resolve', tg_table_name;
  end if;
  return new;
end;
$$;

create function scaler.evaluate_risk_inheritance(requested_at timestamptz)
returns table (
  target_ref text,
  risk_flag_type scaler.risk_flag_type,
  source_flag_id uuid,
  inheritance_path text[]
)
language sql
stable
security definer
set search_path = ''
as $$
with recursive reachable(source_ref, target_ref, inheritance_path) as (
  select
    case assertion.predicate when 'contains' then assertion.from_ref else assertion.to_ref end,
    case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end,
    array[
      case assertion.predicate when 'contains' then assertion.from_ref else assertion.to_ref end,
      case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end
    ]
  from scaler.relationship_assertion_history assertion
  where assertion.predicate in ('contains', 'part_of', 'derived_from')
    and assertion.governance_status = 'approved'
    and assertion.valid_from <= requested_at
    and (assertion.valid_to is null or requested_at < assertion.valid_to)
  union all
  select
    reachable.source_ref,
    case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end,
    reachable.inheritance_path || case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end
  from reachable
  join scaler.relationship_assertion_history assertion
    on case assertion.predicate when 'contains' then assertion.from_ref else assertion.to_ref end = reachable.target_ref
  where assertion.predicate in ('contains', 'part_of', 'derived_from')
    and assertion.governance_status = 'approved'
    and assertion.valid_from <= requested_at
    and (assertion.valid_to is null or requested_at < assertion.valid_to)
    and not (case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end = any(reachable.inheritance_path))
), ranked as (
  select
    reachable.target_ref,
    flag.risk_flag_type,
    flag.risk_flag_id,
    reachable.inheritance_path,
    row_number() over (
      partition by reachable.target_ref, flag.risk_flag_type, flag.risk_flag_id
      order by cardinality(reachable.inheritance_path), reachable.inheritance_path
    ) as path_rank
  from scaler.risk_flags flag
  join reachable on reachable.source_ref = flag.target_ref
  where flag.origin = 'local'
    and flag.risk_flag_type in ('confidentiality', 'edit_restriction')
    and flag.activated_at <= requested_at
    and (flag.deactivated_at is null or requested_at < flag.deactivated_at)
)
select ranked.target_ref, ranked.risk_flag_type, ranked.risk_flag_id, ranked.inheritance_path
from ranked
where path_rank = 1;
$$;

create function scaler.evaluate_legal_review_requirements(requested_at timestamptz)
returns table (
  target_ref text,
  review_requirement_id uuid,
  inheritance_path text[]
)
language sql
stable
security definer
set search_path = ''
as $$
with recursive reachable(source_ref, target_ref, inheritance_path) as (
  select
    case assertion.predicate when 'contains' then assertion.from_ref else assertion.to_ref end,
    case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end,
    array[
      case assertion.predicate when 'contains' then assertion.from_ref else assertion.to_ref end,
      case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end
    ]
  from scaler.relationship_assertion_history assertion
  where assertion.predicate in ('contains', 'part_of', 'derived_from')
    and assertion.governance_status = 'approved'
    and assertion.valid_from <= requested_at
    and (assertion.valid_to is null or requested_at < assertion.valid_to)
  union all
  select
    reachable.source_ref,
    case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end,
    reachable.inheritance_path || case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end
  from reachable
  join scaler.relationship_assertion_history assertion
    on case assertion.predicate when 'contains' then assertion.from_ref else assertion.to_ref end = reachable.target_ref
  where assertion.predicate in ('contains', 'part_of', 'derived_from')
    and assertion.governance_status = 'approved'
    and assertion.valid_from <= requested_at
    and (assertion.valid_to is null or requested_at < assertion.valid_to)
    and not (case assertion.predicate when 'contains' then assertion.to_ref else assertion.from_ref end = any(reachable.inheritance_path))
), ranked as (
  select
    reachable.target_ref,
    requirement.review_requirement_id,
    reachable.inheritance_path,
    row_number() over (
      partition by reachable.target_ref, requirement.review_requirement_id
      order by cardinality(reachable.inheritance_path), reachable.inheritance_path
    ) as path_rank
  from scaler.review_requirements requirement
  join reachable on reachable.source_ref = requirement.target_ref
  where requirement.requirement_type = 'legal_review_required'
    and requirement.activated_at <= requested_at
    and (requirement.deactivated_at is null or requested_at < requirement.deactivated_at)
)
select ranked.target_ref, ranked.review_requirement_id, ranked.inheritance_path
from ranked
where path_rank = 1;
$$;

create function scaler.risk_inheritance_snapshot(requested_scope text, requested_at timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
select jsonb_build_object(
  'risk_flags', coalesce((
    select jsonb_agg(jsonb_build_object(
      'target_ref', inherited.target_ref,
      'risk_flag_type', inherited.risk_flag_type
    ) order by inherited.target_ref, inherited.risk_flag_type)
    from scaler.evaluate_risk_inheritance(requested_at) inherited
    where inherited.target_ref like requested_scope || '%'
  ), '[]'::jsonb),
  'review_requirements', coalesce((
    select jsonb_agg(jsonb_build_object(
      'target_ref', inherited.target_ref,
      'requirement_type', 'legal_review_required'
    ) order by inherited.target_ref)
    from scaler.evaluate_legal_review_requirements(requested_at) inherited
    where inherited.target_ref like requested_scope || '%'
  ), '[]'::jsonb)
);
$$;

create trigger risk_flags_validate_provenance before insert on scaler.risk_flags
for each row execute function scaler.validate_risk_provenance();
create trigger review_requirements_validate_provenance before insert on scaler.review_requirements
for each row execute function scaler.validate_risk_provenance();
create trigger risk_flags_reject_mutation before update or delete on scaler.risk_flags
for each row execute function scaler.reject_mutation();
create trigger review_requirements_reject_mutation before update or delete on scaler.review_requirements
for each row execute function scaler.reject_mutation();
create trigger risk_inheritance_fixture_cases_reject_mutation before update or delete on scaler.risk_inheritance_fixture_cases
for each row execute function scaler.reject_mutation();

alter table scaler.risk_flags enable row level security;
alter table scaler.review_requirements enable row level security;
alter table scaler.risk_inheritance_fixture_cases enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on function scaler.evaluate_risk_inheritance is 'Evaluates sparse confidentiality and edit-restriction inheritance as of a time without persisting a projection.';
comment on function scaler.evaluate_legal_review_requirements is 'Propagates review obligations separately; a legal review requirement is never represented as an inherited legal conclusion.';
