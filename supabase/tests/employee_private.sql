-- D-081 checks: PAN/citizenship, bank and SSF/PF fields of employees are readable only by
-- the Owner, the Accountant and the employee themself; Manager and Teacher are denied at
-- the database level; the values are masked in audit_logs.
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
  ('e1000000-0000-0000-0000-000000000001', 'owner@t.test'),
  ('e1000000-0000-0000-0000-000000000002', 'manager@t.test'),
  ('e1000000-0000-0000-0000-000000000003', 'acct@t.test'),
  ('e1000000-0000-0000-0000-000000000004', 'teacher@t.test'),
  ('e1000000-0000-0000-0000-000000000005', 'self@t.test');
insert into public.schools (id, name) values ('e1111111-0000-0000-0000-000000000000', 'Test School T');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e1000000-0000-0000-0000-000000000001', 'e1111111-0000-0000-0000-000000000000', 'T Owner', 'towner'),
  ('e1000000-0000-0000-0000-000000000002', 'e1111111-0000-0000-0000-000000000000', 'T Manager', 'tmanager'),
  ('e1000000-0000-0000-0000-000000000003', 'e1111111-0000-0000-0000-000000000000', 'T Acct', 'tacct'),
  ('e1000000-0000-0000-0000-000000000004', 'e1111111-0000-0000-0000-000000000000', 'T Teacher', 'tteacher'),
  ('e1000000-0000-0000-0000-000000000005', 'e1111111-0000-0000-0000-000000000000', 'T Self', 'tself');
insert into public.user_roles (school_id, user_id, role) values
  ('e1111111-0000-0000-0000-000000000000', 'e1000000-0000-0000-0000-000000000001', 'owner'),
  ('e1111111-0000-0000-0000-000000000000', 'e1000000-0000-0000-0000-000000000002', 'manager'),
  ('e1111111-0000-0000-0000-000000000000', 'e1000000-0000-0000-0000-000000000003', 'accountant'),
  ('e1111111-0000-0000-0000-000000000000', 'e1000000-0000-0000-0000-000000000004', 'teacher'),
  ('e1111111-0000-0000-0000-000000000000', 'e1000000-0000-0000-0000-000000000005', 'teacher');

do $$
declare
  t_owner constant uuid := 'e1000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e1000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e1000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e1000000-0000-0000-0000-000000000004';
  t_self constant uuid := 'e1000000-0000-0000-0000-000000000005';
  v_emp uuid;
  v_j jsonb;
  v_audit text;
  v_col text;
begin
  v_emp := public.employee_save(t_owner, null, '{"code":"P-1","full_name":"Gita Rai",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14",
    "pan_or_citizenship_no":"PAN-998877","bank_name":"Demo Bank","bank_account_no":"0011223344",
    "bank_account_name":"Gita Rai","ssf_pf_no":"SSF-5566"}', '198.51.100.60');
  update public.profiles set employee_id = v_emp where user_id = t_self;

  -- 1. Direct column reads: denied for every signed-in role (column privileges).
  foreach v_col in array array['pan_or_citizenship_no', 'bank_name', 'bank_account_no',
                               'bank_account_name', 'ssf_pf_no'] loop
    perform pg_temp.ok('manager cannot select ' || v_col,
      pg_temp.as_user(t_manager, format('select %I from public.employees limit 1', v_col)) = 'ERROR:42501');
    perform pg_temp.ok('teacher cannot select ' || v_col,
      pg_temp.as_user(t_teacher, format('select %I from public.employees limit 1', v_col)) = 'ERROR:42501');
  end loop;
  perform pg_temp.ok('select * is refused too (no way around the column rule)',
    pg_temp.as_user(t_manager, 'select count(*)::text from (select * from public.employees) x') = 'ERROR:42501');
  perform pg_temp.ok('other columns stay readable for the manager',
    pg_temp.as_user(t_manager, format('select full_name from public.employees where id = %L', v_emp)) = 'Gita Rai');

  -- 2. The private-fields function: O, A and the employee themself only.
  perform pg_temp.ok('owner reads the private fields',
    pg_temp.as_user(t_owner, format('select public.employee_private_fields(%L) ->> ''bank_account_no''', v_emp)) = '0011223344');
  perform pg_temp.ok('accountant reads the private fields',
    pg_temp.as_user(t_acct, format('select public.employee_private_fields(%L) ->> ''pan_or_citizenship_no''', v_emp)) = 'PAN-998877');
  perform pg_temp.ok('the employee reads own private fields',
    pg_temp.as_user(t_self, format('select public.employee_private_fields(%L) ->> ''ssf_pf_no''', v_emp)) = 'SSF-5566');
  perform pg_temp.ok('manager gets nothing',
    pg_temp.as_user(t_manager, format('select coalesce(public.employee_private_fields(%L)::text, ''null'')', v_emp)) = 'null');
  perform pg_temp.ok('another teacher gets nothing',
    pg_temp.as_user(t_teacher, format('select coalesce(public.employee_private_fields(%L)::text, ''null'')', v_emp)) = 'null');

  -- 3. The list: private keys for O/A only.
  v_j := pg_temp.as_user(t_manager, 'select public.list_employees()::text')::jsonb;
  perform pg_temp.ok('manager list has none of the private keys',
    not (v_j -> 'rows' -> 0 ?| array['pan_or_citizenship_no', 'bank_name', 'bank_account_no',
                                     'bank_account_name', 'ssf_pf_no'])
    and v_j #>> '{rows,0,full_name}' = 'Gita Rai', v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.list_employees()::text')::jsonb;
  perform pg_temp.ok('accountant list has them', v_j #>> '{rows,0,bank_account_no}' = '0011223344');

  -- 4. Writing them: Manager refused; Owner allowed.
  perform pg_temp.ok('manager cannot set bank details',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"bank_account_no":"999"}'')', t_manager, v_emp)) = '42501');
  perform pg_temp.ok('manager can still edit other fields',
    pg_temp.state_of(format('select public.employee_save(%L, %L, ''{"designation":"Senior Teacher"}'')', t_manager, v_emp)) = 'none');
  perform public.employee_save(t_owner, v_emp, '{"bank_account_no":"5555666677"}', '198.51.100.61');

  -- 5. Audit: values masked on create and update, never the real number.
  select string_agg(coalesce(before::text, '') || ' ' || coalesce(after::text, ''), ' | ') into v_audit
  from public.audit_logs where table_name = 'employees' and record_id = v_emp::text;
  perform pg_temp.ok('audit never holds the private values',
    v_audit not like '%0011223344%' and v_audit not like '%5555666677%' and v_audit not like '%PAN-998877%'
    and v_audit not like '%SSF-5566%' and v_audit not like '%Demo Bank%', v_audit);
  perform pg_temp.ok('audit shows that a private field changed',
    exists (select 1 from public.audit_logs where table_name = 'employees' and record_id = v_emp::text
            and action = 'update' and before ->> 'bank_account_no' = '***' and after ->> 'bank_account_no' = '***'));
  perform pg_temp.ok('non-private fields stay readable in the audit',
    exists (select 1 from public.audit_logs where table_name = 'employees' and record_id = v_emp::text
            and action = 'update' and after ->> 'designation' = 'Senior Teacher'));
end;
$$;

do $$
begin
  raise notice 'D-081 employee private field checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
