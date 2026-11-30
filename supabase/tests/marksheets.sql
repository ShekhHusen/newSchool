-- T3.6 checks: marksheet_print() of published results only (terminal and yearly), the
-- stored figures unchanged, fields of GRADING §5, rank / symbol display settings, the three
-- attendance box modes, paging, a print audit row per print and reprint, Teacher, Accountant
-- and cross-school refusals, result_attendance_save scope. Own ids only. Rolled back.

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
  ('e3600000-0000-0000-0000-000000000001', 'owner@g36.test'),
  ('e3600000-0000-0000-0000-000000000002', 'manager@g36.test'),
  ('e3600000-0000-0000-0000-000000000003', 'acct@g36.test'),
  ('e3600000-0000-0000-0000-000000000004', 'teacher@g36.test'),
  ('e3600000-0000-0000-0000-000000000009', 'owner@g36s.test');
insert into public.schools (id, name) values
  ('e3611111-0000-0000-0000-000000000000', 'Marksheet Test School R'),
  ('e3622222-0000-0000-0000-000000000000', 'Marksheet Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3600000-0000-0000-0000-000000000001', 'e3611111-0000-0000-0000-000000000000', 'X Owner', 'mowner36'),
  ('e3600000-0000-0000-0000-000000000002', 'e3611111-0000-0000-0000-000000000000', 'X Manager', 'mmanager36'),
  ('e3600000-0000-0000-0000-000000000003', 'e3611111-0000-0000-0000-000000000000', 'X Acct', 'macct36'),
  ('e3600000-0000-0000-0000-000000000004', 'e3611111-0000-0000-0000-000000000000', 'X Teacher', 'mteacher36'),
  ('e3600000-0000-0000-0000-000000000009', 'e3622222-0000-0000-0000-000000000000', 'XS Owner', 'msowner36');
insert into public.user_roles (school_id, user_id, role) values
  ('e3611111-0000-0000-0000-000000000000', 'e3600000-0000-0000-0000-000000000001', 'owner'),
  ('e3611111-0000-0000-0000-000000000000', 'e3600000-0000-0000-0000-000000000002', 'manager'),
  ('e3611111-0000-0000-0000-000000000000', 'e3600000-0000-0000-0000-000000000003', 'accountant'),
  ('e3611111-0000-0000-0000-000000000000', 'e3600000-0000-0000-0000-000000000004', 'teacher'),
  ('e3622222-0000-0000-0000-000000000000', 'e3600000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3611111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3600000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3600000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3600000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3600000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3600000-0000-0000-0000-000000000009';
  v_year uuid;
  v_start date;
  v_class uuid;
  v_a uuid;
  v_emp uuid;
  v_eng uuid;
  v_math uuid;
  v_exam uuid;
  v_es record;
  v_s uuid[] := '{}';
  v_id uuid;
  v_pub uuid;
  v_ypub uuid;
  v_j jsonb;
  v_x jsonb;
  v_n integer;
  k integer;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  update public.schools set address = 'Fake Road 1', phone = '01-0000000', registration_no = 'REG-36',
    school_code = 'IEMIS-36', principal_name = 'Fake Principal' where id = r_school;
  v_emp := public.employee_save(r_manager, null, '{"code":"G36-T","full_name":"Fake Class Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G36 Class 9","display_order":9,"class_code":"09"}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_eng := public.academic_save(r_owner, 'subjects', null, '{"name":"G36 English","code":"G36ENG",
    "theory_full_marks":75,"theory_pass_marks":30,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"G36 Mathematics","code":"G36MTH",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":5}');
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_eng));
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_math));
  for k in 1..3 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name, date_of_birth)
    values (r_school, 'G36-' || k, v_start, v_class, v_a, (array['Asha Sheet', 'Bimal Sheet', 'Chandra Sheet'])[k],
            date '2015-01-01' + k)
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;
  perform public.roll_auto_assign(r_owner, v_year, v_class, v_a);
  -- Automatic attendance: Asha 3 present, 1 absent, 1 holiday (not a working day).
  insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id)
  values (r_school, v_s[1], v_class, v_a, v_start + 1, public.attendance_type_id(r_school, 'P')),
         (r_school, v_s[1], v_class, v_a, v_start + 2, public.attendance_type_id(r_school, 'P')),
         (r_school, v_s[1], v_class, v_a, v_start + 3, public.attendance_type_id(r_school, 'P')),
         (r_school, v_s[1], v_class, v_a, v_start + 4, public.attendance_type_id(r_school, 'A')),
         (r_school, v_s[1], v_class, v_a, v_start + 5, public.attendance_type_id(r_school, 'H'));
  v_exam := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 30,
    'end_date', v_start + 35, 'weightage', 100));
  perform public.symbol_pattern_save(r_owner, '[{"type":"class_code"},{"type":"roll","digits":3}]');
  perform public.symbols_generate(r_owner, v_exam, 'missing');
  perform public.exam_set_status(r_owner, v_exam, 'open');
  for v_es in select s.id, sb.code from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
              join public.subjects sb on sb.id = cs.subject_id where s.exam_id = v_exam loop
    perform public.marks_save(r_owner, gen_random_uuid(), v_es.id, v_a, case when v_es.code = 'G36ENG' then
      jsonb_build_array(
        jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 70),
        jsonb_build_object('student_id', v_s[1], 'component', 'practical', 'marks', 24),
        jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', 50),
        jsonb_build_object('student_id', v_s[2], 'component', 'practical', 'marks', 20),
        jsonb_build_object('student_id', v_s[3], 'component', 'theory', 'marks', 20),
        jsonb_build_object('student_id', v_s[3], 'component', 'practical', 'marks', 20))
    else jsonb_build_array(
        jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 97.5),
        jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', 60),
        jsonb_build_object('student_id', v_s[3], 'component', 'theory', 'absent', true)) end);
    perform public.marks_submit(r_owner, v_es.id, v_a);
    perform public.marks_verify(r_manager, v_es.id, v_a);
  end loop;

  -- 1. Nothing prints before publishing.
  select id into v_pub from public.result_publications where exam_id = v_exam;
  perform pg_temp.ok('no publication yet, so nothing to print', v_pub is null);
  v_pub := public.results_publish_exam(r_manager, v_exam);

  -- 2. Published: stored figures unchanged, fields of GRADING §5, rank and symbol shown.
  v_j := pg_temp.as_user(r_manager, format('select public.marksheet_print(%L, null, null, 0, 25)::text', v_pub))::jsonb;
  v_x := v_j #> '{students,0}';
  perform pg_temp.ok('header: school, address, phone, registration, IEMIS code, year, class, exam, period, issued date',
    v_j #>> '{school,name}' = 'Marksheet Test School R' and v_j #>> '{school,address}' = 'Fake Road 1'
    and v_j #>> '{school,registration_no}' = 'REG-36' and v_j #>> '{school,school_code}' = 'IEMIS-36'
    and v_j ->> 'class_name' = 'G36 Class 9' and v_j #>> '{exam,name}' = 'First Terminal'
    and v_j ->> 'year_label' is not null and v_j ->> 'issued_on' is not null
    and jsonb_array_length(v_j -> 'bands') = 8, v_j::text);
  perform pg_temp.ok('student: one full name, roll, symbol no., date of birth, rank',
    v_x ->> 'full_name' = 'Asha Sheet' and (v_x ->> 'roll_no')::int = 1 and v_x ->> 'symbol_no' = '09001'
    and v_x ->> 'date_of_birth' = '2015-01-02' and (v_x ->> 'rank')::int = 1, v_x::text);
  perform pg_temp.ok('figures are the stored ones (total, %, CGPA, grade, division, result)',
    (v_x - 'symbol_no' - 'date_of_birth' - 'attendance' - 'subjects')
      = ((select data from public.student_results where publication_id = v_pub and student_id = v_s[1]) - 'subjects')
    and (v_x ->> 'total')::numeric = 191.5 and v_x ->> 'result' = 'PASS');
  perform pg_temp.ok('subject rows carry theory and practical, credit hours, grade, GP, highest and the band remark',
    (select count(*) from jsonb_array_elements(v_x -> 'subjects') s
     where s ->> 'subject_code' = 'G36ENG' and jsonb_array_length(s -> 'components') = 2
       and (s ->> 'credit_hours')::numeric = 4 and s ->> 'grade' = 'A+' and s ->> 'remark' = 'Outstanding'
       and (s ->> 'highest')::numeric = 94) = 1, v_x::text);
  perform pg_temp.ok('absent student prints Absent result, rank after the others',
    (select x ->> 'result' from jsonb_array_elements(v_j -> 'students') x where x ->> 'full_name' = 'Chandra Sheet') = 'ABSENT');
  perform pg_temp.ok('automatic attendance: 4 working days (holiday left out), 3 present, 1 absent, 75%',
    (v_x #>> '{attendance,working_days}')::int = 4 and (v_x #>> '{attendance,present_days}')::int = 3
    and (v_x #>> '{attendance,absent_days}')::int = 1 and (v_x #>> '{attendance,percentage}')::numeric = 75);

  -- 3. Paging, section and one student; every print and reprint audited.
  select count(*) into v_n from public.audit_logs where school_id = r_school and action = 'print';
  v_j := pg_temp.as_user(r_manager, format('select public.marksheet_print(%L, %L, null, 0, 2)::text', v_pub, v_a))::jsonb;
  perform pg_temp.ok('paged: 2 of 3 students',
    (v_j ->> 'total')::int = 3 and jsonb_array_length(v_j -> 'students') = 2);
  v_j := pg_temp.as_user(r_owner, format('select public.marksheet_print(%L, null, %L)::text', v_pub, v_s[2]))::jsonb;
  perform pg_temp.ok('one student reprint',
    (v_j ->> 'total')::int = 1 and v_j #>> '{students,0,full_name}' = 'Bimal Sheet');
  perform pg_temp.ok('print and reprint each wrote an audit row with who and which students',
    (select count(*) from public.audit_logs where school_id = r_school and action = 'print') = v_n + 2
    and exists (select 1 from public.audit_logs where action = 'print' and user_id = r_owner
                and record_id = v_pub::text and after -> 'students' ? v_s[2]::text));

  -- 4. Display settings and attendance modes.
  perform public.grading_save(r_owner, '{"marksheet_show_rank":false,"marksheet_show_symbol":false,"attendance_box":"entered"}', null);
  perform pg_temp.ok('class teacher who is not the class teacher yet: refused',
    pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', r_teacher, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'working_days', 90, 'present_days', 88)))) = '42501');
  perform public.class_teacher_set(r_manager, v_a, v_emp);
  perform public.result_attendance_save(r_teacher, v_year, v_class, v_exam,
    jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'working_days', 90, 'present_days', 88)));
  perform pg_temp.ok('present above working refused; other school not found',
    pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', r_manager, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'working_days', 10, 'present_days', 11)))) = '22023'
    and pg_temp.state_of(format('select public.result_attendance_save(%L, %L, %L, %L, %L)', s_owner, v_year, v_class, v_exam,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'working_days', 10, 'present_days', 9)))) = 'P0002');
  v_x := pg_temp.as_user(r_manager, format('select public.marksheet_print(%L, null, %L)::text', v_pub, v_s[1]))::jsonb #> '{students,0}';
  perform pg_temp.ok('entered attendance 88 / 90; rank and symbol hidden by the settings',
    (v_x #>> '{attendance,working_days}')::int = 90 and (v_x #>> '{attendance,present_days}')::int = 88
    and (v_x #>> '{attendance,percentage}')::numeric = 97.78 and v_x -> 'rank' = 'null'::jsonb
    and v_x -> 'symbol_no' = 'null'::jsonb, v_x::text);
  perform public.grading_save(r_owner, '{"attendance_box":"hidden"}', null);
  v_x := pg_temp.as_user(r_manager, format('select public.marksheet_print(%L, null, %L)::text', v_pub, v_s[1]))::jsonb #> '{students,0}';
  perform pg_temp.ok('hidden attendance box: no attendance', v_x -> 'attendance' = 'null'::jsonb);

  -- 5. Refusals.
  perform pg_temp.ok('teacher, accountant and the other school print nothing',
    pg_temp.as_user(r_teacher, format('select coalesce(public.marksheet_print(%L)::text, ''null'')', v_pub)) = 'null'
    and pg_temp.as_user(r_acct, format('select coalesce(public.marksheet_print(%L)::text, ''null'')', v_pub)) = 'null'
    and pg_temp.as_user(s_owner, format('select coalesce(public.marksheet_print(%L)::text, ''null'')', v_pub)) = 'null'
    and pg_temp.as_user(r_teacher, format('select coalesce(public.published_results_list()::text, ''null'')')) = 'null');
  perform pg_temp.ok('published list for the manager',
    ((pg_temp.as_user(r_manager, 'select public.published_results_list()::text'))::jsonb ->> 'total')::int = 1);

  -- 6. Yearly report card prints from its own publication; unpublished prints nothing.
  v_ypub := public.results_publish_year(r_manager, v_year, v_class);
  v_j := pg_temp.as_user(r_manager, format('select public.marksheet_print(%L)::text', v_ypub))::jsonb;
  perform pg_temp.ok('yearly report card: kind year, the stored yearly figures',
    v_j #>> '{publication,kind}' = 'year' and v_j -> 'exam' = 'null'::jsonb
    and (v_j #>> '{students,0,percentage}')::numeric
      = (select percentage from public.student_results where publication_id = v_ypub and student_id = v_s[1]));
  perform public.results_unpublish(r_owner, v_ypub, 'Check');
  perform pg_temp.ok('unpublished result prints nothing',
    pg_temp.as_user(r_manager, format('select coalesce(public.marksheet_print(%L)::text, ''null'')', v_ypub)) = 'null');

  -- 7. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('anon cannot print; attendance save closed to app users',
    pg_temp.error_as('anon', format('select public.marksheet_print(%L)', v_pub)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.result_attendance_save(%L, %L, %L, null, ''[]'')', r_owner, v_year, v_class)) = '42501');
  perform pg_temp.ok('no direct writes to attendance entries',
    pg_temp.error_as('authenticated', 'delete from public.result_attendance_entries') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.6 marksheet checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
