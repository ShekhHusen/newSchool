-- T3.8 Class routine (FIELDS Masters §14; D-116).
-- class_routines: one period of one class section on one weekday in an academic year:
-- subject (class subject), teacher (default: the subject teacher), room, start and end.
-- A class section has one slot per weekday and period (refused otherwise). Clashes are
-- warned and need an explicit confirmation: the same teacher, the same room or the same
-- class section at an overlapping time on the same weekday.
-- Writes: Owner and Manager (service role, checked inside, audited). Reads: every user of
-- the school (the routine is shown to teachers too).

create table public.class_routines (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  section_id uuid references public.sections (id),
  weekday smallint not null check (weekday between 0 and 6),
  period_no smallint not null check (period_no between 1 and 12),
  start_time time not null,
  end_time time not null,
  class_subject_id uuid not null references public.class_subjects (id),
  teacher_employee_id uuid references public.employees (id),
  room text check (room is null or length(btrim(room)) between 1 and 30),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint class_routines_time check (end_time > start_time)
);
create unique index class_routines_slot_key on public.class_routines
  (academic_year_id, class_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid), weekday, period_no);
create index class_routines_school_idx on public.class_routines (school_id, academic_year_id, weekday);
create index class_routines_class_idx on public.class_routines (class_id);
create index class_routines_section_idx on public.class_routines (section_id);
create index class_routines_subject_idx on public.class_routines (class_subject_id);
create index class_routines_teacher_idx on public.class_routines (teacher_employee_id, weekday);
create index class_routines_created_by_idx on public.class_routines (created_by);
create index class_routines_updated_by_idx on public.class_routines (updated_by);
create trigger class_routines_set_updated_at before update on public.class_routines
  for each row execute function public.set_updated_at();

alter table public.class_routines enable row level security;
revoke all on public.class_routines from public, anon, authenticated;
grant select on public.class_routines to authenticated;
grant select, insert, update, delete on public.class_routines to service_role;
create policy class_routines_select on public.class_routines for select to authenticated
  using (school_id = public.auth_school_id());

-- Clashes of a slot with the other slots of the school's year (internal):
-- [{ "kind": "teacher" | "room" | "class", "id", "class_name", "section_name", "period_no",
--    "start_time", "end_time" }]
create or replace function public.routine_clashes(
  p_school uuid, p_year uuid, p_id uuid, p_class uuid, p_section uuid, p_weekday smallint,
  p_start time, p_end time, p_teacher uuid, p_room text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'id', x.id, 'class_name', x.class_name,
           'section_name', x.section_name, 'period_no', x.period_no, 'start_time', x.start_time,
           'end_time', x.end_time) order by x.kind, x.start_time), '[]'::jsonb)
  from (
    select k.kind, r.id, c.name as class_name, s.name as section_name, r.period_no, r.start_time, r.end_time
    from public.class_routines r
    join public.classes c on c.id = r.class_id
    left join public.sections s on s.id = r.section_id
    cross join lateral (values
      ('teacher', p_teacher is not null and r.teacher_employee_id = p_teacher),
      ('room', p_room is not null and lower(btrim(r.room)) = lower(btrim(p_room))),
      ('class', r.class_id = p_class and r.section_id is not distinct from p_section)
    ) as k(kind, hit)
    where r.school_id = p_school and r.academic_year_id = p_year and r.weekday = p_weekday
      and r.id is distinct from p_id and k.hit
      and r.start_time < p_end and p_start < r.end_time
  ) x;
$$;

-- Save one slot. p_values: academic_year_id, class_id, section_id, weekday, period_no,
-- start_time, end_time, class_subject_id, teacher_employee_id (null = subject teacher),
-- room. With clashes and p_confirm_clash false nothing is saved (23514).
create or replace function public.routine_save(
  p_actor uuid,
  p_id uuid,
  p_values jsonb,
  p_confirm_clash boolean default false,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row public.class_routines;
  v_before jsonb;
  v_clashes jsonb;
  v_id uuid := p_id;
  v_key text;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (array['academic_year_id', 'class_id', 'section_id', 'weekday', 'period_no',
        'start_time', 'end_time', 'class_subject_id', 'teacher_employee_id', 'room'])) then
      raise exception 'unknown field %', v_key using errcode = '22023';
    end if;
  end loop;
  if p_id is not null then
    select * into v_row from public.class_routines where id = p_id and school_id = v_school;
    if v_row.id is null then
      raise exception 'routine slot not found' using errcode = 'P0002';
    end if;
    v_before := to_jsonb(v_row);
  end if;
  if p_id is null then
    v_row := jsonb_populate_record(null::public.class_routines, p_values);
  else
    v_row := jsonb_populate_record(v_row, p_values);
  end if;
  if not exists (select 1 from public.academic_years where id = v_row.academic_year_id and school_id = v_school)
     or not exists (select 1 from public.classes where id = v_row.class_id and school_id = v_school)
     or (v_row.section_id is not null and not exists (select 1 from public.sections
           where id = v_row.section_id and class_id = v_row.class_id))
     or not exists (select 1 from public.class_subjects where id = v_row.class_subject_id and class_id = v_row.class_id)
     or (v_row.teacher_employee_id is not null and not exists (select 1 from public.employees
           where id = v_row.teacher_employee_id and school_id = v_school and status = 'active' and deleted_at is null)) then
    raise exception 'class, section, subject or teacher not found' using errcode = 'P0002';
  end if;
  if v_row.teacher_employee_id is null then
    select teacher_employee_id into v_row.teacher_employee_id from public.class_subjects where id = v_row.class_subject_id;
  end if;
  v_row.room := nullif(btrim(coalesce(v_row.room, '')), '');
  if v_row.start_time is null or v_row.end_time is null or v_row.end_time <= v_row.start_time then
    raise exception 'the end time must be after the start time' using errcode = '22023';
  end if;
  v_clashes := public.routine_clashes(v_school, v_row.academic_year_id, p_id, v_row.class_id, v_row.section_id,
    v_row.weekday, v_row.start_time, v_row.end_time, v_row.teacher_employee_id, v_row.room);
  if jsonb_array_length(v_clashes) > 0 and not coalesce(p_confirm_clash, false) then
    raise exception 'clash with % other period(s); confirm to save anyway', jsonb_array_length(v_clashes)
      using errcode = '23514';
  end if;
  if p_id is null then
    insert into public.class_routines (school_id, academic_year_id, class_id, section_id, weekday, period_no,
      start_time, end_time, class_subject_id, teacher_employee_id, room, created_by, updated_by)
    values (v_school, v_row.academic_year_id, v_row.class_id, v_row.section_id, v_row.weekday, v_row.period_no,
      v_row.start_time, v_row.end_time, v_row.class_subject_id, v_row.teacher_employee_id, v_row.room, p_actor, p_actor)
    returning id into v_id;
  else
    update public.class_routines set weekday = v_row.weekday, period_no = v_row.period_no,
      start_time = v_row.start_time, end_time = v_row.end_time, class_subject_id = v_row.class_subject_id,
      teacher_employee_id = v_row.teacher_employee_id, room = v_row.room, updated_by = p_actor
    where id = p_id;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_id is null then 'create' else 'update' end, 'class_routines', v_id::text,
          v_before - 'school_id' - 'created_by' - 'updated_by' - 'created_at' - 'updated_at',
          (select to_jsonb(r) - 'school_id' - 'created_by' - 'updated_by' - 'created_at' - 'updated_at'
           from public.class_routines r where r.id = v_id)
            || jsonb_build_object('clashes_confirmed', jsonb_array_length(v_clashes)), p_ip);
  return jsonb_build_object('id', v_id, 'clashes', v_clashes);
end;
$$;

create or replace function public.routine_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
begin
  select to_jsonb(r) into v_row from public.class_routines r where r.id = p_id and r.school_id = v_school;
  if v_row is null then
    raise exception 'routine slot not found' using errcode = 'P0002';
  end if;
  delete from public.class_routines where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', 'class_routines', p_id::text,
          v_row - 'school_id' - 'created_by' - 'updated_by' - 'created_at' - 'updated_at', p_ip);
end;
$$;

-- Clash check before saving (O/M); same rules as routine_save.
create or replace function public.routine_check(p_id uuid, p_values jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.academic_reader_school() is null then null else
    public.routine_clashes(public.academic_reader_school(), (p_values ->> 'academic_year_id')::uuid, p_id,
      (p_values ->> 'class_id')::uuid, (p_values ->> 'section_id')::uuid, (p_values ->> 'weekday')::smallint,
      (p_values ->> 'start_time')::time, (p_values ->> 'end_time')::time,
      coalesce((p_values ->> 'teacher_employee_id')::uuid,
               (select cs.teacher_employee_id from public.class_subjects cs
                where cs.id = (p_values ->> 'class_subject_id')::uuid
                  and cs.school_id = public.academic_reader_school())),
      nullif(btrim(coalesce(p_values ->> 'room', '')), '')) end;
$$;

-- The week of one class section (every user of the school): slots with names and the
-- number of clashes of each (bounded: 7 days x 12 periods).
create or replace function public.routine_grid(p_year uuid, p_class uuid, p_section uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.auth_school_id() is null
              or not exists (select 1 from public.classes where id = p_class and school_id = public.auth_school_id())
         then null else jsonb_build_object(
    'slots', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'weekday', r.weekday, 'period_no', r.period_no,
               'start_time', to_char(r.start_time, 'HH24:MI'), 'end_time', to_char(r.end_time, 'HH24:MI'),
               'class_subject_id', r.class_subject_id, 'subject_name', sb.name, 'subject_code', sb.code,
               'teacher_employee_id', r.teacher_employee_id, 'teacher_name', e.full_name, 'room', r.room,
               'clashes', jsonb_array_length(public.routine_clashes(r.school_id, r.academic_year_id, r.id,
                  r.class_id, r.section_id, r.weekday, r.start_time, r.end_time, r.teacher_employee_id, r.room)))
             order by r.weekday, r.period_no)
      from public.class_routines r
      join public.class_subjects cs on cs.id = r.class_subject_id
      join public.subjects sb on sb.id = cs.subject_id
      left join public.employees e on e.id = r.teacher_employee_id
      where r.school_id = public.auth_school_id() and r.academic_year_id = p_year and r.class_id = p_class
        and r.section_id is not distinct from p_section), '[]'::jsonb)) end;
$$;

revoke execute on function public.routine_clashes(uuid, uuid, uuid, uuid, uuid, smallint, time, time, uuid, text)
  from public, anon, authenticated;
revoke execute on function public.routine_save(uuid, uuid, jsonb, boolean, text) from public, anon, authenticated;
revoke execute on function public.routine_delete(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.routine_check(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.routine_grid(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.routine_save(uuid, uuid, jsonb, boolean, text) to service_role;
grant execute on function public.routine_delete(uuid, uuid, text) to service_role;
grant execute on function public.routine_check(uuid, jsonb) to authenticated;
grant execute on function public.routine_grid(uuid, uuid, uuid) to authenticated;
