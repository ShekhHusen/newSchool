-- T3.10 full-cycle rehearsal on fake data: grading settings, exam, roll and symbol numbers,
-- marks by the subject teacher, submit, verify, publish, marksheet print, character
-- certificate and TC with dues, year-end preview, closed-year correction, the calendar
-- check, Estd. on the school. Own ids only. Rolled back.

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
  ('e3f00000-0000-0000-0000-000000000001', 'owner@g3f.test'),
  ('e3f00000-0000-0000-0000-000000000002', 'manager@g3f.test'),
  ('e3f00000-0000-0000-0000-000000000003', 'acct@g3f.test'),
  ('e3f00000-0000-0000-0000-000000000004', 'teacher@g3f.test'),
  ('e3f00000-0000-0000-0000-000000000009', 'owner@g3fs.test');
insert into public.schools (id, name) values
  ('e3f11111-0000-0000-0000-000000000000', 'Rehearsal School R'),
  ('e3f22222-0000-0000-0000-000000000000', 'Rehearsal School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3f00000-0000-0000-0000-000000000001', 'e3f11111-0000-0000-0000-000000000000', 'X Owner', 'oe3f'),
  ('e3f00000-0000-0000-0000-000000000002', 'e3f11111-0000-0000-0000-000000000000', 'X Manager', 'me3f'),
  ('e3f00000-0000-0000-0000-000000000003', 'e3f11111-0000-0000-0000-000000000000', 'X Acct', 'ae3f'),
  ('e3f00000-0000-0000-0000-000000000004', 'e3f11111-0000-0000-0000-000000000000', 'X Teacher', 'te3f'),
  ('e3f00000-0000-0000-0000-000000000009', 'e3f22222-0000-0000-0000-000000000000', 'XS Owner', 'se3f');
insert into public.user_roles (school_id, user_id, role) values
  ('e3f11111-0000-0000-0000-000000000000', 'e3f00000-0000-0000-0000-000000000001', 'owner'),
  ('e3f11111-0000-0000-0000-000000000000', 'e3f00000-0000-0000-0000-000000000002', 'manager'),
  ('e3f11111-0000-0000-0000-000000000000', 'e3f00000-0000-0000-0000-000000000003', 'accountant'),
  ('e3f11111-0000-0000-0000-000000000000', 'e3f00000-0000-0000-0000-000000000004', 'teacher'),
  ('e3f22222-0000-0000-0000-000000000000', 'e3f00000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3f11111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3f00000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3f00000-0000-0000-0000-000000000002';
  r_teacher constant uuid := 'e3f00000-0000-0000-0000-000000000004';
  v_year uuid;
  v_start date;
  v_fy uuid;
  v_prev uuid;
  p public.fiscal_years;
  v_emp uuid;
  v_class uuid;
  v_sec uuid;
  v_sub uuid;
  v_s uuid[] := '{}';
  v_id uuid;
  v_exam uuid;
  v_es uuid;
  v_pub uuid;
  v_ypub uuid;
  v_cert uuid;
  v_recv uuid;
  v_income uuid;
  v_a1 uuid;
  v_a2 uuid;
  v_old uuid;
  v_j jsonb;
  k integer;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  perform public.save_school_profile(r_owner, '{"established_year":"2045","address":"Fake Road 9"}');
  perform pg_temp.ok('1. Estd. saved on the school profile (4 digits only)',
    (select established_year from public.schools where id = r_school) = '2045'
    and pg_temp.state_of(format('select public.save_school_profile(%L, ''{"established_year":"20x5"}'')', r_owner)) = '23514');

  -- 2. Grading and structure.
  perform public.grading_save(r_owner, '{"rank_scope":"class","yearly_mode":"weighted"}', public.grading_default_bands());
  v_emp := public.employee_save(r_manager, null, '{"code":"G3F-T","full_name":"Fake Rehearsal Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G3F Class 7","display_order":7,"class_code":"07"}');
  v_sec := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_sub := public.academic_save(r_owner, 'subjects', null, '{"name":"G3F Science","code":"G3FSCI",
    "theory_full_marks":75,"theory_pass_marks":30,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  perform public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_sub, 'teacher_employee_id', v_emp));
  for k in 1..2 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
    values (r_school, 'G3F-' || k, v_start, v_class, v_sec, (array['Asha Rehearsal', 'Bimal Rehearsal'])[k])
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;
  perform public.roll_auto_assign(r_manager, v_year, v_class, v_sec);

  -- 3. Exam, symbols, open.
  v_exam := public.exam_save(r_manager, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 20,
    'end_date', v_start + 25, 'weightage', 100));
  perform public.symbol_pattern_save(r_manager, '[{"type":"class_code"},{"type":"roll","digits":3}]');
  perform public.symbols_generate(r_manager, v_exam, 'missing');
  perform public.exam_set_status(r_manager, v_exam, 'open');
  select id into v_es from public.exam_subjects where exam_id = v_exam;
  perform pg_temp.ok('3. exam open with symbol numbers 07001, 07002',
    (select string_agg(symbol_no, ',' order by symbol_no) from public.exam_symbols where exam_id = v_exam) = '07001,07002');

  -- 4. Marks by the subject teacher, submit, verify, publish.
  perform public.marks_save(r_teacher, gen_random_uuid(), v_es, v_sec, jsonb_build_array(
    jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 70.5),
    jsonb_build_object('student_id', v_s[1], 'component', 'practical', 'marks', 24),
    jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'marks', 25),
    jsonb_build_object('student_id', v_s[2], 'component', 'practical', 'marks', 20)));
  perform public.marks_submit(r_teacher, v_es, v_sec);
  perform public.marks_verify(r_manager, v_es, v_sec);
  v_pub := public.results_publish_exam(r_manager, v_exam);
  perform pg_temp.ok('4. published: 94.5 PASS rank 1; theory 25 < 30 = FAIL',
    (select data ->> 'total' || '|' || result || '|' || rank from public.student_results where publication_id = v_pub and student_id = v_s[1]) = '94.50|PASS|1'
    and (select result from public.student_results where publication_id = v_pub and student_id = v_s[2]) = 'FAIL');

  -- 5. Marksheet print (Manager) and audit.
  v_j := pg_temp.as_user(r_manager, format('select public.marksheet_print(%L)::text', v_pub))::jsonb;
  perform pg_temp.ok('5. marksheet print: 2 students, symbol, stored grade, print audited',
    (v_j ->> 'total')::int = 2 and v_j #>> '{students,0,symbol_no}' = '07001' and v_j #>> '{students,0,grade}' is not null
    and exists (select 1 from public.audit_logs where school_id = r_school and action = 'print' and record_id = v_pub::text));

  -- 6. Certificates: character, then TC refused with dues unless "issue anyway".
  v_cert := public.certificate_issue_character(r_manager, v_s[1], public.kathmandu_today());
  perform pg_temp.ok('6a. character certificate numbered',
    (select certificate_no from public.certificates where id = v_cert) is not null);
  select id into v_recv from public.accounts where school_id = r_school and system_key = 'student_receivable';
  select id into v_income from public.accounts where school_id = r_school and system_key = 'fee_income';
  perform public.post_journal(r_school, r_owner, public.kathmandu_today(), 'Fake fee due', 'manual', null,
    jsonb_build_array(jsonb_build_object('account_id', v_recv, 'debit_paisa', 250000, 'party_type', 'student', 'party_id', v_s[2]),
                      jsonb_build_object('account_id', v_income, 'credit_paisa', 250000)));
  perform pg_temp.ok('6b. TC form shows the dues (Rs. 2,500); teacher gets nothing',
    (pg_temp.as_user(r_manager, format('select public.tc_dues(%L)::text', v_s[2])))::bigint = 250000
    and pg_temp.as_user(r_teacher, format('select coalesce(public.tc_dues(%L)::text, ''null'')', v_s[2])) = 'null');
  perform pg_temp.ok('6c. TC with dues refused without "issue anyway"',
    pg_temp.state_of(format('select public.certificate_issue_tc(%L, %L, %L, %L, ''Family moved'', ''G3F-2'')',
      r_owner, v_s[2], public.kathmandu_today(), public.kathmandu_today())) = '23514');
  v_cert := public.certificate_issue_tc(r_owner, v_s[2], public.kathmandu_today(), public.kathmandu_today(),
    'Family moved', 'G3F-2', null, true);
  perform pg_temp.ok('6d. TC issued anyway: student inactive, audit keeps the dues',
    (select status from public.students where id = v_s[2]) = 'inactive'
    and exists (select 1 from public.audit_logs where record_id = v_cert::text and action = 'issue'
                and (after ->> 'issued_with_dues')::boolean and (after ->> 'dues_outstanding_paisa')::bigint = 250000));

  -- 7. Yearly result and year-end preview (the calendar check finds the missing next BS year).
  v_ypub := public.results_publish_year(r_manager, v_year, v_class);
  v_fy := public.fiscal_year_for(r_school, public.kathmandu_today());
  v_j := pg_temp.as_user(r_manager, format('select public.year_end_preview(%L)::text', v_fy))::jsonb;
  perform pg_temp.ok('7. year-end preview: 5 checks incl. the BS calendar; plan for 1 active student',
    jsonb_array_length(v_j #> '{readiness,checks}') = 5
    and exists (select 1 from jsonb_array_elements(v_j #> '{readiness,checks}') c where c ->> 'key' = 'calendar')
    and (v_j ->> 'total')::int = 1, v_j::text);
  perform pg_temp.ok('7b. the calendar check matches the BS table',
    (select (c ->> 'ok')::boolean from jsonb_array_elements(v_j #> '{readiness,checks}') c where c ->> 'key' = 'calendar')
      = exists (select 1 from public.bs_years b where b.start_date = (select end_date + 1 from public.fiscal_years where id = v_fy)
                and b.month_days is not null));

  -- 8. Closed-year correction.
  v_prev := public.fiscal_year_for(r_school, public.kathmandu_today() - 400);
  select * into p from public.fiscal_years where id = v_prev;
  select id into v_a1 from public.accounts a where a.school_id = r_school and public.is_plain_account(r_school, a.id)
    and not public.is_cash_bank_account(a.id) order by code limit 1;
  select id into v_a2 from public.accounts a where a.school_id = r_school and public.is_plain_account(r_school, a.id)
    and not public.is_cash_bank_account(a.id) and a.id <> v_a1 order by code limit 1;
  v_old := public.post_journal(r_school, r_owner, p.end_date - 2, 'Fake old entry', 'manual', null,
    jsonb_build_array(jsonb_build_object('account_id', v_a1, 'debit_paisa', 900), jsonb_build_object('account_id', v_a2, 'credit_paisa', 900)),
    null, 'Late bill');
  update public.fiscal_years set status = 'closed' where id = v_prev;
  perform public.correct_closed_entry(r_owner, v_old, 'Wrong head last year', null, 'rehearsal-key-1');
  perform pg_temp.ok('8. closed-year entry corrected in the open year; trial balance balanced',
    exists (select 1 from public.journal_entries where adjustment_of = v_old and fiscal_year_id = v_fy)
    and (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = r_school));
end;
$$;

-- 9. The BS calendar must reach at least 60 days past today (add the next year in time).
do $$
begin
  perform pg_temp.ok('9. BS calendar covers today + 60 days (add the next BS year before then)',
    (select max(end_date) from public.bs_years where month_days is not null) >= public.kathmandu_today() + 60);
end;
$$;

do $$
begin
  raise notice 'T3.10 rehearsal checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
