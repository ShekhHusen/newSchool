-- T2.2 Student attendance marking (FR-40, FR-84, D-054, D-094).
-- attendance_sections(): the sections the signed-in user may open.
-- student_attendance_sheet(section, date): roster with marks, day off and can_edit.
-- student_attendance_save(actor, section, date, rows): bulk upsert, one audit row.
-- Teacher: class teacher of the section in that academic year, inside the edit window
-- (setting teacher_attendance_edit_days, default same day). Owner/Manager: any past day.
-- Accountant: view only. Nobody marks a future day.
-- TODO(T2.2b): offline queue (D-022) — batchId, clientMarkedAt and conflicts[] go here.

-- Sections the user may open: office all; a Teacher the sections of classes they teach.
create or replace function public.attendance_sections()
returns table (section_id uuid, class_id uuid, class_name text, section_name text, is_class_teacher boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, c.id, c.name, s.name, public.is_class_teacher(c.id, s.id)
  from public.sections s
  join public.classes c on c.id = s.class_id
  where s.school_id = public.auth_school_id() and s.archived_at is null and c.archived_at is null
    and (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
         or (public.has_role('teacher') and public.teacher_sees_class(c.id, s.id)))
  order by c.display_order, lower(c.name), lower(s.name)
  limit 500;
$$;

-- Whether p_actor may write the section's attendance on p_date (reasons as errors).
create or replace function public.student_attendance_check(p_actor uuid, p_section uuid, p_date date)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'teacher']::public.app_role[]);
  v_today date := public.kathmandu_today();
  v_days integer;
  v_office boolean;
begin
  if not exists (select 1 from public.sections where id = p_section and school_id = v_school) then
    raise exception 'section not found' using errcode = 'P0002';
  end if;
  if p_date > v_today then
    raise exception 'attendance cannot be marked for a future day' using errcode = '23514';
  end if;
  v_office := exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = v_school
                      and r.role in ('owner', 'manager'));
  if v_office then
    return v_school;
  end if;
  if not public.actor_class_teacher_on(p_actor, p_section, p_date) then
    raise exception 'you can mark only your own class' using errcode = '42501';
  end if;
  v_days := coalesce((public.effective_settings(v_school, v_today) ->> 'teacher_attendance_edit_days')::integer, 0);
  if v_today - p_date > v_days then
    raise exception 'the edit window for teachers has passed; ask the Owner or Manager' using errcode = '23514';
  end if;
  return v_school;
end;
$$;

create or replace function public.student_attendance_sheet(p_section uuid, p_date date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_class uuid;
  v_can_edit boolean;
  v_rows jsonb;
begin
  select s.class_id into v_class from public.sections s where s.id = p_section and s.school_id = v_school;
  if v_class is null then
    raise exception 'section not found' using errcode = 'P0002';
  end if;
  if not (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
          or (public.has_role('teacher') and public.teacher_sees_class(v_class, p_section))) then
    raise exception 'you can open only the classes you teach' using errcode = '42501';
  end if;
  begin
    perform public.student_attendance_check(auth.uid(), p_section, p_date);
    v_can_edit := true;
  exception when others then
    v_can_edit := false;
  end;

  -- Students in the section now (active, joined by then) plus anyone marked here that day.
  select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', x.id, 'student_no', x.student_no, 'roll_no', x.roll_no, 'full_name', x.full_name,
      'type_id', x.type_id, 'remark', x.remark, 'source', x.source)
      order by x.roll_no nulls last, lower(x.full_name), x.id), '[]'::jsonb)
  into v_rows
  from (
    select st.id, st.student_no, st.roll_no, st.full_name, a.type_id, a.remark, a.source
    from public.students st
    left join public.student_attendance a on a.student_id = st.id and a.date = p_date
    where st.school_id = v_school and st.deleted_at is null
      and ((st.section_id = p_section and st.status = 'active' and st.joined_on <= p_date)
           or a.section_id = p_section)
    limit 300
  ) x;

  return jsonb_build_object(
    'section_id', p_section, 'class_id', v_class, 'date', p_date, 'can_edit', v_can_edit,
    'day_off', public.day_off_reason(v_school, p_date, 'students'), 'rows', v_rows);
end;
$$;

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
  v_changed integer;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0
     or jsonb_array_length(p_rows) > 300 then
    raise exception 'send between 1 and 300 rows' using errcode = '22023';
  end if;

  select count(*), count(distinct m.student_id) into v_count, v_changed
  from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text);
  if v_count <> v_changed then
    raise exception 'a student is listed twice' using errcode = '22023';
  end if;

  select m.student_id::text into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text)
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

  -- Unchanged rows keep their source and marker (an approved leave stays a leave).
  with up as (
    insert into public.student_attendance as a
      (school_id, student_id, class_id, section_id, date, type_id, remark, source, marked_by, marked_at)
    select v_school, m.student_id, v_class, p_section, p_date, m.type_id,
           nullif(btrim(coalesce(m.remark, '')), ''), 'manual', p_actor, now()
    from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text)
    on conflict (student_id, date) do update
      set type_id = excluded.type_id, remark = excluded.remark, source = 'manual',
          class_id = excluded.class_id, section_id = excluded.section_id,
          marked_by = excluded.marked_by, marked_at = excluded.marked_at
      where (a.type_id, a.remark) is distinct from (excluded.type_id, excluded.remark)
    returning 1
  )
  select count(*) into v_changed from up;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'student_attendance', p_section::text || ':' || p_date::text,
          jsonb_build_object('date', p_date, 'section_id', p_section, 'rows', v_count, 'changed', v_changed), p_ip);
  return jsonb_build_object('saved', v_count, 'changed', v_changed);
end;
$$;

revoke execute on function public.attendance_sections() from public, anon;
revoke execute on function public.student_attendance_check(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function public.student_attendance_sheet(uuid, date) from public, anon;
revoke execute on function public.student_attendance_save(uuid, uuid, date, jsonb, text) from public, anon, authenticated;
grant execute on function public.attendance_sections() to authenticated;
grant execute on function public.student_attendance_sheet(uuid, date) to authenticated;
grant execute on function public.student_attendance_save(uuid, uuid, date, jsonb, text) to service_role;
