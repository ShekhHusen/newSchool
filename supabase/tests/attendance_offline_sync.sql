-- T2.2b checks: batch dedupe (a repeated batchId changes nothing), the clientMarkedAt
-- rule (newer applies, older is a conflict and the stored value stays, own marks never
-- conflict), checks at sync time (a teacher who lost the class is refused, a locked day
-- is refused and the batch is not kept), the offline pack (own classes only, nothing
-- financial) and the grants. Run: `pnpm db:test` or the SQL Editor. Pass = no error.
-- Rolled back. Own ids only (school "Test School 0B").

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
  ('0b000000-0000-0000-0000-000000000001', 'owner@0b.test'),
  ('0b000000-0000-0000-0000-000000000002', 'acct@0b.test'),
  ('0b000000-0000-0000-0000-000000000003', 'teacher@0b.test'),
  ('0b000000-0000-0000-0000-000000000004', 'teacher2@0b.test');
insert into public.schools (id, name) values ('0b111111-0000-0000-0000-000000000000', 'Test School 0B');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('0b000000-0000-0000-0000-000000000001', '0b111111-0000-0000-0000-000000000000', '0B Owner', '0bowner'),
  ('0b000000-0000-0000-0000-000000000002', '0b111111-0000-0000-0000-000000000000', '0B Acct', '0bacct'),
  ('0b000000-0000-0000-0000-000000000003', '0b111111-0000-0000-0000-000000000000', '0B Teacher', '0bteacher'),
  ('0b000000-0000-0000-0000-000000000004', '0b111111-0000-0000-0000-000000000000', '0B Teacher Two', '0bteacher2');
insert into public.user_roles (school_id, user_id, role) values
  ('0b111111-0000-0000-0000-000000000000', '0b000000-0000-0000-0000-000000000001', 'owner'),
  ('0b111111-0000-0000-0000-000000000000', '0b000000-0000-0000-0000-000000000002', 'accountant'),
  ('0b111111-0000-0000-0000-000000000000', '0b000000-0000-0000-0000-000000000003', 'teacher'),
  ('0b111111-0000-0000-0000-000000000000', '0b000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := '0b000000-0000-0000-0000-000000000001';
  t_acct constant uuid := '0b000000-0000-0000-0000-000000000002';
  t_teacher constant uuid := '0b000000-0000-0000-0000-000000000003';
  t_teacher2 constant uuid := '0b000000-0000-0000-0000-000000000004';
  v_school constant uuid := '0b111111-0000-0000-0000-000000000000';
  b1 constant uuid := '0b0000b1-0000-0000-0000-000000000001';
  b2 constant uuid := '0b0000b1-0000-0000-0000-000000000002';
  b3 constant uuid := '0b0000b1-0000-0000-0000-000000000003';
  b4 constant uuid := '0b0000b1-0000-0000-0000-000000000004';
  b5 constant uuid := '0b0000b1-0000-0000-0000-000000000005';
  b6 constant uuid := '0b0000b1-0000-0000-0000-000000000006';
  b7 constant uuid := '0b0000b1-0000-0000-0000-000000000007';
  v_today date := public.kathmandu_today();
  v_c uuid; v_a uuid; v_b uuid; v_emp uuid; v_emp2 uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid;
  v_p uuid; v_ab uuid; v_r jsonb; v_pack jsonb; v_sql text; v_audits integer;
begin
  v_p := public.attendance_type_id(v_school, 'P');
  v_ab := public.attendance_type_id(v_school, 'A');
  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"0B Class 4","display_order":4}');
  v_a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c)::jsonb);
  v_b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"0B-T1","full_name":"0B Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_emp2 := public.employee_save(t_owner, null, '{"code":"0B-T2","full_name":"0B Teacher Two",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  update public.profiles set employee_id = v_emp2 where user_id = t_teacher2;
  perform public.class_teacher_set(t_owner, v_a, v_emp);
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"0B-1","joined_on":"2025-04-14","roll_no":1,"class_id":"%s","section_id":"%s","full_name":"0B Kid One"}', v_c, v_a)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"0B-2","joined_on":"2025-04-14","roll_no":2,"class_id":"%s","section_id":"%s","full_name":"0B Kid Two"}', v_c, v_a)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"0B-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"0B Kid Three"}', v_c, v_b)::jsonb);

  -- 1. A new batch applies; the same batch again changes nothing.
  v_r := public.student_attendance_sync(t_teacher, b1, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s1, 'type_id', v_p, 'client_marked_at', clock_timestamp()),
    jsonb_build_object('student_id', v_s2, 'type_id', v_p, 'client_marked_at', clock_timestamp())));
  perform pg_temp.ok('a new batch applies both rows',
    (v_r ->> 'applied')::int = 2 and (v_r ->> 'skipped')::int = 0
    and jsonb_array_length(v_r -> 'conflicts') = 0 and not (v_r ->> 'duplicate')::boolean, v_r::text);
  perform pg_temp.ok('the batch is recorded once for the teacher',
    (select count(*) from public.attendance_sync_batches where batch_id = b1 and user_id = t_teacher) = 1);

  -- The Owner changes kid two to Absent, then the teacher's device repeats batch 1.
  perform public.student_attendance_save(t_owner, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s2, 'type_id', v_ab, 'remark', 'Owner fix')));
  v_audits := (select count(*) from public.audit_logs where school_id = v_school and table_name = 'student_attendance');
  v_r := public.student_attendance_sync(t_teacher, b1, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s1, 'type_id', v_p, 'client_marked_at', clock_timestamp()),
    jsonb_build_object('student_id', v_s2, 'type_id', v_p, 'client_marked_at', clock_timestamp())));
  perform pg_temp.ok('a repeated batch returns the first answer, flagged duplicate',
    (v_r ->> 'duplicate')::boolean and (v_r ->> 'applied')::int = 2, v_r::text);
  perform pg_temp.ok('a repeated batch changes nothing (the Owner value stays, no audit row)',
    (select type_id from public.student_attendance where student_id = v_s2 and date = v_today) = v_ab
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'student_attendance') = v_audits);
  perform pg_temp.ok('another user cannot reuse a batch id',
    pg_temp.state_of(format('select public.student_attendance_sync(%L, %L, %L, %L, %L)', t_owner, b1, v_a, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_ab)))) = '23505');
  perform pg_temp.ok('a batch id is required',
    pg_temp.state_of(format('select public.student_attendance_sync(%L, null, %L, %L, %L)', t_teacher, v_a, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_ab)))) = '22023');

  -- 2. Older clientMarkedAt than the Owner's edit: conflict, the Owner value stays.
  v_r := public.student_attendance_sync(t_teacher, b2, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s1, 'type_id', v_ab, 'client_marked_at', clock_timestamp()),
    jsonb_build_object('student_id', v_s2, 'type_id', v_p, 'client_marked_at', now() - interval '1 hour')));
  perform pg_temp.ok('older row is a conflict with the stored value and who changed it',
    (v_r ->> 'applied')::int = 1 and jsonb_array_length(v_r -> 'conflicts') = 1
    and (v_r #>> '{conflicts,0,id}')::uuid = v_s2 and (v_r #>> '{conflicts,0,type_id}')::uuid = v_ab
    and v_r #>> '{conflicts,0,marked_by_name}' = '0B Owner', v_r::text);
  perform pg_temp.ok('after the conflict the Owner value stays',
    (select type_id from public.student_attendance where student_id = v_s2 and date = v_today) = v_ab
    and (select remark from public.student_attendance where student_id = v_s2 and date = v_today) = 'Owner fix');
  perform pg_temp.ok('the teacher''s other row in the same batch was applied',
    (select type_id from public.student_attendance where student_id = v_s1 and date = v_today) = v_ab);

  -- 3. Newer clientMarkedAt than the stored mark: applied.
  v_r := public.student_attendance_sync(t_teacher, b3, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s2, 'type_id', v_p, 'client_marked_at', clock_timestamp() + interval '1 second')));
  perform pg_temp.ok('a newer row overwrites the Owner mark',
    (v_r ->> 'applied')::int = 1 and jsonb_array_length(v_r -> 'conflicts') = 0
    and (select type_id from public.student_attendance where student_id = v_s2 and date = v_today) = v_p, v_r::text);
  -- Same values again: skipped, not a conflict.
  v_r := public.student_attendance_sync(t_teacher, b4, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s2, 'type_id', v_p, 'client_marked_at', now() - interval '2 hours')));
  perform pg_temp.ok('the same value is skipped, not a conflict',
    (v_r ->> 'skipped')::int = 1 and (v_r ->> 'applied')::int = 0 and jsonb_array_length(v_r -> 'conflicts') = 0, v_r::text);
  -- Own older mark (another device of the same teacher, synced late): applied, no self-conflict.
  v_r := public.student_attendance_sync(t_teacher, b5, v_a, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s2, 'type_id', v_ab, 'client_marked_at', now() - interval '2 hours')));
  perform pg_temp.ok('the teacher''s own older mark never conflicts with itself',
    (v_r ->> 'applied')::int = 1 and jsonb_array_length(v_r -> 'conflicts') = 0, v_r::text);

  -- 4. Checks run at sync time: a teacher who lost the class is refused, nothing kept.
  perform public.class_teacher_set(t_owner, v_a, v_emp2);
  -- Yesterday may be last academic year (Baisakh 1): teacher two is class teacher there too,
  -- so the locked-day check below is about the edit window, not about the class.
  insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id)
  select school_id, public.academic_year_for(school_id, v_today - 1), class_id, id, v_emp2
  from public.sections where id = v_a
  on conflict (academic_year_id, section_id) do nothing;
  perform pg_temp.ok('a teacher who lost the class gets the batch rejected',
    pg_temp.state_of(format('select public.student_attendance_sync(%L, %L, %L, %L, %L)', t_teacher, b6, v_a, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_p, 'client_marked_at', clock_timestamp())))) = '42501');
  perform pg_temp.ok('a rejected batch is not recorded (it may be retried after a fix)',
    not exists (select 1 from public.attendance_sync_batches where batch_id = b6));
  perform pg_temp.ok('the new class teacher may sync',
    pg_temp.state_of(format('select public.student_attendance_sync(%L, %L, %L, %L, %L)', t_teacher2, b7, v_a, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_p, 'client_marked_at', clock_timestamp())))) = 'none');

  -- 5. Locked day (the teacher edit window passed) is refused at sync time.
  perform pg_temp.ok('a batch for a locked day is refused',
    pg_temp.state_of(format('select public.student_attendance_sync(%L, %L, %L, %L, %L)', t_teacher2, b6, v_a, v_today - 1,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_p, 'client_marked_at', clock_timestamp())))) = '23514');
  perform pg_temp.ok('the locked-day batch is not recorded and wrote nothing',
    not exists (select 1 from public.attendance_sync_batches where batch_id = b6)
    and not exists (select 1 from public.student_attendance where student_id = v_s1 and date = v_today - 1));

  -- 6. Employees: the same batch and conflict rule (office only).
  v_r := public.employee_attendance_sync(t_acct, b6, v_today, jsonb_build_array(
    jsonb_build_object('employee_id', v_emp, 'type_id', v_p, 'client_marked_at', clock_timestamp())));
  perform pg_temp.ok('employee batch applies', (v_r ->> 'applied')::int = 1, v_r::text);
  v_r := public.employee_attendance_sync(t_acct, b6, v_today, jsonb_build_array(
    jsonb_build_object('employee_id', v_emp, 'type_id', v_ab, 'client_marked_at', clock_timestamp())));
  perform pg_temp.ok('a repeated employee batch changes nothing',
    (v_r ->> 'duplicate')::boolean
    and (select type_id from public.employee_attendance where employee_id = v_emp and date = v_today) = v_p, v_r::text);
  perform public.employee_attendance_save(t_owner, v_today, jsonb_build_array(
    jsonb_build_object('employee_id', v_emp, 'type_id', v_ab)));
  v_r := public.employee_attendance_sync(t_acct, '0b0000b1-0000-0000-0000-000000000008', v_today, jsonb_build_array(
    jsonb_build_object('employee_id', v_emp, 'type_id', v_p, 'client_marked_at', now() - interval '1 hour')));
  perform pg_temp.ok('an older employee row is a conflict and the Owner value stays',
    jsonb_array_length(v_r -> 'conflicts') = 1
    and (select type_id from public.employee_attendance where employee_id = v_emp and date = v_today) = v_ab, v_r::text);
  perform pg_temp.ok('a teacher cannot sync employee attendance',
    pg_temp.state_of(format('select public.employee_attendance_sync(%L, %L, %L, %L)', t_teacher,
      '0b0000b1-0000-0000-0000-000000000009', v_today,
      jsonb_build_array(jsonb_build_object('employee_id', v_emp, 'type_id', v_p)))) = '42501');

  -- 7. Offline pack: own classes only, ids, roll numbers and names, nothing financial.
  v_pack := pg_temp.as_user(t_teacher2, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('pack holds only the class-teacher section with its two students',
    jsonb_array_length(v_pack -> 'sections') = 1 and (v_pack #>> '{sections,0,section_id}')::uuid = v_a
    and jsonb_array_length(v_pack #> '{sections,0,students}') = 2
    and v_pack #>> '{sections,0,students,0,full_name}' = '0B Kid One'
    and (v_pack ->> 'today')::date = v_today and (v_pack ->> 'user_id')::uuid = t_teacher2, v_pack::text);
  perform pg_temp.ok('pack never holds another class or money fields',
    position(v_s3::text in v_pack::text) = 0 and position('paisa' in v_pack::text) = 0
    and position('salary' in v_pack::text) = 0 and position('student_no' in v_pack::text) = 0);
  perform pg_temp.ok('pack carries the student attendance types',
    jsonb_array_length(v_pack -> 'types') >= 3
    and exists (select 1 from jsonb_array_elements(v_pack -> 'types') t where (t ->> 'id')::uuid = v_p));
  v_pack := pg_temp.as_user(t_teacher, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('a teacher who lost the class gets an empty pack',
    jsonb_array_length(v_pack -> 'sections') = 0, v_pack::text);
  v_pack := pg_temp.as_user(t_owner, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('the Owner (not a class teacher) gets no sections', jsonb_array_length(v_pack -> 'sections') = 0);
  perform pg_temp.ok('anon cannot read the pack',
    not has_function_privilege('anon', 'public.my_offline_pack()', 'EXECUTE'));

  -- 8. Grants (D-072) and the batch table is closed to app roles.
  perform pg_temp.ok('sync functions are service-role only',
    not has_function_privilege('authenticated', 'public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.employee_attendance_sync(uuid, uuid, date, jsonb, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.attendance_batch_claim(uuid, uuid, uuid, text, uuid, date)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid)', 'EXECUTE'));
  perform pg_temp.ok('the batch table is not readable by signed-in users',
    pg_temp.as_user(t_owner, 'select count(*)::text from public.attendance_sync_batches') = 'ERROR:42501');
end;
$$;

do $$
begin
  raise notice 'T2.2b offline sync checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
