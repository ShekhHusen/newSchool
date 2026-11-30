-- C5 checks (D-121): exams (draft too), weightage and Marks Setup are visible only to the
-- Owner, the Manager and a Teacher assigned to a subject of that exam. A teacher not
-- assigned, the Accountant, another school and anon see nothing (functions and table
-- policies). Own ids only. Rolled back.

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
  ('e3c50000-0000-0000-0000-000000000001', 'owner@c5x.test'),
  ('e3c50000-0000-0000-0000-000000000002', 'manager@c5x.test'),
  ('e3c50000-0000-0000-0000-000000000003', 'acct@c5x.test'),
  ('e3c50000-0000-0000-0000-000000000004', 'teacher@c5x.test'),
  ('e3c50000-0000-0000-0000-000000000009', 'owner@c5xs.test');
insert into public.schools (id, name) values
  ('e3c51111-0000-0000-0000-000000000000', 'Routine Test School R'),
  ('e3c52222-0000-0000-0000-000000000000', 'Routine Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3c50000-0000-0000-0000-000000000001', 'e3c51111-0000-0000-0000-000000000000', 'X Owner', 'towner38'),
  ('e3c50000-0000-0000-0000-000000000002', 'e3c51111-0000-0000-0000-000000000000', 'X Manager', 'tmanager38'),
  ('e3c50000-0000-0000-0000-000000000003', 'e3c51111-0000-0000-0000-000000000000', 'X Acct', 'tacct38'),
  ('e3c50000-0000-0000-0000-000000000004', 'e3c51111-0000-0000-0000-000000000000', 'X Teacher', 'tteacher38'),
  ('e3c50000-0000-0000-0000-000000000009', 'e3c52222-0000-0000-0000-000000000000', 'XS Owner', 'tsowner38');
insert into public.user_roles (school_id, user_id, role) values
  ('e3c51111-0000-0000-0000-000000000000', 'e3c50000-0000-0000-0000-000000000001', 'owner'),
  ('e3c51111-0000-0000-0000-000000000000', 'e3c50000-0000-0000-0000-000000000002', 'manager'),
  ('e3c51111-0000-0000-0000-000000000000', 'e3c50000-0000-0000-0000-000000000003', 'accountant'),
  ('e3c51111-0000-0000-0000-000000000000', 'e3c50000-0000-0000-0000-000000000004', 'teacher'),
  ('e3c52222-0000-0000-0000-000000000000', 'e3c50000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3c51111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3c50000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3c50000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3c50000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3c50000-0000-0000-0000-000000000004';
  r_teacher_b constant uuid := 'e3c50000-0000-0000-0000-000000000005';
  s_owner constant uuid := 'e3c50000-0000-0000-0000-000000000009';
  v_year uuid;
  v_start date;
  v_emp uuid;
  v_emp_b uuid;
  v_class uuid;
  v_math uuid;
  v_exam uuid;
  v_es uuid;
  v_j jsonb;
  v_q text;
begin
  insert into auth.users (id, email) values (r_teacher_b, 'teacherb@c5x.test');
  insert into public.profiles (user_id, school_id, full_name, username)
  values (r_teacher_b, r_school, 'X Teacher B', 'tteacherbc5');
  insert into public.user_roles (school_id, user_id, role) values (r_school, r_teacher_b, 'teacher');
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  v_emp := public.employee_save(r_manager, null, '{"code":"C5X-T1","full_name":"Fake Assigned Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_emp_b := public.employee_save(r_manager, null, '{"code":"C5X-T2","full_name":"Fake Other Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  update public.profiles set employee_id = v_emp_b where user_id = r_teacher_b;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"C5X Class 9","display_order":9}');
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"C5X Mathematics","code":"C5XMTH",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":4}');
  perform public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  v_exam := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'C5X Draft Terminal', 'start_date', v_start + 30,
    'end_date', v_start + 35, 'weightage', 25));
  select id into v_es from public.exam_subjects where exam_id = v_exam;
  v_q := format('select (select count(*) from jsonb_array_elements(public.list_exams(%L) -> ''rows'') r
                         where r ->> ''id'' = %L)
                 || '','' || coalesce(public.exam_detail(%L) ->> ''name'', ''-'')
                 || '','' || (public.exam_subjects_page(%L) ->> ''total'')
                 || '','' || (select count(*) from public.exams where id = %L)
                 || '','' || (select count(*) from public.exam_subjects where exam_id = %L)
                 || '','' || (select count(*) from public.exam_subject_components where exam_subject_id = %L)',
                v_year, v_exam, v_exam, v_exam, v_exam, v_exam, v_es);

  -- 1. Owner and Manager see the draft exam with its weightage.
  perform pg_temp.ok('owner and manager see the draft exam, its subjects and components',
    pg_temp.as_user(r_owner, v_q) = '1,C5X Draft Terminal,1,1,1,1'
    and pg_temp.as_user(r_manager, v_q) = '1,C5X Draft Terminal,1,1,1,1', pg_temp.as_user(r_manager, v_q));
  v_j := pg_temp.as_user(r_manager, format('select public.exam_detail(%L)::text', v_exam))::jsonb;
  perform pg_temp.ok('manager sees weightage 25 and the year total',
    (v_j ->> 'weightage')::numeric = 25 and (v_j ->> 'year_weightage_total')::numeric = 25, v_j::text);

  -- 2. Teacher assigned to a subject of the exam: sees it.
  perform pg_temp.ok('assigned teacher sees the exam',
    pg_temp.as_user(r_teacher, v_q) = '1,C5X Draft Terminal,1,1,1,1', pg_temp.as_user(r_teacher, v_q));
  v_j := pg_temp.as_user(r_teacher, format('select public.exam_detail(%L)::text', v_exam))::jsonb;
  perform pg_temp.ok('assigned teacher sees its weightage but not the year total of other exams',
    (v_j ->> 'weightage')::numeric = 25 and v_j -> 'year_weightage_total' = 'null'::jsonb, v_j::text);

  -- 3. Teacher not assigned, Accountant, other school: nothing.
  perform pg_temp.ok('teacher not assigned sees nothing',
    pg_temp.as_user(r_teacher_b, v_q) = '0,-,0,0,0,0', pg_temp.as_user(r_teacher_b, v_q));
  perform pg_temp.ok('accountant sees nothing',
    pg_temp.as_user(r_acct, v_q) = '0,-,0,0,0,0', pg_temp.as_user(r_acct, v_q));
  perform pg_temp.ok('other school owner sees nothing',
    pg_temp.as_user(s_owner, v_q) = '0,-,0,0,0,0', pg_temp.as_user(s_owner, v_q));

  -- 4. Unassigning the teacher hides the exam again.
  update public.class_subjects set teacher_employee_id = v_emp_b where class_id = v_class;
  perform pg_temp.ok('after reassigning the subject: the old teacher sees nothing, the new one sees it',
    pg_temp.as_user(r_teacher, v_q) = '0,-,0,0,0,0'
    and pg_temp.as_user(r_teacher_b, v_q) = '1,C5X Draft Terminal,1,1,1,1');

  -- 5. anon nothing; the helpers answer only about the caller.
  perform pg_temp.ok('anon cannot read exams or call the helper',
    pg_temp.error_as('anon', 'select count(*) from public.exams') = '42501'
    and pg_temp.error_as('anon', format('select public.exam_visible(%L)', v_exam)) = '42501'
    and pg_temp.error_as('anon', format('select public.list_exams(%L)', v_year)) = '42501');
end;
$$;

do $$
begin
  raise notice 'C5 exams visibility checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
