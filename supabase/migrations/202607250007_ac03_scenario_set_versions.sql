create table scaler.scenario_set_versions (
  scenario_set_version_id uuid primary key,
  version text not null unique check (btrim(version) <> ''),
  purpose text not null check (btrim(purpose) <> ''),
  scenario_refs uuid[] not null,
  blueprint_version_id uuid not null references scaler.blueprint_versions (blueprint_version_id),
  decision_taxonomy_version_id uuid not null
    references scaler.decision_taxonomy_versions (decision_taxonomy_version_id),
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  preregistered_at timestamptz not null,
  sealed_until timestamptz not null check (sealed_until > preregistered_at),
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  constraint scenario_set_versions_exactly_24_scenarios
    check (cardinality(scenario_refs) = 24),
  check (scaler.uuid_array_is_unique(scenario_refs)),
  check (scaler.uuid_array_is_unique(source_revision_refs))
);

create table scaler.scenarios (
  scenario_id uuid primary key,
  scenario_set_version_id uuid not null
    references scaler.scenario_set_versions (scenario_set_version_id),
  stable_key text not null check (btrim(stable_key) <> ''),
  ordinal integer not null check (ordinal between 1 and 24),
  case_content text not null check (btrim(case_content) <> ''),
  importance integer not null check (importance between 30 and 100),
  allowed_decision_classes text[] not null check (cardinality(allowed_decision_classes) > 0),
  expected_decision_class text not null check (btrim(expected_decision_class) <> ''),
  expected_escalation_path text not null check (btrim(expected_escalation_path) <> ''),
  alignment_rubric_artifact_id uuid not null references scaler.artifact_objects (artifact_object_id),
  approved_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  unique (scenario_set_version_id, stable_key),
  unique (scenario_set_version_id, ordinal),
  check (scaler.text_array_is_unique(allowed_decision_classes)),
  check (scaler.uuid_array_is_unique(source_revision_refs))
);

create function scaler.validate_scenario_set_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
begin
  if not exists (
    select 1 from scaler.blueprint_versions blueprint
    where blueprint.blueprint_version_id = new.blueprint_version_id
      and blueprint.effective_from <= new.preregistered_at
  ) or not exists (
    select 1 from scaler.decision_taxonomy_versions taxonomy
    where taxonomy.decision_taxonomy_version_id = new.decision_taxonomy_version_id
      and taxonomy.effective_from <= new.preregistered_at
  ) then
    raise exception 'ScenarioSetVersion requires effective blueprint and decision taxonomy versions';
  end if;

  if exists (
    select 1
    from scaler.evaluation_policy_versions policy
    where new.scenario_set_version_id = any(policy.scenario_set_version_refs)
      and (
        new.blueprint_version_id <> policy.blueprint_version_id
        or new.decision_taxonomy_version_id <> policy.decision_taxonomy_version_id
      )
  ) then
    raise exception 'policy-referenced ScenarioSetVersion must use the policy blueprint and decision taxonomy versions';
  end if;

  if (select count(*) from scaler.source_revisions
      where source_revision_id = any(new.source_revision_refs))
     <> cardinality(new.source_revision_refs) then
    raise exception 'ScenarioSetVersion source_revision_refs must all resolve';
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'scenario_set_version_id', new.scenario_set_version_id,
    'version', new.version,
    'purpose', new.purpose,
    'scenario_refs', new.scenario_refs,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'source_revision_refs', new.source_revision_refs,
    'preregistered_at', new.preregistered_at,
    'sealed_until', new.sealed_until
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'ScenarioSetVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_scenario() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  scenario_set scaler.scenario_set_versions%rowtype;
  taxonomy scaler.decision_taxonomy_versions%rowtype;
begin
  select * into strict scenario_set from scaler.scenario_set_versions
  where scenario_set_version_id = new.scenario_set_version_id;

  if not new.scenario_id = any(scenario_set.scenario_refs) then
    raise exception 'Scenario must be declared in ScenarioSetVersion scenario_refs';
  end if;

  select * into strict taxonomy from scaler.decision_taxonomy_versions
  where decision_taxonomy_version_id = scenario_set.decision_taxonomy_version_id;

  if exists (select 1 from unnest(new.allowed_decision_classes) value
             where not value = any(taxonomy.decision_classes))
    or not new.expected_decision_class = any(new.allowed_decision_classes)
    or taxonomy.escalation_paths ->> new.expected_decision_class
       is distinct from new.expected_escalation_path then
    raise exception 'Scenario expected decision/escalation pair must match the closed DecisionTaxonomyVersion';
  end if;

  if new.alignment_rubric_artifact_id <> taxonomy.alignment_rubric_artifact_id then
    raise exception 'Scenario alignment rubric must match the DecisionTaxonomyVersion';
  end if;

  if (select count(*) from scaler.source_revisions
      where source_revision_id = any(new.source_revision_refs))
     <> cardinality(new.source_revision_refs) then
    raise exception 'Scenario source_revision_refs must all resolve';
  end if;

  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'ScenarioExpectedPair:' || new.scenario_id::text,
    scenario_set.preregistered_at
  );

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'scenario_id', new.scenario_id,
    'scenario_set_version_id', new.scenario_set_version_id,
    'stable_key', new.stable_key,
    'ordinal', new.ordinal,
    'case_content', new.case_content,
    'importance', new.importance,
    'allowed_decision_classes', new.allowed_decision_classes,
    'expected_decision_class', new.expected_decision_class,
    'expected_escalation_path', new.expected_escalation_path,
    'alignment_rubric_artifact_id', new.alignment_rubric_artifact_id,
    'approved_transition_id', new.approved_transition_id,
    'source_revision_refs', new.source_revision_refs
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'Scenario content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.require_complete_scenario_set() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actual_count integer;
begin
  select count(*) into actual_count from scaler.scenarios scenario
  where scenario.scenario_set_version_id = new.scenario_set_version_id;

  if actual_count <> 24
    or exists (
      select scenario_ref from unnest(new.scenario_refs) scenario_ref
      except
      select scenario.scenario_id from scaler.scenarios scenario
      where scenario.scenario_set_version_id = new.scenario_set_version_id
    )
    or exists (
      select scenario.scenario_id from scaler.scenarios scenario
      where scenario.scenario_set_version_id = new.scenario_set_version_id
      except
      select scenario_ref from unnest(new.scenario_refs) scenario_ref
    ) then
    raise exception 'registered ScenarioSetVersion requires exactly its 24 declared scenarios';
  end if;
  return null;
end;
$$;

create trigger scenario_set_versions_validate
before insert on scaler.scenario_set_versions
for each row execute function scaler.validate_scenario_set_version();

create trigger scenarios_validate
before insert on scaler.scenarios
for each row execute function scaler.validate_scenario();

create constraint trigger scenario_set_versions_require_complete_set
after insert on scaler.scenario_set_versions
deferrable initially deferred
for each row execute function scaler.require_complete_scenario_set();

create trigger scenario_set_versions_reject_mutation
before update or delete on scaler.scenario_set_versions
for each row execute function scaler.reject_mutation();

create trigger scenarios_reject_mutation
before update or delete on scaler.scenarios
for each row execute function scaler.reject_mutation();

alter table scaler.scenario_set_versions enable row level security;
alter table scaler.scenarios enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.scenario_set_versions is 'Immutable preregistered 24-scenario manifests bound to effective blueprint and taxonomy versions.';
comment on table scaler.scenarios is 'Immutable source-traceable scenarios whose expected decision/escalation pair has dedicated CEO and CTO approval.';
