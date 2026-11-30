-- T2.2 checks: a Teacher marks only own class (class teacher this year) inside the
-- edit window; Owner/Manager mark any past day; the Accountant only views; no future
-- days; only student types; unchanged rows are not rewritten; every save is audited.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School FB").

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
  ('fb000000-0000-0000-0000-000000000001', 'owner@fb.test'),
  ('fb000000-0000-0000-0000-000000000002', 'manager@fb.test'),
  ('fb000000-0000-0000-0000-000000000003', 'acct@fb.test'),
  ('fb000000-0000-0000-0000-000000000004', 'teacher@fb.test');
insert into public.schools (id, name) values ('fb111111-0000-0000-0000-000000000000', 'Test School FB');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fb000000-0000-0000-0000-000000000001', 'fb111111-0000-0000-0000-000000000000', 'FB Owner', 'fbowner'),
  ('fb000000-0000-0000-0000-000000000002', 'fb111111-0000-0000-0000-000000000000', 'FB Manager', 'fbmanager'),
  ('fb000000-0000-0000-0000-000000000003', 'fb111111-0000-0000-0000-000000000000', 'FB Acct', 'fbacct'),
  ('fb000000-0000-0000-0000-000000000004', 'fb111111-0000-0000-0000-000000000000', 'FB Teacher', 'fbteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000001', 'owner'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000002', 'manager'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000003', 'accountant'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'fb000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fb000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fb000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fb000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'fb111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_c5 uuid; v_5a uuid; v_5b uuid; v_emp uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid;
  v_p uuid; v_a uuid; v_ul uuid; v_rows jsonb; v_r jsonb; v_sql text; v_sheet jsonb;
begin
  v_p := public.attendance_type_id(v_school, 'P');
  v_a := public.attendance_type_id(v_school, 'A');
  v_ul := public.attendance_type_id(v_school, 'UL');
  v_c5 := public.academic_save(t_owner, 'classes', null, '{"name":"FB Class 5","display_order":5}');
  v_5a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c5)::jsonb);
  v_5b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c5)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"FB-T1","full_name":"FB Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_5a, v_emp);
  -- The window checks reach back to v_today - 2; in the first days of Baisakh that is last
  -- academic year, where the class teacher is set separately (per year).
  insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id)
  values (v_school, public.academic_year_for(v_school, v_today - 2), v_c5, v_5a, v_emp)
  on conflict (academic_year_id, section_id) do nothing;
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"FB-1","joined_on":"2025-04-14","roll_no":1,"class_id":"%s","section_id":"%s","full_name":"FB Kid One"}', v_c5, v_5a)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"FB-2","joined_on":"2025-04-14","roll_no":2,"class_id":"%s","section_id":"%s","full_name":"FB Kid Two"}', v_c5, v_5a)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"FB-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"FB Kid Three"}', v_c5, v_5b)::jsonb);
  v_rows := jsonb_build_array(
    jsonb_build_object('student_id', v_s1, 'type_id', v_p),
    jsonb_build_object('student_id', v_s2, 'type_id', v_a, 'remark', 'Fever'));

  -- Teacher, own class, today
  v_r := public.student_attendance_save(t_teacher, v_5a, v_today, v_rows);
  perform pg_temp.ok('teacher marks own class today', (v_r ->> 'saved')::int = 2 and (v_r ->> 'changed')::int = 2, v_r::text);
  perform pg_temp.ok('remark stored for the absent student',
    (select remark from public.student_attendance where student_id = v_s2 and date = v_today) = 'Fever');
  v_r := public.student_attendance_save(t_teacher, v_5a, v_today, v_rows);
  perform pg_temp.ok('saving the same marks changes nothing', (v_r ->> 'changed')::int = 0, v_r::text);
  perform pg_temp.ok('teacher cannot mark another section',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5b, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s3, 'type_id', v_p)))) = '42501');
  perform pg_temp.ok('a student of another section is refused',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5a, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s3, 'type_id', v_p)))) = '22023');
  perform pg_temp.ok('an employee-only type is refused',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5a, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_ul)))) = '22023');
  perform pg_temp.ok('a student listed twice is refused',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5a, v_today,
      v_rows || jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_a)))) = '22023');
  perform pg_temp.ok('teacher cannot correct yesterday (same-day window)',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5a, v_today - 1, v_rows)) = '23514');
  perform pg_temp.ok('nobody marks a future day',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_owner, v_5a, v_today + 1, v_rows)) = '23514');
  perform pg_temp.ok('accountant cannot mark',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_acct, v_5a, v_today, v_rows)) = '42501');

  -- Owner/Manager edit past days; the window setting opens yesterday for the teacher.
  v_r := public.student_attendance_save(t_owner, v_5a, v_today - 5, v_rows);
  perform pg_temp.ok('owner edits a past day', (v_r ->> 'saved')::int = 2);
  v_r := public.student_attendance_save(t_manager, v_5b, v_today - 5,
    jsonb_build_array(jsonb_build_object('student_id', v_s3, 'type_id', v_a)));
  perform pg_temp.ok('manager marks any section', (v_r ->> 'saved')::int = 1);
  insert into public.school_settings (school_id, key, value, effective_from)
  values (v_school, 'teacher_attendance_edit_days', '1', v_today - 30);
  perform pg_temp.ok('with a 1-day window the teacher corrects yesterday',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5a, v_today - 1, v_rows)) = 'none');
  perform pg_temp.ok('but not 2 days back',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_teacher, v_5a, v_today - 2, v_rows)) = '23514');

  -- Sheet and sections (as the signed-in user)
  v_sheet := pg_temp.as_user(t_teacher, format('select public.student_attendance_sheet(%L, %L)::text', v_5a, v_today))::jsonb;
  perform pg_temp.ok('teacher sheet: two students in roll order, editable',
    (v_sheet ->> 'can_edit')::boolean and jsonb_array_length(v_sheet -> 'rows') = 2
    and v_sheet #>> '{rows,0,student_no}' = 'FB-1' and (v_sheet #>> '{rows,1,type_id}')::uuid = v_a, v_sheet::text);
  perform pg_temp.ok('teacher cannot open another section sheet',
    pg_temp.as_user(t_teacher, format('select public.student_attendance_sheet(%L, %L)::text', v_5b, v_today)) = 'ERROR:42501');
  v_sheet := pg_temp.as_user(t_acct, format('select public.student_attendance_sheet(%L, %L)::text', v_5b, v_today - 5))::jsonb;
  perform pg_temp.ok('accountant views but cannot edit',
    not (v_sheet ->> 'can_edit')::boolean and jsonb_array_length(v_sheet -> 'rows') = 1);
  perform pg_temp.ok('teacher sees only own sections in the picker',
    pg_temp.as_user(t_teacher, 'select string_agg(section_name, '','') from public.attendance_sections()') = 'A');
  perform pg_temp.ok('manager sees both sections',
    pg_temp.as_user(t_manager, 'select count(*)::text from public.attendance_sections()') = '2');

  perform pg_temp.ok('every save is audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'student_attendance') = 5);
  perform pg_temp.ok('the save is closed to app roles',
    not has_function_privilege('authenticated', 'public.student_attendance_save(uuid, uuid, date, jsonb, text, uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.student_attendance_sheet(uuid, date)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T2.2 student attendance checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
