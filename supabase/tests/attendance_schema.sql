-- T2.1 checks: attendance types are seeded per school and configurable by O/A only;
-- app users cannot write attendance tables directly; a Teacher reads the attendance
-- of own classes only and never another employee's attendance; system types stay on.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School FA").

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
  ('fa000000-0000-0000-0000-000000000001', 'owner@fa.test'),
  ('fa000000-0000-0000-0000-000000000002', 'manager@fa.test'),
  ('fa000000-0000-0000-0000-000000000003', 'acct@fa.test'),
  ('fa000000-0000-0000-0000-000000000004', 'teacher@fa.test');
insert into public.schools (id, name) values ('fa111111-0000-0000-0000-000000000000', 'Test School FA');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fa000000-0000-0000-0000-000000000001', 'fa111111-0000-0000-0000-000000000000', 'FA Owner', 'faowner'),
  ('fa000000-0000-0000-0000-000000000002', 'fa111111-0000-0000-0000-000000000000', 'FA Manager', 'famanager'),
  ('fa000000-0000-0000-0000-000000000003', 'fa111111-0000-0000-0000-000000000000', 'FA Acct', 'faacct'),
  ('fa000000-0000-0000-0000-000000000004', 'fa111111-0000-0000-0000-000000000000', 'FA Teacher', 'fateacher');
insert into public.user_roles (school_id, user_id, role) values
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000001', 'owner'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000002', 'manager'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000003', 'accountant'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'fa000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fa000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fa000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fa000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'fa111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_c5 uuid; v_5a uuid; v_5b uuid; v_emp uuid; v_emp2 uuid; v_s1 uuid; v_s3 uuid;
  v_p uuid; v_a uuid; v_hd uuid; v_new uuid; v_sql text;
begin
  perform pg_temp.ok('six default types seeded for a new school',
    (select count(*) from public.attendance_types where school_id = v_school) = 6);
  perform pg_temp.ok('Half Day is off by default, paid 0.50',
    (select not is_active and paid_fraction = 0.50 from public.attendance_types
     where school_id = v_school and code = 'HD'));
  v_p := public.attendance_type_id(v_school, 'P');
  v_a := public.attendance_type_id(v_school, 'A');
  v_hd := public.attendance_type_id(v_school, 'HD');

  v_c5 := public.academic_save(t_owner, 'classes', null, '{"name":"FA Class 5","display_order":5}');
  v_5a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c5)::jsonb);
  v_5b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c5)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"FA-T1","full_name":"FA Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_emp2 := public.employee_save(t_owner, null, '{"code":"FA-T2","full_name":"FA Other",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_5a, v_emp);
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"FA-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"FA Kid One"}', v_c5, v_5a)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"FA-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"FA Kid Three"}', v_c5, v_5b)::jsonb);

  -- Rows written as the service role (the functions of T2.2/T2.4 do this).
  insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id)
  values (v_school, v_s1, v_c5, v_5a, v_today, v_p), (v_school, v_s3, v_c5, v_5b, v_today, v_a);
  insert into public.employee_attendance (school_id, employee_id, date, type_id)
  values (v_school, v_emp, v_today, v_p), (v_school, v_emp2, v_today, v_a);

  -- Direct writes by app users are refused (grants), whatever the role.
  v_sql := format('insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id)
    values (%L, %L, %L, %L, %L, %L) returning 1', v_school, v_s1, v_c5, v_5a, v_today - 1, v_p);
  perform pg_temp.ok('teacher cannot insert student attendance directly, own class included',
    pg_temp.as_user(t_teacher, v_sql) = 'ERROR:42501');
  perform pg_temp.ok('owner cannot insert student attendance directly either',
    pg_temp.as_user(t_owner, v_sql) = 'ERROR:42501');
  v_sql := format('insert into public.employee_attendance (school_id, employee_id, date, type_id)
    values (%L, %L, %L, %L) returning 1', v_school, v_emp, v_today - 1, v_p);
  perform pg_temp.ok('teacher cannot write employee attendance (own row included)',
    pg_temp.as_user(t_teacher, v_sql) = 'ERROR:42501');
  perform pg_temp.ok('teacher cannot update employee attendance',
    pg_temp.as_user(t_teacher, format('update public.employee_attendance set type_id = %L returning 1', v_p)) = 'ERROR:42501');
  perform pg_temp.ok('teacher cannot update attendance types',
    pg_temp.as_user(t_teacher, 'update public.attendance_types set paid_fraction = 1 returning 1') = 'ERROR:42501');

  -- Reads
  perform pg_temp.ok('teacher reads own class attendance only',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.student_attendance') = '1');
  perform pg_temp.ok('teacher reads only own employee attendance',
    pg_temp.as_user(t_teacher, format('select string_agg(employee_id::text, '','') from public.employee_attendance')) = v_emp::text);
  perform pg_temp.ok('accountant reads all staff attendance',
    pg_temp.as_user(t_acct, 'select count(*)::text from public.employee_attendance') = '2');
  perform pg_temp.ok('manager reads all student attendance',
    pg_temp.as_user(t_manager, 'select count(*)::text from public.student_attendance') = '2');
  perform pg_temp.ok('types listed for students exclude employee-only ones',
    pg_temp.as_user(t_teacher, 'select string_agg(code, '','' order by display_order) from public.list_attendance_types(''student'')') = 'P,A,PL,H');

  -- Save types: O/A only, system types protected, audited.
  perform public.attendance_type_save(t_acct, v_hd, '{"is_active":true}');
  perform pg_temp.ok('accountant enables Half Day',
    (select is_active from public.attendance_types where id = v_hd));
  v_new := public.attendance_type_save(t_owner, null, '{"code":"SL","name":"Sick Leave","applies_to":"employee","paid_fraction":1,"is_leave":true,"short_code":"S"}');
  perform pg_temp.ok('owner adds a type', (select code from public.attendance_types where id = v_new) = 'SL');
  perform pg_temp.ok('manager cannot configure types',
    pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"name":"X"}'')', t_manager, v_new)) = '42501');
  perform pg_temp.ok('teacher cannot configure types',
    pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"name":"X"}'')', t_teacher, v_new)) = '42501');
  perform pg_temp.ok('Present cannot be switched off',
    pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"is_active":false}'')', t_owner, v_p)) = '23514');
  perform pg_temp.ok('Present can be renamed',
    pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"name":"In"}'')', t_owner, v_p)) = 'none');
  perform pg_temp.ok('a used code cannot change',
    pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"code":"AB"}'')', t_owner,
      public.attendance_type_id(v_school, 'PL'))) = 'none'
    and pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"short_code":"x","code":"Q"}'')', t_owner, v_a)) = '23514');
  perform pg_temp.ok('unknown field refused',
    pg_temp.state_of(format('select public.attendance_type_save(%L, %L, ''{"school_id":"x"}'')', t_owner, v_new)) = '22023');
  perform pg_temp.ok('type saves are audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'attendance_types') >= 4);

  -- Holiday and weekly off helpers
  insert into public.calendar_events (school_id, title, start_date, end_date, applies_to)
  values (v_school, 'FA Festival', v_today + 3, v_today + 4, 'staff');
  perform pg_temp.ok('a staff holiday is a day off for staff, not students',
    public.day_off_reason(v_school, v_today + 3, 'staff') = 'FA Festival'
    and public.day_off_reason(v_school, v_today + 3, 'students') is distinct from 'FA Festival');
  perform pg_temp.ok('Saturday is the default weekly off',
    public.is_weekly_off(v_school, date '2026-11-28') and not public.is_weekly_off(v_school, date '2026-11-27'));

  perform pg_temp.ok('anon cannot list types',
    not has_function_privilege('anon', 'public.list_attendance_types(text)', 'EXECUTE'));
  perform pg_temp.ok('authenticated cannot call the type save or the helpers',
    not has_function_privilege('authenticated', 'public.attendance_type_save(uuid, uuid, jsonb, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.day_off_reason(uuid, date, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.actor_class_teacher_on(uuid, uuid, date)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T2.1 attendance schema checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
