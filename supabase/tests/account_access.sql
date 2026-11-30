-- T1.3 Account Access checks: Owner-only management, school scope, the "keep one
-- active Owner" rules, audit, the Owner list and the two-Owner warning count.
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

-- SQLSTATE of p_sql run as the current admin role, or 'none'.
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
  ('e0000000-0000-0000-0000-000000000001', 'owner@e.test'),
  ('e0000000-0000-0000-0000-000000000002', 'manager@e.test'),
  ('e0000000-0000-0000-0000-000000000003', 'acct.e00000000000@no-email.schoolflow.invalid'),
  ('e0000000-0000-0000-0000-000000000004', 'owner2@e.test'),
  ('e0000000-0000-0000-0000-000000000009', 'owner@h.test'),
  ('e0000000-0000-0000-0000-000000000010', 'staff@h.test');
insert into public.schools (id, name) values
  ('eeeeeeee-0000-0000-0000-000000000000', 'Test School E'),
  ('88888888-0000-0000-0000-000000000000', 'Test School H');
insert into public.profiles (user_id, school_id, full_name, username, email) values
  ('e0000000-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000000', 'E Owner', 'eowner', 'owner@e.test'),
  ('e0000000-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000000', 'E Manager', 'emanager', 'manager@e.test'),
  ('e0000000-0000-0000-0000-000000000009', '88888888-0000-0000-0000-000000000000', 'H Owner', 'howner', 'owner@h.test'),
  ('e0000000-0000-0000-0000-000000000010', '88888888-0000-0000-0000-000000000000', 'H Staff', 'hstaff', 'staff@h.test');
insert into public.user_roles (school_id, user_id, role) values
  ('eeeeeeee-0000-0000-0000-000000000000', 'e0000000-0000-0000-0000-000000000001', 'owner'),
  ('eeeeeeee-0000-0000-0000-000000000000', 'e0000000-0000-0000-0000-000000000002', 'manager'),
  ('88888888-0000-0000-0000-000000000000', 'e0000000-0000-0000-0000-000000000009', 'owner'),
  ('88888888-0000-0000-0000-000000000000', 'e0000000-0000-0000-0000-000000000010', 'teacher');

do $$
declare
  e_owner constant uuid := 'e0000000-0000-0000-0000-000000000001';
  e_manager constant uuid := 'e0000000-0000-0000-0000-000000000002';
  e_acct constant uuid := 'e0000000-0000-0000-0000-000000000003';
  e_owner2 constant uuid := 'e0000000-0000-0000-0000-000000000004';
  h_owner constant uuid := 'e0000000-0000-0000-0000-000000000009';
  h_staff constant uuid := 'e0000000-0000-0000-0000-000000000010';
  v_j jsonb;
  v_n integer;
begin
  -- 1. Create: username-only Accountant (no email), starts with a forced change.
  perform public.account_create(e_owner, e_acct, 'Acct', 'E Accountant', null, '9800000003',
    array['accountant']::public.app_role[], '198.51.100.20');
  select jsonb_build_object('u', username, 'e', email, 'm', must_change_password, 's', school_id)
    into v_j from public.profiles where user_id = e_acct;
  perform pg_temp.ok('created in the Owner''s school, username lowercased, must change',
    v_j = jsonb_build_object('u', 'acct', 'e', null, 'm', true,
                             's', 'eeeeeeee-0000-0000-0000-000000000000'), v_j::text);
  select count(*) into v_n from public.audit_logs
  where action = 'create' and record_id = e_acct::text and user_id = e_owner
    and after ->> 'username' = 'acct' and after -> 'roles' = '["accountant"]';
  perform pg_temp.ok('create is audited with the new values', v_n = 1);

  -- 2. Rules on create.
  perform pg_temp.ok('Manager cannot create users',
    pg_temp.state_of(format('select public.account_create(%L, %L, ''x1'', ''X'', null, null, ''{teacher}'')',
      e_manager, e_owner2)) = '42501');
  perform pg_temp.ok('Owner role needs a real email',
    pg_temp.state_of(format('select public.account_create(%L, %L, ''o2'', ''O2'', null, null, ''{owner}'')',
      e_owner, e_owner2)) = '22023');
  perform pg_temp.ok('at least one role',
    pg_temp.state_of(format('select public.account_create(%L, %L, ''o2'', ''O2'', null, null, ''{}'')',
      e_owner, e_owner2)) = '22023');
  perform pg_temp.ok('username unique in the school',
    pg_temp.state_of(format('select public.account_create(%L, %L, ''emanager'', ''Dup'', ''owner2@e.test'', null, ''{teacher}'')',
      e_owner, e_owner2)) = '23505');

  -- 3. Owner count and warning: one Owner, then two.
  perform pg_temp.ok('one active Owner',
    pg_temp.as_user(e_owner, 'select public.active_owner_count()::text') = '1');
  perform public.account_create(e_owner, e_owner2, 'eowner2', 'E Owner Two', 'Owner2@E.test', null,
    array['owner', 'accountant']::public.app_role[]);
  perform pg_temp.ok('new Owner cannot manage accounts before setting a password',
    pg_temp.state_of(format('select public.account_unlock(%L, %L)', e_owner2, e_acct)) = '42501');
  update public.profiles set must_change_password = false where user_id = e_owner2;
  perform pg_temp.ok('two active Owners after adding one',
    pg_temp.as_user(e_owner, 'select public.active_owner_count()::text') = '2');
  perform pg_temp.ok('non-Owner gets no count',
    pg_temp.as_user(e_manager, 'select coalesce(public.active_owner_count()::text, ''null'')') = 'null');

  -- 4. Update: roles change and are audited; email lowercased.
  perform public.account_update(e_owner, e_acct, 'E Accountant', 'Acct@E.test', null,
    array['accountant', 'teacher']::public.app_role[]);
  select count(*) into v_n from public.audit_logs
  where action = 'update' and record_id = e_acct::text
    and before -> 'roles' = '["accountant"]' and after -> 'roles' = '["accountant", "teacher"]'
    and after ->> 'email' = 'acct@e.test';
  perform pg_temp.ok('role change audited with before/after', v_n = 1);

  -- 5. Status rules.
  perform pg_temp.ok('cannot deactivate yourself',
    pg_temp.state_of(format('select public.account_set_status(%L, %L, ''inactive'')', e_owner, e_owner)) = '23514');
  perform public.account_set_status(e_owner, e_acct, 'inactive', '198.51.100.21');
  perform pg_temp.ok('deactivated user sees nothing',
    pg_temp.as_user(e_acct, 'select coalesce(public.auth_school_id()::text, ''none'')') = 'none');
  select count(*) into v_n from public.audit_logs where action = 'deactivate' and record_id = e_acct::text;
  perform pg_temp.ok('deactivation audited', v_n = 1);
  perform public.account_set_status(e_owner, e_acct, 'active');
  select count(*) into v_n from public.audit_logs where action = 'reactivate' and record_id = e_acct::text;
  perform pg_temp.ok('reactivation audited', v_n = 1);

  -- 6. Keep at least one active Owner.
  perform public.account_set_status(e_owner, e_owner2, 'inactive');
  perform pg_temp.ok('warning count back to one',
    pg_temp.as_user(e_owner, 'select public.active_owner_count()::text') = '1');
  perform public.account_set_status(e_owner, e_owner2, 'active');
  perform public.account_update(e_owner2, e_owner, 'E Owner', 'owner@e.test', null,
    array['manager']::public.app_role[]);
  perform pg_temp.ok('an Owner can be demoted while another Owner remains',
    pg_temp.as_user(e_owner2, 'select public.active_owner_count()::text') = '1');
  perform pg_temp.ok('the last Owner cannot be demoted',
    pg_temp.state_of(format('select public.account_update(%L, %L, ''x'', ''owner2@e.test'', null, ''{manager}'')',
      e_owner2, e_owner2)) = '23514');
  perform pg_temp.ok('a demoted Owner can no longer manage accounts',
    pg_temp.state_of(format('select public.account_set_status(%L, %L, ''inactive'')', e_owner, e_acct)) = '42501');
  perform public.account_update(e_owner2, e_owner, 'E Owner', 'owner@e.test', null,
    array['owner']::public.app_role[]);

  -- 7. Password reset mark, unlock, two-factor reset.
  update public.profiles set must_change_password = false where user_id = e_acct;
  perform public.account_mark_password_reset(e_owner, e_acct, '198.51.100.22');
  perform pg_temp.ok('reset sets the forced change',
    (select must_change_password from public.profiles where user_id = e_acct));
  select count(*) into v_n from public.audit_logs
  where action = 'reset_password' and record_id = e_acct::text and after::text not like '%password"%:%"%';
  perform pg_temp.ok('reset audited without any password', v_n = 1);
  perform pg_temp.ok('own password is not reset here',
    pg_temp.state_of(format('select public.account_mark_password_reset(%L, %L)', e_owner, e_owner)) = '23514');

  insert into public.login_locks (key, school_id, user_id, locked_until)
  values ('user:' || e_acct, 'eeeeeeee-0000-0000-0000-000000000000', e_acct, now() + interval '15 minutes');
  perform pg_temp.ok('unlock ends a lock', public.account_unlock(e_owner, e_acct, '198.51.100.23'));
  perform pg_temp.ok('gate is open after unlock',
    public.auth_login_gate('user:' || e_acct, 'x') ->> 'lockedUntil' is null);
  perform pg_temp.ok('unlock without a lock does nothing', not public.account_unlock(e_owner, e_acct));
  select count(*) into v_n from public.audit_logs where action = 'unlock' and record_id = e_acct::text;
  perform pg_temp.ok('unlock audited once', v_n = 1);

  perform public.account_mark_mfa_reset(e_owner, e_owner2);
  perform pg_temp.ok('two-factor reset only for another Owner (self)',
    pg_temp.state_of(format('select public.account_mark_mfa_reset(%L, %L)', e_owner, e_owner)) = '23514');
  -- T7.4 (D-142): any account that chose to enrol can be reset, not only Owners.
  perform pg_temp.ok('two-factor reset for a non-Owner account too',
    pg_temp.state_of(format('select public.account_mark_mfa_reset(%L, %L)', e_owner, e_manager)) = 'none');

  -- 8. School scope: an Owner of H cannot touch E's users (reported as not found).
  perform pg_temp.ok('other school: status change refused as not found',
    pg_temp.state_of(format('select public.account_set_status(%L, %L, ''inactive'')', h_owner, e_acct)) = 'P0002');
  perform pg_temp.ok('other school: reset refused as not found',
    pg_temp.state_of(format('select public.account_mark_password_reset(%L, %L)', h_owner, e_acct)) = 'P0002');

  -- 9. Owner list.
  v_j := pg_temp.as_user(e_owner, 'select public.list_accounts()::text')::jsonb;
  perform pg_temp.ok('Owner list shows the school''s 4 users and the Owner count',
    (v_j ->> 'total')::int = 4 and (v_j ->> 'activeOwners')::int = 2, v_j::text);
  v_j := pg_temp.as_user(e_owner, 'select public.list_accounts(''ACCT'')::text')::jsonb;
  perform pg_temp.ok('search by username finds the accountant',
    (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,username}' = 'acct'
    and v_j #> '{rows,0,roles}' = '["accountant", "teacher"]');
  v_j := pg_temp.as_user(e_owner, 'select public.list_accounts(null, ''inactive'')::text')::jsonb;
  perform pg_temp.ok('status filter', (v_j ->> 'total')::int = 0);
  perform pg_temp.ok('non-Owner gets no list',
    pg_temp.as_user(e_manager, 'select coalesce(public.list_accounts()::text, ''null'')') = 'null');
  perform pg_temp.ok('H owner sees only H users',
    (pg_temp.as_user(h_owner, 'select public.list_accounts()::text')::jsonb ->> 'total')::int = 2);

  -- 10. App roles cannot call the management functions.
  perform set_config('request.jwt.claims', json_build_object('sub', e_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('Owner session cannot call account_create directly',
    pg_temp.error_as('authenticated', format(
      'select public.account_create(%L, %L, ''z'', ''Z'', null, null, ''{teacher}'')', e_owner, e_owner2)) = '42501');
  perform pg_temp.ok('Owner session cannot call account_set_status directly',
    pg_temp.error_as('authenticated', format(
      'select public.account_set_status(%L, %L, ''inactive'')', e_owner, e_acct)) = '42501');
  perform pg_temp.ok('internal helper closed to service_role',
    pg_temp.error_as('service_role', format('select public.account_owner_school(%L)', e_owner)) = '42501');
  perform pg_temp.ok('anon cannot list accounts',
    pg_temp.error_as('anon', 'select public.list_accounts()') = '42501');
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.ok('H staff unaffected', (select status from public.profiles where user_id = h_staff) = 'active');
end;
$$;

do $$
begin
  raise notice 'T1.3 account access checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
