-- C4 checks (D-121): result-card attendance (Entered mode) for the class teacher: the class
-- teacher of a section reads and saves only that section (another section 42501 / nothing),
-- no draft exams for a Teacher, Owner/Manager any section, Accountant and other school
-- nothing, grants. Own ids only. Rolled back.

begin;

create temp table t_results (label text not null) on commit drop;

create function pg_temp.ok(p_label text, p_condition boolean, p_detail text default null)
returns void
language plpgsql as $$
begin
  if p_condition is distinct from true then
    raise exception 'FAIL: % %', p_label, coalesce('(' || p_detail || ')', '');
  end if;
  insert into t_results values (p_label);
end;
$$;

create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlstate;
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  execute p_sql into v;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;

create function pg_temp.error_as(p_role text, p_sql text) returns text
language plpgsql as $$
begin
  begin
    execute format('set local role %I', p_role);
    execute p_sql;
    reset role;
  exception when others then
    reset role;
    return sqlstate;
  end;
  return 'none';
end;
$$;

insert into auth.users (id, email) values
  ('e3c40000-0000-0000-0000-000000000001', 'owner@c4r.test'),
  ('e3c40000-0000-0000-0000-000000000002', 'manager@c4r.test'),
  ('e3c40000-0000-0000-0000-000000000003', 'acct@c4r.test'),
  ('e3c40000-0000-0000-0000-000000000004', 'teacher@c4r.test'),
  ('e3c40000-0000-0000-0000-000000000009', 'owner@c4rs.test');
insert into public.schools (id, name) values
  ('e3c41111-0000-0000-0000-000000000000', 'Routine Test School R'),
  ('e3c42222-0000-0000-0000-000000000000', 'Routine Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3c40000-0000-0000-0000-000000000001', 'e3c41111-0000-0000-0000-000000000000', 'X Owner', 'towner38'),
  ('e3c40000-0000-0000-0000-000000000002', 'e3c41111-0000-0000-0000-000000000000', 'X Manager', 'tmanager38'),
  ('e3c40000-0000-0000-0000-000000000003', 'e3c41111-0000-0000-0000-000000000000', 'X Acct', 'tacct38'),
  ('e3c40000-0000-0000-0000-000000000004', 'e3c41111-0000-0000-0000-000000000000', 'X Teacher', 'tteacher38'),
  ('e3c40000-0000-0000-0000-000000000009', 'e3c42222-0000-0000-0000-000000000000', 'XS Owner', 'tsowner38');
insert into public.user_roles (school_id, user_id, role) values
  ('e3c41111-0000-0000-0000-000000000000', 'e3c40000-0000-0000-0000-000000000001', 'owner'),
  ('e3c41111-0000-0000-0000-000000000000', 'e3c40000-0000-0000-0000-000000000002', 'manager'),
  ('e3c41111-0000-0000-0000-000000000000', 'e3c40000-0000-0000-0000-000000000003', 'accountant'),
  ('e3c41111-0000-0000-0000-000000000000', 'e3c40000-0000-0000-0000-000000000004', 'teacher'),
  ('e3c42222-0000-0000-0000-000000000000', 'e3c40000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3c41111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3c40000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3c40000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3c40000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3c40000-0000-0000-0000-000000000004';
  r_teacher_b constant uuid := 'e3c40000-0000-0000-0000-000000000005';
  s_owner constant uuid := 'e3c40000-0000-0000-0000-000000000009';
  v_year uuid;
  v_start date;
  v_emp uuid;
  v_emp_b uuid;
  v_class uuid;
  v_a uuid;
  v_b uuid;
  v_exam uuid;
  v_draft uuid;
  v_sa uuid;
  v_sb uuid;
  v_j jsonb;
begin
  insert into auth.users (id, email) values (r_teacher_b, 'teacherb@c4r.test');
  insert into public.profiles (user_id, school_id, full_name, username)
  values (r_teacher_b, r_school, 'X Teacher B', 'tteacherbc4');
  insert into public.user_roles (school_id, user_id, role) values (r_school, r_teacher_b, 'teacher');
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  v_emp := public.employee_save(r_manager, null, '{"code":"C4R-T1","full_name":"Fake Class Teacher A",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_emp_b := public.employee_save(r_manager, null, '{"code":"C4R-T2","full_name":"Fake Class Teacher B",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  update public.profiles set employee_id = v_emp_b where user_id = r_teacher_b;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"C4R Class 7","display_order":7}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_b := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'B'));
  perform public.class_teacher_set(r_manager, v_a, v_emp);
  perform public.class_teacher_set(r_manager, v_b, v_emp_b);
  insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
  values (r_school, 'C4R-1', v_start, v_class, v_a, 'Asha Days') returning id into v_sa;
  insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
  values (r_school, 'C4R-2', v_start, v_class, v_b, 'Bimal Days') returning id into v_sb;
  v_exam := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 30,
    'end_date', v_start + 35));
  v_draft := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 2, 'name', 'Second Terminal', 'start_date', v_start + 60,
    'end_date', v_start + 65));
  perform public.exam_set_status(r_owner, v_exam, 'open');

  -- 1. Class teacher of section A: reads and saves own section.
  v_j := pg_temp.as_user(r_teacher, format('select public.result_attendance_sheet(%L, %L, %L)::text', v_year, v_a, v_exam))::jsonb;
  perform pg_temp.ok('class teacher reads own section: students and non-draft exams only',
    (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,full_name}' = 'Asha Days'
    and jsonb_array_length(v_j -> 'exams') = 1 and v_j #>> '{exams,0,name}' = 'First Terminal', v_j::text);
  perform public.result_attendance_save(r_teacher, v_year, v_class, v_exam,
    jsonb_build_array(jsonb_build_object('student_id', v_sa, 'working_days', 90, 'present_days', 85)));
  v_j := pg_temp.as_user(r_teacher, format('select public.result_attendance_sheet(%L, %L, %L)::text', v_year, v_a, v_exam))::jsonb;
  perform pg_temp.ok('saved days read back 85 / 90 and audited',
    (v_j #>> '{rows,0,working_days}')::int = 90 and (v_j #>> '{rows,0,present_days}')::int = 85
    and exists (select 1 from public.audit_logs where table_name = 'result_attendance_entries' and user_id = r_teacher), v_j::text);
  perform public.result_attendance_save(r_teacher, v_year, v_class, null,
    jsonb_build_array(jsonb_build_object('student_id', v_sa, 'working_days', 200, 'present_days', 190)));
  perform pg_temp.ok('yearly report card days kept apart from the exam',
    (pg_temp.as_user(r_teacher, format('select public.result_attendance_sheet(%L, %L)::text', v_year, v_a))::jsonb
      #>> '{rows,0,working_days}')::int = 200);

  -- 2. Teacher of another section: refused.
  perform pg_temp.ok('class teacher of A cannot read section B',
    pg_temp.as_user(r_teacher, format('select coalesce(public.result_attendance_sheet(%L, %L, %L)::text, ''null'')', v_year, v_b, v_exam)) = 'null');
  perform pg_temp.ok('class teacher of A cannot save section B (42501), nothing saved',
    pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', r_teacher, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_sb, 'working_days', 90, 'present_days', 80)))) = '42501'
    and not exists (select 1 from public.result_attendance_entries where student_id = v_sb));
  perform pg_temp.ok('class teacher of B saves B but not A',
    pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', r_teacher_b, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_sb, 'working_days', 90, 'present_days', 80)))) = 'none'
    and pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', r_teacher_b, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_sa, 'working_days', 90, 'present_days', 1)))) = '42501'
    and (select present_days from public.result_attendance_entries where student_id = v_sa and exam_id = v_exam) = 85);
  perform pg_temp.ok('a teacher cannot open a draft exam of the class',
    pg_temp.as_user(r_teacher, format('select coalesce(public.result_attendance_sheet(%L, %L, %L)::text, ''null'')', v_year, v_a, v_draft)) = 'null');

  -- 3. Owner / Manager any section; Accountant and other school nothing.
  v_j := pg_temp.as_user(r_manager, format('select public.result_attendance_sheet(%L, %L, %L)::text', v_year, v_b, v_draft))::jsonb;
  perform pg_temp.ok('manager reads any section and sees draft exams too',
    (v_j ->> 'total')::int = 1 and jsonb_array_length(v_j -> 'exams') = 2, v_j::text);
  perform public.result_attendance_save(r_owner, v_year, v_class, v_exam,
    jsonb_build_array(jsonb_build_object('student_id', v_sb, 'working_days', 90, 'present_days', 70)));
  perform pg_temp.ok('owner saves any section',
    (select present_days from public.result_attendance_entries where student_id = v_sb and exam_id = v_exam) = 70);
  perform pg_temp.ok('accountant and other school read nothing; accountant cannot save',
    pg_temp.as_user(r_acct, format('select coalesce(public.result_attendance_sheet(%L, %L, %L)::text, ''null'')', v_year, v_a, v_exam)) = 'null'
    and pg_temp.as_user(s_owner, format('select coalesce(public.result_attendance_sheet(%L, %L, %L)::text, ''null'')', v_year, v_a, v_exam)) = 'null'
    and pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', r_acct, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_sa, 'working_days', 90, 'present_days', 1)))) = '42501'
    and pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', s_owner, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_sa, 'working_days', 90, 'present_days', 1)))) = 'P0002');
  perform pg_temp.ok('anon cannot read; app roles cannot save directly',
    pg_temp.error_as('anon', format('select public.result_attendance_sheet(%L, %L)', v_year, v_a)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.result_attendance_save(%L, %L, %L, null, ''[]'')', r_owner, v_year, v_class)) = '42501');
end;
$$;

do $$
begin
  raise notice 'C4 result attendance class teacher checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
