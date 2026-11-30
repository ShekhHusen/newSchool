-- T7.7 support requests (D-145): any staff member reports a problem from the page they are
-- on; numbers per school without gaps; the Owner sees all and moves them on (fixed / closed
-- need a note); others see only their own; another school sees nothing. Audited. Own ids
-- only ("Test School SU"). Rolled back.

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
  return 'ok';
exception when others then
  return sqlstate;
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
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
  ('fd000000-0000-0000-0000-000000000001', 'owner@su.test'),
  ('fd000000-0000-0000-0000-000000000002', 'manager@su.test'),
  ('fd000000-0000-0000-0000-000000000003', 'acct@su.test'),
  ('fd000000-0000-0000-0000-000000000004', 'teacher@su.test'),
  ('fd000000-0000-0000-0000-000000000006', 'owner@sv.test');
insert into public.schools (id, name) values
  ('fd111111-0000-0000-0000-000000000000', 'Test School SU'),
  ('fd222222-0000-0000-0000-000000000000', 'Test School SV');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fd000000-0000-0000-0000-000000000001', 'fd111111-0000-0000-0000-000000000000', 'SU Owner', 'suowner'),
  ('fd000000-0000-0000-0000-000000000002', 'fd111111-0000-0000-0000-000000000000', 'SU Manager', 'sumanager'),
  ('fd000000-0000-0000-0000-000000000003', 'fd111111-0000-0000-0000-000000000000', 'SU Acct', 'suacct'),
  ('fd000000-0000-0000-0000-000000000004', 'fd111111-0000-0000-0000-000000000000', 'SU Teacher', 'suteacher'),
  ('fd000000-0000-0000-0000-000000000006', 'fd222222-0000-0000-0000-000000000000', 'SV Owner', 'svowner');
insert into public.user_roles (school_id, user_id, role) values
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000001', 'owner'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000002', 'manager'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000003', 'accountant'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000004', 'teacher'),
  ('fd222222-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000006', 'owner');

do $$
declare
  t_owner constant uuid := 'fd000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fd000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fd000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fd000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'fd000000-0000-0000-0000-000000000006';
  v_a jsonb; v_b jsonb; v_c jsonb; v_list jsonb;
begin
  -- 1. Reporting.
  v_a := public.support_request_create(t_acct, '/money-in/fees', 'Receipt does not print', 'Clicked Print, nothing happened.', 'blocking', '10.0.0.3');
  v_b := public.support_request_create(t_teacher, '/attendance', 'Section list is empty', null, 'normal');
  v_c := public.support_request_create(t_acct, null, 'Day Book total looks wrong', null, null);
  perform pg_temp.ok('numbered 1, 2, 3 per school', (v_a ->> 'requestNo')::int = 1 and (v_b ->> 'requestNo')::int = 2 and (v_c ->> 'requestNo')::int = 3);
  perform pg_temp.ok('another school starts at 1',
    (public.support_request_create(t_other, '/', 'Login page is slow today', null, 'normal') ->> 'requestNo')::int = 1);
  perform pg_temp.ok('short summary, long details, bad urgency or page refused',
    pg_temp.state_of(format('select public.support_request_create(%L, null, ''bad'', null, null)', t_acct)) = '22023'
    and pg_temp.state_of(format('select public.support_request_create(%L, null, ''Five or more'', %L, null)', t_acct, repeat('x', 2001))) = '22023'
    and pg_temp.state_of(format('select public.support_request_create(%L, null, ''Five or more'', null, ''urgent'')', t_acct)) = '22023'
    and pg_temp.state_of(format('select public.support_request_create(%L, ''https://evil.example'', ''Five or more'', null, null)', t_acct)) = '22023');

  -- 2. Who sees what.
  v_list := pg_temp.as_user(t_owner, 'select public.support_request_list()::text')::jsonb;
  perform pg_temp.ok('the Owner sees all 3 active; the blocking one first',
    (v_list ->> 'total')::int = 3 and (v_list ->> 'blocking')::int = 1 and (v_list ->> 'owner')::boolean
    and (v_list #>> '{rows,0,requestNo}')::int = 1 and v_list #>> '{rows,0,createdBy}' = 'SU Acct'
    and v_list #>> '{rows,0,page}' = '/money-in/fees', v_list::text);
  v_list := pg_temp.as_user(t_acct, 'select public.support_request_list()::text')::jsonb;
  perform pg_temp.ok('the Accountant sees only own (2)', (v_list ->> 'total')::int = 2 and not (v_list ->> 'owner')::boolean);
  v_list := pg_temp.as_user(t_manager, 'select public.support_request_list()::text')::jsonb;
  perform pg_temp.ok('the Manager sees only own (none)', (v_list ->> 'total')::int = 0);
  v_list := pg_temp.as_user(t_teacher, 'select public.support_request_list()::text')::jsonb;
  perform pg_temp.ok('the Teacher sees own (1)', (v_list ->> 'total')::int = 1 and v_list #>> '{rows,0,summary}' = 'Section list is empty');
  v_list := pg_temp.as_user(t_other, 'select public.support_request_list()::text')::jsonb;
  perform pg_temp.ok('another school''s Owner sees only its own', (v_list ->> 'total')::int = 1 and v_list #>> '{rows,0,summary}' = 'Login page is slow today');
  v_list := pg_temp.as_user(t_owner, 'select public.support_request_list(''active'', 1, 1)::text')::jsonb;
  perform pg_temp.ok('server paging', jsonb_array_length(v_list -> 'rows') = 1 and (v_list ->> 'total')::int = 3);

  -- 3. The Owner moves requests on.
  perform public.support_request_update(t_owner, (v_a ->> 'id')::uuid, 'in_progress');
  perform pg_temp.ok('fixed needs a note',
    pg_temp.state_of(format('select public.support_request_update(%L, %L, ''fixed'')', t_owner, v_a ->> 'id')) = '22023');
  perform public.support_request_update(t_owner, (v_a ->> 'id')::uuid, 'fixed', 'Pop-ups were blocked in the browser; allowed them.');
  perform pg_temp.ok('only the Owner updates; another school''s Owner gets not found',
    pg_temp.state_of(format('select public.support_request_update(%L, %L, ''closed'', ''done'')', t_manager, v_b ->> 'id')) = '42501'
    and pg_temp.state_of(format('select public.support_request_update(%L, %L, ''closed'', ''done'')', t_acct, v_b ->> 'id')) = '42501'
    and pg_temp.state_of(format('select public.support_request_update(%L, %L, ''closed'', ''done'')', t_other, v_b ->> 'id')) = 'P0002'
    and pg_temp.state_of(format('select public.support_request_update(%L, %L, ''done'')', t_owner, v_b ->> 'id')) = '22023');
  v_list := pg_temp.as_user(t_acct, 'select public.support_request_list(''fixed'')::text')::jsonb;
  perform pg_temp.ok('the reporter sees it fixed with the note',
    (v_list ->> 'total')::int = 1 and v_list #>> '{rows,0,resolution}' like 'Pop-ups were blocked%'
    and v_list #>> '{rows,0,updatedBy}' = 'SU Owner');
  v_list := pg_temp.as_user(t_owner, 'select public.support_request_list()::text')::jsonb;
  perform pg_temp.ok('active now 2, none blocking', (v_list ->> 'total')::int = 2 and (v_list ->> 'blocking')::int = 0);
  v_list := pg_temp.as_user(t_owner, 'select public.support_request_list(null)::text')::jsonb;
  perform pg_temp.ok('all statuses: 3', (v_list ->> 'total')::int = 3);

  -- 4. Access and audit.
  perform pg_temp.ok('no direct table access; writes are service role only',
    pg_temp.as_user(t_owner, 'select count(*)::text from public.support_requests') = 'ERROR:42501'
    and not has_function_privilege('authenticated', 'public.support_request_create(uuid, text, text, text, text, text)', 'execute')
    and not has_function_privilege('authenticated', 'public.support_request_update(uuid, uuid, text, text, text)', 'execute')
    and has_function_privilege('service_role', 'public.support_request_update(uuid, uuid, text, text, text)', 'execute'));
  perform pg_temp.ok('created and updated audited',
    (select count(*) from public.audit_logs where table_name = 'support_requests'
       and school_id = 'fd111111-0000-0000-0000-000000000000') = 5
    and exists (select 1 from public.audit_logs where table_name = 'support_requests' and record_id = v_a ->> 'id'
       and after ->> 'status' = 'fixed' and before ->> 'status' = 'in_progress' and user_id = t_owner));
end;
$$;

select 'support_requests: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
