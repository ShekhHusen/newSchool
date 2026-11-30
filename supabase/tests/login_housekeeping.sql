-- Security hardening S3 (D-154): login_attempts retention (90 days, never below 30) and
-- login_locks clean-up (ended + 24 hours; active locks never). Two schools, unknown-name
-- rows (no school), grants (D-072). One transaction, rolled back: nothing is kept.
-- Run: `pnpm db:test`, or paste into the Supabase SQL Editor. Pass = no error.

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
  ('f0000000-0000-0000-0000-000000000001', 'owner@hk-a.test'),
  ('f0000000-0000-0000-0000-000000000002', 'owner@hk-b.test');
insert into public.schools (id, name) values
  ('ffffffff-0000-0000-0000-00000000000a', 'Housekeeping A'),
  ('ffffffff-0000-0000-0000-00000000000b', 'Housekeeping B');
insert into public.profiles (user_id, school_id, full_name, username, email, status, must_change_password) values
  ('f0000000-0000-0000-0000-000000000001', 'ffffffff-0000-0000-0000-00000000000a', 'HK Owner A', 'zzhk-a', 'owner@hk-a.test', 'active', false),
  ('f0000000-0000-0000-0000-000000000002', 'ffffffff-0000-0000-0000-00000000000b', 'HK Owner B', 'zzhk-b', 'owner@hk-b.test', 'active', false);

-- Attempts: A and B each have one 100-day, one 89-day and one 25-day-old success;
-- unknown names (no school) one 100-day failure.
insert into public.login_attempts (school_id, user_id, kind, key, ip, success, at)
select s.school, s.uid, 'login', 'user:' || s.uid, '192.0.2.1', true, now() - d.age
from (values ('ffffffff-0000-0000-0000-00000000000a'::uuid, 'f0000000-0000-0000-0000-000000000001'::uuid),
             ('ffffffff-0000-0000-0000-00000000000b'::uuid, 'f0000000-0000-0000-0000-000000000002'::uuid)) s(school, uid)
cross join (values (interval '100 days'), (interval '89 days'), (interval '25 days')) d(age);
insert into public.login_attempts (school_id, user_id, kind, key, ip, success, at)
values (null, null, 'login', 'id:zzhk-ghost', '198.51.100.1', false, now() - interval '100 days');

-- Locks (key, school, locked_until, unlocked_at):
--   *-old-expired: ended 3 days ago            -> deleted
--   *-old-unlocked: unlocked 2 days ago, its until still ahead -> deleted
--   *-fresh-ended: ended 2 hours ago (marker for the counts)  -> kept
--   *-active: until in 10 minutes, not unlocked -> never deleted
--   *-ancient-active: locked 5 days ago, until still ahead (long lock) -> never deleted
insert into public.login_locks (key, account_key, school_id, user_id, locked_at, locked_until, unlocked_at)
select s.tag || k.name, 'user:' || s.uid, s.school, s.uid, now() - k.since, now() + k.until, k.unlocked
from (values ('A', 'ffffffff-0000-0000-0000-00000000000a'::uuid, 'f0000000-0000-0000-0000-000000000001'::uuid),
             ('B', 'ffffffff-0000-0000-0000-00000000000b'::uuid, 'f0000000-0000-0000-0000-000000000002'::uuid)) s(tag, school, uid)
cross join (values
  ('-old-expired', interval '3 days', interval '-3 days', null::timestamptz),
  ('-old-unlocked', interval '2 days', interval '1 hour', now() - interval '2 days'),
  ('-fresh-ended', interval '3 hours', interval '-2 hours', null::timestamptz),
  ('-active', interval '5 minutes', interval '10 minutes', null::timestamptz),
  ('-ancient-active', interval '5 days', interval '30 minutes', null::timestamptz)) k(name, since, until, unlocked);
insert into public.login_locks (key, account_key, school_id, locked_at, locked_until)
values ('ghost-old-expired', 'id:zzhk-ghost', null, now() - interval '4 days', now() - interval '4 days');

do $$
declare
  a constant uuid := 'ffffffff-0000-0000-0000-00000000000a';
  b constant uuid := 'ffffffff-0000-0000-0000-00000000000b';
  v jsonb;
begin
  -- 1. Retention can never go below 30 days, nor the lock grace below 24 hours.
  perform pg_temp.ok('29 days is refused (known place needs 30)', pg_temp.error_as('postgres',
    'select public.login_housekeeping(null, 29)') = '22023');
  perform pg_temp.ok('null days is refused', pg_temp.error_as('postgres',
    'select public.login_housekeeping(null, null)') = '22023');
  perform pg_temp.ok('lock grace under 24 hours is refused', pg_temp.error_as('postgres',
    'select public.login_housekeeping(null, 90, 1)') = '22023');

  -- 2. Run for school A only.
  v := public.login_housekeeping(a);
  perform pg_temp.ok('school A: one old attempt and two ended locks deleted',
    (v ->> 'attemptsDeleted')::int = 1 and (v ->> 'locksDeleted')::int = 2, v::text);
  perform pg_temp.ok('school A: attempts of 89 and 25 days kept',
    (select count(*) from public.login_attempts where school_id = a) = 2);
  perform pg_temp.ok('school A: the 25-day success is still a known place',
    public.login_known_place('user:f0000000-0000-0000-0000-000000000001', '192.0.2.1', 30));
  perform pg_temp.ok('school A: active locks never deleted',
    exists (select 1 from public.login_locks where key = 'A-active')
    and exists (select 1 from public.login_locks where key = 'A-ancient-active'));
  perform pg_temp.ok('school A: a lock that ended 2 hours ago is kept (count marker)',
    exists (select 1 from public.login_locks where key = 'A-fresh-ended'));
  perform pg_temp.ok('school A: old expired and old unlocked rows gone',
    not exists (select 1 from public.login_locks where key in ('A-old-expired', 'A-old-unlocked')));
  perform pg_temp.ok('school B untouched by the school A run',
    (select count(*) from public.login_attempts where school_id = b) = 3
    and (select count(*) from public.login_locks where school_id = b) = 5);
  perform pg_temp.ok('unknown-name rows untouched by a one-school run',
    exists (select 1 from public.login_attempts where key = 'id:zzhk-ghost')
    and exists (select 1 from public.login_locks where key = 'ghost-old-expired'));

  -- 3. A second run changes nothing.
  v := public.login_housekeeping(a);
  perform pg_temp.ok('school A: second run deletes nothing',
    (v ->> 'attemptsDeleted')::int = 0 and (v ->> 'locksDeleted')::int = 0);

  -- 4. Daily worker: every school and the unknown-name rows. A shared dev DB holds real
  -- login rows, so the returned counts may be bigger: check only this test's own rows.
  v := public.login_housekeeping();
  perform pg_temp.ok('all schools: B 100-day attempt and ghost attempt gone, 89 and 25 days kept',
    not exists (select 1 from public.login_attempts
      where school_id = b and at < now() - interval '90 days')
    and not exists (select 1 from public.login_attempts where key = 'id:zzhk-ghost')
    and (select count(*) from public.login_attempts where school_id = b) = 2
    and (v ->> 'attemptsDeleted')::int >= 2, v::text);
  perform pg_temp.ok('all schools: B two ended locks and the ghost lock gone, fresh-ended kept',
    not exists (select 1 from public.login_locks
      where key in ('B-old-expired', 'B-old-unlocked', 'ghost-old-expired'))
    and exists (select 1 from public.login_locks where key = 'B-fresh-ended')
    and (v ->> 'locksDeleted')::int >= 3, v::text);
  perform pg_temp.ok('all schools: every active lock kept',
    (select count(*) from public.login_locks
     where school_id in (a, b) and unlocked_at is null and locked_until > now()) = 4);
  perform pg_temp.ok('all schools: nothing younger than 90 days removed',
    (select count(*) from public.login_attempts
     where (school_id in (a, b) or key = 'id:zzhk-ghost')
       and at >= now() - interval '90 days') = 4);
  perform pg_temp.ok('default retention is 90 days', (v ->> 'attemptDays')::int = 90);

  -- 5. Grants (D-072).
  perform pg_temp.ok('authenticated cannot run housekeeping', pg_temp.error_as('authenticated',
    'select public.login_housekeeping()') = '42501');
  perform pg_temp.ok('anon cannot run housekeeping', pg_temp.error_as('anon',
    'select public.login_housekeeping()') = '42501');
  perform pg_temp.ok('service_role can run housekeeping',
    has_function_privilege('service_role', 'public.login_housekeeping(uuid, integer, integer)', 'EXECUTE'));
  perform pg_temp.ok('authenticated cannot delete login rows directly',
    pg_temp.error_as('authenticated', 'delete from public.login_locks') = '42501'
    and pg_temp.error_as('authenticated', 'delete from public.login_attempts') = '42501');
end;
$$;

do $$
begin
  raise notice 'S3 login housekeeping checks: all % passed', (select count(*) from t_results);
end;
$$;
