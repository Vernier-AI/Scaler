create type scaler.evaluation_threshold_status as enum ('calibration', 'frozen', 'retired');

create table scaler.blueprint_versions (
  blueprint_version_id uuid primary key,
  version text not null unique check (btrim(version) <> ''),
  title text not null check (btrim(title) <> ''),
  governing_claim_revision_refs text[] not null check (cardinality(governing_claim_revision_refs) > 0),
  governing_relationship_assertion_refs text[] not null check (cardinality(governing_relationship_assertion_refs) > 0),
  source_revision_refs uuid[] not null check (cardinality(source_revision_refs) > 0),
  approved_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  effective_from timestamptz not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.decision_taxonomy_versions (
  decision_taxonomy_version_id uuid primary key,
  version text not null unique check (btrim(version) <> ''),
  decision_classes text[] not null check (cardinality(decision_classes) > 0),
  escalation_paths jsonb not null check (jsonb_typeof(escalation_paths) = 'object'),
  alignment_rubric_artifact_id uuid not null references scaler.artifact_objects (artifact_object_id),
  approved_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  effective_from timestamptz not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.threshold_selection_rule_versions (
  threshold_selection_rule_version_id uuid primary key,
  version text not null unique check (version = 'threshold_selection_rule_v1'),
  policy_range jsonb not null check (jsonb_typeof(policy_range) = 'object'),
  calculation_method jsonb not null check (jsonb_typeof(calculation_method) = 'object'),
  calibration_session_count integer not null check (calibration_session_count = 2),
  requires_disjoint_sealed_holdout boolean not null check (requires_disjoint_sealed_holdout),
  approved_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  effective_from timestamptz not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$')
);

create table scaler.evaluation_policy_versions (
  evaluation_policy_version_id uuid primary key,
  version_number integer not null check (version_number > 0),
  predecessor_evaluation_policy_version_id uuid unique
    references scaler.evaluation_policy_versions (evaluation_policy_version_id),
  scenario_set_version_refs uuid[] not null check (cardinality(scenario_set_version_refs) > 0),
  blueprint_version_id uuid not null references scaler.blueprint_versions (blueprint_version_id),
  decision_taxonomy_version_id uuid not null references scaler.decision_taxonomy_versions (decision_taxonomy_version_id),
  participant_roles text[] not null check (cardinality(participant_roles) > 0),
  metrics jsonb not null check (jsonb_typeof(metrics) = 'object'),
  threshold_selection_rule_version_id uuid not null
    references scaler.threshold_selection_rule_versions (threshold_selection_rule_version_id),
  blueprint_alignment_threshold numeric(4,3) not null,
  critical_blueprint_alignment_threshold numeric(4,3) not null,
  threshold_status scaler.evaluation_threshold_status not null,
  approved_transition_id uuid not null unique references scaler.governance_transitions (transition_id),
  effective_from timestamptz not null,
  content_hash text not null unique check (content_hash ~ '^[0-9a-f]{64}$'),
  unique (evaluation_policy_version_id, version_number),
  check (
    (version_number = 1 and predecessor_evaluation_policy_version_id is null)
    or (version_number > 1 and predecessor_evaluation_policy_version_id is not null)
  )
);

create unique index evaluation_policy_versions_one_root_per_scope
  on scaler.evaluation_policy_versions (
    blueprint_version_id,
    decision_taxonomy_version_id,
    threshold_selection_rule_version_id,
    scenario_set_version_refs
  )
  where version_number = 1;

create function scaler.uuid_array_is_unique(values_to_check uuid[]) returns boolean
language sql
immutable
strict
set search_path = ''
as $$
  select cardinality(values_to_check) = (select count(distinct value) from unnest(values_to_check) value)
$$;

create function scaler.text_array_is_unique(values_to_check text[]) returns boolean
language sql
immutable
strict
set search_path = ''
as $$
  select cardinality(values_to_check) = (select count(distinct value) from unnest(values_to_check) value)
$$;

alter table scaler.blueprint_versions
  add check (scaler.uuid_array_is_unique(source_revision_refs)),
  add check (scaler.text_array_is_unique(governing_claim_revision_refs)),
  add check (scaler.text_array_is_unique(governing_relationship_assertion_refs));

alter table scaler.decision_taxonomy_versions
  add check (scaler.text_array_is_unique(decision_classes));

alter table scaler.evaluation_policy_versions
  add check (scaler.uuid_array_is_unique(scenario_set_version_refs)),
  add check (scaler.text_array_is_unique(participant_roles));

create function scaler.require_joint_executive_approval(
  requested_transition_id uuid,
  expected_target_ref text,
  record_effective_from timestamptz
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  transition_matches boolean;
  executive_role_count integer;
begin
  select coalesce(bool_and(
    transition.target_ref = expected_target_ref
    and transition.from_status = 'candidate'
    and transition.to_status = 'approved'
    and transition.operation_outcome = 'PASS'
    and transition.effective_at is not null
    and transition.effective_at <= record_effective_from
  ), false)
  into transition_matches
  from scaler.governance_transitions transition
  where transition.transition_id = requested_transition_id;

  if not transition_matches then
    raise exception 'version requires its effective candidate-to-approved PASS GovernanceTransition';
  end if;

  select count(distinct actor.actor_role)
  into executive_role_count
  from scaler.approval_votes vote
  join scaler.actors actor on actor.actor_id = vote.approver_actor_id
  where vote.transition_id = requested_transition_id
    and vote.outcome = 'approve'
    and actor.actor_kind = 'human'
    and actor.actor_role in ('ceo', 'cto')
    and vote.satisfies_requirement_keys @> array[actor.actor_role];

  if executive_role_count <> 2 then
    raise exception 'version requires distinct human CEO and CTO approval votes';
  end if;
end;
$$;

create function scaler.validate_blueprint_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
begin
  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'BlueprintVersion:' || new.blueprint_version_id::text,
    new.effective_from
  );
  if (select count(*) from scaler.source_revisions where source_revision_id = any(new.source_revision_refs))
     <> cardinality(new.source_revision_refs) then
    raise exception 'BlueprintVersion source_revision_refs must all resolve';
  end if;
  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'blueprint_version_id', new.blueprint_version_id,
    'version', new.version,
    'title', new.title,
    'governing_claim_revision_refs', new.governing_claim_revision_refs,
    'governing_relationship_assertion_refs', new.governing_relationship_assertion_refs,
    'source_revision_refs', new.source_revision_refs,
    'approved_transition_id', new.approved_transition_id,
    'effective_from', new.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'BlueprintVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_decision_taxonomy_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
begin
  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'DecisionTaxonomyVersion:' || new.decision_taxonomy_version_id::text,
    new.effective_from
  );
  if exists (select 1 from unnest(new.decision_classes) value where btrim(value) = '') then
    raise exception 'DecisionTaxonomyVersion decision classes must be non-empty';
  end if;
  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'version', new.version,
    'decision_classes', new.decision_classes,
    'escalation_paths', new.escalation_paths,
    'alignment_rubric_artifact_id', new.alignment_rubric_artifact_id,
    'approved_transition_id', new.approved_transition_id,
    'effective_from', new.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'DecisionTaxonomyVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_threshold_selection_rule_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  range_keys text[];
  blueprint_keys text[];
  critical_keys text[];
  raw_agreement_keys text[];
  fleiss_kappa_keys text[];
  calculation_keys text[];
begin
  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'ThresholdSelectionRuleVersion:' || new.threshold_selection_rule_version_id::text,
    new.effective_from
  );

  select array_agg(key order by key) into range_keys
  from jsonb_object_keys(new.policy_range) key;
  select array_agg(key order by key) into blueprint_keys
  from jsonb_object_keys(new.policy_range -> 'blueprint_alignment') key;
  select array_agg(key order by key) into critical_keys
  from jsonb_object_keys(new.policy_range -> 'critical_blueprint_alignment') key;
  select array_agg(key order by key) into raw_agreement_keys
  from jsonb_object_keys(new.policy_range -> 'raw_agreement') key;
  select array_agg(key order by key) into fleiss_kappa_keys
  from jsonb_object_keys(new.policy_range -> 'fleiss_kappa') key;
  select array_agg(key order by key) into calculation_keys
  from jsonb_object_keys(new.calculation_method) key;

  if range_keys is distinct from array[
      'blueprint_alignment', 'critical_blueprint_alignment',
      'fleiss_kappa', 'raw_agreement', 'relation'
    ]::text[]
    or blueprint_keys is distinct from array['maximum', 'minimum']::text[]
    or critical_keys is distinct from array['maximum', 'minimum']::text[]
    or raw_agreement_keys is distinct from array['maximum', 'minimum']::text[]
    or fleiss_kappa_keys is distinct from array['maximum', 'minimum']::text[]
    or calculation_keys is distinct from array[
      'confidence_level', 'lower_quantile', 'resample_algorithm', 'resample_count',
      'resample_unit', 'rounding', 'statistic'
    ]::text[]
    or jsonb_typeof(new.policy_range -> 'blueprint_alignment' -> 'minimum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'blueprint_alignment' -> 'maximum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'critical_blueprint_alignment' -> 'minimum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'critical_blueprint_alignment' -> 'maximum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'raw_agreement' -> 'minimum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'raw_agreement' -> 'maximum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'fleiss_kappa' -> 'minimum') <> 'number'
    or jsonb_typeof(new.policy_range -> 'fleiss_kappa' -> 'maximum') <> 'number'
    or new.policy_range ->> 'relation' <> 'blueprint_lte_critical'
    or (new.policy_range #>> '{blueprint_alignment,minimum}')::numeric < 0
    or (new.policy_range #>> '{blueprint_alignment,maximum}')::numeric > 1
    or (new.policy_range #>> '{blueprint_alignment,minimum}')::numeric
       > (new.policy_range #>> '{blueprint_alignment,maximum}')::numeric
    or (new.policy_range #>> '{critical_blueprint_alignment,minimum}')::numeric < 0
    or (new.policy_range #>> '{critical_blueprint_alignment,maximum}')::numeric > 1
    or (new.policy_range #>> '{critical_blueprint_alignment,minimum}')::numeric
       > (new.policy_range #>> '{critical_blueprint_alignment,maximum}')::numeric
    or (new.policy_range #>> '{raw_agreement,minimum}')::numeric <> 0.80
    or (new.policy_range #>> '{raw_agreement,maximum}')::numeric <> 0.95
    or (new.policy_range #>> '{fleiss_kappa,minimum}')::numeric <> 0.60
    or (new.policy_range #>> '{fleiss_kappa,maximum}')::numeric <> 0.85
    or new.calculation_method ->> 'statistic' <> 'exact_structured_pair_alignment'
    or new.calculation_method ->> 'resample_unit' <> 'judgment'
    or (new.calculation_method ->> 'resample_count')::integer <> 10000
    or (new.calculation_method ->> 'confidence_level')::numeric <> 0.95
    or (new.calculation_method ->> 'lower_quantile')::numeric <> 0.05
    or new.calculation_method ->> 'resample_algorithm' <> 'sha256_counter_v1'
    or new.calculation_method ->> 'rounding' <> 'floor_0.001' then
    raise exception 'threshold_selection_rule_v1 policy_range is invalid or not closed';
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'threshold_selection_rule_version_id', new.threshold_selection_rule_version_id,
    'version', new.version,
    'policy_range', new.policy_range,
    'calculation_method', new.calculation_method,
    'calibration_session_count', new.calibration_session_count,
    'requires_disjoint_sealed_holdout', new.requires_disjoint_sealed_holdout,
    'approved_transition_id', new.approved_transition_id,
    'effective_from', new.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'ThresholdSelectionRuleVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create function scaler.validate_evaluation_policy_version() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  expected_hash text;
  selection_rule scaler.threshold_selection_rule_versions%rowtype;
  predecessor scaler.evaluation_policy_versions%rowtype;
begin
  perform scaler.require_joint_executive_approval(
    new.approved_transition_id,
    'EvaluationPolicyVersion:' || new.evaluation_policy_version_id::text,
    new.effective_from
  );
  if exists (select 1 from unnest(new.participant_roles) value where btrim(value) = '') then
    raise exception 'EvaluationPolicyVersion participant roles must be non-empty';
  end if;

  select * into selection_rule
  from scaler.threshold_selection_rule_versions
  where threshold_selection_rule_version_id = new.threshold_selection_rule_version_id
    and effective_from <= new.effective_from;
  if not found then
    raise exception 'EvaluationPolicyVersion requires an effective threshold selection rule';
  end if;
  if new.blueprint_alignment_threshold
       not between (selection_rule.policy_range #>> '{blueprint_alignment,minimum}')::numeric
               and (selection_rule.policy_range #>> '{blueprint_alignment,maximum}')::numeric
    or new.critical_blueprint_alignment_threshold
       not between (selection_rule.policy_range #>> '{critical_blueprint_alignment,minimum}')::numeric
               and (selection_rule.policy_range #>> '{critical_blueprint_alignment,maximum}')::numeric
    or new.blueprint_alignment_threshold > new.critical_blueprint_alignment_threshold then
    raise exception 'EvaluationPolicyVersion thresholds are outside threshold_selection_rule_v1 policy_range';
  end if;

  if new.version_number > 1 then
    select * into predecessor
    from scaler.evaluation_policy_versions
    where evaluation_policy_version_id = new.predecessor_evaluation_policy_version_id;
    if not found
      or new.version_number <> predecessor.version_number + 1
      or new.effective_from <= predecessor.effective_from
      or new.scenario_set_version_refs <> predecessor.scenario_set_version_refs
      or new.blueprint_version_id <> predecessor.blueprint_version_id
      or new.decision_taxonomy_version_id <> predecessor.decision_taxonomy_version_id
      or new.threshold_selection_rule_version_id <> predecessor.threshold_selection_rule_version_id then
      raise exception 'EvaluationPolicyVersion threshold changes require a chronological direct successor version';
    end if;
  elsif exists (
    select 1
    from scaler.evaluation_policy_versions existing_policy
    where existing_policy.version_number = 1
      and existing_policy.scenario_set_version_refs = new.scenario_set_version_refs
      and existing_policy.blueprint_version_id = new.blueprint_version_id
      and existing_policy.decision_taxonomy_version_id = new.decision_taxonomy_version_id
      and existing_policy.threshold_selection_rule_version_id = new.threshold_selection_rule_version_id
  ) then
    raise exception 'EvaluationPolicyVersion threshold changes require a chronological direct successor version';
  end if;

  expected_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'evaluation_policy_version_id', new.evaluation_policy_version_id,
    'version_number', new.version_number,
    'predecessor_evaluation_policy_version_id', new.predecessor_evaluation_policy_version_id,
    'scenario_set_version_refs', new.scenario_set_version_refs,
    'blueprint_version_id', new.blueprint_version_id,
    'decision_taxonomy_version_id', new.decision_taxonomy_version_id,
    'participant_roles', new.participant_roles,
    'metrics', new.metrics,
    'threshold_selection_rule_version_id', new.threshold_selection_rule_version_id,
    'blueprint_alignment_threshold', new.blueprint_alignment_threshold,
    'critical_blueprint_alignment_threshold', new.critical_blueprint_alignment_threshold,
    'threshold_status', new.threshold_status,
    'approved_transition_id', new.approved_transition_id,
    'effective_from', new.effective_from
  )::text, 'UTF8'), 'sha256'), 'hex');
  if new.content_hash <> expected_hash then
    raise exception 'EvaluationPolicyVersion content_hash is not reproducible';
  end if;
  return new;
end;
$$;

create trigger blueprint_versions_validate
before insert on scaler.blueprint_versions
for each row execute function scaler.validate_blueprint_version();

create trigger decision_taxonomy_versions_validate
before insert on scaler.decision_taxonomy_versions
for each row execute function scaler.validate_decision_taxonomy_version();

create trigger threshold_selection_rule_versions_validate
before insert on scaler.threshold_selection_rule_versions
for each row execute function scaler.validate_threshold_selection_rule_version();

create trigger evaluation_policy_versions_validate
before insert on scaler.evaluation_policy_versions
for each row execute function scaler.validate_evaluation_policy_version();

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'blueprint_versions', 'decision_taxonomy_versions',
    'threshold_selection_rule_versions', 'evaluation_policy_versions'
  ] loop
    execute format(
      'create trigger %I_reject_mutation before update or delete on scaler.%I for each row execute function scaler.reject_mutation()',
      table_name, table_name
    );
  end loop;
end;
$$;

alter table scaler.blueprint_versions enable row level security;
alter table scaler.decision_taxonomy_versions enable row level security;
alter table scaler.threshold_selection_rule_versions enable row level security;
alter table scaler.evaluation_policy_versions enable row level security;

revoke all on all tables in schema scaler from public;
revoke all on all functions in schema scaler from public;

comment on table scaler.blueprint_versions is 'Immutable source-traceable blueprint lifecycle records requiring distinct CEO and CTO approval.';
comment on table scaler.decision_taxonomy_versions is 'Immutable closed decision and escalation taxonomies requiring distinct CEO and CTO approval.';
comment on table scaler.threshold_selection_rule_versions is 'Immutable closed policy ranges; v1 preregisters calibration and sealed holdout selection before unblinding.';
comment on table scaler.evaluation_policy_versions is 'Immutable evaluation policies whose threshold changes require approved chronological successor versions.';
