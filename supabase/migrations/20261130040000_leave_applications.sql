-- T2.6 Leave applications (FR-44, PRD §4, FIELDS Entries §18, D-097).
-- Apply: students by the office (O/M/A) or their class teacher; employees by themself
-- or by the office on their behalf. Decide: Owner or Manager, pending only. Approval
-- writes attendance with source 'leave' for every day of the range except days off
-- (holiday or weekly off); rejection changes nothing. Closed by default (D-072).

create table public.leave_applications (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  applicant_kind text not null check (applicant_kind in ('student', 'employee')),
  student_id uuid references public.students (id),
  employee_id uuid references public.employees (id),
  type_id uuid not null references public.attendance_types (id),
  from_date date not null,
  to_date date not null,
  reason text not null check (length(btrim(reason)) between 1 and 500),
  -- Optional (Configure): half day. Stored for the record; attendance uses the type.
  half_day boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  applied_by uuid not null references auth.users (id),
  applied_at timestamptz not null default now(),
  decided_by uuid references auth.users (id),
  decided_at timestamptz,
  decision_note text check (decision_note is null or length(decision_note) <= 300),
  constraint leave_applications_person check (
    (applicant_kind = 'student' and student_id is not null and employee_id is null)
    or (applicant_kind = 'employee' and employee_id is not null and student_id is null)),
  constraint leave_applications_dates check (to_date >= from_date and to_date - from_date <= 60),
  constraint leave_applications_decided check ((status = 'pending') = (decided_at is null))
);
create index leave_applications_school_dates_idx on public.leave_applications (school_id, from_date, to_date);
create index leave_applications_status_idx on public.leave_applications (school_id, status, applied_at);
create index leave_applications_student_idx on public.leave_applications (student_id);
create index leave_applications_employee_idx on public.leave_applications (employee_id);
create index leave_applications_type_idx on public.leave_applications (type_id);
create index leave_applications_applied_by_idx on public.leave_applications (applied_by);
create index leave_applications_decided_by_idx on public.leave_applications (decided_by);

alter table public.leave_applications enable row level security;
revoke all on public.leave_applications from public, anon, authenticated;
grant select on public.leave_applications to authenticated;
grant select, insert, update on public.leave_applications to service_role;

-- Office: all. Anyone: what they applied for and their own employee leave.
-- Teacher: leave of students in the classes they teach.
create policy leave_applications_select on public.leave_applications for select to authenticated
  using (
    school_id = (select public.auth_school_id())
    and ((select public.has_role('owner') or public.has_role('manager') or public.has_role('accountant'))
         or applied_by = auth.uid()
         or employee_id = (select p.employee_id from public.profiles p where p.user_id = auth.uid())
         or (student_id is not null and (select public.has_role('teacher'))
             and exists (select 1 from public.students s where s.id = student_id
                         and public.teacher_sees_class(s.class_id, s.section_id))))
  );

-- Students a user may apply for: office all active; a Teacher own class-teacher sections.
create or replace function public.leave_student_lookup(p_q text default null)
returns table (value uuid, label text)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.student_no || ' · ' || s.full_name || ' · ' || c.name || coalesce(' ' || x.name, '')
  from public.students s
  join public.classes c on c.id = s.class_id
  left join public.sections x on x.id = s.section_id
  where s.school_id = public.auth_school_id() and s.deleted_at is null and s.status = 'active'
    and (nullif(btrim(coalesce(p_q, '')), '') is null
         or s.student_no ilike btrim(p_q) || '%' or s.full_name ilike '%' || btrim(p_q) || '%')
    and (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
         or (public.has_role('teacher') and public.is_class_teacher(s.class_id, s.section_id)))
  order by lower(s.full_name), s.id
  limit 20;
$$;

create or replace function public.leave_apply(p_actor uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]);
  v_v jsonb := coalesce(p_values, '{}'::jsonb);
  v_kind text := v_v ->> 'applicant_kind';
  v_from date := (v_v ->> 'from_date')::date;
  v_to date := coalesce(nullif(v_v ->> 'to_date', '')::date, (v_v ->> 'from_date')::date);
  v_office boolean;
  v_student uuid;
  v_employee uuid;
  v_section uuid;
  v_type uuid := nullif(v_v ->> 'type_id', '')::uuid;
  v_id uuid;
  v_key text;
begin
  for v_key in select jsonb_object_keys(v_v) loop
    if not (v_key = any (array['applicant_kind', 'student_id', 'employee_id', 'type_id', 'from_date',
                               'to_date', 'reason', 'half_day'])) then
      raise exception 'unknown leave field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_kind is null or v_from is null or length(btrim(coalesce(v_v ->> 'reason', ''))) = 0 then
    raise exception 'applicant, from date and reason are required' using errcode = '22023';
  end if;
  v_office := exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = v_school
                      and r.role in ('owner', 'manager', 'accountant'));

  if v_kind = 'student' then
    select s.id, s.section_id into v_student, v_section from public.students s
    where s.id = nullif(v_v ->> 'student_id', '')::uuid and s.school_id = v_school
      and s.deleted_at is null and s.status = 'active';
    if v_student is null then
      raise exception 'student not found' using errcode = 'P0002';
    end if;
    if not v_office and not (v_section is not null and public.actor_class_teacher_on(p_actor, v_section, v_from)) then
      raise exception 'only the office or the class teacher applies for a student' using errcode = '42501';
    end if;
    v_type := coalesce(v_type, public.attendance_type_id(v_school, 'PL'));
  elsif v_kind = 'employee' then
    v_employee := coalesce(nullif(v_v ->> 'employee_id', '')::uuid, public.actor_employee(p_actor));
    if v_employee is null or not exists (select 1 from public.employees e where e.id = v_employee
        and e.school_id = v_school and e.deleted_at is null and e.status = 'active') then
      raise exception 'employee not found' using errcode = 'P0002';
    end if;
    if not v_office and v_employee is distinct from public.actor_employee(p_actor) then
      raise exception 'you can apply only for yourself' using errcode = '42501';
    end if;
  else
    raise exception 'applicant must be a student or an employee' using errcode = '22023';
  end if;

  if not exists (select 1 from public.attendance_types t where t.id = v_type and t.school_id = v_school
                 and t.is_active and t.is_leave
                 and t.applies_to in ('both', case v_kind when 'student' then 'student' else 'employee' end)) then
    raise exception 'choose an active leave type' using errcode = '22023';
  end if;
  if exists (select 1 from public.leave_applications l
             where l.school_id = v_school and l.status in ('pending', 'approved')
               and (l.student_id = v_student or l.employee_id = v_employee)
               and l.from_date <= v_to and l.to_date >= v_from) then
    raise exception 'a leave application already covers some of these days' using errcode = '23514';
  end if;

  insert into public.leave_applications (school_id, applicant_kind, student_id, employee_id, type_id,
    from_date, to_date, reason, half_day, applied_by)
  values (v_school, v_kind, v_student, v_employee, v_type, v_from, v_to, btrim(v_v ->> 'reason'),
    coalesce((v_v ->> 'half_day')::boolean, false), p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'leave_applications', v_id::text, v_v, p_ip);
  return v_id;
end;
$$;

-- Approve or reject (O/M). Approval marks every non-day-off day of the range as the
-- leave type, replacing what was marked (source 'leave'). Returns the days marked.
create or replace function public.leave_decide(
  p_actor uuid, p_id uuid, p_approve boolean, p_note text default null, p_ip text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_l public.leave_applications;
  v_days integer := 0;
begin
  select * into v_l from public.leave_applications where id = p_id and school_id = v_school for update;
  if v_l.id is null then
    raise exception 'leave application not found' using errcode = 'P0002';
  end if;
  if v_l.status <> 'pending' then
    raise exception 'this application is already decided' using errcode = '23514';
  end if;
  if p_approve and v_l.from_date > public.kathmandu_today() + 60 then
    raise exception 'approve leave at most 60 days ahead' using errcode = '23514';
  end if;
  update public.leave_applications
  set status = case when p_approve then 'approved' else 'rejected' end,
      decided_by = p_actor, decided_at = now(),
      decision_note = nullif(btrim(coalesce(p_note, '')), '')
  where id = p_id;

  if p_approve and v_l.applicant_kind = 'student' then
    with up as (
      insert into public.student_attendance as a
        (school_id, student_id, class_id, section_id, date, type_id, remark, source, marked_by)
      select v_school, s.id, s.class_id, s.section_id, d::date, v_l.type_id, left(v_l.reason, 200), 'leave', p_actor
      from public.students s, generate_series(v_l.from_date, v_l.to_date, interval '1 day') d
      where s.id = v_l.student_id and public.day_off_reason(v_school, d::date, 'students') is null
      on conflict (student_id, date) do update
        set type_id = excluded.type_id, remark = excluded.remark, source = 'leave',
            marked_by = excluded.marked_by, marked_at = now()
      returning 1)
    select count(*) into v_days from up;
  elsif p_approve then
    with up as (
      insert into public.employee_attendance as a
        (school_id, employee_id, date, type_id, remark, source, marked_by)
      select v_school, v_l.employee_id, d::date, v_l.type_id, left(v_l.reason, 200), 'leave', p_actor
      from generate_series(v_l.from_date, v_l.to_date, interval '1 day') d
      where public.day_off_reason(v_school, d::date, 'staff') is null
      on conflict (employee_id, date) do update
        set type_id = excluded.type_id, remark = excluded.remark, source = 'leave',
            marked_by = excluded.marked_by, marked_at = now()
      returning 1)
    select count(*) into v_days from up;
  end if;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_approve then 'approve' else 'reject' end, 'leave_applications',
          p_id::text, jsonb_build_object('status', 'pending'),
          jsonb_build_object('status', case when p_approve then 'approved' else 'rejected' end,
                             'days_marked', v_days, 'note', p_note), p_ip);
  return v_days;
end;
$$;

-- List for the signed-in user (runs with the caller's RLS). Pending ignores the dates,
-- so nothing waiting is hidden; other statuses show leave overlapping the range.
create or replace function public.list_leave_applications(
  p_from date, p_to date, p_status text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with hit as (
    select l.*, coalesce(s.student_no || ' · ' || s.full_name, e.code || ' · ' || e.full_name, 'Hidden') as applicant,
           t.name as type_name
    from public.leave_applications l
    left join public.students s on s.id = l.student_id
    left join public.employees e on e.id = l.employee_id
    join public.attendance_types t on t.id = l.type_id
    where (p_status is null or l.status = p_status)
      and (p_status = 'pending' or (l.from_date <= p_to and l.to_date >= p_from))
  )
  select jsonb_build_object(
    'total', (select count(*) from hit),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.from_date desc, r.applied_at desc) from (
      select id, applicant_kind, applicant, type_name, from_date, to_date, reason, half_day, status,
             applied_at, decided_at, decision_note
      from hit order by from_date desc, applied_at desc, id
      limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) r),
      '[]'::jsonb));
$$;

revoke execute on function public.leave_student_lookup(text) from public, anon;
revoke execute on function public.leave_apply(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.leave_decide(uuid, uuid, boolean, text, text) from public, anon, authenticated;
revoke execute on function public.list_leave_applications(date, date, text, integer, integer) from public, anon;
grant execute on function public.leave_student_lookup(text) to authenticated;
grant execute on function public.list_leave_applications(date, date, text, integer, integer) to authenticated;
grant execute on function public.leave_apply(uuid, jsonb, text) to service_role;
grant execute on function public.leave_decide(uuid, uuid, boolean, text, text) to service_role;
