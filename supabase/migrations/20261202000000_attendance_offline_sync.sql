-- T2.2b Offline attendance queue (D-022, ARCHITECTURE §14, D-101).
-- * attendance_sync_batches: one row per batchId; a repeated batch returns the first
--   result and changes nothing.
-- * student_attendance_save / employee_attendance_save (same signatures): rows may carry
--   client_marked_at. Such a row is applied only when it is newer than the stored
--   marked_at (or the stored mark is the caller's own); otherwise it is skipped and
--   returned in conflicts[]. Rows without client_marked_at keep the old behaviour.
--   The answer adds applied, skipped and conflicts (saved and changed stay).
-- * student_attendance_sync / employee_attendance_sync: the batch wrapper the API calls.
--   Role and scope checks run here, at sync time (a teacher who lost the class gets 42501).
-- * my_offline_pack(): the signed-in user's own classes (class teacher today), their
--   students (id, roll, name) and the student attendance types. Nothing financial.
-- No data is changed or deleted.

create table public.attendance_sync_batches (
  batch_id uuid primary key,
  school_id uuid not null references public.schools (id),
  user_id uuid not null references auth.users (id),
  kind text not null check (kind in ('students', 'employees')),
  section_id uuid references public.sections (id),
  date date not null,
  result jsonb,
  created_at timestamptz not null default now()
);
create index attendance_sync_batches_school_idx on public.attendance_sync_batches (school_id, created_at);
create index attendance_sync_batches_user_idx on public.attendance_sync_batches (user_id);
create index attendance_sync_batches_section_idx on public.attendance_sync_batches (section_id);

-- Written and read only by the functions below (service role); no app-role access.
alter table public.attendance_sync_batches enable row level security;
revoke all on public.attendance_sync_batches from public, anon, authenticated;
grant select, insert, update on public.attendance_sync_batches to service_role;

-- Claim a batch id. Null = new batch (go on); otherwise the first answer with
-- duplicate = true. Another user's or another kind's id is refused.
create or replace function public.attendance_batch_claim(
  p_actor uuid, p_school uuid, p_batch uuid, p_kind text, p_section uuid, p_date date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.attendance_sync_batches;
begin
  if p_batch is null then
    raise exception 'batchId is required' using errcode = '22023';
  end if;
  insert into public.attendance_sync_batches (batch_id, school_id, user_id, kind, section_id, date)
  values (p_batch, p_school, p_actor, p_kind, p_section, p_date)
  on conflict (batch_id) do nothing;
  if found then
    return null;
  end if;
  select * into v_row from public.attendance_sync_batches where batch_id = p_batch;
  if v_row.user_id <> p_actor or v_row.kind <> p_kind or v_row.school_id <> p_school
     or v_row.section_id is distinct from p_section or v_row.date <> p_date then
    raise exception 'this batch id is already used for other attendance' using errcode = '23505';
  end if;
  return coalesce(v_row.result, '{}'::jsonb) || jsonb_build_object('duplicate', true);
end;
$$;

-- Student save with the offline conflict rule.
create or replace function public.student_attendance_save(
  p_actor uuid, p_section uuid, p_date date, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.student_attendance_check(p_actor, p_section, p_date);
  v_class uuid := (select class_id from public.sections where id = p_section);
  v_bad text;
  v_count integer;
  v_distinct integer;
  v_applied integer;
  v_skipped integer;
  v_conflicts jsonb;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0
     or jsonb_array_length(p_rows) > 300 then
    raise exception 'send between 1 and 300 rows' using errcode = '22023';
  end if;

  select count(*), count(distinct m.student_id) into v_count, v_distinct
  from jsonb_to_recordset(p_rows) as m(student_id uuid);
  if v_count <> v_distinct then
    raise exception 'a student is listed twice' using errcode = '22023';
  end if;

  select m.student_id::text into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid)
  where m.student_id is null or not exists (
    select 1 from public.students st where st.id = m.student_id and st.school_id = v_school
      and st.deleted_at is null
      and ((st.section_id = p_section and st.status = 'active' and st.joined_on <= p_date)
           or exists (select 1 from public.student_attendance a
                      where a.student_id = st.id and a.date = p_date and a.section_id = p_section)))
  limit 1;
  if v_bad is not null then
    raise exception 'a student is not in this section on this day' using errcode = '22023';
  end if;
  select coalesce(m.student_id::text, '?') into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text)
  where m.type_id is null or length(btrim(coalesce(m.remark, ''))) > 200 or not exists (
    select 1 from public.attendance_types t where t.id = m.type_id and t.school_id = v_school
      and t.is_active and t.applies_to in ('student', 'both'))
  limit 1;
  if v_bad is not null then
    raise exception 'choose Present, Absent or Leave for every student (remark up to 200 characters)'
      using errcode = '22023';
  end if;

  -- Lock the stored rows so the comparison below sees the latest committed marks.
  perform 1 from public.student_attendance a
  where a.date = p_date and a.student_id in (select m.student_id from jsonb_to_recordset(p_rows) as m(student_id uuid))
  for update;

  -- Judge every row against the stored mark, write the applied ones, count the rest.
  with i as (
    select m.student_id as id, m.type_id, nullif(btrim(coalesce(m.remark, '')), '') as remark,
           case when m.client_marked_at is null then null
                else least(m.client_marked_at, clock_timestamp()) end as at
    from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text, client_marked_at timestamptz)
  ), j as (
    select i.id, i.type_id, i.remark, a.type_id as cur_type, a.remark as cur_remark,
           a.marked_at as cur_at, p.full_name as cur_by_name,
           case when a.id is null then 'apply'
                when (a.type_id, a.remark) is not distinct from (i.type_id, i.remark) then 'skip'
                when i.at is not null and a.marked_at >= i.at and a.marked_by is distinct from p_actor
                  then 'conflict'
                else 'apply' end as verdict
    from i
    left join public.student_attendance a on a.student_id = i.id and a.date = p_date
    left join public.profiles p on p.user_id = a.marked_by
  ), up as (
    insert into public.student_attendance as a
      (school_id, student_id, class_id, section_id, date, type_id, remark, source, marked_by, marked_at)
    select v_school, j.id, v_class, p_section, p_date, j.type_id, j.remark, 'manual', p_actor, now()
    from j where j.verdict = 'apply'
    on conflict (student_id, date) do update
      set type_id = excluded.type_id, remark = excluded.remark, source = 'manual',
          class_id = excluded.class_id, section_id = excluded.section_id,
          marked_by = excluded.marked_by, marked_at = excluded.marked_at
    returning 1
  )
  select (select count(*) from up)::integer,
         (count(*) filter (where j.verdict = 'skip'))::integer,
         coalesce(jsonb_agg(jsonb_build_object(
           'id', j.id, 'type_id', j.cur_type, 'remark', j.cur_remark, 'marked_at', j.cur_at,
           'marked_by_name', j.cur_by_name) order by j.id) filter (where j.verdict = 'conflict'), '[]'::jsonb)
  into v_applied, v_skipped, v_conflicts
  from j;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'student_attendance', p_section::text || ':' || p_date::text,
          jsonb_build_object('date', p_date, 'section_id', p_section, 'rows', v_count, 'changed', v_applied,
                             'conflicts', jsonb_array_length(v_conflicts)), p_ip);
  return jsonb_build_object('applied', v_applied, 'skipped', v_skipped, 'conflicts', v_conflicts,
                            'saved', v_count, 'changed', v_applied);
end;
$$;

-- Employee save with the same conflict rule.
create or replace function public.employee_attendance_save(
  p_actor uuid, p_date date, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_count integer;
  v_distinct integer;
  v_applied integer;
  v_skipped integer;
  v_conflicts jsonb;
begin
  if p_date > public.kathmandu_today() then
    raise exception 'attendance cannot be marked for a future day' using errcode = '23514';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0
     or jsonb_array_length(p_rows) > 100 then
    raise exception 'send between 1 and 100 rows' using errcode = '22023';
  end if;
  select count(*), count(distinct m.employee_id) into v_count, v_distinct
  from jsonb_to_recordset(p_rows) as m(employee_id uuid);
  if v_count <> v_distinct then
    raise exception 'an employee is listed twice' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_rows) as m(employee_id uuid)
    where m.employee_id is null or not exists (
      select 1 from public.employees e where e.id = m.employee_id and e.school_id = v_school
        and e.deleted_at is null and e.joined_on <= p_date
        and (e.status = 'active' or exists (select 1 from public.employee_attendance a
                                            where a.employee_id = e.id and a.date = p_date)))) then
    raise exception 'an employee is not active on this day' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_rows) as m(employee_id uuid, type_id uuid, remark text)
    where m.type_id is null or length(btrim(coalesce(m.remark, ''))) > 200 or not exists (
      select 1 from public.attendance_types t where t.id = m.type_id and t.school_id = v_school
        and t.is_active and t.applies_to in ('employee', 'both'))) then
    raise exception 'choose an active employee type for every row (remark up to 200 characters)'
      using errcode = '22023';
  end if;

  perform 1 from public.employee_attendance a
  where a.date = p_date and a.employee_id in (select m.employee_id from jsonb_to_recordset(p_rows) as m(employee_id uuid))
  for update;

  -- Judge every row against the stored mark, write the applied ones, count the rest.
  with i as (
    select m.employee_id as id, m.type_id, nullif(btrim(coalesce(m.remark, '')), '') as remark,
           case when m.client_marked_at is null then null
                else least(m.client_marked_at, clock_timestamp()) end as at
    from jsonb_to_recordset(p_rows) as m(employee_id uuid, type_id uuid, remark text, client_marked_at timestamptz)
  ), j as (
    select i.id, i.type_id, i.remark, a.type_id as cur_type, a.remark as cur_remark,
           a.marked_at as cur_at, p.full_name as cur_by_name,
           case when a.id is null then 'apply'
                when (a.type_id, a.remark) is not distinct from (i.type_id, i.remark) then 'skip'
                when i.at is not null and a.marked_at >= i.at and a.marked_by is distinct from p_actor
                  then 'conflict'
                else 'apply' end as verdict
    from i
    left join public.employee_attendance a on a.employee_id = i.id and a.date = p_date
    left join public.profiles p on p.user_id = a.marked_by
  ), up as (
    insert into public.employee_attendance as a
      (school_id, employee_id, date, type_id, remark, source, marked_by, marked_at)
    select v_school, j.id, p_date, j.type_id, j.remark, 'manual', p_actor, now()
    from j where j.verdict = 'apply'
    on conflict (employee_id, date) do update
      set type_id = excluded.type_id, remark = excluded.remark, source = 'manual',
          marked_by = excluded.marked_by, marked_at = excluded.marked_at
    returning 1
  )
  select (select count(*) from up)::integer,
         (count(*) filter (where j.verdict = 'skip'))::integer,
         coalesce(jsonb_agg(jsonb_build_object(
           'id', j.id, 'type_id', j.cur_type, 'remark', j.cur_remark, 'marked_at', j.cur_at,
           'marked_by_name', j.cur_by_name) order by j.id) filter (where j.verdict = 'conflict'), '[]'::jsonb)
  into v_applied, v_skipped, v_conflicts
  from j;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'employee_attendance', p_date::text,
          jsonb_build_object('date', p_date, 'rows', v_count, 'changed', v_applied,
                             'conflicts', jsonb_array_length(v_conflicts)), p_ip);
  return jsonb_build_object('applied', v_applied, 'skipped', v_skipped, 'conflicts', v_conflicts,
                            'saved', v_count, 'changed', v_applied);
end;
$$;

-- One student batch (API PUT /attendance/students with batchId).
create or replace function public.student_attendance_sync(
  p_actor uuid, p_batch uuid, p_section uuid, p_date date, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.student_attendance_check(p_actor, p_section, p_date);
  v_seen jsonb := public.attendance_batch_claim(p_actor, v_school, p_batch, 'students', p_section, p_date);
  v_result jsonb;
begin
  if v_seen is not null then
    return v_seen;
  end if;
  v_result := public.student_attendance_save(p_actor, p_section, p_date, p_rows, p_ip);
  update public.attendance_sync_batches set result = v_result where batch_id = p_batch;
  return v_result || jsonb_build_object('duplicate', false);
end;
$$;

-- One employee batch (API PUT /attendance/employees with batchId).
create or replace function public.employee_attendance_sync(
  p_actor uuid, p_batch uuid, p_date date, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_seen jsonb := public.attendance_batch_claim(p_actor, v_school, p_batch, 'employees', null, p_date);
  v_result jsonb;
begin
  if v_seen is not null then
    return v_seen;
  end if;
  v_result := public.employee_attendance_save(p_actor, p_date, p_rows, p_ip);
  update public.attendance_sync_batches set result = v_result where batch_id = p_batch;
  return v_result || jsonb_build_object('duplicate', false);
end;
$$;

-- Offline pack: only the sections the caller is class teacher of today (the ones they
-- can mark), at most 20 sections of 300 students. Ids, roll numbers and names only.
create or replace function public.my_offline_pack()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_school uuid := public.auth_school_id();
  v_today date := public.kathmandu_today();
begin
  if v_user is null or v_school is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'user_id', v_user,
    'today', v_today,
    'generated_at', now(),
    'types', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', t.id, 'code', t.code, 'name', t.name, 'short_code', t.short_code,
          'is_leave', t.is_leave, 'display_order', t.display_order)
        order by t.display_order, t.code)
      from public.attendance_types t
      where t.school_id = v_school and t.is_active and t.applies_to in ('student', 'both')), '[]'::jsonb),
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
          'section_id', x.section_id, 'class_id', x.class_id, 'class_name', x.class_name,
          'section_name', x.section_name, 'students', x.students)
        order by x.display_order, lower(x.class_name), lower(x.section_name))
      from (
        select s.id as section_id, c.id as class_id, c.name as class_name, s.name as section_name,
               c.display_order,
               coalesce((
                 select jsonb_agg(jsonb_build_object('id', st.id, 'roll_no', st.roll_no, 'full_name', st.full_name)
                   order by st.roll_no nulls last, lower(st.full_name), st.id)
                 from (select st.id, st.roll_no, st.full_name from public.students st
                       where st.school_id = v_school and st.section_id = s.id and st.deleted_at is null
                         and st.status = 'active' and st.joined_on <= v_today
                       order by st.roll_no nulls last, lower(st.full_name), st.id
                       limit 300) st), '[]'::jsonb) as students
        from public.sections s
        join public.classes c on c.id = s.class_id
        where s.school_id = v_school and s.archived_at is null and c.archived_at is null
          and public.actor_class_teacher_on(v_user, s.id, v_today)
        order by c.display_order, lower(c.name), lower(s.name)
        limit 20
      ) x), '[]'::jsonb));
end;
$$;

revoke execute on function public.attendance_batch_claim(uuid, uuid, uuid, text, uuid, date) from public, anon, authenticated;
revoke execute on function public.student_attendance_save(uuid, uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.employee_attendance_save(uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.employee_attendance_sync(uuid, uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.my_offline_pack() from public, anon;
grant execute on function public.student_attendance_save(uuid, uuid, date, jsonb, text) to service_role;
grant execute on function public.employee_attendance_save(uuid, date, jsonb, text) to service_role;
grant execute on function public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text) to service_role;
grant execute on function public.employee_attendance_sync(uuid, uuid, date, jsonb, text) to service_role;
grant execute on function public.my_offline_pack() to authenticated;
