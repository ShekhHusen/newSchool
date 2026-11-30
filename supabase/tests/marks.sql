-- T3.4 checks: marks entry scope (Teacher own subject only, O/M any), exam must be Open,
-- absent flag separate from 0, 0..full with 2 decimals, idempotent batches and conflicts,
-- submit/lock/unlock, Owner correction with reason, frozen Marks Setup, reads, offline pack,
-- cross-school refusals and grants. Own schools and ids only. Rolled back.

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
  ('e3400000-0000-0000-0000-000000000001', 'owner@g34.test'),
  ('e3400000-0000-0000-0000-000000000002', 'manager@g34.test'),
  ('e3400000-0000-0000-0000-000000000003', 'acct@g34.test'),
  ('e3400000-0000-0000-0000-000000000004', 'teacher@g34.test'),
  ('e3400000-0000-0000-0000-000000000009', 'owner@g34s.test');
insert into public.schools (id, name) values
  ('e3411111-0000-0000-0000-000000000000', 'Marks Test School R'),
  ('e3422222-0000-0000-0000-000000000000', 'Marks Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3400000-0000-0000-0000-000000000001', 'e3411111-0000-0000-0000-000000000000', 'X Owner', 'zowner'),
  ('e3400000-0000-0000-0000-000000000002', 'e3411111-0000-0000-0000-000000000000', 'X Manager', 'zmanager'),
  ('e3400000-0000-0000-0000-000000000003', 'e3411111-0000-0000-0000-000000000000', 'X Acct', 'zacct'),
  ('e3400000-0000-0000-0000-000000000004', 'e3411111-0000-0000-0000-000000000000', 'X Teacher', 'zteacher'),
  ('e3400000-0000-0000-0000-000000000009', 'e3422222-0000-0000-0000-000000000000', 'XS Owner', 'zsowner');
insert into public.user_roles (school_id, user_id, role) values
  ('e3411111-0000-0000-0000-000000000000', 'e3400000-0000-0000-0000-000000000001', 'owner'),
  ('e3411111-0000-0000-0000-000000000000', 'e3400000-0000-0000-0000-000000000002', 'manager'),
  ('e3411111-0000-0000-0000-000000000000', 'e3400000-0000-0000-0000-000000000003', 'accountant'),
  ('e3411111-0000-0000-0000-000000000000', 'e3400000-0000-0000-0000-000000000004', 'teacher'),
  ('e3422222-0000-0000-0000-000000000000', 'e3400000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3411111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3400000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3400000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3400000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3400000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3400000-0000-0000-0000-000000000009';
  v_year uuid;
  v_start date;
  v_class uuid;
  v_a uuid;
  v_emp uuid;
  v_math uuid;
  v_sci uuid;
  v_exam uuid;
  v_es_math uuid;
  v_es_sci uuid;
  v_s uuid[] := '{}';
  v_id uuid;
  v_batch uuid := 'e34b0000-0000-0000-0000-000000000001';
  v_j jsonb;
  v_rows jsonb;
  i integer;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  v_emp := public.employee_save(r_manager, null, '{"code":"G34-T","full_name":"Fake Math Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G34 Class 8","display_order":8}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"G34 Mathematics","code":"G34MTH",
    "theory_full_marks":75,"theory_pass_marks":27,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  v_sci := public.academic_save(r_owner, 'subjects', null, '{"name":"G34 Science","code":"G34SCI",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":4}');
  perform public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_sci));
  for i in 1..3 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
    values (r_school, 'G34-' || i, v_start, v_class, v_a, (array['Asha Fake', 'Bimal Fake', 'Chandra Fake'])[i])
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;
  perform public.roll_auto_assign(r_owner, v_year, v_class, v_a);
  v_exam := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 30,
    'end_date', v_start + 35));
  select s.id into v_es_math from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
  where s.exam_id = v_exam and cs.subject_id = v_math;
  select s.id into v_es_sci from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
  where s.exam_id = v_exam and cs.subject_id = v_sci;
  v_rows := jsonb_build_array(
    jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 70.5),
    jsonb_build_object('student_id', v_s[1], 'component', 'practical', 'marks', 25),
    jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', 0),
    jsonb_build_object('student_id', v_s[2], 'component', 'practical', 'marks', 10));

  -- 1. Draft exam: no entry.
  perform pg_temp.ok('marks refused while the exam is a draft',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a, v_rows)) = '23514');
  perform public.exam_set_status(r_owner, v_exam, 'open');

  -- 2. Scope: Teacher own subject OK, other subject 42501; Accountant 42501; other school P0002.
  v_j := public.marks_save(r_teacher, v_batch, v_es_math, v_a, v_rows, null, '198.51.100.70');
  perform pg_temp.ok('teacher saves marks of the own subject',
    (v_j ->> 'applied')::int = 4
    and (select marks from public.marks where exam_subject_id = v_es_math and student_id = v_s[1] and component = 'theory') = 70.5, v_j::text);
  perform pg_temp.ok('save audited with the changes',
    exists (select 1 from public.audit_logs where school_id = r_school and table_name = 'marks' and user_id = r_teacher
            and record_id = v_es_math::text and ip = '198.51.100.70' and jsonb_array_length(after -> 'changes') = 4));
  perform pg_temp.ok('teacher cannot enter another subject (42501)',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_sci, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 50)))) = '42501');
  perform pg_temp.ok('accountant cannot enter marks',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_acct, v_es_math, v_a, v_rows)) = '42501');
  perform pg_temp.ok('other school blocked (not found)',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', s_owner, v_es_math, v_a, v_rows)) = 'P0002');
  perform public.marks_save(r_manager, gen_random_uuid(), v_es_sci, v_a,
    jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 88)));
  perform pg_temp.ok('manager enters any subject',
    (select marks from public.marks where exam_subject_id = v_es_sci and student_id = v_s[1]) = 88);

  -- 3. Idempotent batch; batch id of another user refused.
  v_j := public.marks_save(r_teacher, v_batch, v_es_math, v_a, v_rows);
  perform pg_temp.ok('repeated batch returns the first answer and changes nothing',
    (v_j ->> 'duplicate')::boolean and (v_j ->> 'applied')::int = 4
    and (select count(*) from public.marks where exam_subject_id = v_es_math) = 4);
  perform pg_temp.ok('same batch id from another user refused',
    pg_temp.state_of(format('select public.marks_save(%L, %L, %L, %L, %L)', r_manager, v_batch, v_es_math, v_a, v_rows)) = '23505');
  v_j := public.marks_save(r_teacher, gen_random_uuid(), v_es_math, v_a, v_rows);
  perform pg_temp.ok('same values in a new batch: all unchanged',
    (v_j ->> 'applied')::int = 0 and (v_j ->> 'unchanged')::int = 4);

  -- 4. Absent is a flag, not 0; validation of the range and decimals.
  perform public.marks_save(r_teacher, gen_random_uuid(), v_es_math, v_a, jsonb_build_array(
    jsonb_build_object('student_id', v_s[3], 'component', 'theory', 'absent', true),
    jsonb_build_object('student_id', v_s[3], 'component', 'practical', 'absent', true)));
  perform pg_temp.ok('absent stored as the flag with no marks; a 0 stays a 0',
    (select absent and marks is null from public.marks where exam_subject_id = v_es_math and student_id = v_s[3] and component = 'theory')
    and (select not absent and marks = 0 from public.marks where exam_subject_id = v_es_math and student_id = v_s[2] and component = 'theory'));
  perform pg_temp.ok('absent with marks refused',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[3], 'component', 'theory', 'marks', 5, 'absent', true)))) = '22023');
  perform pg_temp.ok('above full marks refused (practical full 25)',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'practical', 'marks', 25.5)))) = '22023');
  perform pg_temp.ok('negative and 3 decimals refused',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', -1)))) = '22023'
    and pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 10.125)))) = '22023');
  perform pg_temp.ok('unknown component and a student of another class refused',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'internal', 'marks', 1)))) = '22023'
    and pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', gen_random_uuid(), 'component', 'theory', 'marks', 1)))) = '22023');
  perform pg_temp.ok('one bad row refuses the whole batch',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 60),
                        jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', 99)))) = '22023'
    and (select marks from public.marks where exam_subject_id = v_es_math and student_id = v_s[1] and component = 'theory') = 70.5);

  -- 5. Offline conflict: the Manager changed it after the teacher typed offline.
  perform public.marks_save(r_manager, gen_random_uuid(), v_es_math, v_a,
    jsonb_build_array(jsonb_build_object('student_id', v_s[2], 'component', 'practical', 'marks', 12)));
  v_j := public.marks_save(r_teacher, gen_random_uuid(), v_es_math, v_a, jsonb_build_array(jsonb_build_object(
    'student_id', v_s[2], 'component', 'practical', 'marks', 11, 'client_marked_at', now() - interval '1 hour')));
  perform pg_temp.ok('older offline value skipped as a conflict; the Manager''s value stays',
    jsonb_array_length(v_j -> 'conflicts') = 1
    and (select marks from public.marks where exam_subject_id = v_es_math and student_id = v_s[2] and component = 'practical') = 12, v_j::text);

  -- 6. Setup frozen once marks exist (full marks); pass marks may still change.
  perform pg_temp.ok('full marks cannot change once marks exist',
    pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, null, %L)', r_owner, v_es_math,
      '[{"component":"theory","full_marks":80,"pass_marks":27},{"component":"practical","full_marks":25,"pass_marks":10}]')) = '23514');
  perform pg_temp.ok('pass marks can still change',
    pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, null, %L)', r_owner, v_es_math,
      '[{"component":"theory","full_marks":75,"pass_marks":30},{"component":"practical","full_marks":25,"pass_marks":10}]')) = 'none');

  -- 7. Reads: teacher sees the own sheet only; paged; accountant and other school nothing.
  v_j := pg_temp.as_user(r_teacher, format('select public.marks_sheet(%L, %L, 0, 2)::text', v_es_math, v_a))::jsonb;
  perform pg_temp.ok('teacher reads the own sheet, paged, with components and marks',
    (v_j ->> 'total')::int = 3 and jsonb_array_length(v_j -> 'rows') = 2 and (v_j ->> 'empty')::int = 0
    and v_j #>> '{rows,0,full_name}' = 'Asha Fake' and v_j #>> '{rows,0,marks,theory,marks}' = '70.50'
    and jsonb_array_length(v_j -> 'components') = 2 and v_j ->> 'status' = 'open', v_j::text);
  perform pg_temp.ok('teacher gets nothing for another subject; accountant and other school nothing',
    pg_temp.as_user(r_teacher, format('select coalesce(public.marks_sheet(%L, %L)::text, ''null'')', v_es_sci, v_a)) = 'null'
    and pg_temp.as_user(r_acct, format('select coalesce(public.marks_sheet(%L, %L)::text, ''null'')', v_es_math, v_a)) = 'null'
    and pg_temp.as_user(s_owner, format('select coalesce(public.marks_sheet(%L, %L)::text, ''null'')', v_es_math, v_a)) = 'null');
  v_j := pg_temp.as_user(r_teacher, 'select public.my_marks_assignments(0, 50)::text')::jsonb;
  perform pg_temp.ok('teacher assignments: only the own subject of the open exam',
    (select count(*) from jsonb_array_elements(v_j -> 'rows') r where r ->> 'exam_subject_id' = v_es_math::text) = 1
    and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'exam_subject_id' = v_es_sci::text), v_j::text);
  perform pg_temp.ok('teacher cannot read marks rows directly',
    pg_temp.as_user(r_teacher, 'select count(*)::text from public.marks') = '0');
  v_j := pg_temp.as_user(r_teacher, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('offline pack carries the subject teacher''s exam subject with students',
    (select count(*) from jsonb_array_elements(v_j -> 'marks') m where m ->> 'exam_subject_id' = v_es_math::text) = 1
    and not exists (select 1 from jsonb_array_elements(v_j -> 'marks') m where m ->> 'exam_subject_id' = v_es_sci::text)
    and (select jsonb_array_length(m #> '{sections,0,students}') from jsonb_array_elements(v_j -> 'marks') m
         where m ->> 'exam_subject_id' = v_es_math::text) = 3
    and jsonb_array_length(v_j -> 'sections') = 0, v_j::text);

  -- 8. Submit (complete only) locks; Owner corrects with a reason; O/M unlock with a reason.
  perform pg_temp.ok('incomplete science sheet cannot be submitted',
    pg_temp.state_of(format('select public.marks_submit(%L, %L, %L)', r_manager, v_es_sci, v_a)) = '23514');
  perform pg_temp.ok('teacher cannot submit another subject',
    pg_temp.state_of(format('select public.marks_submit(%L, %L, %L)', r_teacher, v_es_sci, v_a)) = '42501');
  perform public.marks_submit(r_teacher, v_es_math, v_a);
  perform pg_temp.ok('submitted and audited',
    public.marks_sheet_status(v_es_math, v_a) = 'submitted'
    and exists (select 1 from public.audit_logs where table_name = 'marks_sheets' and action = 'submit' and user_id = r_teacher));
  perform pg_temp.ok('locked: teacher and manager cannot change',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 71)))) = '23514'
    and pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L, ''typo'')', r_manager, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 71)))) = '23514');
  perform pg_temp.ok('owner correction needs a reason',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_owner, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 71)))) = '22023');
  perform public.marks_save(r_owner, gen_random_uuid(), v_es_math, v_a,
    jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 71)), 'Re-checked paper');
  perform pg_temp.ok('owner corrected a locked mark; audit action correct with the reason',
    (select marks from public.marks where exam_subject_id = v_es_math and student_id = v_s[1] and component = 'theory') = 71
    and exists (select 1 from public.audit_logs where table_name = 'marks' and action = 'correct' and user_id = r_owner
                and after ->> 'reason' = 'Re-checked paper'));
  perform pg_temp.ok('teacher cannot unlock; manager needs a reason',
    pg_temp.state_of(format('select public.marks_unlock(%L, %L, %L, ''please'')', r_teacher, v_es_math, v_a)) = '42501'
    and pg_temp.state_of(format('select public.marks_unlock(%L, %L, %L, '''')', r_manager, v_es_math, v_a)) = '22023');
  perform public.marks_unlock(r_manager, v_es_math, v_a, 'Teacher asked to fix roll 2');
  perform pg_temp.ok('unlocked: teacher can edit again',
    public.marks_sheet_status(v_es_math, v_a) = 'open'
    and pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_teacher, v_es_math, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', 1)))) = 'none');

  -- 9. Clearing an entry; exam back to draft blocks entry again.
  perform public.marks_save(r_teacher, gen_random_uuid(), v_es_math, v_a,
    jsonb_build_array(jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', null)));
  perform pg_temp.ok('empty value clears the entry',
    not exists (select 1 from public.marks where exam_subject_id = v_es_math and student_id = v_s[2] and component = 'theory'));
  perform public.exam_set_status(r_owner, v_exam, 'draft');
  perform pg_temp.ok('exam back to draft: entry blocked again',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L)', r_owner, v_es_math, v_a, v_rows)) = '23514');

  -- 10. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('write functions closed to app users',
    pg_temp.error_as('authenticated', format('select public.marks_save(%L, gen_random_uuid(), %L, %L, ''[]'')', r_owner, v_es_math, v_a)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.marks_submit(%L, %L, %L)', r_owner, v_es_math, v_a)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.marks_unlock(%L, %L, %L, ''x y'')', r_owner, v_es_math, v_a)) = '42501');
  perform pg_temp.ok('no direct writes to marks; batches closed',
    pg_temp.error_as('authenticated', 'update public.marks set marks = 0') = '42501'
    and pg_temp.error_as('authenticated', 'select count(*) from public.marks_sync_batches') = '42501');
  perform pg_temp.ok('anon cannot read a sheet',
    pg_temp.error_as('anon', format('select public.marks_sheet(%L)', v_es_math)) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.4 marks entry checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
