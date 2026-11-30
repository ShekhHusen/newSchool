-- T3.2 checks: exams (terminals 1-4, final, class tests) with dates and weightage, Marks
-- Setup copied from the class subjects and edited per exam (full and pass marks per
-- component, credit hours, paper date), class code, symbol number pattern, paging,
-- audit and the role matrix (O/M change; A/T cannot). Uses its own schools and ids only,
-- so it passes on a database with real data. Pass = no error. Rolled back.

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
  ('e3200000-0000-0000-0000-000000000001', 'owner@g32.test'),
  ('e3200000-0000-0000-0000-000000000002', 'manager@g32.test'),
  ('e3200000-0000-0000-0000-000000000003', 'acct@g32.test'),
  ('e3200000-0000-0000-0000-000000000004', 'teacher@g32.test'),
  ('e3200000-0000-0000-0000-000000000009', 'owner@g32s.test');
insert into public.schools (id, name) values
  ('e3211111-0000-0000-0000-000000000000', 'Exams Test School R'),
  ('e3222222-0000-0000-0000-000000000000', 'Exams Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3200000-0000-0000-0000-000000000001', 'e3211111-0000-0000-0000-000000000000', 'X Owner', 'xowner'),
  ('e3200000-0000-0000-0000-000000000002', 'e3211111-0000-0000-0000-000000000000', 'X Manager', 'xmanager'),
  ('e3200000-0000-0000-0000-000000000003', 'e3211111-0000-0000-0000-000000000000', 'X Acct', 'xacct'),
  ('e3200000-0000-0000-0000-000000000004', 'e3211111-0000-0000-0000-000000000000', 'X Teacher', 'xteacher'),
  ('e3200000-0000-0000-0000-000000000009', 'e3222222-0000-0000-0000-000000000000', 'XS Owner', 'xsowner');
insert into public.user_roles (school_id, user_id, role) values
  ('e3211111-0000-0000-0000-000000000000', 'e3200000-0000-0000-0000-000000000001', 'owner'),
  ('e3211111-0000-0000-0000-000000000000', 'e3200000-0000-0000-0000-000000000002', 'manager'),
  ('e3211111-0000-0000-0000-000000000000', 'e3200000-0000-0000-0000-000000000003', 'accountant'),
  ('e3211111-0000-0000-0000-000000000000', 'e3200000-0000-0000-0000-000000000004', 'teacher'),
  ('e3222222-0000-0000-0000-000000000000', 'e3200000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3211111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3200000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3200000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3200000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3200000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3200000-0000-0000-0000-000000000009';
  v_year uuid;
  v_start date;
  v_end date;
  v_class uuid;
  v_eng uuid;
  v_sci uuid;
  v_art uuid;
  v_cs_sci uuid;
  v_exam uuid;
  v_t1 uuid;
  v_es_sci uuid;
  v_j jsonb;
  v_role uuid;
  v_n integer;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date, end_date into v_start, v_end from public.academic_years where id = v_year;

  -- 1. Class with a code and three subjects (Science has theory + practical).
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G32 Class 5","display_order":5,"class_code":"05"}');
  perform pg_temp.ok('class code saved',
    (select class_code from public.classes where id = v_class) = '05');
  perform pg_temp.ok('class code must be 2 digits',
    pg_temp.state_of(format('select public.academic_save(%L, ''classes'', %L, ''{"class_code":"5"}'')', r_owner, v_class)) = '22023');
  perform pg_temp.ok('class code unique in the school',
    pg_temp.state_of(format('select public.academic_save(%L, ''classes'', null, ''{"name":"G32 Class 6","display_order":6,"class_code":"05"}'')', r_owner)) = '23505');
  v_eng := public.academic_save(r_owner, 'subjects', null, '{"name":"G32 English","code":"G32ENG",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":5}');
  v_sci := public.academic_save(r_owner, 'subjects', null, '{"name":"G32 Science","code":"G32SCI",
    "theory_full_marks":75,"theory_pass_marks":27,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  v_art := public.academic_save(r_owner, 'subjects', null, '{"name":"G32 Art","code":"G32ART","credit_hours":2}');
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_eng));
  v_cs_sci := public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_sci));
  perform public.class_subject_marks_save(r_owner, v_cs_sci, 4.5,
    '[{"component":"theory","full_marks":75,"pass_marks":27},{"component":"practical","full_marks":25,"pass_marks":10}]');

  -- 2. Manager creates Terminal 1 and Terminal 2 with weightage; subjects copied in.
  v_t1 := public.exam_save(r_manager, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 20,
    'end_date', v_start + 25, 'weightage', 25));
  v_exam := public.exam_save(r_manager, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 2, 'name', 'Second Terminal', 'start_date', v_start + 100,
    'end_date', v_start + 106, 'weightage', 25), '198.51.100.40');
  perform pg_temp.ok('Terminal 2 created as draft with its weightage',
    (select status || '|' || terminal_no || '|' || weightage from public.exams where id = v_exam) = 'draft|2|25.00');
  perform pg_temp.ok('exam creation audited',
    exists (select 1 from public.audit_logs where school_id = r_school and table_name = 'exams'
            and action = 'create' and record_id = v_exam::text and user_id = r_manager and ip = '198.51.100.40'));
  perform pg_temp.ok('class subjects copied into the exam (2 of 2)',
    (select count(*) from public.exam_subjects where exam_id = v_exam) = 2);
  select s.id into v_es_sci from public.exam_subjects s
  join public.class_subjects cs on cs.id = s.class_subject_id where s.exam_id = v_exam and cs.subject_id = v_sci;
  perform pg_temp.ok('components and credit hours copied from the class subject',
    (select credit_hours from public.exam_subjects where id = v_es_sci) = 4.5
    and (select string_agg(component || ':' || full_marks || '/' || pass_marks, ',' order by component)
         from public.exam_subject_components where exam_subject_id = v_es_sci) = 'practical:25.00/10.00,theory:75.00/27.00');
  perform pg_temp.ok('English credit hours from the subject default',
    (select s.credit_hours from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
     where s.exam_id = v_exam and cs.subject_id = v_eng) = 5);

  -- 3. Rules on kinds, numbers, dates.
  perform pg_temp.ok('a second Terminal 2 for the class and year refused',
    pg_temp.state_of(format('select public.exam_save(%L, null, %L)', r_owner, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_class, 'kind', 'terminal', 'terminal_no', 2,
      'name', 'Terminal Two again', 'start_date', v_start + 110, 'end_date', v_start + 111))) = '23505');
  perform pg_temp.ok('terminal number 5 refused',
    pg_temp.state_of(format('select public.exam_save(%L, null, %L)', r_owner, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_class, 'kind', 'terminal', 'terminal_no', 5,
      'name', 'Fifth', 'start_date', v_start + 110, 'end_date', v_start + 111))) = '23514');
  perform pg_temp.ok('terminal without a number refused',
    pg_temp.state_of(format('select public.exam_save(%L, null, %L)', r_owner, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_class, 'kind', 'terminal',
      'name', 'No number', 'start_date', v_start + 110, 'end_date', v_start + 111))) = '22023');
  perform pg_temp.ok('dates outside the academic year refused',
    pg_temp.state_of(format('select public.exam_save(%L, null, %L)', r_owner, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_class, 'kind', 'class_test',
      'name', 'Late test', 'start_date', v_end, 'end_date', v_end + 1))) = '22023');
  perform pg_temp.ok('end before start refused',
    pg_temp.state_of(format('select public.exam_save(%L, null, %L)', r_owner, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_class, 'kind', 'class_test',
      'name', 'Backwards', 'start_date', v_start + 30, 'end_date', v_start + 29))) = '23514');
  perform public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'final', 'name', 'Final Exam', 'start_date', v_start + 300, 'end_date', v_start + 305, 'weightage', 50));
  perform pg_temp.ok('only one final per class and year',
    pg_temp.state_of(format('select public.exam_save(%L, null, %L)', r_owner, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_class, 'kind', 'final',
      'name', 'Final again', 'start_date', v_start + 310, 'end_date', v_start + 311))) = '23505');
  perform public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'class_test', 'name', 'Unit Test 1', 'start_date', v_start + 40, 'end_date', v_start + 40));
  perform public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'class_test', 'name', 'Unit Test 2', 'start_date', v_start + 60, 'end_date', v_start + 60,
    'terminal_no', 3));
  perform pg_temp.ok('class tests allowed many; a terminal number on a class test is dropped',
    (select count(*) from public.exams where class_id = v_class and kind = 'class_test') = 2
    and (select terminal_no from public.exams where class_id = v_class and name = 'Unit Test 2') is null);
  perform pg_temp.ok('weightage above 100 refused',
    pg_temp.state_of(format('select public.exam_save(%L, %L, ''{"weightage":101}'')', r_owner, v_exam)) = '23514');
  perform pg_temp.ok('class cannot change after create',
    pg_temp.state_of(format('select public.exam_save(%L, %L, %L)', r_owner, v_exam,
      jsonb_build_object('class_id', v_class))) = '22023');
  perform public.exam_save(r_owner, v_exam, '{"weightage":30,"name":"Second Terminal Exam"}');
  perform pg_temp.ok('edit changes name and weightage, audited with before and after',
    (select name || '|' || weightage from public.exams where id = v_exam) = 'Second Terminal Exam|30.00'
    and exists (select 1 from public.audit_logs where table_name = 'exams' and action = 'update'
                and record_id = v_exam::text and before ->> 'weightage' = '25.00' and after ->> 'weightage' = '30.00'));

  -- 4. Marks Setup per exam: pass marks change for this exam only.
  perform public.exam_subject_save(r_manager, v_es_sci, 4, v_start + 101,
    '[{"component":"theory","full_marks":75,"pass_marks":30},{"component":"practical","full_marks":25,"pass_marks":12.5}]',
    '198.51.100.41');
  perform pg_temp.ok('exam pass marks saved (theory 30, practical 12.5) with paper date and credit hours',
    (select string_agg(component || ':' || pass_marks, ',' order by component)
     from public.exam_subject_components where exam_subject_id = v_es_sci) = 'practical:12.50,theory:30.00'
    and (select credit_hours || '|' || (paper_date - v_start) from public.exam_subjects where id = v_es_sci) = '4.00|101');
  perform pg_temp.ok('class subject defaults unchanged (theory pass 27)',
    (select pass_marks from public.class_subject_components where class_subject_id = v_cs_sci and component = 'theory') = 27);
  perform pg_temp.ok('Terminal 1 keeps its own pass marks (theory 27)',
    (select k.pass_marks from public.exam_subject_components k join public.exam_subjects s on s.id = k.exam_subject_id
     join public.class_subjects cs on cs.id = s.class_subject_id
     where s.exam_id = v_t1 and cs.subject_id = v_sci and k.component = 'theory') = 27);
  perform pg_temp.ok('marks setup change audited',
    exists (select 1 from public.audit_logs where table_name = 'exam_subjects' and record_id = v_es_sci::text
            and user_id = r_manager and after #>> '{components,theory,1}' = '30.00'));
  perform pg_temp.ok('paper date outside the exam refused',
    pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, %L, %L)', r_owner, v_es_sci, v_start + 1,
      '[{"component":"theory","full_marks":75,"pass_marks":30}]')) = '22023');
  perform pg_temp.ok('pass above full refused in Marks Setup',
    pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, null, %L)', r_owner, v_es_sci,
      '[{"component":"theory","full_marks":75,"pass_marks":76}]')) = '22023');
  perform pg_temp.ok('switched-off extra component refused in Marks Setup',
    pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, null, %L)', r_owner, v_es_sci,
      '[{"component":"theory","full_marks":75,"pass_marks":30},{"component":"discipline","full_marks":5,"pass_marks":0}]')) = '22023');

  -- 5. Pages and sync: Manager reads (a Teacher only exams with an own subject, C5 /
  -- exams_visibility.sql); a subject added later is synced in; removal.
  perform pg_temp.ok('a teacher with no subject in these exams sees none (C5)',
    (pg_temp.as_user(r_teacher, format('select public.list_exams(%L, %L, null, 0, 2)::text', v_year, v_class))::jsonb ->> 'total')::int = 0);
  v_j := pg_temp.as_user(r_manager, format('select public.list_exams(%L, %L, null, 0, 2)::text', v_year, v_class))::jsonb;
  perform pg_temp.ok('list_exams paged: total 5, page of 2, newest first',
    (v_j ->> 'total')::int = 5 and jsonb_array_length(v_j -> 'rows') = 2
    and v_j #>> '{rows,0,name}' = 'Final Exam', v_j::text);
  v_j := pg_temp.as_user(r_manager, format('select public.list_exams(%L, %L, ''terminal'', 0, 50)::text', v_year, v_class))::jsonb;
  perform pg_temp.ok('list_exams filters by kind',
    (v_j ->> 'total')::int = 2 and (v_j #>> '{rows,0,subject_count}')::int = 2);
  v_j := pg_temp.as_user(r_owner, format('select public.exam_subjects_page(%L, 0, 1)::text', v_exam))::jsonb;
  perform pg_temp.ok('exam_subjects_page paged with components',
    (v_j ->> 'total')::int = 2 and jsonb_array_length(v_j -> 'rows') = 1
    and v_j #>> '{rows,0,subject_name}' = 'G32 English' and v_j #>> '{rows,0,components,0,component}' = 'theory', v_j::text);
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_art));
  v_j := pg_temp.as_user(r_owner, format('select public.exam_detail(%L)::text', v_exam))::jsonb;
  perform pg_temp.ok('exam detail: class code, weightage total of the year, one subject missing',
    v_j ->> 'class_code' = '05' and (v_j ->> 'year_weightage_total')::numeric = 105
    and (v_j ->> 'missing_subjects')::int = 1, v_j::text);
  v_n := public.exam_sync_subjects(r_owner, v_exam);
  perform pg_temp.ok('sync adds the missing subject once',
    v_n = 1 and public.exam_sync_subjects(r_owner, v_exam) = 0
    and (select count(*) from public.exam_subjects where exam_id = v_exam) = 3);
  perform pg_temp.ok('a class subject used by an exam cannot be removed from the class',
    pg_temp.state_of(format('select public.academic_delete(%L, ''class_subjects'', %L)', r_owner, v_cs_sci)) = '23514');
  perform public.exam_subject_remove(r_owner, (select s.id from public.exam_subjects s
    join public.class_subjects cs on cs.id = s.class_subject_id where s.exam_id = v_exam and cs.subject_id = v_art));
  perform pg_temp.ok('subject removed from the exam setup',
    (select count(*) from public.exam_subjects where exam_id = v_exam) = 2);
  perform pg_temp.ok('other school sees no exams',
    (pg_temp.as_user(s_owner, format('select public.list_exams(%L, null, null, 0, 50)::text', v_year))::jsonb ->> 'total')::int = 0
    and pg_temp.as_user(s_owner, format('select coalesce(public.exam_detail(%L)::text, ''null'')', v_exam)) = 'null');
  perform pg_temp.ok('other school cannot edit the setup (not found)',
    pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, null, %L)', s_owner, v_es_sci,
      '[{"component":"theory","full_marks":75,"pass_marks":30}]')) = 'P0002');

  -- 6. Closed exam: setup frozen; draft only deletable.
  update public.exams set status = 'closed' where id = v_t1;
  perform pg_temp.ok('closed exam setup cannot change',
    pg_temp.state_of(format('select public.exam_save(%L, %L, ''{"weightage":10}'')', r_owner, v_t1)) = '23514'
    and pg_temp.state_of(format('select public.exam_delete(%L, %L)', r_owner, v_t1)) = '23514');
  perform public.exam_delete(r_owner, (select id from public.exams where class_id = v_class and name = 'Unit Test 1'));
  perform pg_temp.ok('draft exam deleted with its setup and audited',
    not exists (select 1 from public.exams where class_id = v_class and name = 'Unit Test 1')
    and exists (select 1 from public.audit_logs where school_id = r_school and table_name = 'exams' and action = 'delete'));
  perform pg_temp.ok('class with exams cannot be deleted',
    pg_temp.state_of(format('select public.academic_delete(%L, ''classes'', %L)', r_owner, v_class)) = '23514');

  -- 7. Symbol number pattern.
  v_j := public.grading_config_for(r_school) -> 'symbol_pattern';
  perform pg_temp.ok('default symbol pattern: year, month, day, class code, roll(3)',
    v_j = '[{"type":"year"},{"type":"month"},{"type":"day"},{"type":"class_code"},{"type":"roll","digits":3}]'::jsonb);
  perform public.symbol_pattern_save(r_manager, '[{"type":"text","value":"S-"},{"type":"year"},{"type":"serial","digits":4}]');
  perform pg_temp.ok('manager saves a pattern; audited',
    public.grading_config_for(r_school) #>> '{symbol_pattern,0,value}' = 'S-'
    and exists (select 1 from public.audit_logs where school_id = r_school and table_name = 'symbol_pattern'));
  perform pg_temp.ok('pattern without roll or serial refused',
    pg_temp.state_of(format('select public.symbol_pattern_save(%L, ''[{"type":"year"}]'')', r_owner)) = '22023');
  perform pg_temp.ok('roll with 7 digits refused',
    pg_temp.state_of(format('select public.symbol_pattern_save(%L, ''[{"type":"roll","digits":7}]'')', r_owner)) = '22023');
  perform pg_temp.ok('unknown token or bad text refused',
    pg_temp.state_of(format('select public.symbol_pattern_save(%L, ''[{"type":"roll","digits":2},{"type":"name"}]'')', r_owner)) = '22023'
    and pg_temp.state_of(format('select public.symbol_pattern_save(%L, ''[{"type":"roll","digits":2},{"type":"text","value":"a b"}]'')', r_owner)) = '22023');

  -- 8. Role matrix: Accountant and Teacher cannot create exams or change Marks Setup.
  foreach v_role in array array[r_acct, r_teacher] loop
    perform pg_temp.ok('role ' || v_role || ' cannot create an exam',
      pg_temp.state_of(format('select public.exam_save(%L, null, %L)', v_role, jsonb_build_object(
        'academic_year_id', v_year, 'class_id', v_class, 'kind', 'terminal', 'terminal_no', 3,
        'name', 'Third', 'start_date', v_start + 200, 'end_date', v_start + 205))) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot edit an exam',
      pg_temp.state_of(format('select public.exam_save(%L, %L, ''{"weightage":1}'')', v_role, v_exam)) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot change Marks Setup',
      pg_temp.state_of(format('select public.exam_subject_save(%L, %L, 4, null, %L)', v_role, v_es_sci,
        '[{"component":"theory","full_marks":75,"pass_marks":1}]')) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot sync, remove or delete',
      pg_temp.state_of(format('select public.exam_sync_subjects(%L, %L)', v_role, v_exam)) = '42501'
      and pg_temp.state_of(format('select public.exam_subject_remove(%L, %L)', v_role, v_es_sci)) = '42501'
      and pg_temp.state_of(format('select public.exam_delete(%L, %L)', v_role, v_exam)) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot change the symbol pattern',
      pg_temp.state_of(format('select public.symbol_pattern_save(%L, ''[{"type":"roll","digits":2}]'')', v_role)) = '42501');
  end loop;
  perform pg_temp.ok('teacher pass marks attempt left the setup unchanged',
    (select pass_marks from public.exam_subject_components where exam_subject_id = v_es_sci and component = 'theory') = 30);

  -- 9. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('exam_save closed to app users',
    pg_temp.error_as('authenticated', format('select public.exam_save(%L, null, ''{}'')', r_owner)) = '42501');
  perform pg_temp.ok('exam_subject_save closed to app users',
    pg_temp.error_as('authenticated', format('select public.exam_subject_save(%L, %L, 1, null, ''[]'')', r_owner, v_es_sci)) = '42501');
  perform pg_temp.ok('no direct writes to exams or their components',
    pg_temp.error_as('authenticated', 'update public.exams set weightage = 0') = '42501'
    and pg_temp.error_as('authenticated', 'delete from public.exam_subject_components') = '42501');
  perform pg_temp.ok('anon cannot list exams',
    pg_temp.error_as('anon', 'select public.list_exams()') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.2 exams and marks setup checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
