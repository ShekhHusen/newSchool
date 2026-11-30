-- T3.1 Grading settings and subject marks (GRADING.md §1-§3; D-101 to D-103).
-- - grading_settings: one row per school (Settings > Academics, Owner and Manager).
--   A school without a row uses the defaults of GRADING §1.
-- - grading_bands: the editable band table (Min %, Max %, Grade, GP, Division, Remark).
--   A school without rows uses the defaults of GRADING §2 (grading_default_bands()).
--   Bands must be contiguous (next Min = previous Max + 0.01) and cover 0 to 100.
-- - class_subject_components: full and pass marks per component of a class subject
--   (Theory, Practical, Internal and the extra components). Seeded from the subject's
--   defaults when the class subject is created; edited per class subject afterwards.
-- - One credit-hour value per subject row (D-101): subjects.credit_hours (default) and
--   class_subjects.credit_hours (override). The old split columns stay but are no longer
--   shown; their sum is copied into the new column once here.
-- Writes go through service-role functions that re-check O/M and audit (D-072).

-- ---------------------------------------------------------------------------
-- One credit-hour value per subject row
-- ---------------------------------------------------------------------------
alter table public.subjects
  add column credit_hours numeric(4, 2) check (credit_hours is null or credit_hours between 0 and 99);
alter table public.class_subjects
  add column credit_hours numeric(4, 2) check (credit_hours is null or credit_hours between 0 and 99);

update public.subjects
set credit_hours = least(coalesce(credit_hours_theory, 0) + coalesce(credit_hours_practical, 0), 99)
where credit_hours is null and (credit_hours_theory is not null or credit_hours_practical is not null);
update public.class_subjects
set credit_hours = least(coalesce(credit_hours_theory, 0) + coalesce(credit_hours_practical, 0), 99)
where credit_hours is null and (credit_hours_theory is not null or credit_hours_practical is not null);

-- ---------------------------------------------------------------------------
-- Marks components
-- ---------------------------------------------------------------------------
create or replace function public.marks_components()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['theory', 'practical', 'internal',
               'discipline', 'homework', 'attendance', 'handwriting', 'presentation'];
$$;

create or replace function public.extra_marks_components()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['discipline', 'homework', 'attendance', 'handwriting', 'presentation'];
$$;

-- ---------------------------------------------------------------------------
-- Grading settings (GRADING §1)
-- ---------------------------------------------------------------------------
create table public.grading_settings (
  school_id uuid primary key references public.schools (id),
  result_display text not null default 'both'
    check (result_display in ('percentage', 'grade', 'both')),
  overall_grade_from text not null default 'cgpa'
    check (overall_grade_from in ('cgpa', 'percentage')),
  combine_theory_practical boolean not null default false,
  rank_scope text not null default 'class' check (rank_scope in ('class', 'section')),
  rank_order text not null default 'pass_fail_absent'
    check (rank_order in ('pass_fail_absent', 'sat_together', 'everyone')),
  yearly_mode text not null default 'weighted'
    check (yearly_mode in ('terminal_only', 'weighted', 'unweighted')),
  attendance_box text not null default 'automatic'
    check (attendance_box in ('automatic', 'entered', 'hidden')),
  extra_components text[] not null default '{}'
    check (extra_components <@ array['discipline', 'homework', 'attendance', 'handwriting', 'presentation']),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create index grading_settings_updated_by_idx on public.grading_settings (updated_by);

create trigger grading_settings_set_updated_at before update on public.grading_settings
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Grading bands (GRADING §2)
-- ---------------------------------------------------------------------------
create table public.grading_bands (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  min_percent numeric(5, 2) not null check (min_percent between 0 and 100),
  max_percent numeric(5, 2) not null check (max_percent between 0 and 100),
  grade text not null check (length(btrim(grade)) between 1 and 10),
  grade_point numeric(4, 2) not null check (grade_point between 0 and 10),
  division text not null check (length(btrim(division)) between 1 and 30),
  remark text check (remark is null or length(remark) <= 60),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint grading_bands_range check (min_percent <= max_percent),
  constraint grading_bands_school_min_key unique (school_id, min_percent)
);
create index grading_bands_created_by_idx on public.grading_bands (created_by);

-- ---------------------------------------------------------------------------
-- Class subject components (ARCHITECTURE §4.8, FIELDS §11)
-- ---------------------------------------------------------------------------
create table public.class_subject_components (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  class_subject_id uuid not null references public.class_subjects (id) on delete cascade,
  component text not null check (component in ('theory', 'practical', 'internal',
    'discipline', 'homework', 'attendance', 'handwriting', 'presentation')),
  full_marks numeric(6, 2) not null check (full_marks > 0 and full_marks <= 1000),
  pass_marks numeric(6, 2) not null check (pass_marks >= 0),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint class_subject_components_pass check (pass_marks <= full_marks),
  constraint class_subject_components_key unique (class_subject_id, component)
);
create index class_subject_components_school_idx on public.class_subject_components (school_id);
create index class_subject_components_created_by_idx on public.class_subject_components (created_by);
create index class_subject_components_updated_by_idx on public.class_subject_components (updated_by);

create trigger class_subject_components_set_updated_at before update on public.class_subject_components
  for each row execute function public.set_updated_at();

alter table public.grading_settings enable row level security;
alter table public.grading_bands enable row level security;
alter table public.class_subject_components enable row level security;
revoke all on public.grading_settings, public.grading_bands, public.class_subject_components
  from public, anon, authenticated;
grant select on public.grading_settings, public.grading_bands, public.class_subject_components
  to authenticated;
grant select, insert, update, delete on public.grading_settings, public.grading_bands,
  public.class_subject_components to service_role;

-- Every signed-in user of the school reads them (marks entry and results need them).
create policy grading_settings_select on public.grading_settings for select to authenticated
  using (school_id = public.auth_school_id());
create policy grading_bands_select on public.grading_bands for select to authenticated
  using (school_id = public.auth_school_id());
create policy class_subject_components_select on public.class_subject_components for select
  to authenticated using (school_id = public.auth_school_id());

-- ---------------------------------------------------------------------------
-- Seeding components from the subject defaults (internal; trigger and backfill)
-- A component is seeded when both its full and pass marks are known (class subject
-- override first, then the subject default). Others are added by hand.
-- ---------------------------------------------------------------------------
create or replace function public.class_subject_seed_components(p_class_subject_id uuid, p_actor uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.class_subject_components
    (school_id, class_subject_id, component, full_marks, pass_marks, created_by, updated_by)
  select cs.school_id, cs.id, x.component, x.full_marks, x.pass_marks, p_actor, p_actor
  from public.class_subjects cs
  join public.subjects sb on sb.id = cs.subject_id
  cross join lateral (values
    ('theory', coalesce(cs.theory_full_marks, sb.theory_full_marks),
               coalesce(cs.theory_pass_marks, sb.theory_pass_marks)),
    ('practical', coalesce(cs.practical_full_marks, sb.practical_full_marks),
                  coalesce(cs.practical_pass_marks, sb.practical_pass_marks))
  ) as x(component, full_marks, pass_marks)
  where cs.id = p_class_subject_id
    and x.full_marks > 0 and x.pass_marks is not null and x.pass_marks <= x.full_marks
  on conflict (class_subject_id, component) do nothing;
$$;

create or replace function public.class_subjects_seed_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.class_subject_seed_components(new.id, new.created_by);
  return new;
end;
$$;

create trigger class_subjects_seed_components after insert on public.class_subjects
  for each row execute function public.class_subjects_seed_trigger();

-- Existing class subjects get their components once.
select public.class_subject_seed_components(cs.id, null) from public.class_subjects cs;

-- ---------------------------------------------------------------------------
-- Defaults and validation
-- ---------------------------------------------------------------------------
create or replace function public.grading_default_bands()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '[
    {"min_percent": 90, "max_percent": 100, "grade": "A+", "grade_point": 4.0, "division": "Distinction", "remark": "Outstanding"},
    {"min_percent": 80, "max_percent": 89.99, "grade": "A", "grade_point": 3.6, "division": "Distinction", "remark": "Excellent"},
    {"min_percent": 70, "max_percent": 79.99, "grade": "B+", "grade_point": 3.2, "division": "First Division", "remark": "Very Good"},
    {"min_percent": 60, "max_percent": 69.99, "grade": "B", "grade_point": 2.8, "division": "First Division", "remark": "Good"},
    {"min_percent": 50, "max_percent": 59.99, "grade": "C+", "grade_point": 2.4, "division": "Second Division", "remark": "Satisfactory"},
    {"min_percent": 45, "max_percent": 49.99, "grade": "C", "grade_point": 2.0, "division": "Second Division", "remark": "Acceptable"},
    {"min_percent": 40, "max_percent": 44.99, "grade": "C", "grade_point": 2.0, "division": "Third Division", "remark": "Acceptable"},
    {"min_percent": 0, "max_percent": 39.99, "grade": "NG", "grade_point": 0.0, "division": "Fail", "remark": "Not Graded"}
  ]'::jsonb;
$$;

create or replace function public.grading_default_settings()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'result_display', 'both', 'overall_grade_from', 'cgpa', 'combine_theory_practical', false,
    'rank_scope', 'class', 'rank_order', 'pass_fail_absent', 'yearly_mode', 'weighted',
    'attendance_box', 'automatic', 'extra_components', '[]'::jsonb);
$$;

-- Raises 22023 unless the bands are contiguous (next Min = previous Max + 0.01),
-- start at 0, end at 100, have 1-20 rows and 2-decimal percentages.
create or replace function public.grading_check_bands(p_bands jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_row record;
  v_prev_max numeric;
  v_n integer := 0;
begin
  if jsonb_typeof(p_bands) <> 'array' or jsonb_array_length(p_bands) not between 1 and 20 then
    raise exception 'enter between 1 and 20 bands' using errcode = '22023';
  end if;
  for v_row in
    select * from jsonb_to_recordset(p_bands)
      as x(min_percent numeric, max_percent numeric, grade text, grade_point numeric, division text)
    order by min_percent
  loop
    v_n := v_n + 1;
    if v_row.min_percent is null or v_row.max_percent is null
       or v_row.min_percent <> round(v_row.min_percent, 2) or v_row.max_percent <> round(v_row.max_percent, 2)
       or v_row.min_percent < 0 or v_row.max_percent > 100 or v_row.min_percent > v_row.max_percent then
      raise exception 'each band needs Min and Max between 0 and 100 (2 decimals), Min not above Max'
        using errcode = '22023';
    end if;
    if coalesce(btrim(v_row.grade), '') = '' or coalesce(btrim(v_row.division), '') = ''
       or v_row.grade_point is null or v_row.grade_point not between 0 and 10 then
      raise exception 'each band needs a grade, a grade point from 0 to 10 and a division'
        using errcode = '22023';
    end if;
    if v_n = 1 and v_row.min_percent <> 0 then
      raise exception 'the lowest band must start at 0' using errcode = '22023';
    end if;
    if v_prev_max is not null and v_row.min_percent <= v_prev_max then
      raise exception 'bands overlap at %', v_row.min_percent using errcode = '22023';
    end if;
    if v_prev_max is not null and v_row.min_percent > v_prev_max + 0.01 then
      raise exception 'gap between % and %', v_prev_max, v_row.min_percent using errcode = '22023';
    end if;
    v_prev_max := v_row.max_percent;
  end loop;
  if v_prev_max <> 100 then
    raise exception 'the highest band must end at 100' using errcode = '22023';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Read: settings and bands in force (stored or defaults), for the caller's school.
-- ---------------------------------------------------------------------------
create or replace function public.grading_config_for(p_school uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'settings', coalesce((
      select jsonb_build_object(
        'result_display', g.result_display, 'overall_grade_from', g.overall_grade_from,
        'combine_theory_practical', g.combine_theory_practical, 'rank_scope', g.rank_scope,
        'rank_order', g.rank_order, 'yearly_mode', g.yearly_mode,
        'attendance_box', g.attendance_box, 'extra_components', to_jsonb(g.extra_components))
      from public.grading_settings g where g.school_id = p_school),
      public.grading_default_settings()),
    'bands', coalesce((
      select jsonb_agg(jsonb_build_object(
          'min_percent', b.min_percent, 'max_percent', b.max_percent, 'grade', b.grade,
          'grade_point', b.grade_point, 'division', b.division, 'remark', b.remark)
        order by b.min_percent desc)
      from public.grading_bands b where b.school_id = p_school),
      public.grading_default_bands()),
    'bands_are_default', not exists (select 1 from public.grading_bands b where b.school_id = p_school),
    'settings_are_default', not exists (select 1 from public.grading_settings g where g.school_id = p_school));
$$;

create or replace function public.grading_config()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.auth_school_id() is null then null
              else public.grading_config_for(public.auth_school_id()) end;
$$;

-- ---------------------------------------------------------------------------
-- Writes (O/M), audited
-- ---------------------------------------------------------------------------

-- Saves the settings (all keys of GRADING §1, validated again here) and, when
-- p_bands is not null, replaces the band table. One audit row per part changed.
create or replace function public.grading_save(
  p_actor uuid,
  p_settings jsonb,
  p_bands jsonb,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb := public.grading_config_for(v_school);
  v_key text;
  v_settings jsonb;
begin
  if p_settings is not null then
    for v_key in select jsonb_object_keys(p_settings) loop
      if not (v_key = any (array['result_display', 'overall_grade_from', 'combine_theory_practical',
          'rank_scope', 'rank_order', 'yearly_mode', 'attendance_box', 'extra_components'])) then
        raise exception 'unknown grading setting %', v_key using errcode = '22023';
      end if;
    end loop;
    v_settings := (v_before -> 'settings') || p_settings;
    if jsonb_typeof(v_settings -> 'extra_components') <> 'array'
       or jsonb_typeof(v_settings -> 'combine_theory_practical') <> 'boolean' then
      raise exception 'grading settings have the wrong type' using errcode = '22023';
    end if;
    insert into public.grading_settings as g (school_id, result_display, overall_grade_from,
      combine_theory_practical, rank_scope, rank_order, yearly_mode, attendance_box,
      extra_components, updated_by)
    values (v_school, v_settings ->> 'result_display', v_settings ->> 'overall_grade_from',
      (v_settings ->> 'combine_theory_practical')::boolean, v_settings ->> 'rank_scope',
      v_settings ->> 'rank_order', v_settings ->> 'yearly_mode', v_settings ->> 'attendance_box',
      array(select distinct jsonb_array_elements_text(v_settings -> 'extra_components') order by 1),
      p_actor)
    on conflict (school_id) do update set
      result_display = excluded.result_display, overall_grade_from = excluded.overall_grade_from,
      combine_theory_practical = excluded.combine_theory_practical, rank_scope = excluded.rank_scope,
      rank_order = excluded.rank_order, yearly_mode = excluded.yearly_mode,
      attendance_box = excluded.attendance_box, extra_components = excluded.extra_components,
      updated_by = excluded.updated_by;
  end if;

  if p_bands is not null then
    perform public.grading_check_bands(p_bands);
    delete from public.grading_bands where school_id = v_school;
    insert into public.grading_bands (school_id, min_percent, max_percent, grade, grade_point,
      division, remark, created_by)
    select v_school, x.min_percent, x.max_percent, btrim(x.grade), x.grade_point, btrim(x.division),
           nullif(btrim(coalesce(x.remark, '')), ''), p_actor
    from jsonb_to_recordset(p_bands) as x(min_percent numeric, max_percent numeric, grade text,
      grade_point numeric, division text, remark text);
  end if;

  declare
    v_after jsonb := public.grading_config_for(v_school);
  begin
    if v_after -> 'settings' is distinct from v_before -> 'settings' then
      insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
      values (v_school, p_actor, 'update', 'grading_settings', v_school::text,
              v_before -> 'settings', v_after -> 'settings', p_ip);
    end if;
    if v_after -> 'bands' is distinct from v_before -> 'bands' then
      insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
      values (v_school, p_actor, 'update', 'grading_bands', v_school::text,
              jsonb_build_object('bands', v_before -> 'bands'),
              jsonb_build_object('bands', v_after -> 'bands'), p_ip);
    end if;
  end;
end;
$$;

-- Reset the band table to the defaults of GRADING §2 (removes the school's own rows).
create or replace function public.grading_reset_bands(p_actor uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb := public.grading_config_for(v_school);
begin
  if v_before ->> 'bands_are_default' = 'true' then
    return;
  end if;
  delete from public.grading_bands where school_id = v_school;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'reset', 'grading_bands', v_school::text,
          jsonb_build_object('bands', v_before -> 'bands'),
          jsonb_build_object('bands', public.grading_default_bands()), p_ip);
end;
$$;

-- Full and pass marks per component plus the one credit-hour value of a class subject.
-- p_components: [{ "component": "theory", "full_marks": 75, "pass_marks": 27 }, ...]
-- replaces the class subject's components. Extra components must be switched on.
create or replace function public.class_subject_marks_save(
  p_actor uuid,
  p_class_subject_id uuid,
  p_credit_hours numeric,
  p_components jsonb,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_extras text[];
  v_before jsonb;
  v_after jsonb;
  v_credit_before numeric;
begin
  select credit_hours into v_credit_before from public.class_subjects
  where id = p_class_subject_id and school_id = v_school;
  if not found then
    raise exception 'class subject not found' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_components) <> 'array' or jsonb_array_length(p_components) not between 1 and 8 then
    raise exception 'enter at least one marks component' using errcode = '22023';
  end if;
  if p_credit_hours is not null and (p_credit_hours < 0 or p_credit_hours > 99
       or p_credit_hours <> round(p_credit_hours, 2)) then
    raise exception 'credit hours must be between 0 and 99' using errcode = '22023';
  end if;
  select array(select jsonb_array_elements_text(public.grading_config_for(v_school) #> '{settings,extra_components}'))
  into v_extras;
  if exists (
    select 1 from jsonb_to_recordset(p_components) as x(component text, full_marks numeric, pass_marks numeric)
    where x.component is null or not (x.component = any (public.marks_components()))
       or (x.component = any (public.extra_marks_components()) and not (x.component = any (v_extras)))
  ) then
    raise exception 'unknown or switched-off marks component' using errcode = '22023';
  end if;
  if (select count(*) <> count(distinct x.component)
      from jsonb_to_recordset(p_components) as x(component text)) then
    raise exception 'each component once' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_components) as x(component text, full_marks numeric, pass_marks numeric)
    where x.full_marks is null or x.pass_marks is null or x.full_marks <= 0 or x.full_marks > 1000
       or x.pass_marks < 0 or x.pass_marks > x.full_marks
       or x.full_marks <> round(x.full_marks, 2) or x.pass_marks <> round(x.pass_marks, 2)
  ) then
    raise exception 'full marks must be above 0 and pass marks between 0 and the full marks'
      using errcode = '22023';
  end if;

  select jsonb_object_agg(component, jsonb_build_array(full_marks, pass_marks)) into v_before
  from public.class_subject_components where class_subject_id = p_class_subject_id;

  delete from public.class_subject_components c
  where c.class_subject_id = p_class_subject_id
    and not exists (select 1 from jsonb_to_recordset(p_components) as x(component text)
                    where x.component = c.component);
  insert into public.class_subject_components as c
    (school_id, class_subject_id, component, full_marks, pass_marks, created_by, updated_by)
  select v_school, p_class_subject_id, x.component, x.full_marks, x.pass_marks, p_actor, p_actor
  from jsonb_to_recordset(p_components) as x(component text, full_marks numeric, pass_marks numeric)
  on conflict (class_subject_id, component) do update
    set full_marks = excluded.full_marks, pass_marks = excluded.pass_marks, updated_by = excluded.updated_by
    where c.full_marks is distinct from excluded.full_marks or c.pass_marks is distinct from excluded.pass_marks;
  update public.class_subjects set credit_hours = p_credit_hours, updated_by = p_actor
  where id = p_class_subject_id and credit_hours is distinct from p_credit_hours;

  select jsonb_object_agg(component, jsonb_build_array(full_marks, pass_marks)) into v_after
  from public.class_subject_components where class_subject_id = p_class_subject_id;
  if v_after is distinct from v_before or p_credit_hours is distinct from v_credit_before then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', 'class_subject_components', p_class_subject_id::text,
            jsonb_build_object('components', v_before, 'credit_hours', v_credit_before),
            jsonb_build_object('components', v_after, 'credit_hours', p_credit_hours), p_ip);
  end if;
end;
$$;

-- academic_save (T1.6) now also takes the one credit-hour value.
create or replace function public.academic_save(
  p_actor uuid,
  p_kind text,
  p_id uuid,
  p_values jsonb,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_allowed text[];
  v_key text;
  v_id uuid := p_id;
  v_before jsonb;
  v_after jsonb;
  v_merged jsonb;
begin
  v_allowed := case p_kind
    when 'classes' then array['name', 'display_order', 'class_group']
    when 'sections' then array['class_id', 'name']
    when 'subjects' then array['name', 'code', 'subject_type', 'is_language', 'exam_type',
      'theory_full_marks', 'theory_pass_marks', 'practical_full_marks', 'practical_pass_marks',
      'credit_hours_theory', 'credit_hours_practical', 'credit_hours']
    when 'class_subjects' then array['class_id', 'subject_id', 'teacher_employee_id',
      'periods_per_week', 'is_optional', 'theory_full_marks', 'theory_pass_marks',
      'practical_full_marks', 'practical_pass_marks', 'credit_hours_theory', 'credit_hours_practical',
      'credit_hours']
  end;
  if v_allowed is null then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown field %', v_key using errcode = '22023';
    end if;
  end loop;
  if (p_values ? 'class_id' and not exists (select 1 from public.classes
        where id = (p_values ->> 'class_id')::uuid and school_id = v_school))
     or (p_values ? 'subject_id' and not exists (select 1 from public.subjects
        where id = (p_values ->> 'subject_id')::uuid and school_id = v_school))
     or (p_values ->> 'teacher_employee_id' is not null and not exists (select 1 from public.employees
        where id = (p_values ->> 'teacher_employee_id')::uuid and school_id = v_school
          and deleted_at is null and status = 'active')) then
    raise exception 'a linked record was not found' using errcode = 'P0002';
  end if;

  if v_id is not null then
    execute format('select to_jsonb(t) from public.%I t where t.id = $1 and t.school_id = $2', p_kind)
      into v_before using v_id, v_school;
    if v_before is null then
      raise exception 'record not found' using errcode = 'P0002';
    end if;
  end if;
  v_merged := coalesce(v_before, '{}'::jsonb) || p_values
    || jsonb_build_object('school_id', v_school, 'updated_by', p_actor);

  if v_id is null then
    v_merged := v_merged || jsonb_build_object('id', gen_random_uuid(), 'created_by', p_actor,
                                               'created_at', now(), 'updated_at', now());
    execute format(
      'insert into public.%1$I select * from jsonb_populate_record(null::public.%1$I, $1) returning id',
      p_kind) into v_id using v_merged;
  else
    execute format(
      'update public.%1$I t set (%2$s) = (select %2$s from jsonb_populate_record(null::public.%1$I, $1)) where t.id = $2',
      p_kind, array_to_string(v_allowed || array['updated_by'], ', '))
      using v_merged, v_id;
  end if;

  execute format('select to_jsonb(t) from public.%I t where t.id = $1', p_kind) into v_after using v_id;
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(v_allowed) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end,
            p_kind, v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- class_detail (T1.6) now also returns each class subject's components and the
-- credit hours in force (class override, else the subject default).
create or replace function public.class_detail(p_class_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with c as (
    select * from public.classes where id = p_class_id and school_id = public.auth_school_id()
  ), yr as (
    select a.id from public.academic_years a
    where a.school_id = public.auth_school_id()
      and public.kathmandu_today() between a.start_date and a.end_date
  )
  select jsonb_build_object(
    'class', to_jsonb(c) - 'school_id' - 'created_by' - 'updated_by',
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'name', s.name, 'archived_at', s.archived_at,
        'teacher', (select jsonb_build_object('id', e.id, 'name', e.full_name, 'code', e.code)
                    from public.class_teachers ct join public.employees e on e.id = ct.teacher_employee_id
                    where ct.section_id = s.id and ct.academic_year_id = (select id from yr)))
        order by lower(s.name))
      from public.sections s where s.class_id = c.id), '[]'::jsonb),
    'subjects', coalesce((
      select jsonb_agg((to_jsonb(cs) - 'school_id' - 'created_by' - 'updated_by')
        || jsonb_build_object('subject_name', sb.name, 'subject_code', sb.code,
                              'teacher_name', e.full_name, 'teacher_code', e.code,
                              'credit_hours_in_force', coalesce(cs.credit_hours, sb.credit_hours),
                              'components', coalesce((
                                select jsonb_agg(jsonb_build_object('component', k.component,
                                  'full_marks', k.full_marks, 'pass_marks', k.pass_marks)
                                  order by array_position(public.marks_components(), k.component))
                                from public.class_subject_components k
                                where k.class_subject_id = cs.id), '[]'::jsonb))
        order by lower(sb.name))
      from public.class_subjects cs
      join public.subjects sb on sb.id = cs.subject_id
      left join public.employees e on e.id = cs.teacher_employee_id
      where cs.class_id = c.id), '[]'::jsonb)
  )
  from c;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.marks_components() from public, anon, authenticated;
revoke execute on function public.extra_marks_components() from public, anon, authenticated;
revoke execute on function public.class_subject_seed_components(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.class_subjects_seed_trigger() from public, anon, authenticated;
revoke execute on function public.grading_default_bands() from public, anon, authenticated;
revoke execute on function public.grading_default_settings() from public, anon, authenticated;
revoke execute on function public.grading_check_bands(jsonb) from public, anon, authenticated;
revoke execute on function public.grading_config_for(uuid) from public, anon, authenticated;
revoke execute on function public.grading_config() from public, anon, authenticated;
revoke execute on function public.grading_save(uuid, jsonb, jsonb, text) from public, anon, authenticated;
revoke execute on function public.grading_reset_bands(uuid, text) from public, anon, authenticated;
revoke execute on function public.class_subject_marks_save(uuid, uuid, numeric, jsonb, text)
  from public, anon, authenticated;
revoke execute on function public.academic_save(uuid, text, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.class_detail(uuid) from public, anon;

grant execute on function public.grading_config() to authenticated;
grant execute on function public.class_detail(uuid) to authenticated;
grant execute on function public.grading_config_for(uuid) to service_role;
grant execute on function public.grading_save(uuid, jsonb, jsonb, text) to service_role;
grant execute on function public.grading_reset_bands(uuid, text) to service_role;
grant execute on function public.class_subject_marks_save(uuid, uuid, numeric, jsonb, text) to service_role;
grant execute on function public.academic_save(uuid, text, uuid, jsonb, text) to service_role;
