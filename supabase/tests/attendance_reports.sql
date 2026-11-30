-- T2.3 checks: register, attendance report and class-wise report totals match the
-- marked data; paging keeps the totals; a Teacher sees own classes only and no staff
-- reports. Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids
-- only (school "Test School FF").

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

create function pg_temp.msg_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlerrm;
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  begin
    set local role authenticated;
    execute p_sql into v;
    reset role;
  exception when others then
    reset role;
    v := 'ERROR:' || sqlstate;
  end;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;


insert into auth.users (id, email) values
  ('ff000000-0000-0000-0000-000000000001', 'owner@ff.test'),
  ('ff000000-0000-0000-0000-000000000002', 'manager@ff.test'),
  ('ff000000-0000-0000-0000-000000000003', 'acct@ff.test'),
  ('ff000000-0000-0000-0000-000000000004', 'teacher@ff.test');
insert into public.schools (id, name) values ('ff111111-0000-0000-0000-000000000000', 'Test School FF');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ff000000-0000-0000-0000-000000000001', 'ff111111-0000-0000-0000-000000000000', 'FF Owner', 'ffowner'),
  ('ff000000-0000-0000-0000-000000000002', 'ff111111-0000-0000-0000-000000000000', 'FF Manager', 'ffmanager'),
  ('ff000000-0000-0000-0000-000000000003', 'ff111111-0000-0000-0000-000000000000', 'FF Acct', 'ffacct'),
  ('ff000000-0000-0000-0000-000000000004', 'ff111111-0000-0000-0000-000000000000', 'FF Teacher', 'ffteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('ff111111-0000-0000-0000-000000000000', 'ff000000-0000-0000-0000-000000000001', 'owner'),
  ('ff111111-0000-0000-0000-000000000000', 'ff000000-0000-0000-0000-000000000002', 'manager'),
  ('ff111111-0000-0000-0000-000000000000', 'ff000000-0000-0000-0000-000000000003', 'accountant'),
  ('ff111111-0000-0000-0000-000000000000', 'ff000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'ff000000-0000-0000-0000-000000000001';
  t_acct constant uuid := 'ff000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'ff000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'ff111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_from date := v_today - 6;
  v_c5 uuid; v_5a uuid; v_5b uuid; v_emp uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid;
  v_p uuid; v_a uuid; v_pl uuid; v_r jsonb; v_d date;
begin
  v_p := public.attendance_type_id(v_school, 'P');
  v_a := public.attendance_type_id(v_school, 'A');
  v_pl := public.attendance_type_id(v_school, 'PL');
  v_c5 := public.academic_save(t_owner, 'classes', null, '{"name":"FF Class 5","display_order":5}');
  v_5a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c5)::jsonb);
  v_5b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c5)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"FF-T1","full_name":"FF Teacher","employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_5a, v_emp);
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"FF-1","joined_on":"2025-04-14","roll_no":1,"class_id":"%s","section_id":"%s","full_name":"FF Kid One"}', v_c5, v_5a)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"FF-2","joined_on":"2025-04-14","roll_no":2,"class_id":"%s","section_id":"%s","full_name":"FF Kid Two"}', v_c5, v_5a)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"FF-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"FF Kid Three"}', v_c5, v_5b)::jsonb);

  -- 5 days for 5A: s1 present every day; s2 present 3, absent 1, leave 1. 5B: s3 absent 2 days.
  for i in 0..4 loop
    v_d := v_from + i;
    perform public.student_attendance_save(t_owner, v_5a, v_d, jsonb_build_array(
      jsonb_build_object('student_id', v_s1, 'type_id', v_p),
      jsonb_build_object('student_id', v_s2, 'type_id', case i when 1 then v_a when 2 then v_pl else v_p end)));
  end loop;
  perform public.student_attendance_save(t_owner, v_5b, v_from, jsonb_build_array(jsonb_build_object('student_id', v_s3, 'type_id', v_a)));
  perform public.student_attendance_save(t_owner, v_5b, v_from + 1, jsonb_build_array(jsonb_build_object('student_id', v_s3, 'type_id', v_a)));
  perform public.employee_attendance_save(t_owner, v_from, jsonb_build_array(jsonb_build_object('employee_id', v_emp, 'type_id', v_p)));

  -- Register
  v_r := pg_temp.as_user(t_teacher, format('select public.attendance_register(''student'', %L, %L, %L)::text', v_5a, v_from, v_from + 6))::jsonb;
  perform pg_temp.ok('register: 7 day columns and 2 students',
    jsonb_array_length(v_r -> 'days') = 7 and (v_r ->> 'total')::int = 2, v_r::text);
  perform pg_temp.ok('register totals match the marks',
    (v_r #>> '{totals,present}')::int = 8 and (v_r #>> '{totals,absent}')::int = 1 and (v_r #>> '{totals,leave}')::int = 1, v_r::text);
  perform pg_temp.ok('register row of FF-2: codes and counts',
    v_r #>> '{rows,1,no}' = 'FF-2' and v_r #>> array['rows', '1', 'marks', (v_from + 1)::text] = 'A'
    and (v_r #>> '{rows,1,present}')::int = 3 and (v_r #>> '{rows,1,leave}')::int = 1, v_r::text);
  v_r := pg_temp.as_user(t_teacher, format('select public.attendance_register(''student'', %L, %L, %L, 1, 1)::text', v_5a, v_from, v_from + 6))::jsonb;
  perform pg_temp.ok('paging keeps the register totals',
    jsonb_array_length(v_r -> 'rows') = 1 and (v_r #>> '{totals,present}')::int = 8);
  perform pg_temp.ok('teacher cannot open another section register',
    pg_temp.as_user(t_teacher, format('select public.attendance_register(''student'', %L, %L, %L)::text', v_5b, v_from, v_from + 6)) = 'ERROR:42501');
  perform pg_temp.ok('teacher cannot open the staff register',
    pg_temp.as_user(t_teacher, format('select public.attendance_register(''employee'', null, %L, %L)::text', v_from, v_from + 6)) = 'ERROR:42501');
  v_r := pg_temp.as_user(t_acct, format('select public.attendance_register(''employee'', null, %L, %L)::text', v_from, v_from + 6))::jsonb;
  perform pg_temp.ok('accountant opens the staff register', (v_r #>> '{totals,present}')::int = 1, v_r::text);
  perform pg_temp.ok('a register longer than a month is refused',
    pg_temp.as_user(t_acct, format('select public.attendance_register(''employee'', null, %L, %L)::text', v_from - 40, v_from)) = 'ERROR:22023');

  -- Attendance report (per student)
  v_r := pg_temp.as_user(t_acct, format('select public.attendance_summary(''student'', %L, %L)::text', v_from, v_today))::jsonb;
  perform pg_temp.ok('report totals over the school',
    (v_r ->> 'total')::int = 3 and (v_r #>> '{totals,marked}')::int = 12 and (v_r #>> '{totals,absent}')::int = 3, v_r::text);
  perform pg_temp.ok('present percentage of FF-2 is 60.0',
    (select (x ->> 'present_pct')::numeric from jsonb_array_elements(v_r -> 'rows') x where x ->> 'no' = 'FF-2') = 60.0);
  v_r := pg_temp.as_user(t_teacher, format('select public.attendance_summary(''student'', %L, %L, null, %L)::text', v_from, v_today, v_5a))::jsonb;
  perform pg_temp.ok('teacher report of own section', (v_r ->> 'total')::int = 2 and (v_r #>> '{totals,present}')::int = 8);
  perform pg_temp.ok('teacher cannot run the school-wide report',
    pg_temp.as_user(t_teacher, format('select public.attendance_summary(''student'', %L, %L)::text', v_from, v_today)) = 'ERROR:42501');
  perform pg_temp.ok('teacher cannot run the staff report',
    pg_temp.as_user(t_teacher, format('select public.attendance_summary(''employee'', %L, %L)::text', v_from, v_today)) = 'ERROR:42501');

  -- Class-wise
  v_r := pg_temp.as_user(t_owner, format('select public.class_attendance_report(%L, %L)::text', v_from, v_today))::jsonb;
  perform pg_temp.ok('class-wise: two sections, totals match',
    (v_r ->> 'total')::int = 2 and (v_r #>> '{totals,marked}')::int = 12 and (v_r #>> '{totals,students}')::int = 3
    and (v_r #>> '{rows,0,present}')::int = 8 and (v_r #>> '{rows,1,absent}')::int = 2, v_r::text);
  v_r := pg_temp.as_user(t_teacher, format('select public.class_attendance_report(%L, %L)::text', v_from, v_today))::jsonb;
  perform pg_temp.ok('teacher class-wise shows own section only', (v_r ->> 'total')::int = 1);
  perform pg_temp.ok('helpers closed to app roles',
    not has_function_privilege('authenticated', 'public.attendance_report_access(text, uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.attendance_register(text, uuid, date, date, integer, integer)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T2.3 attendance report checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
