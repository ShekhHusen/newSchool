-- C2 Routine cleanup (D-121): teacher-wise weekly view and common bell timings.
-- - routine_teacher_week(): the week of one teacher (every class section they take).
--   Owner and Manager pick any teacher of the school; everyone else gets only the
--   employee linked to their own login (another id returns nothing).
-- - routine_bells: one default start and end time per period number for the school.
--   Used to pre-fill a new slot's time on the screen; a slot keeps its own time and can
--   still be changed. Writes: Owner and Manager (service role, checked inside, audited).
--   Reads: Owner and Manager (the editors) through routine_bells().

create table public.routine_bells (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  period_no smallint not null check (period_no between 1 and 12),
  start_time time not null,
  end_time time not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint routine_bells_time check (end_time > start_time)
);
create unique index routine_bells_period_key on public.routine_bells (school_id, period_no);
create index routine_bells_created_by_idx on public.routine_bells (created_by);

alter table public.routine_bells enable row level security;
revoke all on public.routine_bells from public, anon, authenticated;
grant select on public.routine_bells to authenticated;
grant select, insert, update, delete on public.routine_bells to service_role;
create policy routine_bells_select on public.routine_bells for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- Bell timings of the caller's school (O/M): [{ period_no, start_time, end_time }].
create or replace function public.routine_bells()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.academic_reader_school() is null then null else
    coalesce((select jsonb_agg(jsonb_build_object('period_no', b.period_no,
                'start_time', to_char(b.start_time, 'HH24:MI'), 'end_time', to_char(b.end_time, 'HH24:MI'))
              order by b.period_no)
              from public.routine_bells b where b.school_id = public.academic_reader_school()), '[]'::jsonb) end;
$$;

-- Replace the school's bell timings (O/M). p_bells: [{ period_no, start_time, end_time }],
-- at most 12, one per period, end after start, and each period starting at or after the
-- end of the period before it. An empty list clears them. Existing slots never change.
create or replace function public.routine_bells_save(p_actor uuid, p_bells jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb;
  v_after jsonb;
  v_row record;
  v_prev_end time;
  v_prev_no smallint := 0;
begin
  if p_bells is null or jsonb_typeof(p_bells) <> 'array' or jsonb_array_length(p_bells) > 12 then
    raise exception 'bell timings must be a list of at most 12 periods' using errcode = '22023';
  end if;
  for v_row in
    select (x ->> 'period_no')::smallint as period_no, (x ->> 'start_time')::time as start_time,
           (x ->> 'end_time')::time as end_time
    from jsonb_array_elements(p_bells) x
    order by (x ->> 'period_no')::smallint
  loop
    if v_row.period_no is null or v_row.period_no not between 1 and 12 then
      raise exception 'the period number must be 1 to 12' using errcode = '22023';
    end if;
    if v_row.period_no = v_prev_no then
      raise exception 'period % is listed twice', v_row.period_no using errcode = '22023';
    end if;
    if v_row.start_time is null or v_row.end_time is null or v_row.end_time <= v_row.start_time then
      raise exception 'period %: the end time must be after the start time', v_row.period_no using errcode = '22023';
    end if;
    if v_prev_end is not null and v_row.start_time < v_prev_end then
      raise exception 'period % starts before the period before it ends', v_row.period_no using errcode = '22023';
    end if;
    v_prev_no := v_row.period_no;
    v_prev_end := v_row.end_time;
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object('period_no', b.period_no, 'start_time', to_char(b.start_time, 'HH24:MI'),
           'end_time', to_char(b.end_time, 'HH24:MI')) order by b.period_no), '[]'::jsonb)
  into v_before from public.routine_bells b where b.school_id = v_school;
  delete from public.routine_bells where school_id = v_school;
  insert into public.routine_bells (school_id, period_no, start_time, end_time, created_by)
  select v_school, (x ->> 'period_no')::smallint, (x ->> 'start_time')::time, (x ->> 'end_time')::time, p_actor
  from jsonb_array_elements(p_bells) x;
  select coalesce(jsonb_agg(jsonb_build_object('period_no', b.period_no, 'start_time', to_char(b.start_time, 'HH24:MI'),
           'end_time', to_char(b.end_time, 'HH24:MI')) order by b.period_no), '[]'::jsonb)
  into v_after from public.routine_bells b where b.school_id = v_school;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'routine_bells', v_school::text,
          jsonb_build_object('bells', v_before), jsonb_build_object('bells', v_after), p_ip);
  return v_after;
end;
$$;

-- The week of one teacher in a year: every slot they take, with class, section, subject,
-- room and clash count. O/M: any active teacher of the school (p_teacher, else their own
-- linked employee). Others: only their own linked employee; another id returns null.
create or replace function public.routine_teacher_week(p_year uuid, p_teacher uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with who as (
    select case
      when public.academic_reader_school() is not null then
        (select e.id from public.employees e
         where e.id = coalesce(p_teacher, public.my_employee_id()) and e.school_id = public.auth_school_id()
           and e.deleted_at is null)
      when p_teacher is null or p_teacher = public.my_employee_id() then public.my_employee_id()
    end as emp_id
  )
  select case when w.emp_id is null
              or not exists (select 1 from public.academic_years a where a.id = p_year
                             and a.school_id = public.auth_school_id())
         then null else jsonb_build_object(
    'teacher', (select jsonb_build_object('id', e.id, 'full_name', e.full_name)
                from public.employees e where e.id = w.emp_id),
    'slots', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'weekday', r.weekday, 'period_no', r.period_no,
               'start_time', to_char(r.start_time, 'HH24:MI'), 'end_time', to_char(r.end_time, 'HH24:MI'),
               'class_id', r.class_id, 'class_name', c.name, 'section_id', r.section_id, 'section_name', s.name,
               'subject_name', sb.name, 'subject_code', sb.code, 'room', r.room,
               'clashes', jsonb_array_length(public.routine_clashes(r.school_id, r.academic_year_id, r.id,
                  r.class_id, r.section_id, r.weekday, r.start_time, r.end_time, r.teacher_employee_id, r.room)))
             order by r.weekday, r.period_no, r.start_time)
      from public.class_routines r
      join public.classes c on c.id = r.class_id
      left join public.sections s on s.id = r.section_id
      join public.class_subjects cs on cs.id = r.class_subject_id
      join public.subjects sb on sb.id = cs.subject_id
      where r.school_id = public.auth_school_id() and r.academic_year_id = p_year
        and r.teacher_employee_id = w.emp_id), '[]'::jsonb)) end
  from who w;
$$;

revoke execute on function public.routine_bells() from public, anon, authenticated;
revoke execute on function public.routine_bells_save(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.routine_teacher_week(uuid, uuid) from public, anon, authenticated;
grant execute on function public.routine_bells() to authenticated;
grant execute on function public.routine_bells_save(uuid, jsonb, text) to service_role;
grant execute on function public.routine_teacher_week(uuid, uuid) to authenticated;
