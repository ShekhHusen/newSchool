-- C3 checks (D-121): the offline pack carries the saved marks of the subject teacher's own
-- open exam subjects as a read-only snapshot (marks and absent); never marks of a subject the
-- teacher does not teach; nothing for the Accountant, a Manager who teaches nothing, another
-- school or anon. Own ids only. Rolled back.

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
  ('e3c30000-0000-0000-0000-000000000001', 'owner@c3m.test'),
  ('e3c30000-0000-0000-0000-000000000002', 'manager@c3m.test'),
  ('e3c30000-0000-0000-0000-000000000003', 'acct@c3m.test'),
  ('e3c30000-0000-0000-0000-000000000004', 'teacher@c3m.test'),
  ('e3c30000-0000-0000-0000-000000000009', 'owner@c3ms.test');
insert into public.schools (id, name) values
  ('e3c31111-0000-0000-0000-000000000000', 'Marks Test School R'),
  ('e3c32222-0000-0000-0000-000000000000', 'Marks Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3c30000-0000-0000-0000-000000000001', 'e3c31111-0000-0000-0000-000000000000', 'X Owner', 'zowner'),
  ('e3c30000-0000-0000-0000-000000000002', 'e3c31111-0000-0000-0000-000000000000', 'X Manager', 'zmanager'),
  ('e3c30000-0000-0000-0000-000000000003', 'e3c31111-0000-0000-0000-000000000000', 'X Acct', 'zacct'),
  ('e3c30000-0000-0000-0000-000000000004', 'e3c31111-0000-0000-0000-000000000000', 'X Teacher', 'zteacher'),
  ('e3c30000-0000-0000-0000-000000000009', 'e3c32222-0000-0000-0000-000000000000', 'XS Owner', 'zsowner');
insert into public.user_roles (school_id, user_id, role) values
  ('e3c31111-0000-0000-0000-000000000000', 'e3c30000-0000-0000-0000-000000000001', 'owner'),
  ('e3c31111-0000-0000-0000-000000000000', 'e3c30000-0000-0000-0000-000000000002', 'manager'),
  ('e3c31111-0000-0000-0000-000000000000', 'e3c30000-0000-0000-0000-000000000003', 'accountant'),
  ('e3c31111-0000-0000-0000-000000000000', 'e3c30000-0000-0000-0000-000000000004', 'teacher'),
  ('e3c32222-0000-0000-0000-000000000000', 'e3c30000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3c31111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3c30000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3c30000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3c30000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3c30000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3c30000-0000-0000-0000-000000000009';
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
  v_j jsonb;
  v_sheet jsonb;
  i integer;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  v_emp := public.employee_save(r_manager, null, '{"code":"C3M-T","full_name":"Fake Snapshot Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"C3M Class 8","display_order":8}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"C3M Mathematics","code":"C3MMTH",
    "theory_full_marks":75,"theory_pass_marks":27,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  v_sci := public.academic_save(r_owner, 'subjects', null, '{"name":"C3M Science","code":"C3MSCI",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":4}');
  perform public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_sci));
  for i in 1..3 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
    values (r_school, 'C3M-' || i, v_start, v_class, v_a, (array['Asha Fake', 'Bimal Fake', 'Chandra Fake'])[i])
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
  perform public.exam_set_status(r_owner, v_exam, 'open');

  -- 1. Before any mark: the snapshot is there and empty.
  v_j := pg_temp.as_user(r_teacher, 'select public.my_offline_pack()::text')::jsonb;
  select m into v_sheet from jsonb_array_elements(v_j -> 'marks') m where m ->> 'exam_subject_id' = v_es_math::text;
  perform pg_temp.ok('pack sheet says it carries a snapshot; no marks yet',
    (v_sheet ->> 'marks_snapshot')::boolean
    and (select bool_and(s -> 'marks' = '{}'::jsonb) from jsonb_array_elements(v_sheet #> '{sections,0,students}') s), v_sheet::text);

  -- 2. Saved marks of the own subject travel in the pack (marks and absent).
  perform public.marks_save(r_teacher, gen_random_uuid(), v_es_math, v_a, jsonb_build_array(
    jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 70.5),
    jsonb_build_object('student_id', v_s[1], 'component', 'practical', 'marks', 25),
    jsonb_build_object('student_id', v_s[2], 'component', 'theory', 'absent', true)));
  perform public.marks_save(r_manager, gen_random_uuid(), v_es_sci, v_a,
    jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 88)));
  v_j := pg_temp.as_user(r_teacher, 'select public.my_offline_pack()::text')::jsonb;
  select m into v_sheet from jsonb_array_elements(v_j -> 'marks') m where m ->> 'exam_subject_id' = v_es_math::text;
  perform pg_temp.ok('teacher pack has the saved marks of the own subject',
    (select (s #>> '{marks,theory,marks}')::numeric = 70.5 and (s #>> '{marks,practical,marks}')::numeric = 25
     from jsonb_array_elements(v_sheet #> '{sections,0,students}') s where s ->> 'id' = v_s[1]::text)
    and (select (s #>> '{marks,theory,absent}')::boolean and s #> '{marks,theory,marks}' = 'null'::jsonb
         from jsonb_array_elements(v_sheet #> '{sections,0,students}') s where s ->> 'id' = v_s[2]::text)
    and (select s -> 'marks' = '{}'::jsonb
         from jsonb_array_elements(v_sheet #> '{sections,0,students}') s where s ->> 'id' = v_s[3]::text), v_sheet::text);
  perform pg_temp.ok('teacher never receives marks of a subject they do not teach',
    not exists (select 1 from jsonb_array_elements(v_j -> 'marks') m where m ->> 'exam_subject_id' = v_es_sci::text)
    and not jsonb_path_exists(v_j -> 'marks', '$.** ? (@ == 88)'), v_j::text);

  -- 3. Others: accountant, manager (teaches nothing), other school.
  v_j := pg_temp.as_user(r_acct, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('accountant pack has no marks', jsonb_array_length(v_j -> 'marks') = 0, v_j::text);
  v_j := pg_temp.as_user(r_manager, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('manager who teaches no subject gets no marks sheets', jsonb_array_length(v_j -> 'marks') = 0, v_j::text);
  v_j := pg_temp.as_user(s_owner, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('other school gets nothing of this school',
    jsonb_array_length(v_j -> 'marks') = 0 and position(v_es_math::text in v_j::text) = 0, v_j::text);

  -- 4. Closed to anon; the teacher still cannot read marks rows directly.
  perform pg_temp.ok('anon cannot call the pack', pg_temp.error_as('anon', 'select public.my_offline_pack()') = '42501');
  perform pg_temp.ok('teacher cannot read marks rows directly',
    pg_temp.as_user(r_teacher, 'select count(*)::text from public.marks') = '0');
end;
$$;

do $$
begin
  raise notice 'C3 offline marks snapshot checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
