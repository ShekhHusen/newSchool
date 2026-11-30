-- T1.9 checks: CSV import functions. All rows in one transaction, existing numbers and
-- codes skipped (re-import creates no duplicates), a bad row rolls back the whole run,
-- O/M only, audited. Run: `pnpm db:test` or the SQL Editor. Rolled back. Own ids only.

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

-- Runs p_sql as a signed-in user; returns its text result, or 'ERROR:<sqlstate>'.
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
  ('e3000000-0000-0000-0000-000000000001', 'owner@i.test'),
  ('e3000000-0000-0000-0000-000000000003', 'acct@i.test'),
  ('e3000000-0000-0000-0000-000000000004', 'teacher@i.test');
insert into public.schools (id, name) values ('e3111111-0000-0000-0000-000000000000', 'Test School I');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3000000-0000-0000-0000-000000000001', 'e3111111-0000-0000-0000-000000000000', 'I Owner', 'iowner'),
  ('e3000000-0000-0000-0000-000000000003', 'e3111111-0000-0000-0000-000000000000', 'I Acct', 'iacct'),
  ('e3000000-0000-0000-0000-000000000004', 'e3111111-0000-0000-0000-000000000000', 'I Teacher', 'iteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e3111111-0000-0000-0000-000000000000', 'e3000000-0000-0000-0000-000000000001', 'owner'),
  ('e3111111-0000-0000-0000-000000000000', 'e3000000-0000-0000-0000-000000000003', 'accountant'),
  ('e3111111-0000-0000-0000-000000000000', 'e3000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e3000000-0000-0000-0000-000000000001';
  t_acct constant uuid := 'e3000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e3000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e3111111-0000-0000-0000-000000000000';
  v_class uuid;
  v_rows jsonb;
  v_j jsonb;
begin
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"I Class 1","display_order":1}');
  v_rows := jsonb_build_array(
    jsonb_build_object('values', jsonb_build_object('student_no', 'IM-1', 'joined_on', '2025-04-14',
      'class_id', v_class, 'full_name', 'Import One'),
      'guardians', '[{"relation":"father","full_name":"Papa One","phone":"9800000001"}]'::jsonb),
    jsonb_build_object('values', jsonb_build_object('student_no', 'IM-2', 'joined_on', '2025-04-14',
      'class_id', v_class, 'full_name', 'Import Two')));

  v_j := public.student_import(t_owner, v_rows, '198.51.100.80');
  perform pg_temp.ok('first import creates both', (v_j ->> 'created')::int = 2 and (v_j ->> 'skipped')::int = 0, v_j::text);
  perform pg_temp.ok('guardian imported',
    exists (select 1 from public.student_guardians g join public.students s on s.id = g.student_id
            where s.school_id = v_school and s.student_no = 'IM-1' and g.is_primary));
  v_j := public.student_import(t_owner, v_rows);
  perform pg_temp.ok('re-import creates nothing', (v_j ->> 'created')::int = 0 and (v_j ->> 'skipped')::int = 2, v_j::text);
  perform pg_temp.ok('still two students',
    (select count(*) from public.students where school_id = v_school) = 2);

  -- A bad row (unknown class) anywhere rolls back the whole run.
  perform pg_temp.ok('bad row refused',
    pg_temp.state_of(format('select public.student_import(%L, %L)', t_owner,
      jsonb_build_array(
        jsonb_build_object('values', jsonb_build_object('student_no', 'IM-3', 'joined_on', '2025-04-14', 'class_id', v_class, 'full_name', 'Three')),
        jsonb_build_object('values', jsonb_build_object('student_no', 'IM-4', 'joined_on', '2025-04-14',
          'class_id', '00000000-0000-0000-0000-000000000000', 'full_name', 'Four'))))) <> 'none');
  perform pg_temp.ok('nothing from the failed run stayed',
    not exists (select 1 from public.students where school_id = v_school and student_no = 'IM-3'));

  perform pg_temp.ok('accountant cannot import students',
    pg_temp.state_of(format('select public.student_import(%L, ''[]'')', t_acct)) = '42501');
  perform pg_temp.ok('teacher cannot import employees',
    pg_temp.state_of(format('select public.employee_import(%L, ''[]'')', t_teacher)) = '42501');
  perform pg_temp.ok('import functions closed to signed-in users',
    pg_temp.as_user(t_owner, format('select public.student_import(%L, ''[]'')::text', t_owner)) = 'ERROR:42501');

  v_j := public.employee_import(t_owner, '[{"code":"IE-1","full_name":"Emp One","employment_type":"contract","designation":"Driver","joined_on":"2025-04-14"}]');
  perform pg_temp.ok('employee imported', (v_j ->> 'created')::int = 1);
  v_j := public.employee_import(t_owner, '[{"code":"ie-1","full_name":"Emp One","employment_type":"contract","designation":"Driver","joined_on":"2025-04-14"}]');
  perform pg_temp.ok('employee re-import skipped (code ignores case)', (v_j ->> 'skipped')::int = 1);

  perform pg_temp.ok('dry-run key check finds existing numbers',
    pg_temp.as_user(t_owner, 'select public.import_existing_keys(''students'', array[''im-1'', ''IM-9''])::text') = '{im-1}');
  perform pg_temp.ok('dry-run key check closed to the accountant',
    pg_temp.as_user(t_acct, 'select coalesce(public.import_existing_keys(''students'', array[''IM-1''])::text, ''null'')') = 'null');
  perform pg_temp.ok('each run audited',
    (select count(*) from public.audit_logs where school_id = v_school and action = 'import') = 4);
end;
$$;

do $$
begin
  raise notice 'T1.9 import checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
