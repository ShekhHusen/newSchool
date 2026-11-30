-- T3.2 Exams and Marks Setup (GRADING §3 rules 2-3, §6; D-055, D-102, D-105, D-107).
-- - exams: four terminals, one final and any number of class tests per class and
--   academic year, with dates and a weightage for the yearly result.
-- - exam_subjects + exam_subject_components: the Marks Setup of each exam. Created from
--   the class subjects (components and credit hours copied), then edited per exam;
--   results (T3.5) use these full and pass marks.
-- - classes.class_code: 2-digit code used by the symbol number pattern.
-- - grading_settings.symbol_pattern: token pattern for symbol numbers (generated in T3.3).
-- Writes go through service-role functions that re-check O/M and audit (D-072).

-- ---------------------------------------------------------------------------
-- Class code (2 digits, unique in the school)
-- ---------------------------------------------------------------------------
alter table public.classes
  add column class_code text check (class_code is null or class_code ~ '^[0-9]{2}$');
create unique index classes_school_code_key on public.classes (school_id, class_code)
  where class_code is not null;

-- ---------------------------------------------------------------------------
-- Symbol number pattern (GRADING §6). Tokens:
--   {"type":"year"} last 3 digits of the academic year (BS), {"type":"month"} and
--   {"type":"day"} of the exam start (BS, 2 digits), {"type":"class_code"} (2 digits),
--   {"type":"roll","digits":n}, {"type":"serial","digits":n} (n 1-6),
--   {"type":"text","value":"..."} (1-10 letters, digits, - or /).
-- Default = the school's sample: year + month + day + class code + roll (3 digits).
-- ---------------------------------------------------------------------------
create or replace function public.symbol_default_pattern()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '[{"type":"year"},{"type":"month"},{"type":"day"},{"type":"class_code"},{"type":"roll","digits":3}]'::jsonb;
$$;

alter table public.grading_settings
  add column symbol_pattern jsonb not null default public.symbol_default_pattern();

-- Raises 22023 unless the pattern is 1-10 known tokens with a roll or serial token.
create or replace function public.symbol_check_pattern(p_pattern jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_token jsonb;
  v_unique boolean := false;
begin
  if jsonb_typeof(p_pattern) <> 'array' or jsonb_array_length(p_pattern) not between 1 and 10 then
    raise exception 'the pattern needs 1 to 10 parts' using errcode = '22023';
  end if;
  for v_token in select * from jsonb_array_elements(p_pattern) loop
    case v_token ->> 'type'
      when 'year', 'month', 'day', 'class_code' then
        if (select count(*) from jsonb_object_keys(v_token)) <> 1 then
          raise exception 'pattern part % takes no options', v_token ->> 'type' using errcode = '22023';
        end if;
      when 'roll', 'serial' then
        if jsonb_typeof(v_token -> 'digits') <> 'number'
           or (v_token ->> 'digits')::numeric not in (1, 2, 3, 4, 5, 6)
           or (select count(*) from jsonb_object_keys(v_token)) <> 2 then
          raise exception 'roll and serial need 1 to 6 digits' using errcode = '22023';
        end if;
        v_unique := true;
      when 'text' then
        if coalesce(v_token ->> 'value', '') !~ '^[A-Za-z0-9/-]{1,10}$'
           or (select count(*) from jsonb_object_keys(v_token)) <> 2 then
          raise exception 'fixed text is 1 to 10 letters, digits, - or /' using errcode = '22023';
        end if;
      else
        raise exception 'unknown pattern part' using errcode = '22023';
    end case;
  end loop;
  if not v_unique then
    raise exception 'the pattern needs a roll number or a running serial' using errcode = '22023';
  end if;
end;
$$;

-- grading_config_for (T3.1) now also returns the symbol number pattern.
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
    'settings_are_default', not exists (select 1 from public.grading_settings g where g.school_id = p_school),
    'symbol_pattern', coalesce(
      (select g.symbol_pattern from public.grading_settings g where g.school_id = p_school),
      public.symbol_default_pattern()));
$$;

create or replace function public.symbol_pattern_save(p_actor uuid, p_pattern jsonb, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb := public.grading_config_for(v_school) -> 'symbol_pattern';
begin
  perform public.symbol_check_pattern(p_pattern);
  if v_before = p_pattern then
    return;
  end if;
  insert into public.grading_settings (school_id, symbol_pattern, updated_by)
  values (v_school, p_pattern, p_actor)
  on conflict (school_id) do update
    set symbol_pattern = excluded.symbol_pattern, updated_by = excluded.updated_by;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'symbol_pattern', v_school::text,
          jsonb_build_object('pattern', v_before), jsonb_build_object('pattern', p_pattern), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Exams (FIELDS Entries §23)
-- ---------------------------------------------------------------------------
create table public.exams (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  kind text not null check (kind in ('terminal', 'final', 'class_test')),
  terminal_no smallint check (terminal_no between 1 and 4),
  name text not null check (length(btrim(name)) between 1 and 100),
  start_date date not null,
  end_date date not null,
  weightage numeric(5, 2) check (weightage is null or weightage between 0 and 100),
  status text not null default 'draft' check (status in ('draft', 'open', 'closed')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint exams_dates check (end_date >= start_date),
  constraint exams_terminal_no check ((kind = 'terminal') = (terminal_no is not null))
);
create unique index exams_terminal_key on public.exams (academic_year_id, class_id, terminal_no)
  where kind = 'terminal';
create unique index exams_final_key on public.exams (academic_year_id, class_id) where kind = 'final';
create unique index exams_name_key on public.exams (academic_year_id, class_id, lower(name));
create index exams_school_list_idx on public.exams (school_id, start_date desc, id);
create index exams_class_idx on public.exams (class_id);
create index exams_created_by_idx on public.exams (created_by);
create index exams_updated_by_idx on public.exams (updated_by);

create table public.exam_subjects (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  exam_id uuid not null references public.exams (id) on delete cascade,
  class_subject_id uuid not null references public.class_subjects (id),
  credit_hours numeric(4, 2) check (credit_hours is null or credit_hours between 0 and 99),
  paper_date date,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint exam_subjects_key unique (exam_id, class_subject_id)
);
create index exam_subjects_school_idx on public.exam_subjects (school_id);
create index exam_subjects_class_subject_idx on public.exam_subjects (class_subject_id);
create index exam_subjects_created_by_idx on public.exam_subjects (created_by);
create index exam_subjects_updated_by_idx on public.exam_subjects (updated_by);

create table public.exam_subject_components (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  exam_subject_id uuid not null references public.exam_subjects (id) on delete cascade,
  component text not null check (component in ('theory', 'practical', 'internal',
    'discipline', 'homework', 'attendance', 'handwriting', 'presentation')),
  full_marks numeric(6, 2) not null check (full_marks > 0 and full_marks <= 1000),
  pass_marks numeric(6, 2) not null check (pass_marks >= 0),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint exam_subject_components_pass check (pass_marks <= full_marks),
  constraint exam_subject_components_key unique (exam_subject_id, component)
);
create index exam_subject_components_school_idx on public.exam_subject_components (school_id);
create index exam_subject_components_created_by_idx on public.exam_subject_components (created_by);
create index exam_subject_components_updated_by_idx on public.exam_subject_components (updated_by);

create trigger exams_set_updated_at before update on public.exams
  for each row execute function public.set_updated_at();
create trigger exam_subjects_set_updated_at before update on public.exam_subjects
  for each row execute function public.set_updated_at();
create trigger exam_subject_components_set_updated_at before update on public.exam_subject_components
  for each row execute function public.set_updated_at();

alter table public.exams enable row level security;
alter table public.exam_subjects enable row level security;
alter table public.exam_subject_components enable row level security;
revoke all on public.exams, public.exam_subjects, public.exam_subject_components
  from public, anon, authenticated;
grant select on public.exams, public.exam_subjects, public.exam_subject_components to authenticated;
grant select, insert, update, delete on public.exams, public.exam_subjects,
  public.exam_subject_components to service_role;
create policy exams_select on public.exams for select to authenticated
  using (school_id = public.auth_school_id());
create policy exam_subjects_select on public.exam_subjects for select to authenticated
  using (school_id = public.auth_school_id());
create policy exam_subject_components_select on public.exam_subject_components for select
  to authenticated using (school_id = public.auth_school_id());

-- ---------------------------------------------------------------------------
-- Internal: copy the class subjects (credit hours and components) into an exam.
-- Returns the number of subjects added; existing exam subjects are left alone.
-- ---------------------------------------------------------------------------
create or replace function public.exam_copy_class_subjects(p_exam_id uuid, p_actor uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_added integer;
begin
  with added as (
    insert into public.exam_subjects (school_id, exam_id, class_subject_id, credit_hours,
                                      created_by, updated_by)
    select e.school_id, e.id, cs.id, coalesce(cs.credit_hours, sb.credit_hours), p_actor, p_actor
    from public.exams e
    join public.class_subjects cs on cs.class_id = e.class_id and cs.school_id = e.school_id
    join public.subjects sb on sb.id = cs.subject_id
    where e.id = p_exam_id
    on conflict (exam_id, class_subject_id) do nothing
    returning id, class_subject_id, school_id
  ), comps as (
    insert into public.exam_subject_components (school_id, exam_subject_id, component,
                                                full_marks, pass_marks, created_by, updated_by)
    select a.school_id, a.id, k.component, k.full_marks, k.pass_marks, p_actor, p_actor
    from added a
    join public.class_subject_components k on k.class_subject_id = a.class_subject_id
    returning 1
  )
  select count(*) into v_added from added;
  return v_added;
end;
$$;

-- Raises unless the exam belongs to the school and its setup may still change.
create or replace function public.exam_for_setup(p_school uuid, p_exam_id uuid)
returns public.exams
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_exam public.exams;
begin
  select * into v_exam from public.exams where id = p_exam_id and school_id = p_school;
  if v_exam.id is null then
    raise exception 'exam not found' using errcode = 'P0002';
  end if;
  if v_exam.status = 'closed' then
    raise exception 'this exam is closed; its setup cannot change' using errcode = '23514';
  end if;
  return v_exam;
end;
$$;

-- ---------------------------------------------------------------------------
-- Exam create and edit (O/M). Create: academic_year_id, class_id, kind, terminal_no,
-- name, start_date, end_date, weightage; the class subjects are copied in. Edit: name,
-- dates, weightage (year, class, kind and terminal stay).
-- ---------------------------------------------------------------------------
create or replace function public.exam_save(
  p_actor uuid,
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
  v_allowed text[] := case when p_id is null
    then array['academic_year_id', 'class_id', 'kind', 'terminal_no', 'name', 'start_date',
               'end_date', 'weightage']
    else array['name', 'start_date', 'end_date', 'weightage'] end;
  v_key text;
  v_exam public.exams;
  v_before jsonb;
  v_after jsonb;
  v_year public.academic_years;
  v_id uuid := p_id;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'field % cannot be set here', v_key using errcode = '22023';
    end if;
  end loop;

  if p_id is null then
    v_exam := jsonb_populate_record(null::public.exams, p_values);
    if not exists (select 1 from public.classes where id = v_exam.class_id and school_id = v_school) then
      raise exception 'class not found' using errcode = 'P0002';
    end if;
  else
    v_exam := public.exam_for_setup(v_school, p_id);
    v_before := to_jsonb(v_exam);
    v_exam := jsonb_populate_record(v_exam, p_values);
  end if;

  select * into v_year from public.academic_years
  where id = v_exam.academic_year_id and school_id = v_school;
  if v_year.id is null then
    raise exception 'academic year not found' using errcode = 'P0002';
  end if;
  if v_exam.start_date is null or v_exam.end_date is null
     or v_exam.start_date < v_year.start_date or v_exam.end_date > v_year.end_date then
    raise exception 'exam dates must be inside academic year %', v_year.label_bs using errcode = '22023';
  end if;
  if v_exam.kind = 'terminal' and v_exam.terminal_no is null then
    raise exception 'choose the terminal number (1 to 4)' using errcode = '22023';
  end if;
  if v_exam.kind <> 'terminal' then
    v_exam.terminal_no := null;
  end if;

  if p_id is null then
    insert into public.exams (school_id, academic_year_id, class_id, kind, terminal_no, name,
      start_date, end_date, weightage, created_by, updated_by)
    values (v_school, v_exam.academic_year_id, v_exam.class_id, v_exam.kind, v_exam.terminal_no,
      btrim(v_exam.name), v_exam.start_date, v_exam.end_date, v_exam.weightage, p_actor, p_actor)
    returning id into v_id;
    perform public.exam_copy_class_subjects(v_id, p_actor);
  else
    update public.exams set name = btrim(v_exam.name), start_date = v_exam.start_date,
      end_date = v_exam.end_date, weightage = v_exam.weightage, updated_by = p_actor
    where id = p_id;
  end if;

  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, to_jsonb(e) -> k)
  into v_before, v_after
  from public.exams e, unnest(array['academic_year_id', 'class_id', 'kind', 'terminal_no', 'name',
                                    'start_date', 'end_date', 'weightage']) as k
  where e.id = v_id and (v_before is null or v_before -> k is distinct from to_jsonb(e) -> k);
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end, 'exams',
            v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- Delete a draft exam with its setup (nothing else uses it before marks exist).
create or replace function public.exam_delete(p_actor uuid, p_exam_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_exam public.exams;
begin
  select * into v_exam from public.exams where id = p_exam_id and school_id = v_school;
  if v_exam.id is null then
    raise exception 'exam not found' using errcode = 'P0002';
  end if;
  if v_exam.status <> 'draft' then
    raise exception 'only a draft exam can be deleted' using errcode = '23514';
  end if;
  delete from public.exams where id = p_exam_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', 'exams', p_exam_id::text,
          jsonb_build_object('name', v_exam.name, 'class_id', v_exam.class_id, 'kind', v_exam.kind,
                             'terminal_no', v_exam.terminal_no), p_ip);
end;
$$;

-- Marks Setup of one exam subject: credit hours, paper date and components (full and
-- pass marks). p_components as in class_subject_marks_save; extras must be switched on.
create or replace function public.exam_subject_save(
  p_actor uuid,
  p_exam_subject_id uuid,
  p_credit_hours numeric,
  p_paper_date date,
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
  v_row public.exam_subjects;
  v_exam public.exams;
  v_extras text[];
  v_before jsonb;
  v_after jsonb;
begin
  select * into v_row from public.exam_subjects where id = p_exam_subject_id and school_id = v_school;
  if v_row.id is null then
    raise exception 'exam subject not found' using errcode = 'P0002';
  end if;
  v_exam := public.exam_for_setup(v_school, v_row.exam_id);
  if jsonb_typeof(p_components) <> 'array' or jsonb_array_length(p_components) not between 1 and 8 then
    raise exception 'enter at least one marks component' using errcode = '22023';
  end if;
  if p_credit_hours is not null and (p_credit_hours < 0 or p_credit_hours > 99
       or p_credit_hours <> round(p_credit_hours, 2)) then
    raise exception 'credit hours must be between 0 and 99' using errcode = '22023';
  end if;
  if p_paper_date is not null and p_paper_date not between v_exam.start_date and v_exam.end_date then
    raise exception 'the paper date must be inside the exam dates' using errcode = '22023';
  end if;
  select array(select jsonb_array_elements_text(public.grading_config_for(v_school) #> '{settings,extra_components}'))
  into v_extras;
  if exists (
    select 1 from jsonb_to_recordset(p_components) as x(component text)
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

  select jsonb_build_object('credit_hours', v_row.credit_hours, 'paper_date', v_row.paper_date,
    'components', (select jsonb_object_agg(component, jsonb_build_array(full_marks, pass_marks))
                   from public.exam_subject_components where exam_subject_id = v_row.id))
  into v_before;

  delete from public.exam_subject_components c
  where c.exam_subject_id = v_row.id
    and not exists (select 1 from jsonb_to_recordset(p_components) as x(component text)
                    where x.component = c.component);
  insert into public.exam_subject_components as c
    (school_id, exam_subject_id, component, full_marks, pass_marks, created_by, updated_by)
  select v_school, v_row.id, x.component, x.full_marks, x.pass_marks, p_actor, p_actor
  from jsonb_to_recordset(p_components) as x(component text, full_marks numeric, pass_marks numeric)
  on conflict (exam_subject_id, component) do update
    set full_marks = excluded.full_marks, pass_marks = excluded.pass_marks, updated_by = excluded.updated_by
    where c.full_marks is distinct from excluded.full_marks or c.pass_marks is distinct from excluded.pass_marks;
  update public.exam_subjects set credit_hours = p_credit_hours, paper_date = p_paper_date,
    updated_by = p_actor
  where id = v_row.id
    and (credit_hours is distinct from p_credit_hours or paper_date is distinct from p_paper_date);

  select jsonb_build_object('credit_hours', s.credit_hours, 'paper_date', s.paper_date,
    'components', (select jsonb_object_agg(component, jsonb_build_array(full_marks, pass_marks))
                   from public.exam_subject_components where exam_subject_id = s.id))
  into v_after from public.exam_subjects s where s.id = v_row.id;
  if v_after is distinct from v_before then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', 'exam_subjects', v_row.id::text,
            v_before || jsonb_build_object('exam_id', v_row.exam_id), v_after, p_ip);
  end if;
end;
$$;

-- Add the class subjects that are not in the exam yet (subjects added to the class later).
create or replace function public.exam_sync_subjects(p_actor uuid, p_exam_id uuid, p_ip text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_added integer;
begin
  perform public.exam_for_setup(v_school, p_exam_id);
  v_added := public.exam_copy_class_subjects(p_exam_id, p_actor);
  if v_added > 0 then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'update', 'exams', p_exam_id::text,
            jsonb_build_object('subjects_added', v_added), p_ip);
  end if;
  return v_added;
end;
$$;

-- Remove one subject from an exam's setup (no marks exist before T3.4).
create or replace function public.exam_subject_remove(p_actor uuid, p_exam_subject_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row public.exam_subjects;
begin
  select * into v_row from public.exam_subjects where id = p_exam_subject_id and school_id = v_school;
  if v_row.id is null then
    raise exception 'exam subject not found' using errcode = 'P0002';
  end if;
  perform public.exam_for_setup(v_school, v_row.exam_id);
  delete from public.exam_subjects where id = v_row.id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', 'exam_subjects', v_row.id::text,
          jsonb_build_object('exam_id', v_row.exam_id, 'class_subject_id', v_row.class_subject_id), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (every signed-in user of the school; the screens are O/M)
-- ---------------------------------------------------------------------------

-- Exams, newest first, paged (D-047). Filters: academic year, class, kind.
create or replace function public.list_exams(
  p_year uuid default null,
  p_class uuid default null,
  p_kind text default null,
  p_offset integer default 0,
  p_limit integer default 50
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select e.* from public.exams e
    where e.school_id = public.auth_school_id()
      and (p_year is null or e.academic_year_id = p_year)
      and (p_class is null or e.class_id = p_class)
      and (p_kind is null or e.kind = p_kind)
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((
      select jsonb_agg(r order by r.start_date desc, r.name)
      from (
        select f.id, f.kind, f.terminal_no, f.name, f.start_date, f.end_date, f.weightage, f.status,
               f.class_id, c.name as class_name, f.academic_year_id, y.label_bs as year_label,
               (select count(*) from public.exam_subjects s where s.exam_id = f.id) as subject_count
        from f
        join public.classes c on c.id = f.class_id
        join public.academic_years y on y.id = f.academic_year_id
        order by f.start_date desc, f.name, f.id
        offset greatest(coalesce(p_offset, 0), 0)
        limit least(greatest(coalesce(p_limit, 50), 1), 100)
      ) r), '[]'::jsonb));
$$;

-- One exam with its class and year, plus the weightage of the class's other exams
-- in the same year (for the yearly-result hint).
create or replace function public.exam_detail(p_exam_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select (to_jsonb(e) - 'school_id' - 'created_by' - 'updated_by')
    || jsonb_build_object(
      'class_name', c.name, 'class_code', c.class_code, 'year_label', y.label_bs,
      'year_start', y.start_date, 'year_end', y.end_date,
      'year_weightage_total', (select coalesce(sum(o.weightage), 0) from public.exams o
                               where o.academic_year_id = e.academic_year_id and o.class_id = e.class_id),
      'subject_count', (select count(*) from public.exam_subjects s where s.exam_id = e.id),
      'missing_subjects', (select count(*) from public.class_subjects cs
                           where cs.class_id = e.class_id
                             and not exists (select 1 from public.exam_subjects s
                                             where s.exam_id = e.id and s.class_subject_id = cs.id)))
  from public.exams e
  join public.classes c on c.id = e.class_id
  join public.academic_years y on y.id = e.academic_year_id
  where e.id = p_exam_id and e.school_id = public.auth_school_id();
$$;

-- Marks Setup rows of an exam (subject, credit hours, paper date, components), paged.
create or replace function public.exam_subjects_page(
  p_exam_id uuid,
  p_offset integer default 0,
  p_limit integer default 50
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select s.* from public.exam_subjects s
    where s.exam_id = p_exam_id and s.school_id = public.auth_school_id()
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((
      select jsonb_agg(r order by r.subject_name, r.id)
      from (
        select f.id, f.class_subject_id, f.credit_hours, f.paper_date,
               sb.name as subject_name, sb.code as subject_code,
               coalesce((select jsonb_agg(jsonb_build_object('component', k.component,
                           'full_marks', k.full_marks, 'pass_marks', k.pass_marks)
                           order by array_position(public.marks_components(), k.component))
                         from public.exam_subject_components k where k.exam_subject_id = f.id),
                        '[]'::jsonb) as components
        from f
        join public.class_subjects cs on cs.id = f.class_subject_id
        join public.subjects sb on sb.id = cs.subject_id
        order by lower(sb.name), f.id
        offset greatest(coalesce(p_offset, 0), 0)
        limit least(greatest(coalesce(p_limit, 50), 1), 100)
      ) r), '[]'::jsonb));
$$;

-- ---------------------------------------------------------------------------
-- academic_save (T3.1) now also takes the class code; academic_delete treats a class
-- subject used by an exam as in use.
-- ---------------------------------------------------------------------------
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
    when 'classes' then array['name', 'display_order', 'class_group', 'class_code']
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
  if p_values ->> 'class_code' is not null and p_values ->> 'class_code' !~ '^[0-9]{2}$' then
    raise exception 'the class code is 2 digits, for example 05' using errcode = '22023';
  end if;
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

create or replace function public.academic_delete(
  p_actor uuid,
  p_kind text,
  p_id uuid,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
  v_used boolean;
begin
  if p_kind not in ('classes', 'sections', 'subjects', 'class_subjects', 'class_teachers') then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  execute format('select to_jsonb(t) from public.%I t where t.id = $1 and t.school_id = $2', p_kind)
    into v_row using p_id, v_school;
  if v_row is null then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  v_used := case p_kind
    when 'classes' then exists (select 1 from public.sections where class_id = p_id)
      or exists (select 1 from public.class_subjects where class_id = p_id)
      or exists (select 1 from public.class_teachers where class_id = p_id)
      or exists (select 1 from public.exams where class_id = p_id)
    when 'sections' then exists (select 1 from public.class_teachers where section_id = p_id)
    when 'subjects' then exists (select 1 from public.class_subjects where subject_id = p_id)
    when 'class_subjects' then exists (select 1 from public.exam_subjects where class_subject_id = p_id)
    else false
  end;
  if v_used then
    raise exception 'this record is in use; archive it instead' using errcode = '23514';
  end if;
  execute format('delete from public.%I where id = $1', p_kind) using p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', p_kind, p_id::text,
          v_row - 'school_id' - 'created_by' - 'updated_by' - 'created_at' - 'updated_at', p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.symbol_default_pattern() from public, anon, authenticated;
revoke execute on function public.symbol_check_pattern(jsonb) from public, anon, authenticated;
revoke execute on function public.grading_config_for(uuid) from public, anon, authenticated;
revoke execute on function public.symbol_pattern_save(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.exam_copy_class_subjects(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.exam_for_setup(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.exam_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.exam_delete(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.exam_subject_save(uuid, uuid, numeric, date, jsonb, text)
  from public, anon, authenticated;
revoke execute on function public.exam_sync_subjects(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.exam_subject_remove(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.list_exams(uuid, uuid, text, integer, integer) from public, anon;
revoke execute on function public.exam_detail(uuid) from public, anon;
revoke execute on function public.exam_subjects_page(uuid, integer, integer) from public, anon;
revoke execute on function public.academic_save(uuid, text, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.academic_delete(uuid, text, uuid, text) from public, anon, authenticated;

grant execute on function public.grading_config_for(uuid) to service_role;
grant execute on function public.symbol_pattern_save(uuid, jsonb, text) to service_role;
grant execute on function public.exam_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.exam_delete(uuid, uuid, text) to service_role;
grant execute on function public.exam_subject_save(uuid, uuid, numeric, date, jsonb, text) to service_role;
grant execute on function public.exam_sync_subjects(uuid, uuid, text) to service_role;
grant execute on function public.exam_subject_remove(uuid, uuid, text) to service_role;
grant execute on function public.academic_save(uuid, text, uuid, jsonb, text) to service_role;
grant execute on function public.academic_delete(uuid, text, uuid, text) to service_role;
grant execute on function public.list_exams(uuid, uuid, text, integer, integer) to authenticated;
grant execute on function public.exam_detail(uuid) to authenticated;
grant execute on function public.exam_subjects_page(uuid, integer, integer) to authenticated;
