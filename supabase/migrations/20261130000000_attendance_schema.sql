-- T2.1 Attendance schema and types (ARCHITECTURE §4.6, PRD §5.4, D-028, D-054, D-093).
-- Tables: attendance_types (configurable, pay factor), student_attendance,
-- employee_attendance, calendar_events. App roles get SELECT only, scoped by RLS:
-- a Teacher reads the classes they teach and only their own employee attendance.
-- Every write goes through a service-role function that checks the actor (T2.2+).
-- Functions are closed by default (D-072).

-- ---------------------------------------------------------------------------
-- Attendance types
-- ---------------------------------------------------------------------------
create table public.attendance_types (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  code text not null check (code ~ '^[A-Z][A-Z0-9]{0,5}$'),
  name text not null check (length(btrim(name)) between 1 and 50),
  applies_to text not null check (applies_to in ('student', 'employee', 'both')),
  paid_fraction numeric(3, 2) not null check (paid_fraction between 0 and 1),
  is_leave boolean not null default false,
  is_active boolean not null default true,
  -- System types (Present, Absent, Holiday) cannot be switched off or retyped.
  is_system boolean not null default false,
  -- Optional (Configure): short code shown on registers; the code is used when empty.
  short_code text check (short_code is null or short_code ~ '^[A-Za-z0-9]{1,3}$'),
  display_order smallint not null default 0 check (display_order between 0 and 999),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index attendance_types_school_code_key on public.attendance_types (school_id, code);
create unique index attendance_types_school_name_key on public.attendance_types (school_id, lower(name));
create index attendance_types_created_by_idx on public.attendance_types (created_by);
create index attendance_types_updated_by_idx on public.attendance_types (updated_by);
create trigger attendance_types_set_updated_at before update on public.attendance_types
  for each row execute function public.set_updated_at();

-- Defaults (FIELDS §28): Present, Absent, Paid Leave, Unpaid Leave, Holiday; Half Day off.
-- Students use Present, Absent and Leave (= Paid Leave, D-093).
create or replace function public.ensure_attendance_types(p_school uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.attendance_types
    (school_id, code, name, applies_to, paid_fraction, is_leave, is_active, is_system, display_order)
  select p_school, t.code, t.name, t.applies_to, t.paid, t.is_leave, t.active, t.sys, t.ord
  from (values
    ('P', 'Present', 'both', 1.00, false, true, true, 1),
    ('A', 'Absent', 'both', 0.00, false, true, true, 2),
    ('PL', 'Paid Leave', 'both', 1.00, true, true, false, 3),
    ('UL', 'Unpaid Leave', 'employee', 0.00, true, true, false, 4),
    ('H', 'Holiday', 'both', 1.00, false, true, true, 5),
    ('HD', 'Half Day', 'employee', 0.50, false, false, false, 6)
  ) as t(code, name, applies_to, paid, is_leave, active, sys, ord)
  on conflict do nothing;
$$;

create or replace function public.schools_add_attendance_types()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.ensure_attendance_types(new.id);
  return new;
end;
$$;
create trigger schools_add_attendance_types after insert on public.schools
  for each row execute function public.schools_add_attendance_types();
do $$ begin perform public.ensure_attendance_types(id) from public.schools; end $$;

-- ---------------------------------------------------------------------------
-- Student attendance: one row per student and day. class_id and section_id are
-- stored as of the day, so late promotions never rewrite history.
-- ---------------------------------------------------------------------------
create table public.student_attendance (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  class_id uuid not null references public.classes (id),
  section_id uuid references public.sections (id),
  date date not null,
  type_id uuid not null references public.attendance_types (id),
  remark text check (remark is null or length(remark) <= 200),
  source text not null default 'manual' check (source in ('manual', 'leave', 'holiday')),
  marked_by uuid references auth.users (id),
  marked_at timestamptz not null default now(),
  constraint student_attendance_key unique (student_id, date)
);
create index student_attendance_section_date_idx on public.student_attendance (school_id, section_id, date);
create index student_attendance_class_date_idx on public.student_attendance (school_id, class_id, date);
create index student_attendance_date_idx on public.student_attendance (school_id, date, id);
create index student_attendance_type_idx on public.student_attendance (type_id);
create index student_attendance_marked_by_idx on public.student_attendance (marked_by);

-- ---------------------------------------------------------------------------
-- Employee attendance: one row per employee and day.
-- ---------------------------------------------------------------------------
create table public.employee_attendance (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  employee_id uuid not null references public.employees (id),
  date date not null,
  type_id uuid not null references public.attendance_types (id),
  remark text check (remark is null or length(remark) <= 200),
  source text not null default 'manual' check (source in ('manual', 'leave', 'holiday')),
  marked_by uuid references auth.users (id),
  marked_at timestamptz not null default now(),
  constraint employee_attendance_key unique (employee_id, date)
);
create index employee_attendance_date_idx on public.employee_attendance (school_id, date, id);
create index employee_attendance_type_idx on public.employee_attendance (type_id);
create index employee_attendance_marked_by_idx on public.employee_attendance (marked_by);

-- ---------------------------------------------------------------------------
-- Calendar events and holidays (FIELDS §34). Holidays feed attendance.
-- ---------------------------------------------------------------------------
create table public.calendar_events (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  title text not null check (length(btrim(title)) between 1 and 100),
  start_date date not null,
  end_date date not null,
  is_holiday boolean not null default true,
  -- Optional (Configure)
  event_type text check (event_type is null or event_type in ('public_holiday', 'exam', 'function')),
  applies_to text not null default 'both' check (applies_to in ('students', 'staff', 'both')),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint calendar_events_dates check (end_date >= start_date and end_date - start_date <= 60)
);
create index calendar_events_school_dates_idx on public.calendar_events (school_id, start_date, end_date);
create index calendar_events_created_by_idx on public.calendar_events (created_by);
create index calendar_events_updated_by_idx on public.calendar_events (updated_by);
create trigger calendar_events_set_updated_at before update on public.calendar_events
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- RLS: SELECT only for signed-in users; writes only through service-role functions.
-- ---------------------------------------------------------------------------
alter table public.attendance_types enable row level security;
alter table public.student_attendance enable row level security;
alter table public.employee_attendance enable row level security;
alter table public.calendar_events enable row level security;
revoke all on public.attendance_types, public.student_attendance, public.employee_attendance,
  public.calendar_events from public, anon, authenticated;
grant select on public.attendance_types, public.student_attendance, public.employee_attendance,
  public.calendar_events to authenticated;
grant select, insert, update, delete on public.attendance_types, public.student_attendance,
  public.employee_attendance, public.calendar_events to service_role;

create policy attendance_types_select on public.attendance_types for select to authenticated
  using (school_id = (select public.auth_school_id()));
create policy calendar_events_select on public.calendar_events for select to authenticated
  using (school_id = (select public.auth_school_id()));
-- Office reads the school; a Teacher reads the classes they teach (class or subject teacher).
create policy student_attendance_select on public.student_attendance for select to authenticated
  using (
    school_id = (select public.auth_school_id())
    and ((select public.has_role('owner') or public.has_role('manager') or public.has_role('accountant'))
         or ((select public.has_role('teacher')) and public.teacher_sees_class(class_id, section_id)))
  );
-- Office reads all staff; everyone else reads only their own rows (FR-45).
create policy employee_attendance_select on public.employee_attendance for select to authenticated
  using (
    school_id = (select public.auth_school_id())
    and ((select public.has_role('owner') or public.has_role('manager') or public.has_role('accountant'))
         or employee_id = (select p.employee_id from public.profiles p where p.user_id = auth.uid()))
  );

-- ---------------------------------------------------------------------------
-- Internal helpers used by the write and read functions of T2.2-T2.6.
-- ---------------------------------------------------------------------------

-- The actor's linked employee (null when the login has none).
create or replace function public.actor_employee(p_actor uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.employee_id from public.profiles p where p.user_id = p_actor;
$$;

-- True when the actor is the class teacher of the section in the academic year of p_date.
create or replace function public.actor_class_teacher_on(p_actor uuid, p_section uuid, p_date date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.class_teachers ct
    join public.profiles p on p.employee_id = ct.teacher_employee_id
    join public.academic_years a on a.id = ct.academic_year_id
    where p.user_id = p_actor and ct.school_id = p.school_id
      and ct.section_id = p_section
      and p_date between a.start_date and a.end_date
  );
$$;

-- Weekly off (setting `weekly_off`, default Saturday): lower-case English day names,
-- matched against to_char(date, 'FMday').
create or replace function public.is_weekly_off(p_school uuid, p_date date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select to_char(p_date, 'FMday') in (
    select jsonb_array_elements_text(coalesce(
      public.effective_settings(p_school, p_date) -> 'weekly_off', '["saturday"]'::jsonb)));
$$;

-- Holiday title on p_date for the audience ('students' or 'staff'), else null.
-- A weekly off answers 'Weekly off'.
create or replace function public.day_off_reason(p_school uuid, p_date date, p_audience text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select e.title from public.calendar_events e
     where e.school_id = p_school and e.archived_at is null and e.is_holiday
       and p_date between e.start_date and e.end_date
       and e.applies_to in ('both', p_audience)
     order by e.start_date, e.title limit 1),
    case when public.is_weekly_off(p_school, p_date) then 'Weekly off' end);
$$;

-- The school's attendance type id by code (Present, Absent, Holiday, ...).
create or replace function public.attendance_type_id(p_school uuid, p_code text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select id from public.attendance_types where school_id = p_school and code = p_code;
$$;

-- ---------------------------------------------------------------------------
-- Attendance types: list (everyone) and save (Owner, Accountant; PRD §4).
-- ---------------------------------------------------------------------------
create or replace function public.list_attendance_types(p_for text default null)
returns setof public.attendance_types
language sql
stable
security definer
set search_path = ''
as $$
  select t.* from public.attendance_types t
  where t.school_id = public.auth_school_id()
    and (p_for is null or t.applies_to in ('both', p_for))
  order by t.display_order, t.name;
$$;

create or replace function public.attendance_type_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_allowed constant text[] := array['code', 'name', 'applies_to', 'paid_fraction', 'is_leave',
                                     'is_active', 'short_code', 'display_order'];
  v_key text;
  v_old public.attendance_types;
  v_id uuid := p_id;
  v_v jsonb := coalesce(p_values, '{}'::jsonb);
begin
  for v_key in select jsonb_object_keys(v_v) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown attendance type field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is null then
    if not (v_v ? 'code' and v_v ? 'name' and v_v ? 'applies_to' and v_v ? 'paid_fraction') then
      raise exception 'code, name, applies to and paid fraction are required' using errcode = '22023';
    end if;
    insert into public.attendance_types (school_id, code, name, applies_to, paid_fraction, is_leave,
      is_active, short_code, display_order, created_by, updated_by)
    values (v_school, upper(btrim(v_v ->> 'code')), btrim(v_v ->> 'name'), v_v ->> 'applies_to',
      (v_v ->> 'paid_fraction')::numeric, coalesce((v_v ->> 'is_leave')::boolean, false),
      coalesce((v_v ->> 'is_active')::boolean, true), nullif(btrim(coalesce(v_v ->> 'short_code', '')), ''),
      coalesce((v_v ->> 'display_order')::smallint, 10), p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'attendance_types', v_id::text, v_v, p_ip);
    return v_id;
  end if;

  select * into v_old from public.attendance_types where id = v_id and school_id = v_school for update;
  if v_old.id is null then
    raise exception 'attendance type not found' using errcode = 'P0002';
  end if;
  if v_old.is_system and (v_v ? 'code' or v_v ? 'applies_to' or v_v ? 'paid_fraction' or v_v ? 'is_leave'
                          or (v_v ? 'is_active' and not (v_v ->> 'is_active')::boolean)) then
    raise exception 'Present, Absent and Holiday are system types: only the name, short code and order can change'
      using errcode = '23514';
  end if;
  if v_old.code is distinct from upper(btrim(coalesce(v_v ->> 'code', v_old.code)))
     and (exists (select 1 from public.student_attendance where type_id = v_id)
          or exists (select 1 from public.employee_attendance where type_id = v_id)) then
    raise exception 'this type is used by attendance; its code cannot change' using errcode = '23514';
  end if;
  update public.attendance_types set
    code = upper(btrim(coalesce(v_v ->> 'code', code))),
    name = btrim(coalesce(v_v ->> 'name', name)),
    applies_to = coalesce(v_v ->> 'applies_to', applies_to),
    paid_fraction = coalesce((v_v ->> 'paid_fraction')::numeric, paid_fraction),
    is_leave = coalesce((v_v ->> 'is_leave')::boolean, is_leave),
    is_active = coalesce((v_v ->> 'is_active')::boolean, is_active),
    short_code = case when v_v ? 'short_code' then nullif(btrim(coalesce(v_v ->> 'short_code', '')), '') else short_code end,
    display_order = coalesce((v_v ->> 'display_order')::smallint, display_order),
    updated_by = p_actor
  where id = v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'attendance_types', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_old) -> k) from jsonb_object_keys(v_v) k), v_v, p_ip);
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): helpers closed; the list for signed-in users; the save for the API.
-- ---------------------------------------------------------------------------
revoke execute on function public.ensure_attendance_types(uuid) from public, anon, authenticated;
revoke execute on function public.schools_add_attendance_types() from public, anon, authenticated;
revoke execute on function public.actor_employee(uuid) from public, anon, authenticated;
revoke execute on function public.actor_class_teacher_on(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function public.is_weekly_off(uuid, date) from public, anon, authenticated;
revoke execute on function public.day_off_reason(uuid, date, text) from public, anon, authenticated;
revoke execute on function public.attendance_type_id(uuid, text) from public, anon, authenticated;
revoke execute on function public.list_attendance_types(text) from public, anon;
revoke execute on function public.attendance_type_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.list_attendance_types(text) to authenticated;
grant execute on function public.attendance_type_save(uuid, uuid, jsonb, text) to service_role;
