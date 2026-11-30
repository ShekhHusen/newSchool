-- Security hardening S3, D-154 Part B: audit_logs retention (allow-listed actions only,
-- 2 / 3 years, never under 2), the insert-only trigger for everything else, the 10-minute
-- health read merge, and the portal tables' clean-up. Two schools; tokens carry aal2.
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
  ('d0000000-0000-0000-0000-000000000001', 'owner@ar-a.test'),
  ('d0000000-0000-0000-0000-000000000002', 'nurse@ar-a.test'),
  ('d0000000-0000-0000-0000-000000000009', 'owner@ar-b.test');
insert into public.schools (id, name) values
  ('dddddddd-0000-0000-0000-00000000000a', 'Retention A'),
  ('dddddddd-0000-0000-0000-00000000000b', 'Retention B');
insert into public.profiles (user_id, school_id, full_name, username, email, status, must_change_password) values
  ('d0000000-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-00000000000a', 'AR Owner', 'zzar-owner', 'owner@ar-a.test', 'active', false),
  ('d0000000-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-00000000000a', 'AR Manager', 'zzar-manager', 'nurse@ar-a.test', 'active', false),
  ('d0000000-0000-0000-0000-000000000009', 'dddddddd-0000-0000-0000-00000000000b', 'AR Owner B', 'zzar-ownerb', 'owner@ar-b.test', 'active', false);
insert into public.user_roles (school_id, user_id, role) values
  ('dddddddd-0000-0000-0000-00000000000a', 'd0000000-0000-0000-0000-000000000001', 'owner'),
  ('dddddddd-0000-0000-0000-00000000000a', 'd0000000-0000-0000-0000-000000000002', 'manager'),
  ('dddddddd-0000-0000-0000-00000000000b', 'd0000000-0000-0000-0000-000000000009', 'owner');

-- Audit rows for both schools at three ages: 4 years, 2.5 years, 1 year.
insert into public.audit_logs (school_id, user_id, action, table_name, record_id, at, ip)
select s.id, null, x.action, x.tbl, 'r', now() - age.a, '192.0.2.1'
from (values ('dddddddd-0000-0000-0000-00000000000a'::uuid), ('dddddddd-0000-0000-0000-00000000000b'::uuid)) s(id)
cross join (values
  ('login', 'profiles'), ('logout', 'profiles'), ('login_failed', 'profiles'),
  ('login_blocked', 'profiles'), ('account_locked', 'profiles'),
  ('view', 'health_visits'),
  ('print', 'payments'), ('reprint', 'journal_receipts'),
  ('create', 'payments'), ('update', 'student_attendance'), ('update', 'marks'),
  ('view', 'students'), ('unlock', 'profiles'), ('two_factor_failed', 'profiles')) x(action, tbl)
cross join (values (interval '4 years'), (interval '30 months'), (interval '1 year')) age(a);

do $$
declare
  a constant uuid := 'dddddddd-0000-0000-0000-00000000000a';
  b constant uuid := 'dddddddd-0000-0000-0000-00000000000b';
  owner_a constant uuid := 'd0000000-0000-0000-0000-000000000001';
  manager_a constant uuid := 'd0000000-0000-0000-0000-000000000002';
  v jsonb;
  v_n integer;
  v_student uuid;
begin
  -- 1. Fewer than 2 years is refused.
  perform pg_temp.ok('sign-in rows: 1 year refused', pg_temp.error_as('postgres',
    'select public.audit_retention_purge(null, 1, 3)') = '22023');
  perform pg_temp.ok('health reads: 1 year refused', pg_temp.error_as('postgres',
    'select public.audit_retention_purge(null, 2, 1)') = '22023');
  perform pg_temp.ok('null years refused', pg_temp.error_as('postgres',
    'select public.audit_retention_purge(null, null, 3)') = '22023');

  -- 2. The trigger: no delete or update outside the purge, even for postgres.
  perform pg_temp.ok('plain delete of an old login row is refused', pg_temp.error_as('postgres',
    'delete from public.audit_logs where action = ''login'' and at < now() - interval ''3 years''') = '42501');
  perform pg_temp.ok('update is refused', pg_temp.error_as('postgres',
    'update public.audit_logs set ip = null where action = ''login''') = '42501');
  perform pg_temp.ok('the purge mark alone does not let service_role delete',
    pg_temp.error_as('service_role',
      'select set_config(''schoolflow.audit_purge'', ''on'', true); delete from public.audit_logs where action = ''login''') = '42501');
  perform set_config('schoolflow.audit_purge', 'on', true);
  perform pg_temp.ok('the purge mark does not allow a print row', pg_temp.error_as('postgres',
    'delete from public.audit_logs where action = ''print'' and at < now() - interval ''3 years''') = '42501');
  perform pg_temp.ok('the purge mark does not allow a sign-in row younger than 2 years', pg_temp.error_as('postgres',
    'delete from public.audit_logs where action = ''login'' and at > now() - interval ''18 months''') = '42501');
  perform set_config('schoolflow.audit_purge', 'off', true);

  -- 3. Purge school A only.
  v := public.audit_retention_purge(a);
  -- A: 5 sign-in actions x (4 y, 2.5 y) = 10; health view 4 y only = 1.
  perform pg_temp.ok('school A: 11 rows deleted', (v ->> 'auditDeleted')::int = 11, v::text);
  perform pg_temp.ok('sign-in rows older than 2 years gone',
    not exists (select 1 from public.audit_logs where school_id = a
      and action in ('login', 'logout', 'login_failed', 'login_blocked', 'account_locked')
      and at < now() - interval '2 years'));
  perform pg_temp.ok('sign-in rows of 1 year kept',
    (select count(*) from public.audit_logs where school_id = a and at > now() - interval '13 months'
      and action in ('login', 'logout', 'login_failed', 'login_blocked', 'account_locked')) = 5);
  perform pg_temp.ok('health reads: 4 years gone, 2.5 years and 1 year kept',
    (select count(*) from public.audit_logs where school_id = a and action = 'view' and table_name = 'health_visits') = 2
    and not exists (select 1 from public.audit_logs where school_id = a and action = 'view'
      and table_name = 'health_visits' and at < now() - interval '3 years'));
  perform pg_temp.ok('print and reprint rows never deleted',
    (select count(*) from public.audit_logs where school_id = a and action in ('print', 'reprint')) = 6);
  perform pg_temp.ok('change rows (payments, attendance, marks) never deleted',
    (select count(*) from public.audit_logs where school_id = a and action in ('create', 'update')) = 9);
  perform pg_temp.ok('other views, unlock and two-factor rows are not on the list',
    (select count(*) from public.audit_logs where school_id = a
      and ((action = 'view' and table_name = 'students') or action in ('unlock', 'two_factor_failed'))) = 9);
  perform pg_temp.ok('school B untouched by the school A run',
    (select count(*) from public.audit_logs where school_id = b) = 42);
  perform pg_temp.ok('school A got one kept audit_purge row with the counts',
    (select count(*) from public.audit_logs where school_id = a and action = 'audit_purge'
      and (after #>> '{deleted,login}')::int = 2 and (after #>> '{deleted,view}')::int = 1) = 1);
  v := public.audit_retention_purge(a);
  perform pg_temp.ok('second run deletes nothing and writes no summary',
    (v ->> 'auditDeleted')::int = 0
    and (select count(*) from public.audit_logs where school_id = a and action = 'audit_purge') = 1);

  -- 4. Daily worker: every school.
  v := public.audit_retention_purge();
  -- A shared dev DB holds real audit rows, so the total may be bigger: check school B itself.
  perform pg_temp.ok('all schools: school B loses its 11',
    (v ->> 'auditDeleted')::int >= 11
    and (select count(*) from public.audit_logs where school_id = b and action <> 'audit_purge') = 31
    and not exists (select 1 from public.audit_logs where school_id = b
      and action in ('login', 'logout', 'login_failed', 'login_blocked', 'account_locked')
      and at < now() - interval '2 years'), v::text);
  perform pg_temp.ok('the purge mark is off after the run',
    coalesce(current_setting('schoolflow.audit_purge', true), 'off') = 'off');

  -- 5. Health read merge: one row per user + student within 10 minutes.
  insert into public.classes (school_id, name, display_order) values (a, 'AR Class', 1);
  insert into public.students (school_id, student_no, joined_on, class_id, full_name)
  select a, 'AR-1', current_date - 30, c.id, 'AR Student' from public.classes c
  where c.school_id = a and c.name = 'AR Class'
  returning id into v_student;
  select count(*) into v_n from public.audit_logs where record_id = v_student::text;
  perform pg_temp.as_user(manager_a, format('select public.student_health(%L)::text', v_student));
  perform pg_temp.as_user(manager_a, format('select public.student_health(%L)::text', v_student));
  perform pg_temp.ok('the same user and student twice within 10 minutes: one audit row',
    (select count(*) from public.audit_logs where record_id = v_student::text and action = 'view') = v_n + 1);
  perform pg_temp.as_user(owner_a, format('select public.student_health(%L)::text', v_student));
  perform pg_temp.ok('another user reading the same student: a new row',
    (select count(*) from public.audit_logs where record_id = v_student::text and action = 'view') = v_n + 2);
end;
$$;

-- 6. The 10-minute rule against an older look (own transaction time is fixed, so write
--    the older row directly and call again).
do $$
declare
  a constant uuid := 'dddddddd-0000-0000-0000-00000000000a';
  owner_b constant uuid := 'd0000000-0000-0000-0000-000000000009';
  manager_a constant uuid := 'd0000000-0000-0000-0000-000000000002';
  v_student uuid := (select id from public.students where student_no = 'AR-1' and school_id = a);
  v_other uuid;
begin
  insert into public.students (school_id, student_no, joined_on, class_id, full_name)
  select a, 'AR-2', current_date - 30, class_id, 'AR Student Two' from public.students where id = v_student
  returning id into v_other;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, at)
  values (a, manager_a, 'view', 'health_visits', v_other::text, '{"student": true}', now() - interval '11 minutes');
  perform pg_temp.as_user(manager_a, format('select public.student_health(%L)::text', v_other));
  perform pg_temp.ok('a look 11 minutes after the last one writes a new row',
    (select count(*) from public.audit_logs where user_id = manager_a and record_id = v_other::text) = 2);
  perform pg_temp.as_user(manager_a, format('select public.student_health(%L)::text', v_student));
  perform pg_temp.ok('the merge is per student (the first student still has one row)',
    (select count(*) from public.audit_logs where user_id = manager_a and record_id = v_student::text) = 1);
  perform pg_temp.ok('another school''s Owner gets nothing and writes no row',
    pg_temp.as_user(owner_b, format('select public.student_health(%L)::text', v_student)) is null
    and not exists (select 1 from public.audit_logs where user_id = owner_b and record_id = v_student::text));
end;
$$;

-- 7. Portal tables.
insert into public.portal_otps (school_id, phone, code_hash, created_at, expires_at)
select s.id, '9800000001', repeat('a', 64), now() - age.a, now() - age.a + interval '5 minutes'
from (values ('dddddddd-0000-0000-0000-00000000000a'::uuid), ('dddddddd-0000-0000-0000-00000000000b'::uuid)) s(id)
cross join (values (interval '3 days'), (interval '2 hours'), (interval '1 minute')) age(a);
insert into public.portal_sessions (school_id, phone, token_hash, created_at, expires_at, revoked_at)
select s.id, '9800000001', md5(s.id::text || x.tag) || md5(x.tag || s.id::text), now() - x.created, now() + x.expires, x.revoked
from (values ('dddddddd-0000-0000-0000-00000000000a'::uuid), ('dddddddd-0000-0000-0000-00000000000b'::uuid)) s(id)
cross join (values
  ('old-expired', interval '3 days', interval '-3 days', null::timestamptz),
  ('old-revoked', interval '2 days', interval '20 minutes', now() - interval '2 days'),
  ('fresh-expired', interval '2 hours', interval '-1 hour', null::timestamptz),
  ('live', interval '5 minutes', interval '25 minutes', null::timestamptz)) x(tag, created, expires, revoked);
insert into public.portal_login_attempts (school_id, phone, ip, kind, at)
select s.id, '9800000001', '192.0.2.5', 'request', now() - age.a
from (values ('dddddddd-0000-0000-0000-00000000000a'::uuid), ('dddddddd-0000-0000-0000-00000000000b'::uuid)) s(id)
cross join (values (interval '100 days'), (interval '89 days'), (interval '6 days')) age(a);

do $$
declare
  a constant uuid := 'dddddddd-0000-0000-0000-00000000000a';
  b constant uuid := 'dddddddd-0000-0000-0000-00000000000b';
  v jsonb;
begin
  perform pg_temp.ok('portal: attempts under 30 days refused', pg_temp.error_as('postgres',
    'select public.portal_housekeeping(null, 7)') = '22023');
  perform pg_temp.ok('portal: grace under 24 hours refused', pg_temp.error_as('postgres',
    'select public.portal_housekeeping(null, 90, 1)') = '22023');
  v := public.portal_housekeeping(a);
  perform pg_temp.ok('portal A: 1 old code, 2 old sessions, 1 old attempt',
    (v ->> 'otpsDeleted')::int = 1 and (v ->> 'sessionsDeleted')::int = 2
    and (v ->> 'attemptsDeleted')::int = 1, v::text);
  perform pg_temp.ok('portal A: live session and recently ended session kept',
    (select count(*) from public.portal_sessions where school_id = a) = 2
    and exists (select 1 from public.portal_sessions where school_id = a and expires_at > now() and revoked_at is null));
  perform pg_temp.ok('portal A: codes of the last 24 hours kept (one still valid)',
    (select count(*) from public.portal_otps where school_id = a) = 2
    and exists (select 1 from public.portal_otps where school_id = a and expires_at > now()));
  perform pg_temp.ok('portal A: attempts of 89 and 6 days kept',
    (select count(*) from public.portal_login_attempts where school_id = a) = 2);
  perform pg_temp.ok('portal B untouched by the school A run',
    (select count(*) from public.portal_otps where school_id = b) = 3
    and (select count(*) from public.portal_sessions where school_id = b) = 4
    and (select count(*) from public.portal_login_attempts where school_id = b) = 3);
  v := public.portal_housekeeping();
  -- Real portal rows on a shared dev DB may raise the totals: check school B's own rows.
  perform pg_temp.ok('portal all schools: school B cleaned the same way',
    (select count(*) from public.portal_otps where school_id = b) = 2
    and (select count(*) from public.portal_sessions where school_id = b) = 2
    and (select count(*) from public.portal_login_attempts where school_id = b) = 2
    and (v ->> 'otpsDeleted')::int >= 1 and (v ->> 'sessionsDeleted')::int >= 2
    and (v ->> 'attemptsDeleted')::int >= 1, v::text);

  -- 8. Grants (D-072).
  perform pg_temp.ok('authenticated cannot purge audit rows', pg_temp.error_as('authenticated',
    'select public.audit_retention_purge()') = '42501');
  perform pg_temp.ok('anon cannot run portal housekeeping', pg_temp.error_as('anon',
    'select public.portal_housekeeping()') = '42501');
  perform pg_temp.ok('service_role can run both',
    has_function_privilege('service_role', 'public.audit_retention_purge(uuid, integer, integer)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.portal_housekeeping(uuid, integer, integer)', 'EXECUTE'));
  perform pg_temp.ok('the allow-list helper has no app grant',
    not has_function_privilege('service_role', 'public.audit_purge_class(text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.audit_purge_class(text, text)', 'EXECUTE'));
  perform pg_temp.ok('service_role has no DELETE on audit_logs',
    not has_table_privilege('service_role', 'public.audit_logs', 'DELETE'));
end;
$$;

do $$
begin
  raise notice 'D-154 Part B audit retention and portal clean-up checks: all % passed',
    (select count(*) from t_results);
end;
$$;
