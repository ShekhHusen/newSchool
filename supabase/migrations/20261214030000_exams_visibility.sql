-- C5 Exams visibility (D-121). Exams (draft ones too), their weightage and Marks Setup
-- were readable by every signed-in user of the school. Now only the Owner and Manager,
-- and a Teacher assigned to a subject of that exam (class_subjects.teacher_employee_id =
-- the login's employee), can see an exam, its subjects and components. The Accountant,
-- a teacher not assigned and another school see nothing. Applies to the table policies
-- and to list_exams(), exam_detail() and exam_subjects_page(). exam_detail() shows the
-- year's weightage total (other exams of the class) to the Owner and Manager only.

-- True when the caller may see this exam.
create or replace function public.exam_visible(p_exam uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.exams e
    where e.id = p_exam and e.school_id = public.auth_school_id()
      and (public.has_role('owner') or public.has_role('manager')
           or (public.has_role('teacher') and exists (
                 select 1
                 from public.exam_subjects es
                 join public.class_subjects cs on cs.id = es.class_subject_id
                 join public.profiles p on p.employee_id = cs.teacher_employee_id and p.school_id = es.school_id
                 where es.exam_id = e.id and p.user_id = auth.uid() and p.status = 'active'))));
$$;

create or replace function public.exam_subject_visible(p_exam_subject uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.exam_subjects s
                 where s.id = p_exam_subject and public.exam_visible(s.exam_id));
$$;

-- The table policies call these as the signed-in user, so authenticated may execute them
-- (like has_role); they only answer whether the caller may see one exam.
revoke execute on function public.exam_visible(uuid) from public, anon, authenticated;
revoke execute on function public.exam_subject_visible(uuid) from public, anon, authenticated;
grant execute on function public.exam_visible(uuid) to authenticated;
grant execute on function public.exam_subject_visible(uuid) to authenticated;

drop policy exams_select on public.exams;
drop policy exam_subjects_select on public.exam_subjects;
drop policy exam_subject_components_select on public.exam_subject_components;
create policy exams_select on public.exams for select to authenticated
  using (school_id = public.auth_school_id() and public.exam_visible(id));
create policy exam_subjects_select on public.exam_subjects for select to authenticated
  using (school_id = public.auth_school_id() and public.exam_visible(exam_id));
create policy exam_subject_components_select on public.exam_subject_components for select
  to authenticated using (school_id = public.auth_school_id() and public.exam_subject_visible(exam_subject_id));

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
    where e.school_id = public.auth_school_id() and public.exam_visible(e.id)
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
      'year_weightage_total', case when public.academic_reader_school() is not null then
                                (select coalesce(sum(o.weightage), 0) from public.exams o
                                 where o.academic_year_id = e.academic_year_id and o.class_id = e.class_id) end,
      'subject_count', (select count(*) from public.exam_subjects s where s.exam_id = e.id),
      'missing_subjects', (select count(*) from public.class_subjects cs
                           where cs.class_id = e.class_id
                             and not exists (select 1 from public.exam_subjects s
                                             where s.exam_id = e.id and s.class_subject_id = cs.id)))
  from public.exams e
  join public.classes c on c.id = e.class_id
  join public.academic_years y on y.id = e.academic_year_id
  where e.id = p_exam_id and e.school_id = public.auth_school_id() and public.exam_visible(e.id);
$$;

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
    where s.exam_id = p_exam_id and s.school_id = public.auth_school_id() and public.exam_visible(s.exam_id)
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

revoke execute on function public.list_exams(uuid, uuid, text, integer, integer) from public, anon;
revoke execute on function public.exam_detail(uuid) from public, anon;
revoke execute on function public.exam_subjects_page(uuid, integer, integer) from public, anon;
grant execute on function public.list_exams(uuid, uuid, text, integer, integer) to authenticated;
grant execute on function public.exam_detail(uuid) to authenticated;
grant execute on function public.exam_subjects_page(uuid, integer, integer) to authenticated;
