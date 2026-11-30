-- T2.6 checks: students apply through the office or their class teacher, employees for
-- themself (or the office on behalf); only O/M decide; an approved 2-day leave marks
-- Leave on both days; a rejected one changes nothing; overlaps refused; RLS on reads.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School FE").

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
  ('fe000000-0000-0000-0000-000000000001', 'owner@fe.test'),
  ('fe000000-0000-0000-0000-000000000002', 'manager@fe.test'),
  ('fe000000-0000-0000-0000-000000000003', 'acct@fe.test'),
  ('fe000000-0000-0000-0000-000000000004', 'teacher@fe.test');
insert into public.schools (id, name) values ('fe111111-0000-0000-0000-000000000000', 'Test School FE');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fe000000-0000-0000-0000-000000000001', 'fe111111-0000-0000-0000-000000000000', 'FE Owner', 'feowner'),
  ('fe000000-0000-0000-0000-000000000002', 'fe111111-0000-0000-0000-000000000000', 'FE Manager', 'femanager'),
  ('fe000000-0000-0000-0000-000000000003', 'fe111111-0000-0000-0000-000000000000', 'FE Acct', 'feacct'),
  ('fe000000-0000-0000-0000-000000000004', 'fe111111-0000-0000-0000-000000000000', 'FE Teacher', 'feteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000001', 'owner'),
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000002', 'manager'),
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000003', 'accountant'),
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'fe000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fe000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fe000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fe000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'fe111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_d1 date; v_d2 date;
  v_c5 uuid; v_5a uuid; v_5b uuid; v_emp uuid; v_emp2 uuid; v_s1 uuid; v_s3 uuid;
  v_pl uuid; v_ul uuid; v_l1 uuid; v_l2 uuid; v_l3 uuid; v_l4 uuid; v_r jsonb; v_n integer;
begin
  -- two working days (Sunday-Friday) in a row, in the past week
  v_d1 := v_today - 9;
  while extract(isodow from v_d1) in (5, 6) loop v_d1 := v_d1 - 1; end loop;
  v_d2 := v_d1 + 1;
  v_pl := public.attendance_type_id(v_school, 'PL');
  v_ul := public.attendance_type_id(v_school, 'UL');
  v_c5 := public.academic_save(t_owner, 'classes', null, '{"name":"FE Class 5","display_order":5}');
  v_5a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c5)::jsonb);
  v_5b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c5)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"FE-T1","full_name":"FE Teacher","employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_emp2 := public.employee_save(t_owner, null, '{"code":"FE-T2","full_name":"FE Other","employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_5a, v_emp);
  -- The leave days are about 9 days back; in early Baisakh that is last academic year,
  -- where the class teacher is set separately (per year).
  insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id)
  values (v_school, public.academic_year_for(v_school, v_d1), v_c5, v_5a, v_emp)
  on conflict (academic_year_id, section_id) do nothing;
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"FE-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"FE Kid One"}', v_c5, v_5a)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"FE-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"FE Kid Three"}', v_c5, v_5b)::jsonb);
  -- Something marked before the leave: the approval replaces it.
  perform public.student_attendance_save(t_owner, v_5a, v_d1, jsonb_build_array(
    jsonb_build_object('student_id', v_s1, 'type_id', public.attendance_type_id(v_school, 'A'))));

  -- Apply
  v_l1 := public.leave_apply(t_teacher, jsonb_build_object('applicant_kind', 'student', 'student_id', v_s1,
    'from_date', v_d1, 'to_date', v_d2, 'reason', 'Wedding'));
  perform pg_temp.ok('class teacher applies for own student (type defaults to Leave)',
    (select type_id from public.leave_applications where id = v_l1) = v_pl);
  perform pg_temp.ok('teacher cannot apply for another section',
    pg_temp.state_of(format('select public.leave_apply(%L, %L)', t_teacher, jsonb_build_object(
      'applicant_kind', 'student', 'student_id', v_s3, 'from_date', v_d1, 'reason', 'x'))) = '42501');
  perform pg_temp.ok('overlapping application refused',
    pg_temp.state_of(format('select public.leave_apply(%L, %L)', t_acct, jsonb_build_object(
      'applicant_kind', 'student', 'student_id', v_s1, 'from_date', v_d2, 'reason', 'x'))) = '23514');
  v_l2 := public.leave_apply(t_teacher, jsonb_build_object('applicant_kind', 'employee',
    'type_id', v_ul, 'from_date', v_d1, 'to_date', v_d2, 'reason', 'Personal'));
  perform pg_temp.ok('employee applies for self', (select employee_id from public.leave_applications where id = v_l2) = v_emp);
  perform pg_temp.ok('teacher cannot apply for another employee',
    pg_temp.state_of(format('select public.leave_apply(%L, %L)', t_teacher, jsonb_build_object(
      'applicant_kind', 'employee', 'employee_id', v_emp2, 'type_id', v_ul, 'from_date', v_d1, 'reason', 'x'))) = '42501');
  v_l3 := public.leave_apply(t_acct, jsonb_build_object('applicant_kind', 'employee', 'employee_id', v_emp2,
    'type_id', v_pl, 'from_date', v_d1, 'to_date', v_d2, 'reason', 'Sick'));
  perform pg_temp.ok('office applies on behalf', v_l3 is not null);
  perform pg_temp.ok('a non-leave type is refused',
    pg_temp.state_of(format('select public.leave_apply(%L, %L)', t_acct, jsonb_build_object(
      'applicant_kind', 'student', 'student_id', v_s3, 'type_id', public.attendance_type_id(v_school, 'P'),
      'from_date', v_d1, 'reason', 'x'))) = '22023');

  -- Decide
  perform pg_temp.ok('accountant cannot decide',
    pg_temp.state_of(format('select public.leave_decide(%L, %L, true)', t_acct, v_l1)) = '42501');
  perform pg_temp.ok('teacher cannot decide',
    pg_temp.state_of(format('select public.leave_decide(%L, %L, true)', t_teacher, v_l1)) = '42501');
  v_n := public.leave_decide(t_manager, v_l1, true, 'ok');
  perform pg_temp.ok('approved 2-day student leave marks Leave on both days',
    v_n = 2 and (select count(*) from public.student_attendance where student_id = v_s1
      and date in (v_d1, v_d2) and type_id = v_pl and source = 'leave') = 2, v_n::text);
  perform pg_temp.ok('decided twice is refused',
    pg_temp.state_of(format('select public.leave_decide(%L, %L, false)', t_owner, v_l1)) = '23514');
  v_n := public.leave_decide(t_owner, v_l2, true);
  perform pg_temp.ok('approved employee leave marks Unpaid Leave on both days',
    (select count(*) from public.employee_attendance where employee_id = v_emp and date in (v_d1, v_d2)
      and type_id = v_ul and source = 'leave') = 2);
  v_n := public.leave_decide(t_owner, v_l3, false, 'No cover');
  perform pg_temp.ok('rejected leave changes nothing',
    v_n = 0
    and not exists (select 1 from public.employee_attendance where employee_id = v_emp2)
    and (select status from public.leave_applications where id = v_l3) = 'rejected');
  perform pg_temp.ok('a rejected range can be applied again',
    pg_temp.state_of(format('select public.leave_apply(%L, %L)', t_acct, jsonb_build_object(
      'applicant_kind', 'employee', 'employee_id', v_emp2, 'type_id', v_pl, 'from_date', v_d1, 'reason', 'Again'))) = 'none');
  v_r := public.student_attendance_save(t_owner, v_5a, v_d1, jsonb_build_array(
      jsonb_build_object('student_id', v_s1, 'type_id', v_pl, 'remark', 'Wedding')));
  perform pg_temp.ok('a saved unchanged sheet keeps the leave source',
    (v_r ->> 'changed')::int = 0
    and (select source from public.student_attendance where student_id = v_s1 and date = v_d1) = 'leave');

  -- Reads
  v_r := pg_temp.as_user(t_teacher, format('select public.list_leave_applications(%L, %L)::text', v_d1 - 1, v_d2 + 1))::jsonb;
  perform pg_temp.ok('teacher lists own student and own leave only',
    (v_r ->> 'total')::int = 2, v_r::text);
  v_r := pg_temp.as_user(t_manager, format('select public.list_leave_applications(%L, %L)::text', v_d1 - 1, v_d2 + 1))::jsonb;
  perform pg_temp.ok('manager lists all', (v_r ->> 'total')::int = 4, v_r::text);
  v_r := pg_temp.as_user(t_manager, format('select public.list_leave_applications(%L, %L, ''pending'')::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('pending ignores the dates', (v_r ->> 'total')::int = 1, v_r::text);
  perform pg_temp.ok('teacher student lookup is own class only',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.leave_student_lookup(''FE'')') = '1');
  perform pg_temp.ok('apply and decide are audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'leave_applications') = 7);
  perform pg_temp.ok('writes closed to app roles',
    not has_function_privilege('authenticated', 'public.leave_decide(uuid, uuid, boolean, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.leave_apply(uuid, jsonb, text)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T2.6 leave checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
