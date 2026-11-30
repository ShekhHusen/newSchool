-- Security hardening S2 (D-153): login lock per (account, IP), known place at 10,
-- no IP lock for "unknown", soft account wait, Owner unlock of every place, Account
-- Access lock places without the full IP, two-factor account lock, other school
-- untouched, grants (D-072). Tokens carry "aal": "aal2" (D-142).
-- Run: `pnpm db:test`, or paste into the Supabase SQL Editor. Pass = no error.
-- One transaction, rolled back: nothing is kept. All attempts share now(), so the
-- soft gaps are exact (1, 2, 4 ... 60 seconds).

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

-- n failures of an account from one IP (app defaults: 5 / 15 / 15, known place 10 / 30 days).
create function pg_temp.fail(p_key text, p_user uuid, p_ip text, p_n integer) returns jsonb
language plpgsql as $$
declare
  v jsonb;
begin
  for i in 1..p_n loop
    v := public.auth_login_record(p_key, p_user, p_ip, false, false, 5, 15, 15, 10, 30, false);
  end loop;
  return v;
end;
$$;

create function pg_temp.gate(p_key text, p_ip text) returns jsonb
language sql as $$ select public.auth_login_gate(p_key, p_ip, 15, 5, 30, 60); $$;

insert into auth.users (id, email) values
  ('e0000000-0000-0000-0000-000000000001', 'owner1@lp.test'),
  ('e0000000-0000-0000-0000-000000000002', 'owner2@lp.test'),
  ('e0000000-0000-0000-0000-000000000003', 'teacher@lp.test'),
  ('e0000000-0000-0000-0000-000000000004', 'acct@lp.test'),
  ('e0000000-0000-0000-0000-000000000009', 'ownerb@lp.test');

insert into public.schools (id, name) values
  ('eeeeeeee-0000-0000-0000-00000000000a', 'Lock School A'),
  ('eeeeeeee-0000-0000-0000-00000000000b', 'Lock School B');

insert into public.profiles (user_id, school_id, full_name, username, email, status, must_change_password) values
  ('e0000000-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-00000000000a', 'LP Owner One', 'zzlp-owner1', 'owner1@lp.test', 'active', false),
  ('e0000000-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-00000000000a', 'LP Owner Two', 'zzlp-owner2', 'owner2@lp.test', 'active', false),
  ('e0000000-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-00000000000a', 'LP Teacher', 'zzlp-teacher', 'teacher@lp.test', 'active', false),
  ('e0000000-0000-0000-0000-000000000004', 'eeeeeeee-0000-0000-0000-00000000000a', 'LP Accountant', 'zzlp-acct', 'acct@lp.test', 'active', false),
  ('e0000000-0000-0000-0000-000000000009', 'eeeeeeee-0000-0000-0000-00000000000b', 'LP Owner B', 'zzlp-ownerb', 'ownerb@lp.test', 'active', false);

insert into public.user_roles (school_id, user_id, role) values
  ('eeeeeeee-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-000000000001', 'owner'),
  ('eeeeeeee-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-000000000002', 'owner'),
  ('eeeeeeee-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-000000000003', 'teacher'),
  ('eeeeeeee-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-000000000004', 'accountant'),
  ('eeeeeeee-0000-0000-0000-00000000000b', 'e0000000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  o1 constant uuid := 'e0000000-0000-0000-0000-000000000001';
  o2 constant uuid := 'e0000000-0000-0000-0000-000000000002';
  teacher constant uuid := 'e0000000-0000-0000-0000-000000000003';
  acct constant uuid := 'e0000000-0000-0000-0000-000000000004';
  ob constant uuid := 'e0000000-0000-0000-0000-000000000009';
  k1 constant text := 'user:e0000000-0000-0000-0000-000000000001';
  k2 constant text := 'user:e0000000-0000-0000-0000-000000000002';
  kt constant text := 'user:e0000000-0000-0000-0000-000000000003';
  ka constant text := 'user:e0000000-0000-0000-0000-000000000004';
  kb constant text := 'user:e0000000-0000-0000-0000-000000000009';
  school_ip constant text := '192.0.2.50';
  attacker_ip constant text := '203.0.113.10';
  v jsonb;
  v_list jsonb;
  v_row jsonb;
  v_n integer;
  i integer;
begin
  -- 1. Owner One has signed in from the school's network before (a known place).
  perform public.auth_login_record(k1, o1, school_ip, true, false, 5, 15, 15, 10, 30, false);
  update public.login_attempts set at = now() - interval '1 hour' where key = k1 and success;

  -- 2. New IP: 4 failures leave it open, the 5th locks that IP only.
  v := pg_temp.fail(k1, o1, attacker_ip, 4);
  perform pg_temp.ok('new IP: 4 failures do not lock', v ->> 'lockedUntil' is null);
  v := pg_temp.fail(k1, o1, attacker_ip, 1);
  perform pg_temp.ok('new IP: the 5th failure locks for 15 minutes',
    (v ->> 'lockedUntil')::timestamptz = now() + interval '15 minutes', v::text);
  perform pg_temp.ok('new IP: the gate refuses that IP',
    pg_temp.gate(k1, attacker_ip) ->> 'lockedUntil' is not null);
  perform pg_temp.ok('same Owner from the school IP is not locked',
    pg_temp.gate(k1, school_ip) ->> 'lockedUntil' is null);
  perform pg_temp.ok('same Owner from a third IP is not locked',
    pg_temp.gate(k1, '198.51.100.20') ->> 'lockedUntil' is null);
  perform pg_temp.ok('the lock row is per account + IP',
    exists (select 1 from public.login_locks where key = k1 || '@' || attacker_ip
            and account_key = k1 and ip = attacker_ip)
    and not exists (select 1 from public.login_locks where key = k1));
  perform pg_temp.ok('the lock is audited with the place, not as the whole account',
    exists (select 1 from public.audit_logs where user_id = o1 and action = 'account_locked'
            and after ->> 'place' = '203.0.113.x' and (after ->> 'known_place')::boolean = false));

  -- 3. Known place: 5 failures from the school's network do not lock; 9 do not; 10 do.
  v := pg_temp.fail(k1, o1, school_ip, 5);
  perform pg_temp.ok('known place: 5 failures do not lock', v ->> 'lockedUntil' is null, v::text);
  v := pg_temp.fail(k1, o1, school_ip, 4);
  perform pg_temp.ok('known place: 9 failures do not lock', v ->> 'lockedUntil' is null);
  perform pg_temp.ok('known place: no soft wait (office PC keeps working)',
    (pg_temp.gate(k1, school_ip) ->> 'waitSeconds')::int = 0);
  v := pg_temp.fail(k1, o1, school_ip, 1);
  perform pg_temp.ok('known place: the 10th failure locks', v ->> 'lockedUntil' is not null);
  perform pg_temp.ok('known place lock audited as known place',
    exists (select 1 from public.audit_logs where user_id = o1 and action = 'account_locked'
            and (after ->> 'known_place')::boolean and (after ->> 'failures')::int = 10));

  -- 4. Known place ends after 30 days without a success from that IP.
  update public.login_attempts set at = now() - interval '31 days'
  where key = k1 and ip = school_ip and success;
  perform pg_temp.ok('a success older than 30 days is not a known place',
    not public.login_known_place(k1, school_ip, 30));
  update public.login_attempts set at = now() - interval '1 hour'
  where key = k1 and ip = school_ip and success;

  -- 5. IP "unknown": no per-IP lock, no IP count, never one shared bucket.
  v := pg_temp.fail(ka, acct, 'unknown', 12);
  perform pg_temp.ok('unknown IP: 12 failures make no lock', v ->> 'lockedUntil' is null);
  perform pg_temp.ok('unknown IP: no lock row at all',
    not exists (select 1 from public.login_locks where account_key = ka or key = ka));
  v := pg_temp.gate(ka, 'unknown');
  perform pg_temp.ok('unknown IP: gate open and no IP failure count',
    v ->> 'lockedUntil' is null and (v ->> 'ipFailures')::int = 0, v::text);
  perform pg_temp.ok('unknown IP: the soft account limit still applies (12 failures = 60 s)',
    (v ->> 'waitSeconds')::int = 60, v::text);
  perform pg_temp.ok('unknown IP failures of one account do not slow another account',
    (pg_temp.gate(kt, 'unknown') ->> 'waitSeconds')::int = 0
    and (pg_temp.gate(kt, 'unknown') ->> 'ipFailures')::int = 0);
  perform pg_temp.ok('empty and null IP count as unknown',
    not public.login_ip_known('') and not public.login_ip_known(null)
    and not public.login_ip_known(' unknown '));

  -- 6. Soft gap: failures from different IPs (no pair lock) give 1, 2, 4 ... 60 s.
  for i in 1..4 loop
    perform pg_temp.fail(kt, teacher, '198.51.100.' || i, 1);
  end loop;
  perform pg_temp.ok('soft: 4 failures, no wait', (pg_temp.gate(kt, '198.51.100.99') ->> 'waitSeconds')::int = 0);
  perform pg_temp.fail(kt, teacher, '198.51.100.5', 1);
  perform pg_temp.ok('soft: 5th failure, wait 1 s', (pg_temp.gate(kt, '198.51.100.99') ->> 'waitSeconds')::int = 1);
  perform pg_temp.fail(kt, teacher, '198.51.100.6', 1);
  perform pg_temp.ok('soft: 6th failure, wait 2 s', (pg_temp.gate(kt, '198.51.100.99') ->> 'waitSeconds')::int = 2);
  perform pg_temp.fail(kt, teacher, '198.51.100.7', 1);
  perform pg_temp.ok('soft: 7th failure, wait 4 s', (pg_temp.gate(kt, '198.51.100.99') ->> 'waitSeconds')::int = 4);
  for i in 8..12 loop
    perform pg_temp.fail(kt, teacher, '198.51.100.' || i, 1);
  end loop;
  perform pg_temp.ok('soft: gap stops at 60 s', (pg_temp.gate(kt, '198.51.100.99') ->> 'waitSeconds')::int = 60);
  perform public.auth_login_record(kt, teacher, '198.51.100.99', false, false, 5, 15, 15, 10, 30, true);
  perform pg_temp.ok('soft: a refused (throttled) try is not counted and not audited',
    (select count(*) from public.login_attempts where key = kt and not success and not blocked) = 12
    and (select count(*) from public.login_attempts where key = kt and blocked) = 1
    and (select count(*) from public.audit_logs where user_id = teacher and action = 'login_blocked') = 0);
  perform pg_temp.ok('soft: no pair lock from 12 different IPs',
    not exists (select 1 from public.login_locks where account_key = kt));
  update public.login_attempts set at = at - interval '61 seconds' where key = kt;
  perform pg_temp.ok('soft: after the gap the next check may run',
    (pg_temp.gate(kt, '198.51.100.99') ->> 'waitSeconds')::int = 0);

  -- 7. An unknown name answers like a real account with the same history.
  for i in 1..6 loop
    perform pg_temp.fail('id:zzlp-ghost', null, '198.51.100.' || (100 + i), 1);
    perform pg_temp.fail(k2, o2, '198.51.100.' || (100 + i), 1);
  end loop;
  perform pg_temp.ok('unknown name and real name: same gate answer',
    pg_temp.gate('id:zzlp-ghost', '198.51.100.120') = pg_temp.gate(k2, '198.51.100.120'),
    pg_temp.gate('id:zzlp-ghost', '198.51.100.120')::text || ' vs ' || pg_temp.gate(k2, '198.51.100.120')::text);
  v := pg_temp.fail('id:zzlp-ghost', null, '198.51.100.130', 5);
  perform pg_temp.ok('unknown name: 5 failures from one IP lock that IP like a real one',
    v ->> 'lockedUntil' is not null);
  perform pg_temp.ok('unknown name: no audit rows',
    not exists (select 1 from public.audit_logs where ip like '198.51.100.13%' and user_id is null
                and action like 'login%'));

  -- 8. Account Access: Owner Two sees Owner One locked from 2 places, without full IPs.
  v_list := pg_temp.as_user(o2, 'select public.list_accounts(''zzlp-owner1'')::text')::jsonb;
  v_row := v_list -> 'rows' -> 0;
  perform pg_temp.ok('list: locked from 2 places', jsonb_array_length(v_row -> 'lockPlaces') = 2, v_row::text);
  perform pg_temp.ok('list: places are the IP start and "this school''s network"',
    (v_row -> 'lockPlaces') @> '[{"place": "203.0.113.x"}]'::jsonb
    and (v_row -> 'lockPlaces') @> '[{"place": "this school''s network"}]'::jsonb, v_row::text);
  perform pg_temp.ok('list: the full IP is never in the answer',
    position(attacker_ip in v_list::text) = 0 and position(school_ip in v_list::text) = 0);
  perform pg_temp.ok('list: lockedUntil is set', v_row ->> 'lockedUntil' is not null);
  perform pg_temp.ok('list: a non-Owner gets nothing',
    pg_temp.as_user(acct, 'select public.list_accounts()::text') is null);

  -- 9. Unlock: only an Owner of the same school; the second Owner unlocks the first.
  perform pg_temp.ok('teacher cannot unlock', pg_temp.error_as('postgres',
    format('select public.account_unlock(%L, %L)', teacher, o1)) = '42501');
  perform pg_temp.ok('accountant cannot unlock', pg_temp.error_as('postgres',
    format('select public.account_unlock(%L, %L)', acct, o1)) = '42501');
  perform pg_temp.ok('Owner of another school cannot unlock (not found)', pg_temp.error_as('postgres',
    format('select public.account_unlock(%L, %L)', ob, o1)) = 'P0002');
  -- School B's Owner is locked too, to see that it stays locked.
  perform pg_temp.fail(kb, ob, attacker_ip, 5);
  perform pg_temp.ok('second Owner unlocks the first', public.account_unlock(o2, o1, '192.0.2.60'));
  perform pg_temp.ok('after unlock: every place is open',
    pg_temp.gate(k1, attacker_ip) ->> 'lockedUntil' is null
    and pg_temp.gate(k1, school_ip) ->> 'lockedUntil' is null);
  perform pg_temp.ok('after unlock: the soft count restarted',
    (pg_temp.gate(k1, '198.51.100.250') ->> 'waitSeconds')::int = 0);
  perform pg_temp.ok('after unlock: the next failure does not relock at once',
    pg_temp.fail(k1, o1, attacker_ip, 1) ->> 'lockedUntil' is null);
  perform pg_temp.ok('unlock audited with the number of places',
    exists (select 1 from public.audit_logs where user_id = o2 and action = 'unlock'
            and record_id = o1::text and (before ->> 'places')::int = 2));
  perform pg_temp.ok('a second unlock finds nothing', not public.account_unlock(o2, o1));
  perform pg_temp.ok('the other school''s lock is untouched',
    pg_temp.gate(kb, attacker_ip) ->> 'lockedUntil' is not null);
  perform pg_temp.ok('Account Access shows Owner One unlocked',
    (pg_temp.as_user(o2, 'select public.list_accounts(''zzlp-owner1'')::text')::jsonb
      #> '{rows,0,lockPlaces}') = '[]'::jsonb);

  -- 10. Two-factor: 5 wrong codes lock the account on every IP (unchanged, D-142).
  for i in 1..5 loop
    v := public.two_factor_attempt(o2, '198.51.100.200', false);
  end loop;
  perform pg_temp.ok('2FA: 5 wrong codes lock the account', v ->> 'lockedUntil' is not null, v::text);
  perform pg_temp.ok('2FA lock refuses the password login from any IP',
    pg_temp.gate(k2, '198.51.100.201') ->> 'lockedUntil' is not null
    and pg_temp.gate(k2, 'unknown') ->> 'lockedUntil' is not null);
  perform pg_temp.ok('2FA lock shows as "every place"',
    (pg_temp.as_user(o1, 'select public.list_accounts(''zzlp-owner2'')::text')::jsonb
      #> '{rows,0,lockPlaces}') @> '[{"place": "every place"}]'::jsonb);
  perform pg_temp.ok('first Owner unlocks the second (2FA lock)', public.account_unlock(o1, o2));
  perform pg_temp.ok('2FA gate open after unlock', public.two_factor_gate(o2) is null);

  -- 11. Break-glass lifts every lock of the Owner. (The unlock above happened at now();
  --     move it a minute back so new failures in this transaction count.)
  update public.login_locks set unlocked_at = unlocked_at - interval '1 minute'
  where (key = k1 or account_key = k1) and unlocked_at is not null;
  perform pg_temp.fail(k1, o1, '203.0.113.11', 5);
  v := public.break_glass_record('zzlp-owner1', 'REF-001', 'lost phone and password');
  perform pg_temp.ok('break-glass unlocks the per-IP lock',
    (v ->> 'unlocked')::boolean and pg_temp.gate(k1, '203.0.113.11') ->> 'lockedUntil' is null, v::text);

  -- 12. IP hint.
  perform pg_temp.ok('hint: IPv4 keeps 3 parts', public.login_ip_hint('203.0.113.77') = '203.0.113.x');
  perform pg_temp.ok('hint: IPv6 keeps the /48', public.login_ip_hint('2001:db8:abcd:12::1') = '2001:db8:abcd::x',
    public.login_ip_hint('2001:db8:abcd:12::1'));
  perform pg_temp.ok('hint: junk is unknown', public.login_ip_hint('not-an-ip') = 'unknown');

  -- 13. Grants (D-072).
  perform pg_temp.ok('authenticated cannot call the gate', pg_temp.error_as('authenticated',
    'select public.auth_login_gate(''x'', ''1.2.3.4'')') = '42501');
  perform pg_temp.ok('anon cannot record attempts', pg_temp.error_as('anon',
    'select public.auth_login_record(''x'', null, ''1.2.3.4'', false)') = '42501');
  perform pg_temp.ok('authenticated cannot unlock', pg_temp.error_as('authenticated',
    format('select public.account_unlock(%L, %L)', o2, o1)) = '42501');
  perform pg_temp.ok('service_role can call the gate and record',
    has_function_privilege('service_role', 'public.auth_login_gate(text, text, integer, integer, integer, integer)', 'EXECUTE')
    and has_function_privilege('service_role',
      'public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer, integer, integer, integer, boolean)', 'EXECUTE'));
  select count(*) into v_n
  from unnest(array['public.login_ip_known(text)', 'public.login_ip_hint(text)',
    'public.login_known_place(text, text, integer)', 'public.login_soft_since(text, integer)',
    'public.login_wait_seconds(text, text, integer, integer, integer, integer)',
    'public.login_unlock_all(uuid, uuid)', 'public.account_lock_places(uuid)']) f
  cross join unnest(array['anon', 'authenticated', 'service_role']) r
  where has_function_privilege(r, f, 'EXECUTE');
  perform pg_temp.ok('internal helpers have no app grant', v_n = 0, v_n::text);
  perform pg_temp.ok('the old signatures are gone',
    to_regprocedure('public.auth_login_gate(text, text, integer)') is null
    and to_regprocedure('public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer, integer)') is null);
end;
$$;

do $$
begin
  raise notice 'S2 login lock per IP checks: all % passed', (select count(*) from t_results);
end;
$$;
