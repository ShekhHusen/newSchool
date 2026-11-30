-- Perf phase 2: the 13 read policies of 20270117000000_rls_school_once_per_statement.sql
-- check the school once per statement and still let a signed-in user read only their own
-- school's rows (same command, role and rule). Two fake schools, aal2 tokens. Run:
-- `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back.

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
  ('f1170000-0000-0000-0000-000000000001', 'owner@r17a.test'),
  ('f1170000-0000-0000-0000-000000000002', 'teacher@r17a.test'),
  ('f1170000-0000-0000-0000-000000000003', 'owner@r17b.test');
insert into public.schools (id, name) values
  ('f1171111-0000-0000-0000-000000000000', 'Test School R17A'),
  ('f1172222-0000-0000-0000-000000000000', 'Test School R17B');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f1170000-0000-0000-0000-000000000001', 'f1171111-0000-0000-0000-000000000000', 'R17A Owner', 'r17aowner'),
  ('f1170000-0000-0000-0000-000000000002', 'f1171111-0000-0000-0000-000000000000', 'R17A Teacher', 'r17ateacher'),
  ('f1170000-0000-0000-0000-000000000003', 'f1172222-0000-0000-0000-000000000000', 'R17B Owner', 'r17bowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f1171111-0000-0000-0000-000000000000', 'f1170000-0000-0000-0000-000000000001', 'owner'),
  ('f1171111-0000-0000-0000-000000000000', 'f1170000-0000-0000-0000-000000000002', 'teacher'),
  ('f1172222-0000-0000-0000-000000000000', 'f1170000-0000-0000-0000-000000000003', 'owner');

do $$
declare
  a_owner constant uuid := 'f1170000-0000-0000-0000-000000000001';
  a_teacher constant uuid := 'f1170000-0000-0000-0000-000000000002';
  b_owner constant uuid := 'f1170000-0000-0000-0000-000000000003';
  a_school constant uuid := 'f1171111-0000-0000-0000-000000000000';
  b_school constant uuid := 'f1172222-0000-0000-0000-000000000000';
  v_tables constant text[] := array['academic_years', 'class_routines', 'class_subject_components', 'class_subjects',
    'class_teachers', 'classes', 'fiscal_years', 'form_field_settings', 'grading_bands', 'grading_settings',
    'school_settings', 'sections', 'subjects'];
  v_t text;
  v_c uuid;
begin
  -- 1. The 13 policies: once per statement, same command and role, nothing else in them.
  foreach v_t in array v_tables loop
    perform pg_temp.ok(v_t || ': SELECT for authenticated, school checked once per statement',
      exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = v_t
                and p.policyname = v_t || '_select' and p.cmd = 'SELECT' and p.roles = '{authenticated}'
                and p.permissive = 'PERMISSIVE' and p.with_check is null
                and p.qual = '(school_id = ( SELECT auth_school_id() AS auth_school_id))'),
      (select qual from pg_policies where schemaname = 'public' and tablename = v_t and policyname = v_t || '_select'));
    perform pg_temp.ok(v_t || ': still the only read policy and RLS on',
      (select count(*) from pg_policies where schemaname = 'public' and tablename = v_t and cmd in ('SELECT', 'ALL')) = 1
      and (select relrowsecurity from pg_class where oid = ('public.' || v_t)::regclass));
  end loop;

  -- 2. Rows: each school sees its own classes and sections only.
  v_c := public.academic_save(a_owner, 'classes', null, '{"name":"R17A Class 1","display_order":1}');
  perform public.academic_save(a_owner, 'sections', null, jsonb_build_object('class_id', v_c, 'name', 'A'));
  v_c := public.academic_save(b_owner, 'classes', null, '{"name":"R17B Class 1","display_order":1}');
  perform public.academic_save(b_owner, 'sections', null, jsonb_build_object('class_id', v_c, 'name', 'A'));
  perform pg_temp.ok('school A owner reads A''s class and section, none of B''s',
    pg_temp.as_user(a_owner, format('select count(*)::text from public.classes where school_id = %L', a_school)) = '1'
    and pg_temp.as_user(a_owner, format('select count(*)::text from public.classes where school_id = %L', b_school)) = '0'
    and pg_temp.as_user(a_owner, format('select count(*)::text from public.sections where school_id = %L', b_school)) = '0'
    and pg_temp.as_user(a_owner, 'select count(*)::text from public.sections s join public.classes c on c.id = s.class_id') = '1');
  perform pg_temp.ok('a teacher of A reads A''s classes, none of B''s',
    pg_temp.as_user(a_teacher, 'select string_agg(name, '','') from public.classes') = 'R17A Class 1');
  perform pg_temp.ok('school B owner reads only B''s',
    pg_temp.as_user(b_owner, 'select string_agg(name, '','') from public.classes') = 'R17B Class 1'
    and pg_temp.as_user(b_owner, format('select count(*)::text from public.fiscal_years where school_id = %L', a_school)) = '0');
  perform pg_temp.ok('a token without a user (anon-like) reads no class',
    pg_temp.as_user('00000000-0000-0000-0000-000000000000', 'select count(*)::text from public.classes') = '0');
  perform pg_temp.ok('anon has no read grant on classes',
    not has_table_privilege('anon', 'public.classes', 'SELECT'));
end;
$$;

do $$
begin
  raise notice 'RLS once per statement checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
