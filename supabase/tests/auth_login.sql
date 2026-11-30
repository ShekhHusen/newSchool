-- T1.2 auth checks: username/email resolution, lockout, forgot-password limit,
-- forced password change (RLS hides data until done), get_me, and grants.
-- Run: `pnpm db:test`, or paste into the Supabase SQL Editor. Pass = no error.
-- One transaction, rolled back: nothing is kept.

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

-- Runs p_sql as a signed-in user and returns its single text result.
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

-- Returns the SQLSTATE p_sql raises as p_role ('authenticated' or 'anon'), or 'none'.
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
  ('c0000000-0000-0000-0000-000000000001', 'owner@c.test'),
  ('c0000000-0000-0000-0000-000000000002', 'clerk.0c0000000000@no-email.schoolflow.invalid'),
  ('c0000000-0000-0000-0000-000000000003', 'temp@c.test'),
  ('c0000000-0000-0000-0000-000000000004', 'gone@c.test');

insert into public.schools (id, name) values ('cccccccc-0000-0000-0000-000000000000', 'Test School C');

insert into public.profiles (user_id, school_id, full_name, username, email, status, must_change_password) values
  ('c0000000-0000-0000-0000-000000000001', 'cccccccc-0000-0000-0000-000000000000', 'C Owner', 'zzt-cowner', 'owner@c.test', 'active', false),
  ('c0000000-0000-0000-0000-000000000002', 'cccccccc-0000-0000-0000-000000000000', 'C Clerk', 'zzt-clerk', null, 'active', false),
  ('c0000000-0000-0000-0000-000000000003', 'cccccccc-0000-0000-0000-000000000000', 'C Temp', 'zzt-temp', 'temp@c.test', 'active', true),
  ('c0000000-0000-0000-0000-000000000004', 'cccccccc-0000-0000-0000-000000000000', 'C Gone', 'zzt-gone', 'gone@c.test', 'inactive', false);

insert into public.user_roles (school_id, user_id, role) values
  ('cccccccc-0000-0000-0000-000000000000', 'c0000000-0000-0000-0000-000000000001', 'owner'),
  ('cccccccc-0000-0000-0000-000000000000', 'c0000000-0000-0000-0000-000000000001', 'accountant'),
  ('cccccccc-0000-0000-0000-000000000000', 'c0000000-0000-0000-0000-000000000002', 'teacher'),
  ('cccccccc-0000-0000-0000-000000000000', 'c0000000-0000-0000-0000-000000000003', 'manager');

insert into public.fiscal_years (school_id, label_bs, start_date, end_date, status) values
  ('cccccccc-0000-0000-0000-000000000000', '2083/84',
   (now() at time zone 'Asia/Kathmandu')::date - 10, (now() at time zone 'Asia/Kathmandu')::date + 300, 'open');

do $$
declare
  c_owner constant uuid := 'c0000000-0000-0000-0000-000000000001';
  c_clerk constant uuid := 'c0000000-0000-0000-0000-000000000002';
  c_temp constant uuid := 'c0000000-0000-0000-0000-000000000003';
  c_gone constant uuid := 'c0000000-0000-0000-0000-000000000004';
  k_owner constant text := 'user:c0000000-0000-0000-0000-000000000001';
  v_row record;
  v_n integer;
  v_j jsonb;
  v_locked timestamptz;
  i integer;
begin
  -- 1. Resolve username or email (case and spaces ignored).
  select * into v_row from public.auth_resolve_login('  ZZT-COwner ');
  perform pg_temp.ok('username resolves to the account', v_row.user_id = c_owner
    and v_row.login_email = 'owner@c.test' and v_row.has_real_email and v_row.is_active);
  select * into v_row from public.auth_resolve_login('Owner@C.Test');
  perform pg_temp.ok('email resolves to the same account', v_row.user_id = c_owner);
  select * into v_row from public.auth_resolve_login('zzt-clerk');
  perform pg_temp.ok('user without email: login email is the placeholder, no real email',
    v_row.user_id = c_clerk and not v_row.has_real_email
    and v_row.login_email like '%@no-email.schoolflow.invalid');
  select count(*) into v_n from public.auth_resolve_login('zzt-nobody-unknown');
  perform pg_temp.ok('unknown username resolves to nothing', v_n = 0);
  select count(*) into v_n from public.auth_resolve_login('');
  perform pg_temp.ok('empty identifier resolves to nothing', v_n = 0);
  select * into v_row from public.auth_resolve_login('zzt-gone');
  perform pg_temp.ok('inactive account is reported as inactive', not v_row.is_active);

  -- 2. Lockout: 4 failures keep it open, the 5th locks for 15 minutes.
  for i in 1..4 loop
    v_j := public.auth_login_record(k_owner, c_owner, '198.51.100.1', false);
  end loop;
  perform pg_temp.ok('4 failures do not lock', v_j ->> 'lockedUntil' is null);
  v_j := public.auth_login_record(k_owner, c_owner, '198.51.100.1', false);
  v_locked := (v_j ->> 'lockedUntil')::timestamptz;
  perform pg_temp.ok('5th failure locks for 15 minutes',
    v_locked = now() + interval '15 minutes', v_j::text);
  v_j := public.auth_login_gate(k_owner, '198.51.100.1');
  perform pg_temp.ok('gate reports the lock (right password is not even checked)',
    (v_j ->> 'lockedUntil')::timestamptz = v_locked);
  perform pg_temp.ok('gate counts IP failures for the slowdown', (v_j ->> 'ipFailures')::int = 5);
  v_j := public.auth_login_record(k_owner, c_owner, '198.51.100.1', false, true);
  perform pg_temp.ok('a blocked attempt does not extend the lock',
    (v_j ->> 'lockedUntil')::timestamptz = v_locked);
  select count(*) into v_n from public.audit_logs
  where user_id = c_owner and action in ('login_failed', 'account_locked', 'login_blocked');
  perform pg_temp.ok('failures, the lock and the blocked try are audited', v_n = 7, v_n::text);

  -- 3. After the lock ends the user gets a fresh window (D-153: the lock is per account + IP).
  update public.login_attempts set at = at - interval '20 minutes' where key = k_owner;
  update public.login_locks set locked_until = now() - interval '5 minutes'
  where key = k_owner || '@198.51.100.1';
  v_j := public.auth_login_gate(k_owner, '198.51.100.1');
  perform pg_temp.ok('lock has ended', v_j ->> 'lockedUntil' is null);
  v_j := public.auth_login_record(k_owner, c_owner, '198.51.100.1', false);
  perform pg_temp.ok('one failure after the lock does not relock', v_j ->> 'lockedUntil' is null);

  -- 4. A success resets the count.
  v_j := public.auth_login_record(k_owner, c_owner, '198.51.100.1', true);
  for i in 1..4 loop
    v_j := public.auth_login_record(k_owner, c_owner, '198.51.100.1', false);
  end loop;
  perform pg_temp.ok('success resets the failure count', v_j ->> 'lockedUntil' is null);
  select count(*) into v_n from public.audit_logs where user_id = c_owner and action = 'login';
  perform pg_temp.ok('successful login is audited', v_n = 1);

  -- 5. Unknown identifiers lock the same way (no account discovery).
  for i in 1..5 loop
    v_j := public.auth_login_record('id:zzt-nobody-unknown', null, '198.51.100.2', false);
  end loop;
  perform pg_temp.ok('unknown identifier locks after 5 failures', v_j ->> 'lockedUntil' is not null);
  perform pg_temp.ok('unknown identifier writes no audit row',
    not exists (select 1 from public.audit_logs where ip = '198.51.100.2'));

  -- 6. Owner unlock (T1.3 sets unlocked_at) ends the lock at once.
  update public.login_locks set unlocked_at = now() where account_key = 'id:zzt-nobody-unknown';
  v_j := public.auth_login_gate('id:zzt-nobody-unknown', '198.51.100.2');
  perform pg_temp.ok('unlocked key is open', v_j ->> 'lockedUntil' is null);

  -- 7. Forgot password: 3 per account per hour, then silently refused.
  for i in 1..3 loop
    perform pg_temp.ok('forgot-password request ' || i || ' allowed',
      public.auth_forgot_password_allow(k_owner, c_owner, '198.51.100.3'));
  end loop;
  perform pg_temp.ok('4th forgot-password request refused',
    not public.auth_forgot_password_allow(k_owner, c_owner, '198.51.100.3'));
  select count(*) into v_n from public.audit_logs
  where user_id = c_owner and action = 'password_reset_requested';
  perform pg_temp.ok('allowed reset requests are audited', v_n = 3);

  -- 8. Forced password change: data hidden, get_me still answers.
  perform pg_temp.ok('must-change user: auth_school_id is null',
    pg_temp.as_user(c_temp, 'select public.auth_school_id()::text') is null);
  perform pg_temp.ok('must-change user: sees no school',
    pg_temp.as_user(c_temp, 'select count(*)::text from public.schools') = '0');
  perform pg_temp.ok('must-change user: has no role',
    pg_temp.as_user(c_temp, 'select public.has_role(''manager'')::text') = 'false');
  v_j := pg_temp.as_user(c_temp, 'select public.get_me()::text')::jsonb;
  perform pg_temp.ok('must-change user: get_me says mustChangePassword',
    (v_j ->> 'mustChangePassword')::boolean and v_j -> 'roles' = '["manager"]'::jsonb, v_j::text);

  perform public.complete_password_change(c_temp, '198.51.100.4');
  perform pg_temp.ok('after the change: school visible',
    pg_temp.as_user(c_temp, 'select count(*)::text from public.schools') = '1');
  select count(*) into v_n from public.profiles
  where user_id = c_temp and not must_change_password and password_changed_at = now();
  perform pg_temp.ok('after the change: flag cleared and time recorded', v_n = 1);
  select count(*) into v_n from public.audit_logs
  where user_id = c_temp and action = 'password_changed'
    and before = '{"must_change_password": true}'::jsonb;
  perform pg_temp.ok('password change is audited with before/after', v_n = 1);

  perform public.start_password_reset(c_temp, '198.51.100.4');
  perform pg_temp.ok('reset link sets the forced change again',
    (pg_temp.as_user(c_temp, 'select public.get_me()::text')::jsonb ->> 'mustChangePassword')::boolean
    and pg_temp.as_user(c_temp, 'select count(*)::text from public.schools') = '0');
  perform pg_temp.ok('authenticated cannot start a reset for someone',
    pg_temp.error_as('authenticated',
      'select public.start_password_reset(''c0000000-0000-0000-0000-000000000001'')') = '42501');
  perform public.complete_password_change(c_temp);

  -- 9. get_me for a normal user, an inactive one and nobody.
  v_j := pg_temp.as_user(c_owner, 'select public.get_me()::text')::jsonb;
  perform pg_temp.ok('get_me: roles, school, current fiscal year',
    v_j -> 'roles' = '["owner", "accountant"]'::jsonb
    and v_j #>> '{school,name}' = 'Test School C'
    and v_j #>> '{currentFiscalYear,label}' = '2083/84'
    and v_j -> 'currentAcademicYear' = 'null'::jsonb
    and not (v_j ->> 'mustChangePassword')::boolean, v_j::text);
  v_j := pg_temp.as_user(c_clerk, 'select public.get_me()::text')::jsonb;
  perform pg_temp.ok('get_me: user without email has email null', v_j -> 'email' = 'null'::jsonb);
  perform pg_temp.ok('get_me: inactive user gets null',
    pg_temp.as_user(c_gone, 'select public.get_me()::text') is null);

  -- 10. Logout event is audited; unknown events are refused.
  perform public.log_auth_event(c_owner, 'logout', '198.51.100.5');
  select count(*) into v_n from public.audit_logs where user_id = c_owner and action = 'logout';
  perform pg_temp.ok('logout is audited', v_n = 1);
  perform pg_temp.ok('unknown auth event refused',
    pg_temp.error_as('postgres', 'select public.log_auth_event(null, ''hack'')') = '22023');

  -- 11. App roles cannot call the auth functions or read the lock tables.
  perform pg_temp.ok('authenticated cannot resolve logins',
    pg_temp.error_as('authenticated', 'select * from public.auth_resolve_login(''zzt-cowner'')') = '42501');
  perform pg_temp.ok('anon cannot resolve logins',
    pg_temp.error_as('anon', 'select * from public.auth_resolve_login(''zzt-cowner'')') = '42501');
  perform pg_temp.ok('authenticated cannot record attempts',
    pg_temp.error_as('authenticated',
      'select public.auth_login_record(''x'', null, null, true)') = '42501');
  perform pg_temp.ok('authenticated cannot clear must_change_password',
    pg_temp.error_as('authenticated',
      'select public.complete_password_change(''c0000000-0000-0000-0000-000000000003'')') = '42501');
  perform pg_temp.ok('anon cannot read the login school name',
    pg_temp.error_as('anon', 'select public.login_school_name()') = '42501');
  perform pg_temp.ok('anon cannot call get_me',
    pg_temp.error_as('anon', 'select public.get_me()') = '42501');
  perform pg_temp.ok('authenticated cannot read login_attempts',
    pg_temp.error_as('authenticated', 'select count(*) from public.login_attempts') = '42501');
  perform pg_temp.ok('authenticated cannot read login_locks',
    pg_temp.error_as('authenticated', 'select count(*) from public.login_locks') = '42501');
  perform pg_temp.ok('service_role can resolve logins',
    pg_temp.error_as('service_role', 'select * from public.auth_resolve_login(''zzt-cowner'')') = 'none');
end;
$$;

do $$
begin
  raise notice 'T1.2 auth checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
