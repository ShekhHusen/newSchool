-- T1.6 checks: address lookups and consistency, classes/sections/subjects/mapping,
-- class teacher per section, O/M manage and A/T read, delete only unused, audit,
-- own-class helpers. Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back.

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
  ('d1000000-0000-0000-0000-000000000001', 'owner@r.test'),
  ('d1000000-0000-0000-0000-000000000002', 'manager@r.test'),
  ('d1000000-0000-0000-0000-000000000003', 'acct@r.test'),
  ('d1000000-0000-0000-0000-000000000004', 'teacher@r.test'),
  ('d1000000-0000-0000-0000-000000000009', 'owner@s.test');
insert into public.schools (id, name) values
  ('d1111111-0000-0000-0000-000000000000', 'Test School R'),
  ('d2222222-0000-0000-0000-000000000000', 'Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('d1000000-0000-0000-0000-000000000001', 'd1111111-0000-0000-0000-000000000000', 'R Owner', 'rowner'),
  ('d1000000-0000-0000-0000-000000000002', 'd1111111-0000-0000-0000-000000000000', 'R Manager', 'rmanager'),
  ('d1000000-0000-0000-0000-000000000003', 'd1111111-0000-0000-0000-000000000000', 'R Acct', 'racct'),
  ('d1000000-0000-0000-0000-000000000004', 'd1111111-0000-0000-0000-000000000000', 'R Teacher', 'rteacher'),
  ('d1000000-0000-0000-0000-000000000009', 'd2222222-0000-0000-0000-000000000000', 'S Owner', 'sowner');
insert into public.user_roles (school_id, user_id, role) values
  ('d1111111-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000001', 'owner'),
  ('d1111111-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000002', 'manager'),
  ('d1111111-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000003', 'accountant'),
  ('d1111111-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000004', 'teacher'),
  ('d2222222-0000-0000-0000-000000000000', 'd1000000-0000-0000-0000-000000000009', 'owner');
-- Two local levels for the address checks (the real list arrives with its data migration).
insert into public.municipalities (id, district_id, name, kind) values
  (9901, 27, 'Test Metropolitan City', 'metropolitan'),
  (9902, 4, 'Test Rural Municipality', 'rural_municipality');

do $$
declare
  r_owner constant uuid := 'd1000000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'd1000000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'd1000000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'd1000000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'd1000000-0000-0000-0000-000000000009';
  v_emp uuid;
  v_class uuid;
  v_a uuid;
  v_b uuid;
  v_math uuid;
  v_sci uuid;
  v_cs uuid;
  v_j jsonb;
  v_n integer;
begin
  -- 1. Lookups: 7 provinces, 77 districts with the official counts per province.
  perform pg_temp.ok('7 provinces and 77 districts',
    (select count(*) from public.provinces) = 7 and (select count(*) from public.districts) = 77);
  perform pg_temp.ok('districts per province 14/8/13/11/12/10/9',
    (select string_agg(n::text, '/' order by province_id) from
      (select province_id, count(*) n from public.districts group by province_id) x) = '14/8/13/11/12/10/9');
  perform pg_temp.ok('teacher can read the lookups',
    pg_temp.as_user(r_teacher, 'select count(*)::text from public.districts where province_id = 3') = '13');

  -- 2. Employee address down to municipality, consistent only.
  v_emp := public.employee_save(r_manager, null, '{"code":"T-1","full_name":"Hari Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14",
    "province_id":3,"district_id":27,"municipality_id":9901,"ward_no":4,"tole":"Baneshwor"}');
  perform pg_temp.ok('address saved to municipality, ward and tole',
    (select concat_ws('|', province_id, district_id, municipality_id, ward_no, tole) from public.employees where id = v_emp)
      = '3|27|9901|4|Baneshwor');
  perform pg_temp.ok('district outside the province refused',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"province_id":1,"district_id":27}'')', r_owner, v_emp)) = '23514');
  perform pg_temp.ok('municipality outside the district refused',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"municipality_id":9902}'')', r_owner, v_emp)) = '23514');

  -- 3. Classes, sections, subjects: Manager manages; audited; unique names.
  v_class := public.academic_save(r_manager, 'classes', null, '{"name":"Class 5","display_order":5,"class_group":"primary"}', '198.51.100.50');
  v_a := public.academic_save(r_manager, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_b := public.academic_save(r_manager, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'B'));
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"Mathematics","code":"MATH","subject_type":"compulsory",
    "exam_type":"theory","theory_full_marks":100,"theory_pass_marks":35,"credit_hours_theory":4}');
  v_sci := public.academic_save(r_owner, 'subjects', null, '{"name":"Science","code":"SCI","exam_type":"theory_practical",
    "theory_full_marks":75,"theory_pass_marks":27,"practical_full_marks":25,"practical_pass_marks":10}');
  select count(*) into v_n from public.audit_logs
  where school_id = 'd1111111-0000-0000-0000-000000000000' and table_name = 'classes'
    and action = 'create' and record_id = v_class::text and user_id = r_manager;
  perform pg_temp.ok('class creation audited', v_n = 1);
  perform pg_temp.ok('class name unique ignoring case',
    pg_temp.state_of(format('select public.academic_save(%L, ''classes'', null, ''{"name":"class 5","display_order":1}'')', r_owner)) = '23505');
  perform pg_temp.ok('section name unique within the class',
    pg_temp.state_of(format('select public.academic_save(%L, ''sections'', null, %L)', r_owner,
      jsonb_build_object('class_id', v_class, 'name', 'a'))) = '23505');
  perform pg_temp.ok('pass marks cannot exceed full marks',
    pg_temp.state_of(format('select public.academic_save(%L, ''subjects'', %L, ''{"theory_pass_marks":120}'')', r_owner, v_math)) = '23514');
  perform pg_temp.ok('accountant cannot manage',
    pg_temp.state_of(format('select public.academic_save(%L, ''classes'', null, ''{"name":"X","display_order":1}'')', r_acct)) = '42501');
  perform pg_temp.ok('unknown field refused',
    pg_temp.state_of(format('select public.academic_save(%L, ''classes'', %L, ''{"school_id":"x"}'')', r_owner, v_class)) = '22023');

  -- 4. Class subject with teacher; overrides; subjects taught; own-subject helper.
  v_cs := public.academic_save(r_manager, 'class_subjects', null, jsonb_build_object(
    'class_id', v_class, 'subject_id', v_math, 'teacher_employee_id', v_emp, 'periods_per_week', 6,
    'theory_full_marks', 50));
  perform public.academic_save(r_manager, 'class_subjects', null, jsonb_build_object(
    'class_id', v_class, 'subject_id', v_sci, 'is_optional', true));
  perform pg_temp.ok('a subject once per class',
    pg_temp.state_of(format('select public.academic_save(%L, ''class_subjects'', null, %L)', r_owner,
      jsonb_build_object('class_id', v_class, 'subject_id', v_math))) = '23505');
  perform pg_temp.ok('another school cannot edit the mapping (not found)',
    pg_temp.state_of(format('select public.academic_save(%L, ''class_subjects'', %L, %L)', s_owner, v_cs,
      jsonb_build_object('periods_per_week', 1))) = 'P0002');
  perform pg_temp.ok('a teacher from another school cannot be assigned',
    pg_temp.state_of(format('select public.academic_save(%L, ''class_subjects'', %L, %L)', s_owner, v_cs,
      jsonb_build_object('teacher_employee_id', v_emp))) = 'P0002');
  update public.profiles set employee_id = v_emp where user_id = r_teacher;
  perform pg_temp.ok('teaches_subject for the linked teacher',
    pg_temp.as_user(r_teacher, format('select public.teaches_subject(%L, %L)::text', v_math, v_class)) = 'true'
    and pg_temp.as_user(r_teacher, format('select public.teaches_subject(%L, %L)::text', v_sci, v_class)) = 'false');
  perform pg_temp.ok('subjects taught list',
    (pg_temp.as_user(r_owner, format('select public.subjects_taught(%L)::text', v_emp))::jsonb) =
      '[{"class": "Class 5", "subject": "Mathematics"}]'::jsonb);

  -- 5. Class teacher per section (current academic year created on the spot).
  perform public.class_teacher_set(r_manager, v_a, v_emp);
  perform pg_temp.ok('class teacher set for section A this year',
    (select count(*) from public.class_teachers ct join public.academic_years a on a.id = ct.academic_year_id
     where ct.section_id = v_a and public.kathmandu_today() between a.start_date and a.end_date) = 1);
  perform pg_temp.ok('is_class_teacher for A, not B',
    pg_temp.as_user(r_teacher, format('select public.is_class_teacher(%L, %L)::text', v_class, v_a)) = 'true'
    and pg_temp.as_user(r_teacher, format('select public.is_class_teacher(%L, %L)::text', v_class, v_b)) = 'false');
  perform public.class_teacher_set(r_manager, v_a, null);
  perform pg_temp.ok('class teacher cleared',
    (select count(*) from public.class_teachers where section_id = v_a) = 0);
  perform public.class_teacher_set(r_manager, v_a, v_emp);

  -- 6. Reading: A and T read the structure, the other school nothing.
  v_j := pg_temp.as_user(r_acct, format('select public.class_detail(%L)::text', v_class))::jsonb;
  perform pg_temp.ok('accountant reads class detail with sections, teacher and subjects',
    jsonb_array_length(v_j -> 'sections') = 2 and v_j #>> '{sections,0,teacher,name}' = 'Hari Teacher'
    and jsonb_array_length(v_j -> 'subjects') = 2 and v_j #>> '{subjects,0,teacher_name}' = 'Hari Teacher', v_j::text);
  perform pg_temp.ok('teacher reads classes',
    pg_temp.as_user(r_teacher, 'select count(*)::text from public.classes') = '1');
  perform pg_temp.ok('other school sees nothing',
    pg_temp.as_user(s_owner, 'select count(*)::text from public.subjects') = '0'
    and pg_temp.as_user(s_owner, format('select coalesce(public.class_detail(%L)::text, ''null'')', v_class)) = 'null');

  -- 7. Delete only unused; archive keeps history; employee in use cannot be deleted.
  perform pg_temp.ok('class in use cannot be deleted',
    pg_temp.state_of(format('select public.academic_delete(%L, ''classes'', %L)', r_owner, v_class)) = '23514');
  perform pg_temp.ok('subject in use cannot be deleted',
    pg_temp.state_of(format('select public.academic_delete(%L, ''subjects'', %L)', r_owner, v_math)) = '23514');
  perform public.academic_delete(r_owner, 'sections', v_b);
  perform pg_temp.ok('unused section deleted and audited',
    not exists (select 1 from public.sections where id = v_b)
    and exists (select 1 from public.audit_logs where table_name = 'sections' and action = 'delete' and record_id = v_b::text));
  perform public.academic_archive(r_owner, 'subjects', v_sci, true);
  perform pg_temp.ok('archived subject keeps its row',
    (select archived_at is not null from public.subjects where id = v_sci));
  perform pg_temp.ok('teaching employee cannot be deleted',
    pg_temp.state_of(format('select public.employee_delete(%L, %L)', r_owner, v_emp)) = '23514');

  -- 8. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('no direct writes to classes',
    pg_temp.error_as('authenticated', 'update public.classes set name = ''x''') = '42501');
  perform pg_temp.ok('no direct writes to lookups',
    pg_temp.error_as('authenticated', 'delete from public.municipalities') = '42501');
  perform pg_temp.ok('academic_save closed to app users',
    pg_temp.error_as('authenticated', format('select public.academic_save(%L, ''classes'', null, ''{}'')', r_owner)) = '42501');
  perform pg_temp.ok('anon cannot read lookups',
    pg_temp.error_as('anon', 'select count(*) from public.provinces') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T1.6 academic structure checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
