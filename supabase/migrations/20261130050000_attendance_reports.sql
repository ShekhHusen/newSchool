-- T2.3 Registers and attendance reports (FR-43, PRD §8 client list, D-098).
-- attendance_register(kind, section, from, to, limit, offset): monthly register, one
--   row per person with the register code of each day and the row totals (max 32 days).
-- attendance_summary(kind, from, to, class, section, limit, offset): attendance report
--   per student or employee over any range, with totals over the whole filter.
-- class_attendance_report(from, to, limit, offset): class-wise report per section.
-- All are paged on the server (D-047) and totals are SQL aggregates. Students: office
-- or a Teacher of that class; employees: office only. Closed by default (D-072).

-- Bucket of a type for the reports: present / absent / leave / holiday / other.
create or replace function public.attendance_bucket(p_code text, p_is_leave boolean)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_code = 'P' then 'present' when p_code = 'A' then 'absent'
              when p_code = 'H' then 'holiday' when p_is_leave then 'leave' else 'other' end;
$$;

create or replace function public.attendance_report_access(p_kind text, p_class uuid, p_section uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if public.has_role('owner') or public.has_role('manager') or public.has_role('accountant') then
    return;
  end if;
  if p_kind = 'student' and public.has_role('teacher') and p_class is not null
     and public.teacher_sees_class(p_class, p_section) then
    return;
  end if;
  raise exception 'you can see only the classes you teach' using errcode = '42501';
end;
$$;

create or replace function public.attendance_register(
  p_kind text, p_section uuid, p_from date, p_to date, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_class uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_result jsonb;
begin
  if p_to < p_from or p_to - p_from > 31 then
    raise exception 'a register covers one month (at most 32 days)' using errcode = '22023';
  end if;
  if p_kind = 'student' then
    select class_id into v_class from public.sections where id = p_section and school_id = v_school;
    if v_class is null then
      raise exception 'section not found' using errcode = 'P0002';
    end if;
  elsif p_kind <> 'employee' then
    raise exception 'kind must be student or employee' using errcode = '22023';
  end if;
  perform public.attendance_report_access(p_kind, v_class, p_section);

  with people as (
    -- Students in the section now, plus anyone marked in this section during the range.
    select st.id, st.student_no as no, st.roll_no as roll, st.full_name as name
    from public.students st
    where p_kind = 'student' and st.school_id = v_school and st.deleted_at is null
      and ((st.section_id = p_section and st.status = 'active')
           or exists (select 1 from public.student_attendance a where a.student_id = st.id
                      and a.section_id = p_section and a.date between p_from and p_to))
    union all
    select e.id, e.code, null::smallint, e.full_name
    from public.employees e
    where p_kind = 'employee' and e.school_id = v_school and e.deleted_at is null
      and (e.status = 'active' or exists (select 1 from public.employee_attendance a
           where a.employee_id = e.id and a.date between p_from and p_to))
  ), marks as (
    select a.student_id as person_id, a.date, t.code, coalesce(t.short_code, t.code) as reg,
           public.attendance_bucket(t.code, t.is_leave) as bucket
    from public.student_attendance a join public.attendance_types t on t.id = a.type_id
    where p_kind = 'student' and a.school_id = v_school and a.section_id = p_section
      and a.date between p_from and p_to
    union all
    select a.employee_id, a.date, t.code, coalesce(t.short_code, t.code),
           public.attendance_bucket(t.code, t.is_leave)
    from public.employee_attendance a join public.attendance_types t on t.id = a.type_id
    where p_kind = 'employee' and a.school_id = v_school and a.date between p_from and p_to
  ), page as (
    select * from people order by roll nulls last, lower(name), id limit v_limit offset v_offset
  )
  select jsonb_build_object(
    'from', p_from, 'to', p_to,
    'days', (select jsonb_agg(d::date order by d) from generate_series(p_from, p_to, interval '1 day') d),
    'total', (select count(*) from people),
    'totals', (select jsonb_build_object(
        'present', count(*) filter (where bucket = 'present'), 'absent', count(*) filter (where bucket = 'absent'),
        'leave', count(*) filter (where bucket = 'leave'), 'holiday', count(*) filter (where bucket = 'holiday'),
        'other', count(*) filter (where bucket = 'other'))
      from marks m where m.person_id in (select id from people)),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', p.id, 'no', p.no, 'roll', p.roll, 'name', p.name,
        'marks', coalesce((select jsonb_object_agg(m.date, m.reg) from marks m where m.person_id = p.id), '{}'::jsonb),
        'present', (select count(*) from marks m where m.person_id = p.id and m.bucket = 'present'),
        'absent', (select count(*) from marks m where m.person_id = p.id and m.bucket = 'absent'),
        'leave', (select count(*) from marks m where m.person_id = p.id and m.bucket = 'leave'),
        'holiday', (select count(*) from marks m where m.person_id = p.id and m.bucket = 'holiday'))
      order by p.roll nulls last, lower(p.name), p.id) from page p), '[]'::jsonb))
  into v_result;
  return v_result;
end;
$$;

create or replace function public.attendance_summary(
  p_kind text, p_from date, p_to date, p_class uuid default null, p_section uuid default null,
  p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_class uuid := p_class;
  v_result jsonb;
begin
  if p_to < p_from or p_to - p_from > 400 then
    raise exception 'choose a range of at most one year' using errcode = '22023';
  end if;
  if p_kind not in ('student', 'employee') then
    raise exception 'kind must be student or employee' using errcode = '22023';
  end if;
  if p_section is not null then
    select class_id into v_class from public.sections where id = p_section and school_id = v_school;
  end if;
  perform public.attendance_report_access(p_kind, v_class, p_section);

  with per as (
    select a.student_id as id, public.attendance_bucket(t.code, t.is_leave) as bucket
    from public.student_attendance a join public.attendance_types t on t.id = a.type_id
    where p_kind = 'student' and a.school_id = v_school and a.date between p_from and p_to
      and (v_class is null or a.class_id = v_class) and (p_section is null or a.section_id = p_section)
    union all
    select a.employee_id, public.attendance_bucket(t.code, t.is_leave)
    from public.employee_attendance a join public.attendance_types t on t.id = a.type_id
    where p_kind = 'employee' and a.school_id = v_school and a.date between p_from and p_to
  ), sums as (
    select id, count(*) as marked,
           count(*) filter (where bucket = 'present') as present, count(*) filter (where bucket = 'absent') as absent,
           count(*) filter (where bucket = 'leave') as leave, count(*) filter (where bucket = 'holiday') as holiday,
           count(*) filter (where bucket = 'other') as other
    from per group by id
  ), named as (
    select s.*, coalesce(st.student_no, e.code) as no, st.roll_no as roll,
           coalesce(st.full_name, e.full_name) as name,
           c.name as class_name, x.name as section_name
    from sums s
    left join public.students st on p_kind = 'student' and st.id = s.id
    left join public.classes c on c.id = st.class_id
    left join public.sections x on x.id = st.section_id
    left join public.employees e on p_kind = 'employee' and e.id = s.id
  )
  select jsonb_build_object(
    'total', (select count(*) from named),
    'totals', (select jsonb_build_object('marked', coalesce(sum(marked), 0), 'present', coalesce(sum(present), 0),
        'absent', coalesce(sum(absent), 0), 'leave', coalesce(sum(leave), 0),
        'holiday', coalesce(sum(holiday), 0), 'other', coalesce(sum(other), 0)) from named),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.class_name, r.section_name, r.roll nulls last, lower(r.name)) from (
      select id, no, roll, name, class_name, section_name, marked, present, absent, leave, holiday, other,
             case when marked - holiday > 0 then round(100.0 * present / (marked - holiday), 1) end as present_pct
      from named order by class_name, section_name, roll nulls last, lower(name), id
      limit v_limit offset v_offset) r), '[]'::jsonb))
  into v_result;
  return v_result;
end;
$$;

create or replace function public.class_attendance_report(
  p_from date, p_to date, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with visible as (
    select s.id as section_id, c.id as class_id, c.name as class_name, s.name as section_name, c.display_order
    from public.sections s join public.classes c on c.id = s.class_id
    where s.school_id = public.auth_school_id() and s.archived_at is null
      and (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
           or (public.has_role('teacher') and public.teacher_sees_class(c.id, s.id)))
  ), per as (
    select v.section_id, public.attendance_bucket(t.code, t.is_leave) as bucket
    from visible v
    join public.student_attendance a on a.section_id = v.section_id and a.date between p_from and p_to
    join public.attendance_types t on t.id = a.type_id
  ), sums as (
    select v.*, (select count(*) from public.students st where st.section_id = v.section_id
                   and st.status = 'active' and st.deleted_at is null) as students,
           count(p.bucket) as marked, count(*) filter (where p.bucket = 'present') as present,
           count(*) filter (where p.bucket = 'absent') as absent, count(*) filter (where p.bucket = 'leave') as leave,
           count(*) filter (where p.bucket = 'holiday') as holiday
    from visible v left join per p on p.section_id = v.section_id
    group by v.section_id, v.class_id, v.class_name, v.section_name, v.display_order
  )
  select jsonb_build_object(
    'total', (select count(*) from sums),
    'totals', (select jsonb_build_object('students', coalesce(sum(students), 0), 'marked', coalesce(sum(marked), 0),
        'present', coalesce(sum(present), 0), 'absent', coalesce(sum(absent), 0),
        'leave', coalesce(sum(leave), 0), 'holiday', coalesce(sum(holiday), 0)) from sums),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.display_order, lower(r.class_name), lower(r.section_name)) from (
      select section_id, class_name, section_name, display_order, students, marked, present, absent, leave, holiday,
             case when marked - holiday > 0 then round(100.0 * present / (marked - holiday), 1) end as present_pct
      from sums order by display_order, lower(class_name), lower(section_name)
      limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) r),
      '[]'::jsonb));
$$;

revoke execute on function public.attendance_bucket(text, boolean) from public, anon, authenticated;
revoke execute on function public.attendance_report_access(text, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.attendance_register(text, uuid, date, date, integer, integer) from public, anon;
revoke execute on function public.attendance_summary(text, date, date, uuid, uuid, integer, integer) from public, anon;
revoke execute on function public.class_attendance_report(date, date, integer, integer) from public, anon;
grant execute on function public.attendance_register(text, uuid, date, date, integer, integer) to authenticated;
grant execute on function public.attendance_summary(text, date, date, uuid, uuid, integer, integer) to authenticated;
grant execute on function public.class_attendance_report(date, date, integer, integer) to authenticated;
