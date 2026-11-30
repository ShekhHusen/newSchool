-- C3 Offline marks snapshot (D-121). my_offline_pack() now also carries, for each of the
-- subject teacher's own open exam subjects (same filter as before:
-- user_teaches_exam_subject), the marks already saved on the server for each student
-- ({ component: { marks, absent } }) and 'marks_snapshot': true. The offline grid shows
-- them read-only, so a value typed offline never overwrites a saved mark by mistake.
-- A teacher never receives marks of a subject they do not teach. Same caps (30 exam
-- subjects, 300 students per section). Grants unchanged (authenticated, D-072).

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
      ) x), '[]'::jsonb),
    'marks', coalesce((
      select jsonb_agg(jsonb_build_object(
          'exam_subject_id', y.id, 'exam_id', y.exam_id, 'exam_name', y.exam_name,
          'class_name', y.class_name, 'subject_name', y.subject_name, 'components', y.components,
          'marks_snapshot', true, 'sections', y.sections) order by y.start_date desc, lower(y.class_name), lower(y.subject_name))
      from (
        select es.id, e.id as exam_id, e.name as exam_name, e.start_date, c.name as class_name,
               sb.name as subject_name,
               coalesce((select jsonb_agg(jsonb_build_object('component', k.component, 'full_marks', k.full_marks)
                           order by array_position(public.marks_components(), k.component))
                         from public.exam_subject_components k where k.exam_subject_id = es.id), '[]'::jsonb)
                 as components,
               coalesce((
                 select jsonb_agg(jsonb_build_object('section_id', g.section_id, 'section_name', g.section_name,
                          'status', public.marks_sheet_status(es.id, g.section_id), 'students', g.students)
                          order by lower(coalesce(g.section_name, '')))
                 from (
                   select sec.id as section_id, sec.name as section_name,
                          coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'roll_no', q.roll_no,
                                      'full_name', q.full_name,
                                      'marks', coalesce((select jsonb_object_agg(m.component,
                                                  jsonb_build_object('marks', m.marks, 'absent', m.absent))
                                                from public.marks m
                                                where m.exam_subject_id = es.id and m.student_id = q.id), '{}'::jsonb))
                                      order by q.roll_no nulls last, lower(q.full_name), q.id)
                                    from (select st.id, r.roll_no, st.full_name from public.students st
                                          left join public.student_rolls r on r.student_id = st.id
                                            and r.academic_year_id = e.academic_year_id
                                          where st.school_id = v_school and st.class_id = c.id
                                            and st.section_id is not distinct from sec.id
                                            and st.status = 'active' and st.deleted_at is null
                                          order by r.roll_no nulls last, lower(st.full_name), st.id
                                          limit 300) q), '[]'::jsonb) as students
                   from (select x.id, x.name from public.sections x
                         where x.class_id = c.id and x.archived_at is null
                         union all
                         select null::uuid, null::text
                         where not exists (select 1 from public.sections x
                                           where x.class_id = c.id and x.archived_at is null)) sec
                 ) g), '[]'::jsonb) as sections
        from public.exam_subjects es
        join public.exams e on e.id = es.exam_id and e.status = 'open'
        join public.classes c on c.id = e.class_id
        join public.class_subjects cs on cs.id = es.class_subject_id
        join public.subjects sb on sb.id = cs.subject_id
        where es.school_id = v_school and public.user_teaches_exam_subject(v_user, es.id)
        order by e.start_date desc
        limit 30
      ) y), '[]'::jsonb));
end;
$$;

revoke execute on function public.my_offline_pack() from public, anon;
grant execute on function public.my_offline_pack() to authenticated;
