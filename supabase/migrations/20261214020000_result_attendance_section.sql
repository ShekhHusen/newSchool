-- C4 Result-card attendance for the class teacher (D-121, D-114 "Entered" mode).
-- result_attendance_sheet(): the students of ONE section with the working and present
-- days typed for an exam (or the yearly report card when p_exam is null), paged, plus
-- the exams of that class the caller may pick. Owner and Manager: any section of the
-- school. A Teacher: only a section they are class teacher of today
-- (actor_class_teacher_on); any other section returns null. Saving stays
-- result_attendance_save() (service role, checks the class teacher itself, 42501).

create or replace function public.result_attendance_sheet(
  p_year uuid,
  p_section uuid,
  p_exam uuid default null,
  p_offset integer default 0,
  p_limit integer default 50
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select auth.uid() as uid, public.auth_school_id() as school,
           (public.has_role('owner') or public.has_role('manager')) as office
  ),
  sec as (
    select x.id, x.name, c.id as class_id, c.name as class_name
    from me
    join public.sections x on x.id = p_section and x.school_id = me.school
    join public.classes c on c.id = x.class_id
    where me.uid is not null
      and exists (select 1 from public.academic_years a where a.id = p_year and a.school_id = me.school)
      and (me.office or (public.has_role('teacher')
           and public.actor_class_teacher_on(me.uid, x.id, public.kathmandu_today())))
      and (p_exam is null or exists (select 1 from public.exams e where e.id = p_exam and e.school_id = me.school
             and e.class_id = c.id and e.academic_year_id = p_year
             and ((select office from me) or e.status <> 'draft')))
  ),
  f as (
    select s.id, s.full_name, r.roll_no, e.working_days, e.present_days
    from sec
    join public.students s on s.section_id = sec.id and s.class_id = sec.class_id and s.status = 'active'
      and s.deleted_at is null
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = p_year
    left join public.result_attendance_entries e on e.student_id = s.id and e.academic_year_id = p_year
      and e.exam_id is not distinct from p_exam
  )
  select case when not exists (select 1 from sec) then null else (
    select jsonb_build_object(
      'section_id', sec.id, 'section_name', sec.name, 'class_id', sec.class_id, 'class_name', sec.class_name,
      'exams', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'status', e.status)
                           order by e.start_date, lower(e.name))
                         from public.exams e
                         where e.class_id = sec.class_id and e.academic_year_id = p_year
                           and ((select office from me) or e.status <> 'draft')), '[]'::jsonb),
      'total', (select count(*) from f),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('student_id', x.id, 'full_name', x.full_name,
                 'section_name', sec.name, 'roll_no', x.roll_no, 'working_days', x.working_days,
                 'present_days', x.present_days) order by x.o)
               from (select f.*, row_number() over (order by f.roll_no nulls last, lower(f.full_name), f.id) o
                     from f order by o
                     offset greatest(coalesce(p_offset, 0), 0)
                     limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb))
    from sec) end;
$$;

revoke execute on function public.result_attendance_sheet(uuid, uuid, uuid, integer, integer)
  from public, anon, authenticated;
grant execute on function public.result_attendance_sheet(uuid, uuid, uuid, integer, integer) to authenticated;
