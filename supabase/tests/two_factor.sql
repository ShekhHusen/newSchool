-- T7.4 two-factor gate and break-glass (D-142). The database itself refuses an Owner
-- session that is not at aal2 (password + authenticator code), and any user's session at
-- aal1 once that user has a verified authenticator: auth_school_id() is null, so has_role()
-- is false and RLS reads and signed-in read functions see nothing. get_me() says what is
-- missing. break_glass_record() (service role only) is the maintainer's audited Owner reset.
-- Own ids only ("Test School T2F"). Rolled back.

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

-- Runs p_sql as the signed-in user with the session's assurance level (aal1 / aal2).
create function pg_temp.as_user(p_uid uuid, p_aal text, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, true);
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
  ('f2f00000-0000-0000-0000-000000000001', 'owner@t2f.test'),
  ('f2f00000-0000-0000-0000-000000000002', 'owner2@t2f.test'),
  ('f2f00000-0000-0000-0000-000000000003', 'acct@t2f.test'),
  ('f2f00000-0000-0000-0000-000000000004', 'teacher@t2f.test'),
  ('f2f00000-0000-0000-0000-000000000005', 'twin@t2g.test');
insert into public.schools (id, name) values
  ('f2f11111-0000-0000-0000-000000000000', 'Test School T2F'),
  ('f2f22222-0000-0000-0000-000000000000', 'Test School T2G');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f2f00000-0000-0000-0000-000000000001', 'f2f11111-0000-0000-0000-000000000000', 'T2F Owner', 't2fowner'),
  ('f2f00000-0000-0000-0000-000000000002', 'f2f11111-0000-0000-0000-000000000000', 'T2F Owner Two', 't2fowner2'),
  ('f2f00000-0000-0000-0000-000000000003', 'f2f11111-0000-0000-0000-000000000000', 'T2F Acct', 't2facct'),
  ('f2f00000-0000-0000-0000-000000000004', 'f2f11111-0000-0000-0000-000000000000', 'T2F Teacher', 't2fteacher'),
  ('f2f00000-0000-0000-0000-000000000005', 'f2f22222-0000-0000-0000-000000000000', 'T2G Twin', 't2fowner2');
insert into public.user_roles (school_id, user_id, role) values
  ('f2f11111-0000-0000-0000-000000000000', 'f2f00000-0000-0000-0000-000000000001', 'owner'),
  ('f2f11111-0000-0000-0000-000000000000', 'f2f00000-0000-0000-0000-000000000002', 'owner'),
  ('f2f11111-0000-0000-0000-000000000000', 'f2f00000-0000-0000-0000-000000000003', 'accountant'),
  ('f2f11111-0000-0000-0000-000000000000', 'f2f00000-0000-0000-0000-000000000004', 'teacher'),
  ('f2f22222-0000-0000-0000-000000000000', 'f2f00000-0000-0000-0000-000000000005', 'owner');

-- Owner Two and the Accountant use an authenticator; the Teacher started one and stopped.
-- Supabase's auth.mfa_factors has no defaults: factor_type and both timestamps are required.
insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at) values
  ('f2fa0000-0000-0000-0000-000000000002', 'f2f00000-0000-0000-0000-000000000002', 'totp', 'verified', now(), now()),
  ('f2fa0000-0000-0000-0000-000000000003', 'f2f00000-0000-0000-0000-000000000003', 'totp', 'verified', now(), now()),
  ('f2fa0000-0000-0000-0000-000000000004', 'f2f00000-0000-0000-0000-000000000004', 'totp', 'unverified', now(), now());
-- The Accountant finished enrolling through the app (two_factor_attempt sets the flag;
-- tested below). Owners get it from the user_roles trigger.
update public.profiles set two_factor_required = true where user_id = 'f2f00000-0000-0000-0000-000000000003';

do $$
declare
  o1 constant uuid := 'f2f00000-0000-0000-0000-000000000001';
  o2 constant uuid := 'f2f00000-0000-0000-0000-000000000002';
  ac constant uuid := 'f2f00000-0000-0000-0000-000000000003';
  te constant uuid := 'f2f00000-0000-0000-0000-000000000004';
  sch constant text := 'f2f11111-0000-0000-0000-000000000000';
  v jsonb;
  n integer;
begin
  -- Owner without an authenticator, password only: enrol first, nothing readable.
  perform pg_temp.ok('owner aal1: get_me says enroll',
    pg_temp.as_user(o1, 'aal1', 'select public.get_me() ->> ''twoFactor''') = 'enroll');
  perform pg_temp.ok('owner aal1: get_me still names the roles (for the app)',
    pg_temp.as_user(o1, 'aal1', 'select public.get_me() -> ''roles'' ? ''owner''') = 'true');
  perform pg_temp.ok('owner aal1: no school', pg_temp.as_user(o1, 'aal1', 'select public.auth_school_id()') is null);
  perform pg_temp.ok('owner aal1: has_role(owner) false',
    pg_temp.as_user(o1, 'aal1', 'select public.has_role(''owner'')') = 'false');
  perform pg_temp.ok('owner aal1: profiles not readable',
    pg_temp.as_user(o1, 'aal1', 'select count(*) from public.profiles') = '0');
  perform pg_temp.ok('owner aal1: user_roles not readable',
    pg_temp.as_user(o1, 'aal1', 'select count(*) from public.user_roles') = '0');
  perform pg_temp.ok('owner aal1: Account Access list refused',
    coalesce(pg_temp.as_user(o1, 'aal1', 'select public.list_accounts()::text'), 'null') in ('null', 'ERROR:42501'));
  perform pg_temp.ok('owner aal1: school row not readable',
    pg_temp.as_user(o1, 'aal1', 'select count(*) from public.schools') = '0');

  -- The same Owner after the authenticator code (aal2).
  perform pg_temp.ok('owner aal2: get_me ok',
    pg_temp.as_user(o1, 'aal2', 'select public.get_me() ->> ''twoFactor''') = 'ok');
  perform pg_temp.ok('owner aal2: own school',
    pg_temp.as_user(o1, 'aal2', 'select public.auth_school_id()') = sch);
  perform pg_temp.ok('owner aal2: has_role(owner)',
    pg_temp.as_user(o1, 'aal2', 'select public.has_role(''owner'')') = 'true');
  perform pg_temp.ok('owner aal2: reads own school profiles',
    pg_temp.as_user(o1, 'aal2', 'select count(*) from public.profiles') = '4');
  perform pg_temp.ok('owner aal2: school row readable',
    pg_temp.as_user(o1, 'aal2', 'select count(*) from public.schools') = '1');
  perform pg_temp.ok('owner aal2: Account Access list',
    pg_temp.as_user(o1, 'aal2', 'select (public.list_accounts() ->> ''total'')') = '4');

  -- Owner with an authenticator, password only: verify.
  perform pg_temp.ok('owner with factor aal1: verify',
    pg_temp.as_user(o2, 'aal1', 'select public.get_me() ->> ''twoFactor''') = 'verify');
  perform pg_temp.ok('owner with factor aal1: no school',
    pg_temp.as_user(o2, 'aal1', 'select public.auth_school_id()') is null);
  perform pg_temp.ok('owner with factor aal2: ok',
    pg_temp.as_user(o2, 'aal2', 'select public.auth_school_id()') = sch);
  -- A token without "aal" is not aal2 (the real function, not the shim's default).
  perform pg_temp.ok('no aal claim is not aal2',
    pg_temp.as_user(o2, null, 'select public.get_me() ->> ''twoFactor''') = 'verify');

  -- Accountant who chose to enrol: the same rule; without enrolling nothing changes.
  perform pg_temp.ok('accountant with factor aal1: verify, no school',
    pg_temp.as_user(ac, 'aal1', 'select coalesce(public.auth_school_id()::text, public.get_me() ->> ''twoFactor'')') = 'verify');
  perform pg_temp.ok('accountant with factor aal1: has_role(accountant) false',
    pg_temp.as_user(ac, 'aal1', 'select public.has_role(''accountant'')') = 'false');
  perform pg_temp.ok('accountant aal2: has_role(accountant)',
    pg_temp.as_user(ac, 'aal2', 'select public.has_role(''accountant'')') = 'true');
  perform pg_temp.ok('teacher with only an unfinished factor, aal1: ok',
    pg_temp.as_user(te, 'aal1', 'select public.get_me() ->> ''twoFactor''') = 'ok');
  perform pg_temp.ok('teacher aal1: own school',
    pg_temp.as_user(te, 'aal1', 'select public.auth_school_id()') = sch);
  perform pg_temp.ok('teacher aal1: has_role(teacher)',
    pg_temp.as_user(te, 'aal1', 'select public.has_role(''teacher'')') = 'true');

  -- Password change comes first and still hides the school.
  update public.profiles set must_change_password = true where user_id = te;
  perform pg_temp.ok('must change password: still no school at aal2',
    pg_temp.as_user(te, 'aal2', 'select public.auth_school_id()') is null);
  update public.profiles set must_change_password = false where user_id = te;

  -- A deactivated Owner gets nothing, even at aal2.
  update public.profiles set status = 'inactive' where user_id = o2;
  perform pg_temp.ok('inactive owner aal2: no school, no me',
    pg_temp.as_user(o2, 'aal2', 'select coalesce(public.auth_school_id()::text, public.get_me()::text, ''none'')') = 'none');
  update public.profiles set status = 'active' where user_id = o2;

  -- The helper is internal; the audit functions are service role only.
  perform pg_temp.ok('two_factor_state_of not callable by app users',
    pg_temp.as_user(te, 'aal2', format('select public.two_factor_state_of(%L, ''aal2'')', te)) = 'ERROR:42501');
  perform pg_temp.ok('log_auth_event not callable by app users',
    pg_temp.as_user(o1, 'aal2', format('select public.log_auth_event(%L, ''two_factor_enrolled'')', o1)) = 'ERROR:42501');
  perform pg_temp.ok('break_glass_record not callable by app users',
    pg_temp.as_user(o1, 'aal2', 'select public.break_glass_record(''t2fowner'', ''TICKET-1'', ''the owner lost the phone'')::text') = 'ERROR:42501');
  perform pg_temp.ok('two_factor_state_of not granted to service_role either',
    not has_function_privilege('service_role', 'public.two_factor_state_of(uuid, text)', 'execute'));
  perform pg_temp.ok('break_glass_record granted to service_role',
    has_function_privilege('service_role', 'public.break_glass_record(text, text, text, integer, boolean)', 'execute'));
  perform pg_temp.ok('log_auth_event granted to service_role',
    has_function_privilege('service_role', 'public.log_auth_event(uuid, text, text)', 'execute'));
end;
$$;

-- Audit of two-factor events (service role, as the API calls it).
set local role service_role;
select public.log_auth_event('f2f00000-0000-0000-0000-000000000001', 'two_factor_enrolled', '10.0.0.7');
select public.log_auth_event('f2f00000-0000-0000-0000-000000000001', 'two_factor_verified', '10.0.0.7');
reset role;

do $$
begin
  perform pg_temp.ok('two-factor enrolment and verification audited',
    (select count(*) from public.audit_logs where user_id = 'f2f00000-0000-0000-0000-000000000001'
       and action in ('two_factor_enrolled', 'two_factor_verified') and ip = '10.0.0.7') = 2);
  perform pg_temp.ok('unknown auth event refused',
    pg_temp.state_of('select public.log_auth_event(''f2f00000-0000-0000-0000-000000000001'', ''anything'')') = '22023');
end;
$$;

-- Break-glass: the maintainer resets the first Owner (lost phone, the other Owner away).
insert into public.login_locks (key, school_id, user_id, locked_until)
values ('user:f2f00000-0000-0000-0000-000000000001', 'f2f11111-0000-0000-0000-000000000000',
        'f2f00000-0000-0000-0000-000000000001', now() + interval '10 minutes');

do $$
declare
  o1 constant uuid := 'f2f00000-0000-0000-0000-000000000001';
  v jsonb;
begin
  perform pg_temp.ok('break-glass needs a reference and a reason',
    pg_temp.state_of('select public.break_glass_record(''t2fowner'', '''', ''short'')') = '23514');
  perform pg_temp.ok('break-glass refuses a non-Owner',
    pg_temp.state_of('select public.break_glass_record(''t2facct'', ''TICKET-9'', ''the owner lost the phone'')') = '23514');
  perform pg_temp.ok('break-glass refuses an unknown username',
    pg_temp.state_of('select public.break_glass_record(''nobody-here'', ''TICKET-9'', ''the owner lost the phone'')') = 'P0002');
  perform pg_temp.ok('break-glass refuses a username in two schools',
    pg_temp.state_of('select public.break_glass_record(''t2fowner2'', ''TICKET-9'', ''the owner lost the phone'')') = '23514');

  v := public.break_glass_record(' T2FOWNER ', 'TICKET-42', 'Owner lost the phone; second Owner abroad.', 0, true);
  perform pg_temp.ok('check only: answers the account', v ->> 'userId' = o1::text and (v ->> 'checked')::boolean);
  perform pg_temp.ok('check only: changes nothing',
    not (select must_change_password from public.profiles where user_id = o1)
    and not exists (select 1 from public.audit_logs where action = 'break_glass' and record_id = o1::text)
    and exists (select 1 from public.login_locks where key = 'user:' || o1 and unlocked_at is null));

  v := public.break_glass_record('t2fowner', 'TICKET-42', 'Owner lost the phone; second Owner abroad.', 1);
  perform pg_temp.ok('break-glass: done', v ->> 'userId' = o1::text and (v ->> 'unlocked')::boolean);
  perform pg_temp.ok('break-glass: the new password must be changed',
    (select must_change_password from public.profiles where user_id = o1));
  perform pg_temp.ok('break-glass: the login lock is lifted',
    exists (select 1 from public.login_locks where key = 'user:' || o1 and unlocked_at is not null));
  perform pg_temp.ok('break-glass: audited without a signed-in user, with reference and reason',
    exists (select 1 from public.audit_logs a where a.action = 'break_glass' and a.record_id = o1::text
      and a.user_id is null and a.school_id = 'f2f11111-0000-0000-0000-000000000000'
      and a.after ->> 'reference' = 'TICKET-42' and a.after ->> 'removed_factors' = '1' and a.ip = 'maintainer'));
  -- After break-glass the Owner signs in with the temporary password: change it, then enrol.
  perform pg_temp.ok('break-glass: next sign-in must change the password and enrol',
    pg_temp.as_user(o1, 'aal1', 'select (public.get_me() ->> ''mustChangePassword'') || ''/'' || (public.get_me() ->> ''twoFactor'')') = 'true/enroll');
  perform pg_temp.ok('break-glass: the other Owners see it in the audit trail',
    pg_temp.as_user('f2f00000-0000-0000-0000-000000000002', 'aal2',
      'select count(*) from public.audit_logs where action = ''break_glass''') = '1');
end;
$$;

-- Wrong codes lock like wrong passwords (Owner Two; the service role, as the API calls it).
do $$
declare
  o2 constant uuid := 'f2f00000-0000-0000-0000-000000000002';
  v jsonb;
begin
  perform pg_temp.ok('code gate open', public.two_factor_gate(o2) is null);
  for i in 1..4 loop
    v := public.two_factor_attempt(o2, '10.0.0.8', false);
  end loop;
  perform pg_temp.ok('4 wrong codes: not locked', v ->> 'lockedUntil' is null and (v ->> 'failures')::int = 4);
  v := public.two_factor_attempt(o2, '10.0.0.8', true);
  perform pg_temp.ok('a right code is audited as verified',
    exists (select 1 from public.audit_logs where user_id = o2 and action = 'two_factor_verified'));
  -- One transaction has one now(): put the earlier attempts in the past.
  update public.login_attempts set at = now() - case when success then interval '1 minute' else interval '2 minutes' end
  where user_id = o2 and kind = 'two_factor';
  for i in 1..4 loop
    v := public.two_factor_attempt(o2, '10.0.0.8', false);
  end loop;
  perform pg_temp.ok('the count starts again after a right code', v ->> 'lockedUntil' is null);
  v := public.two_factor_attempt(o2, '10.0.0.8', false);
  perform pg_temp.ok('5 wrong codes lock the account', v ->> 'lockedUntil' is not null);
  perform pg_temp.ok('the lock also stops the password login (same key)',
    (public.auth_login_gate('user:' || o2, '10.0.0.9') ->> 'lockedUntil') is not null
    and public.two_factor_gate(o2) is not null);
  perform pg_temp.ok('wrong codes and the lock audited',
    (select count(*) from public.audit_logs where user_id = o2 and action = 'two_factor_failed') = 9
    and exists (select 1 from public.audit_logs where user_id = o2 and action = 'account_locked'
                and after ->> 'kind' = 'two_factor'));
  v := public.two_factor_attempt('f2f00000-0000-0000-0000-000000000001', '10.0.0.7', true, true);
  perform pg_temp.ok('first right code after enrolling is audited as enrolled',
    exists (select 1 from public.audit_logs where user_id = 'f2f00000-0000-0000-0000-000000000001'
            and action = 'two_factor_enrolled' and ip = '10.0.0.7'));
  perform pg_temp.ok('two_factor_attempt not callable by app users',
    pg_temp.as_user(o2, 'aal2', format('select public.two_factor_attempt(%L, ''x'', true)::text', o2)) = 'ERROR:42501');
  perform pg_temp.ok('two_factor_gate not callable by app users',
    pg_temp.as_user(o2, 'aal2', format('select public.two_factor_gate(%L)::text', o2)) = 'ERROR:42501');
end;
$$;

-- The flag that auth_school_id() reads: Owners by trigger, enrolment, reset, role removal.
do $$
declare
  ac constant uuid := 'f2f00000-0000-0000-0000-000000000003';
  te constant uuid := 'f2f00000-0000-0000-0000-000000000004';
  v jsonb;
begin
  -- The first Owner set a new password after the break-glass above.
  update public.profiles set must_change_password = false where user_id = 'f2f00000-0000-0000-0000-000000000001';
  perform pg_temp.ok('owners are flagged by the user_roles trigger',
    (select bool_and(two_factor_required) from public.profiles
     where user_id in ('f2f00000-0000-0000-0000-000000000001', 'f2f00000-0000-0000-0000-000000000002')));
  perform pg_temp.ok('the teacher is not flagged',
    not (select two_factor_required from public.profiles where user_id = te));
  v := public.two_factor_attempt(te, '10.0.0.5', true, true);
  perform pg_temp.ok('finishing enrolment flags the user',
    (select two_factor_required from public.profiles where user_id = te));
  perform pg_temp.ok('flagged teacher at aal1 has no school any more',
    pg_temp.as_user(te, 'aal1', 'select public.auth_school_id()') is null);
  perform public.account_mark_mfa_reset('f2f00000-0000-0000-0000-000000000001', ac);
  perform pg_temp.ok('Reset two-factor clears a non-Owner',
    not (select two_factor_required from public.profiles where user_id = ac));
  perform public.account_mark_mfa_reset('f2f00000-0000-0000-0000-000000000001', 'f2f00000-0000-0000-0000-000000000002');
  perform pg_temp.ok('Reset two-factor keeps an Owner required',
    (select two_factor_required from public.profiles where user_id = 'f2f00000-0000-0000-0000-000000000002'));
  insert into public.user_roles (school_id, user_id, role)
  values ('f2f11111-0000-0000-0000-000000000000', ac, 'owner');
  perform pg_temp.ok('a new Owner role flags the user', (select two_factor_required from public.profiles where user_id = ac));
  delete from auth.mfa_factors where user_id = ac;
  delete from public.user_roles where user_id = ac and role = 'owner';
  perform pg_temp.ok('a removed Owner role (no authenticator) clears it',
    not (select two_factor_required from public.profiles where user_id = ac));
  perform pg_temp.ok('the trigger function is internal',
    not has_function_privilege('authenticated', 'public.profiles_two_factor_for_owners()', 'execute'));
end;
$$;

select 'two_factor: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
