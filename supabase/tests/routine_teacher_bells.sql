-- C2 checks (D-121): teacher-wise weekly routine (a Teacher sees only their own periods,
-- O/M any teacher, other school nothing) and common bell timings (O/M save and read,
-- validation, audit, Teacher / Accountant / other school refusals, grants). Own ids only.
-- Rolled back.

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
  ('e3c20000-0000-0000-0000-000000000001', 'owner@c2r.test'),
  ('e3c20000-0000-0000-0000-000000000002', 'manager@c2r.test'),
  ('e3c20000-0000-0000-0000-000000000003', 'acct@c2r.test'),
  ('e3c20000-0000-0000-0000-000000000004', 'teacher@c2r.test'),
  ('e3c20000-0000-0000-0000-000000000009', 'owner@c2rs.test');
insert into public.schools (id, name) values
  ('e3c21111-0000-0000-0000-000000000000', 'Routine C2 School R'),
  ('e3c22222-0000-0000-0000-000000000000', 'Routine C2 School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3c20000-0000-0000-0000-000000000001', 'e3c21111-0000-0000-0000-000000000000', 'X Owner', 'townerc2'),
  ('e3c20000-0000-0000-0000-000000000002', 'e3c21111-0000-0000-0000-000000000000', 'X Manager', 'tmanagerc2'),
  ('e3c20000-0000-0000-0000-000000000003', 'e3c21111-0000-0000-0000-000000000000', 'X Acct', 'tacctc2'),
  ('e3c20000-0000-0000-0000-000000000004', 'e3c21111-0000-0000-0000-000000000000', 'X Teacher', 'tteacherc2'),
  ('e3c20000-0000-0000-0000-000000000009', 'e3c22222-0000-0000-0000-000000000000', 'XS Owner', 'tsownerc2');
insert into public.user_roles (school_id, user_id, role) values
  ('e3c21111-0000-0000-0000-000000000000', 'e3c20000-0000-0000-0000-000000000001', 'owner'),
  ('e3c21111-0000-0000-0000-000000000000', 'e3c20000-0000-0000-0000-000000000002', 'manager'),
  ('e3c21111-0000-0000-0000-000000000000', 'e3c20000-0000-0000-0000-000000000003', 'accountant'),
  ('e3c21111-0000-0000-0000-000000000000', 'e3c20000-0000-0000-0000-000000000004', 'teacher'),
  ('e3c22222-0000-0000-0000-000000000000', 'e3c20000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3c21111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3c20000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3c20000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3c20000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3c20000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3c20000-0000-0000-0000-000000000009';
  v_year uuid;
  v_emp uuid;
  v_emp2 uuid;
  v_c5 uuid;
  v_a uuid;
  v_math uuid;
  v_sci uuid;
  v_cs_math uuid;
  v_cs_sci uuid;
  v_j jsonb;
  v_base jsonb;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  v_emp := public.employee_save(r_manager, null, '{"code":"C2R-T1","full_name":"Fake Bell Teacher One",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_emp2 := public.employee_save(r_manager, null, '{"code":"C2R-T2","full_name":"Fake Bell Teacher Two",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  v_c5 := public.academic_save(r_owner, 'classes', null, '{"name":"C2R Class 5","display_order":5}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_c5, 'name', 'A'));
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"C2R Mathematics","code":"C2RMTH"}');
  v_sci := public.academic_save(r_owner, 'subjects', null, '{"name":"C2R Science","code":"C2RSCI"}');
  v_cs_math := public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_c5, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  v_cs_sci := public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_c5, 'subject_id', v_sci, 'teacher_employee_id', v_emp2));
  v_base := jsonb_build_object('academic_year_id', v_year, 'class_id', v_c5, 'section_id', v_a, 'weekday', 1,
    'period_no', 1, 'start_time', '10:00', 'end_time', '10:45', 'class_subject_id', v_cs_math, 'room', 'R-1');
  perform public.routine_save(r_manager, null, v_base, false);
  perform public.routine_save(r_manager, null, v_base || jsonb_build_object('period_no', 2,
    'start_time', '10:45', 'end_time', '11:30', 'class_subject_id', v_cs_sci), false);

  -- 1. Teacher-wise week.
  v_j := pg_temp.as_user(r_teacher, format('select public.routine_teacher_week(%L)::text', v_year))::jsonb;
  perform pg_temp.ok('teacher sees only their own periods, with class and section',
    v_j #>> '{teacher,full_name}' = 'Fake Bell Teacher One' and jsonb_array_length(v_j -> 'slots') = 1
    and v_j #>> '{slots,0,subject_name}' = 'C2R Mathematics' and v_j #>> '{slots,0,class_name}' = 'C2R Class 5'
    and v_j #>> '{slots,0,section_name}' = 'A', v_j::text);
  perform pg_temp.ok('teacher asking for another teacher gets nothing',
    pg_temp.as_user(r_teacher, format('select coalesce(public.routine_teacher_week(%L, %L)::text, ''null'')', v_year, v_emp2)) = 'null');
  v_j := pg_temp.as_user(r_manager, format('select public.routine_teacher_week(%L, %L)::text', v_year, v_emp2))::jsonb;
  perform pg_temp.ok('manager picks any teacher',
    v_j #>> '{teacher,full_name}' = 'Fake Bell Teacher Two' and v_j #>> '{slots,0,subject_name}' = 'C2R Science', v_j::text);
  perform pg_temp.ok('accountant without a linked employee gets nothing',
    pg_temp.as_user(r_acct, format('select coalesce(public.routine_teacher_week(%L, %L)::text, ''null'')', v_year, v_emp)) = 'null');
  perform pg_temp.ok('other school owner gets nothing',
    pg_temp.as_user(s_owner, format('select coalesce(public.routine_teacher_week(%L, %L)::text, ''null'')', v_year, v_emp)) = 'null');

  -- 2. Bell timings.
  v_j := public.routine_bells_save(r_manager, '[{"period_no":1,"start_time":"10:00","end_time":"10:45"},
    {"period_no":2,"start_time":"10:45","end_time":"11:30"}]', '198.51.100.96');
  perform pg_temp.ok('manager saves bell timings; audited',
    jsonb_array_length(v_j) = 2 and v_j #>> '{1,start_time}' = '10:45'
    and exists (select 1 from public.audit_logs where table_name = 'routine_bells' and ip = '198.51.100.96'));
  v_j := pg_temp.as_user(r_owner, 'select public.routine_bells()::text')::jsonb;
  perform pg_temp.ok('owner reads the bells', jsonb_array_length(v_j) = 2 and v_j #>> '{0,end_time}' = '10:45', v_j::text);
  perform pg_temp.ok('teacher, accountant and other school read no bells',
    pg_temp.as_user(r_teacher, 'select coalesce(public.routine_bells()::text, ''null'')') = 'null'
    and pg_temp.as_user(r_acct, 'select coalesce(public.routine_bells()::text, ''null'')') = 'null'
    and pg_temp.as_user(s_owner, 'select public.routine_bells()::text') = '[]'
    and pg_temp.as_user(r_teacher, 'select count(*)::text from public.routine_bells') = '0');
  perform pg_temp.ok('bells: end before start, a duplicate period and overlapping periods refused',
    pg_temp.state_of(format('select public.routine_bells_save(%L, %L)', r_owner,
      '[{"period_no":1,"start_time":"11:00","end_time":"10:00"}]')) = '22023'
    and pg_temp.state_of(format('select public.routine_bells_save(%L, %L)', r_owner,
      '[{"period_no":1,"start_time":"10:00","end_time":"10:30"},{"period_no":1,"start_time":"10:30","end_time":"11:00"}]')) = '22023'
    and pg_temp.state_of(format('select public.routine_bells_save(%L, %L)', r_owner,
      '[{"period_no":1,"start_time":"10:00","end_time":"10:45"},{"period_no":2,"start_time":"10:30","end_time":"11:00"}]')) = '22023'
    and (select count(*) from public.routine_bells where school_id = r_school) = 2);
  perform pg_temp.ok('saving bells never changes a saved slot',
    (select count(*) from public.class_routines where class_id = v_c5 and start_time = '10:00') = 1);
  perform pg_temp.ok('teacher and accountant cannot save bells; other school writes only its own',
    pg_temp.state_of(format('select public.routine_bells_save(%L, ''[]'')', r_teacher)) = '42501'
    and pg_temp.state_of(format('select public.routine_bells_save(%L, ''[]'')', r_acct)) = '42501'
    and pg_temp.state_of(format('select public.routine_bells_save(%L, ''[]'')', s_owner)) = 'none'
    and (select count(*) from public.routine_bells where school_id = r_school) = 2);
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('bell writes closed to app users; no direct writes',
    pg_temp.error_as('authenticated', format('select public.routine_bells_save(%L, ''[]'')', r_owner)) = '42501'
    and pg_temp.error_as('authenticated', 'delete from public.routine_bells') = '42501'
    and pg_temp.error_as('anon', 'select public.routine_bells()') = '42501'
    and pg_temp.error_as('anon', format('select public.routine_teacher_week(%L)', v_year)) = '42501');
  perform set_config('request.jwt.claims', '', true);
  perform public.routine_bells_save(r_owner, '[]');
  perform pg_temp.ok('an empty list clears the bells',
    (select count(*) from public.routine_bells where school_id = r_school) = 0);
end;
$$;

do $$
begin
  raise notice 'C2 routine teacher week and bells checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
