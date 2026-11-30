-- Security hardening S3, D-154 Part B (owner's approval 2026-11-29): audit_logs retention,
-- fewer health read rows, and the portal tables' clean-up. Older migrations untouched.
-- 1. audit_retention_purge(): deletes ONLY these audit rows, run daily (service role):
--      sign-in rows  login, logout, login_failed, login_blocked, account_locked   after 2 years
--      health reads  action 'view' on 'health_visits'                            after 3 years
--    Receipt print / reprint rows and every change row (money, attendance, marks ...) are
--    never deleted. Fewer than 2 years is refused. Each school's run writes one kept row
--    'audit_purge' with the counts.
-- 2. The insert-only trigger stays for everything else: UPDATE and TRUNCATE are always
--    refused; DELETE only inside audit_retention_purge (a transaction-local mark, the
--    function's owner as current user), only for the allow-listed actions, and only for
--    rows older than 2 years whatever the caller asks.
-- 3. student_health(): the same user opening the same student's health file again within
--    10 minutes writes no new audit row (health reads only).
-- 4. portal_housekeeping(): expired / revoked portal sessions and expired OTP codes after
--    24 hours, portal_login_attempts after 90 days (the portal limits look back 7 days).

-- ---------------------------------------------------------------------------
-- 1-2. Audit retention
-- ---------------------------------------------------------------------------
-- The allow-list, in one place (internal, no grant). Returns the minimum age class:
-- 'sign_in', 'health_read' or null (never deleted).
create or replace function public.audit_purge_class(p_action text, p_table text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_action in ('login', 'logout', 'login_failed', 'login_blocked', 'account_locked') then 'sign_in'
    when p_action = 'view' and p_table = 'health_visits' then 'health_read'
    else null end;
$$;

create or replace function public.audit_logs_block_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE'
     and current_setting('schoolflow.audit_purge', true) = 'on'
     and current_user = 'postgres'
     and public.audit_purge_class(old.action, old.table_name) is not null
     and old.at < now() - interval '2 years' then
    return old;
  end if;
  raise exception 'audit_logs is insert-only' using errcode = '42501';
end;
$$;

-- Never by the API: only the purge function below deletes.
revoke delete, update, truncate on public.audit_logs from service_role;

create or replace function public.audit_retention_purge(
  p_school uuid default null,
  p_sign_in_years integer default 2,
  p_health_read_years integer default 3
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_sign_in_cut timestamptz;
  v_health_cut timestamptz;
  v_total integer := 0;
  v_rows jsonb;
begin
  if p_sign_in_years is null or p_sign_in_years < 2
     or p_health_read_years is null or p_health_read_years < 2 then
    raise exception 'audit rows are kept at least 2 years' using errcode = '22023';
  end if;
  v_sign_in_cut := now() - make_interval(years => p_sign_in_years);
  v_health_cut := now() - make_interval(years => p_health_read_years);

  perform set_config('schoolflow.audit_purge', 'on', true);
  with gone as (
    delete from public.audit_logs a
    where (p_school is null or a.school_id = p_school)
      and ((public.audit_purge_class(a.action, a.table_name) = 'sign_in' and a.at < v_sign_in_cut)
        or (public.audit_purge_class(a.action, a.table_name) = 'health_read' and a.at < v_health_cut))
    returning a.school_id, a.action
  ),
  per_action as (
    select g.school_id, g.action, count(*)::integer as n from gone g group by g.school_id, g.action
  )
  select coalesce(jsonb_agg(jsonb_build_object('school_id', p.school_id, 'action', p.action, 'n', p.n)), '[]')
  into v_rows from per_action p;
  perform set_config('schoolflow.audit_purge', 'off', true);

  -- One kept summary row per school that lost rows ('audit_purge' is not purgeable).
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  select r.school_id, null, 'audit_purge', 'audit_logs', null,
         jsonb_build_object('sign_in_before', v_sign_in_cut, 'health_read_before', v_health_cut,
                            'deleted', jsonb_object_agg(r.action, r.n)), 'maintenance'
  from jsonb_to_recordset(v_rows) as r(school_id uuid, action text, n integer)
  group by r.school_id;

  select coalesce(sum(r.n), 0) into v_total
  from jsonb_to_recordset(v_rows) as r(school_id uuid, action text, n integer);
  return jsonb_build_object('auditDeleted', v_total, 'signInYears', p_sign_in_years,
                            'healthReadYears', p_health_read_years);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Health file read: one audit row per user, student and 10 minutes.
-- ---------------------------------------------------------------------------
create index audit_logs_health_read_idx on public.audit_logs (user_id, record_id, at desc)
  where action = 'view' and table_name = 'health_visits';

create or replace function public.student_health(p_student uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.health_reader_school();
  v_s public.students;
begin
  select * into v_s from public.students where id = p_student and school_id = v_school and deleted_at is null;
  if v_s.id is null then
    return null;
  end if;
  -- D-154: a repeated look within 10 minutes is the same read.
  if not exists (
    select 1 from public.audit_logs a
    where a.user_id = auth.uid() and a.record_id = p_student::text
      and a.action = 'view' and a.table_name = 'health_visits'
      and a.school_id = v_school and a.at > now() - interval '10 minutes') then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
    values (v_school, auth.uid(), 'view', 'health_visits', p_student::text, jsonb_build_object('student', true));
  end if;
  return jsonb_build_object(
    'student', jsonb_build_object('id', v_s.id, 'full_name', v_s.full_name, 'student_no', v_s.student_no,
      'blood_group', v_s.blood_group, 'medical_notes', v_s.medical_notes,
      'emergency_contact_name', v_s.emergency_contact_name, 'emergency_contact_phone', v_s.emergency_contact_phone,
      'emergency_contact_relation', v_s.emergency_contact_relation, 'residence_type', v_s.residence_type),
    'visits', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'visit_at', v.visit_at, 'complaint', v.complaint,
        'temperature_c', v.temperature_c, 'treatment', v.treatment, 'outcome', v.outcome, 'follow_up', v.follow_up,
        'rest_until', v.rest_until, 'status', v.status, 'void_reason', v.void_reason) order by v.visit_at desc)
      from (select * from public.health_visits z where z.student_id = p_student order by z.visit_at desc limit 100) v), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Portal tables
-- ---------------------------------------------------------------------------
create index portal_otps_expires_idx on public.portal_otps (expires_at);
create index portal_sessions_expires_idx on public.portal_sessions (expires_at);
create index portal_login_attempts_at_idx on public.portal_login_attempts (at);

create or replace function public.portal_housekeeping(
  p_school uuid default null,
  p_attempt_days integer default 90,
  p_keep_hours integer default 24
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_otps integer;
  v_sessions integer;
  v_attempts integer;
begin
  -- The portal limits look back at most 7 days (sign-in counts on the Owner's page).
  if p_attempt_days is null or p_attempt_days < 30 then
    raise exception 'portal attempts are kept at least 30 days' using errcode = '22023';
  end if;
  if p_keep_hours is null or p_keep_hours < 24 then
    raise exception 'expired portal codes and sessions are kept at least 24 hours' using errcode = '22023';
  end if;

  delete from public.portal_otps o
  where o.expires_at < now() - make_interval(hours => p_keep_hours)
    and (p_school is null or o.school_id = p_school);
  get diagnostics v_otps = row_count;

  delete from public.portal_sessions s
  where least(s.expires_at, coalesce(s.revoked_at, s.expires_at)) < now() - make_interval(hours => p_keep_hours)
    and (p_school is null or s.school_id = p_school);
  get diagnostics v_sessions = row_count;

  delete from public.portal_login_attempts a
  where a.at < now() - make_interval(days => p_attempt_days)
    and (p_school is null or a.school_id = p_school);
  get diagnostics v_attempts = row_count;

  return jsonb_build_object('otpsDeleted', v_otps, 'sessionsDeleted', v_sessions,
                            'attemptsDeleted', v_attempts);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.audit_purge_class(text, text) from public, anon, authenticated, service_role;
revoke execute on function public.audit_retention_purge(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.audit_retention_purge(uuid, integer, integer) to service_role;
revoke execute on function public.portal_housekeeping(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.portal_housekeeping(uuid, integer, integer) to service_role;
revoke execute on function public.student_health(uuid) from public, anon;
grant execute on function public.student_health(uuid) to authenticated;
