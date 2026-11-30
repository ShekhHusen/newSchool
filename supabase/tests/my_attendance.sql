-- T2.5 checks: My Attendance shows only the own employee's rows (no way to ask for
-- another person), with a summary over the whole range; a login without an employee
-- gets nothing. Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back.
-- Own ids only (school "Test School FD").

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
  ('fd000000-0000-0000-0000-000000000001', 'owner@fd.test'),
  ('fd000000-0000-0000-0000-000000000002', 'manager@fd.test'),
  ('fd000000-0000-0000-0000-000000000003', 'acct@fd.test'),
  ('fd000000-0000-0000-0000-000000000004', 'teacher@fd.test');
insert into public.schools (id, name) values ('fd111111-0000-0000-0000-000000000000', 'Test School FD');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fd000000-0000-0000-0000-000000000001', 'fd111111-0000-0000-0000-000000000000', 'FD Owner', 'fdowner'),
  ('fd000000-0000-0000-0000-000000000002', 'fd111111-0000-0000-0000-000000000000', 'FD Manager', 'fdmanager'),
  ('fd000000-0000-0000-0000-000000000003', 'fd111111-0000-0000-0000-000000000000', 'FD Acct', 'fdacct'),
  ('fd000000-0000-0000-0000-000000000004', 'fd111111-0000-0000-0000-000000000000', 'FD Teacher', 'fdteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000001', 'owner'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000002', 'manager'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000003', 'accountant'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'fd000000-0000-0000-0000-000000000001';
  t_acct constant uuid := 'fd000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fd000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'fd111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_e1 uuid; v_e2 uuid; v_r jsonb; v_sql text;
begin
  v_e1 := public.employee_save(t_owner, null, '{"code":"FD-1","full_name":"FD Teacher","employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_e2 := public.employee_save(t_owner, null, '{"code":"FD-2","full_name":"FD Clerk","employment_type":"permanent","designation":"Clerk","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_e1 where user_id = t_teacher;
  update public.profiles set employee_id = v_e2 where user_id = t_acct;
  perform public.employee_attendance_save(t_acct, v_today - 2, jsonb_build_array(
    jsonb_build_object('employee_id', v_e1, 'type_id', public.attendance_type_id(v_school, 'P')),
    jsonb_build_object('employee_id', v_e2, 'type_id', public.attendance_type_id(v_school, 'A'))));
  perform public.employee_attendance_save(t_acct, v_today - 1, jsonb_build_array(
    jsonb_build_object('employee_id', v_e1, 'type_id', public.attendance_type_id(v_school, 'PL'), 'remark', 'Family')));

  v_sql := format('select public.my_attendance(%L, %L)::text', v_today - 10, v_today);
  v_r := pg_temp.as_user(t_teacher, v_sql)::jsonb;
  perform pg_temp.ok('teacher sees own two days, newest first',
    (v_r ->> 'total')::int = 2 and v_r #>> '{rows,0,code}' = 'PL' and v_r #>> '{employee,code}' = 'FD-1', v_r::text);
  perform pg_temp.ok('summary and paid days over the range',
    (v_r ->> 'paid_days')::numeric = 2 and jsonb_array_length(v_r -> 'summary') = 2);
  v_r := pg_temp.as_user(t_acct, v_sql)::jsonb;
  perform pg_temp.ok('accountant sees only own row too', (v_r ->> 'total')::int = 1 and v_r #>> '{rows,0,code}' = 'A');
  v_r := pg_temp.as_user(t_owner, v_sql)::jsonb;
  perform pg_temp.ok('a login without an employee sees nothing',
    (v_r ->> 'total')::int = 0 and v_r -> 'employee' = 'null'::jsonb, v_r::text);
  perform pg_temp.ok('paging returns one row of two',
    jsonb_array_length((pg_temp.as_user(t_teacher, format('select public.my_attendance(%L, %L, 1, 1)::text', v_today - 10, v_today))::jsonb) -> 'rows') = 1);
  perform pg_temp.ok('the function takes no person argument',
    not exists (select 1 from pg_proc where proname = 'my_attendance' and pg_get_function_arguments(oid) ilike '%employee%'));
  perform pg_temp.ok('anon cannot call it',
    not has_function_privilege('anon', 'public.my_attendance(date, date, integer, integer)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T2.5 my attendance checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
