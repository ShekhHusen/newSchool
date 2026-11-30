-- T1.7 checks: who reads and writes employees, unique codes, status with reason,
-- Owner-only login link, delete only when unused, audit, school scope.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back.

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
  ('c1000000-0000-0000-0000-000000000001', 'owner@p.test'),
  ('c1000000-0000-0000-0000-000000000002', 'manager@p.test'),
  ('c1000000-0000-0000-0000-000000000003', 'acct@p.test'),
  ('c1000000-0000-0000-0000-000000000004', 'teacher@p.test'),
  ('c1000000-0000-0000-0000-000000000009', 'owner@q.test');
insert into public.schools (id, name) values
  ('c1111111-0000-0000-0000-000000000000', 'Test School P'),
  ('c2222222-0000-0000-0000-000000000000', 'Test School Q');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('c1000000-0000-0000-0000-000000000001', 'c1111111-0000-0000-0000-000000000000', 'P Owner', 'powner'),
  ('c1000000-0000-0000-0000-000000000002', 'c1111111-0000-0000-0000-000000000000', 'P Manager', 'pmanager'),
  ('c1000000-0000-0000-0000-000000000003', 'c1111111-0000-0000-0000-000000000000', 'P Acct', 'pacct'),
  ('c1000000-0000-0000-0000-000000000004', 'c1111111-0000-0000-0000-000000000000', 'P Teacher', 'pteacher'),
  ('c1000000-0000-0000-0000-000000000009', 'c2222222-0000-0000-0000-000000000000', 'Q Owner', 'qowner');
insert into public.user_roles (school_id, user_id, role) values
  ('c1111111-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000001', 'owner'),
  ('c1111111-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000002', 'manager'),
  ('c1111111-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000003', 'accountant'),
  ('c1111111-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000004', 'teacher'),
  ('c2222222-0000-0000-0000-000000000000', 'c1000000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  p_owner constant uuid := 'c1000000-0000-0000-0000-000000000001';
  p_manager constant uuid := 'c1000000-0000-0000-0000-000000000002';
  p_acct constant uuid := 'c1000000-0000-0000-0000-000000000003';
  p_teacher constant uuid := 'c1000000-0000-0000-0000-000000000004';
  q_owner constant uuid := 'c1000000-0000-0000-0000-000000000009';
  v_ram uuid;
  v_sita uuid;
  v_j jsonb;
  v_n integer;
begin
  -- 1. Create (Manager may), with optional fields; audited.
  v_ram := public.employee_save(p_manager, null, '{
    "code": "EMP-0001", "full_name": "Ram Thapa", "employment_type": "permanent",
    "designation": "Teacher", "phone": "9800000001", "joined_on": "2025-04-14",
    "qualification": "B.Ed.", "gender": "male"}', '198.51.100.40');
  -- Bank details: Owner or Accountant only (D-081).
  perform public.employee_save(p_owner, v_ram, '{"bank_account_no": "0010012345"}');
  v_sita := public.employee_save(p_owner, null, '{
    "code": "EMP-0002", "full_name": "Sita KC", "employment_type": "part_time",
    "designation": "Accountant", "joined_on": "2026-04-14"}');
  perform pg_temp.ok('created in the actor''s school',
    (select count(*) from public.employees where school_id = 'c1111111-0000-0000-0000-000000000000') = 2);
  select count(*) into v_n from public.audit_logs
  where table_name = 'employees' and action = 'create' and record_id = v_ram::text
    and after ->> 'qualification' = 'B.Ed.' and user_id = p_manager;
  perform pg_temp.ok('create audited with values', v_n = 1);
  perform pg_temp.ok('Accountant cannot create',
    pg_temp.state_of(format('select public.employee_save(%L, null, %L)', p_acct,
      '{"code":"X1","full_name":"X","employment_type":"contract","designation":"X","joined_on":"2026-01-01"}')) = '42501');
  perform pg_temp.ok('code unique ignoring case',
    pg_temp.state_of(format('select public.employee_save(%L, null, %L)', p_owner,
      '{"code":"emp-0001","full_name":"X","employment_type":"contract","designation":"X","joined_on":"2026-01-01"}')) = '23505');
  perform pg_temp.ok('unknown field refused',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"status":"inactive"}'')', p_owner, v_ram)) = '22023');
  perform pg_temp.ok('photo outside the school folder refused',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"photo_path":"x/employee-1.png"}'')', p_owner, v_ram)) = '22023');

  -- 2. Edit only the given fields; only changed fields audited.
  perform public.employee_save(p_owner, v_ram, '{"designation": "Senior Teacher"}');
  perform pg_temp.ok('edit keeps other fields',
    (select designation || '|' || phone || '|' || bank_account_no from public.employees where id = v_ram)
      = 'Senior Teacher|9800000001|0010012345');
  select count(*) into v_n from public.audit_logs
  where table_name = 'employees' and action = 'update' and record_id = v_ram::text
    and before = '{"designation": "Teacher"}' and after = '{"designation": "Senior Teacher"}';
  perform pg_temp.ok('edit audited with only the change', v_n = 1);

  -- 3. Reading: O/M/A see all; Teacher sees nothing until linked, then only own row.
  perform pg_temp.ok('accountant list shows 2',
    (pg_temp.as_user(p_acct, 'select public.list_employees()::text')::jsonb ->> 'total')::int = 2);
  perform pg_temp.ok('teacher gets no list',
    pg_temp.as_user(p_teacher, 'select coalesce(public.list_employees()::text, ''null'')') = 'null');
  perform pg_temp.ok('teacher reads no employee rows',
    pg_temp.as_user(p_teacher, 'select count(*)::text from public.employees') = '0');
  perform pg_temp.ok('other school sees none',
    (pg_temp.as_user(q_owner, 'select public.list_employees()::text')::jsonb ->> 'total')::int = 0);
  v_j := pg_temp.as_user(p_manager, $q$select public.list_employees('ram')::text$q$)::jsonb;
  perform pg_temp.ok('search by name', (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,code}' = 'EMP-0001');
  v_j := pg_temp.as_user(p_manager, $q$select public.list_employees(null, null, 'part_time')::text$q$)::jsonb;
  perform pg_temp.ok('type filter', (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,full_name}' = 'Sita KC');
  perform pg_temp.ok('next code suggestion',
    pg_temp.as_user(p_owner, 'select public.employee_next_code()') = 'EMP-0003');

  -- 4. Login link: Owner only, one login per employee.
  perform pg_temp.ok('manager cannot link a login',
    pg_temp.state_of(format('select public.employee_link_login(%L, %L, %L)', p_manager, v_ram, p_teacher)) = '42501');
  perform public.employee_link_login(p_owner, v_ram, p_teacher, '198.51.100.41');
  perform pg_temp.ok('linked teacher reads only own row',
    pg_temp.as_user(p_teacher, 'select string_agg(full_name, '','') from public.employees') = 'Ram Thapa');
  perform pg_temp.ok('one login per employee',
    pg_temp.state_of(format('select public.employee_link_login(%L, %L, %L)', p_owner, v_sita, p_teacher)) = '23514');
  perform pg_temp.ok('login of another school refused',
    pg_temp.state_of(format('select public.employee_link_login(%L, %L, %L)', p_owner, v_sita, q_owner)) = 'P0002');
  v_j := pg_temp.as_user(p_owner, $q$select public.list_employees('ram')::text$q$)::jsonb;
  perform pg_temp.ok('list shows the linked login', v_j #>> '{rows,0,login_username}' = 'pteacher');

  -- 5. Status: reason and date; reactivate; audited.
  perform pg_temp.ok('deactivate needs a reason',
    pg_temp.state_of(format('select public.employee_set_status(%L, %L, ''inactive'', '''', ''2026-11-25'')', p_owner, v_sita)) = '22023');
  perform public.employee_set_status(p_manager, v_sita, 'inactive', 'Resigned', '2026-11-25');
  perform pg_temp.ok('inactive with reason and date',
    (select status || '|' || status_reason || '|' || status_date from public.employees where id = v_sita)
      = 'inactive|Resigned|2026-11-25');
  v_j := pg_temp.as_user(p_owner, $q$select public.list_employees(null, 'inactive')::text$q$)::jsonb;
  perform pg_temp.ok('inactive view', (v_j ->> 'total')::int = 1);
  perform public.employee_set_status(p_manager, v_sita, 'active', null, '2026-11-26');
  select count(*) into v_n from public.audit_logs
  where table_name = 'employees' and record_id = v_sita::text and action in ('deactivate', 'reactivate');
  perform pg_temp.ok('status changes audited', v_n = 2);

  -- 6. Delete only unused.
  perform pg_temp.ok('linked employee cannot be deleted',
    pg_temp.state_of(format('select public.employee_delete(%L, %L)', p_owner, v_ram)) = '23514');
  perform public.employee_delete(p_owner, v_sita);
  perform pg_temp.ok('unused employee deleted (soft) and gone from the list',
    (select deleted_at is not null from public.employees where id = v_sita)
    and (pg_temp.as_user(p_owner, 'select public.list_employees()::text')::jsonb ->> 'total')::int = 1);
  perform pg_temp.ok('a deleted code can be used again',
    public.employee_save(p_owner, null, '{"code":"EMP-0002","full_name":"New","employment_type":"contract","designation":"Driver","joined_on":"2026-11-25"}') is not null);
  perform pg_temp.ok('other school cannot touch it',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"designation":"X"}'')', q_owner, v_ram)) = 'P0002');

  -- 7. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', p_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('no direct writes',
    pg_temp.error_as('authenticated', 'update public.employees set designation = ''x''') = '42501');
  perform pg_temp.ok('save function closed to app users',
    pg_temp.error_as('authenticated', format('select public.employee_save(%L, null, ''{}'')', p_owner)) = '42501');
  perform pg_temp.ok('actor_school is internal',
    pg_temp.error_as('service_role', format('select public.actor_school(%L, ''{owner}'')', p_owner)) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T1.7 employee checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
