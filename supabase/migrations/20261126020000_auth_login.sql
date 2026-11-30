-- T1.2 Auth (ARCHITECTURE §19, SECURITY §2, PRD FR-8/FR-9).
-- - login_attempts and login_locks: lockout after repeated failures (D-073).
-- - Service-role-only functions used by the login, logout, forgot-password and
--   change-password route handlers. They take the user from the route, which has
--   already proven who the caller is (password checked by Supabase Auth).
-- - get_me(): profile, roles, school and current years for the signed-in user.
-- - auth_school_id() now also returns null while must_change_password is set, so
--   RLS hides every school row until the user sets their own password (FR-9).
-- Limits (5 failures / 15 minutes / 15-minute lock) are passed in by the app from
-- src/modules/auth/config.ts; T1.4 moves them to school settings.

-- ---------------------------------------------------------------------------
-- Tables. school_id is nullable here only: an attempt with an unknown username
-- belongs to no school (D-073). No policies: only the service role and the
-- functions below touch them.
-- ---------------------------------------------------------------------------
create table public.login_attempts (
  id bigint generated always as identity primary key,
  school_id uuid references public.schools (id),
  user_id uuid references auth.users (id),
  kind text not null check (kind in ('login', 'forgot_password')),
  -- 'user:<uuid>' for a known account, 'id:<identifier>' otherwise.
  key text not null check (length(key) between 3 and 400),
  ip text,
  success boolean not null default false,
  -- Refused because the account was already locked (does not extend the lock).
  blocked boolean not null default false,
  at timestamptz not null default now()
);

create index login_attempts_key_at_idx on public.login_attempts (kind, key, at desc);
create index login_attempts_ip_at_idx on public.login_attempts (kind, ip, at desc);
create index login_attempts_school_id_idx on public.login_attempts (school_id);
create index login_attempts_user_id_idx on public.login_attempts (user_id);

create table public.login_locks (
  key text primary key,
  school_id uuid references public.schools (id),
  user_id uuid references auth.users (id),
  locked_at timestamptz not null default now(),
  locked_until timestamptz not null,
  -- Set by the Owner's unlock (T1.3).
  unlocked_at timestamptz,
  unlocked_by uuid references auth.users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index login_locks_school_id_idx on public.login_locks (school_id);
create index login_locks_user_id_idx on public.login_locks (user_id);
create index login_locks_unlocked_by_idx on public.login_locks (unlocked_by);
create trigger login_locks_set_updated_at before update on public.login_locks
  for each row execute function public.set_updated_at();

alter table public.login_attempts enable row level security;
alter table public.login_locks enable row level security;

revoke all on public.login_attempts, public.login_locks from public, anon, authenticated;
grant select, insert on public.login_attempts to service_role;
grant select, insert, update on public.login_locks to service_role;

-- ---------------------------------------------------------------------------
-- RLS helper: no school while the password must be changed.
-- ---------------------------------------------------------------------------
create or replace function public.auth_school_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.school_id
  from public.profiles p
  where p.user_id = auth.uid()
    and p.status = 'active'
    and not p.must_change_password;
$$;

-- ---------------------------------------------------------------------------
-- Internal: audit entry for a given user (no session yet at login). Not granted.
-- ---------------------------------------------------------------------------
create or replace function public.audit_for_user(
  p_user_id uuid,
  p_action text,
  p_ip text,
  p_before jsonb default null,
  p_after jsonb default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  select p.school_id, p.user_id, p_action, 'profiles', p.user_id::text, p_before, p_after, p_ip
  from public.profiles p
  where p.user_id = p_user_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Login: find the account for a username or an email (ARCHITECTURE §19).
-- Returns 0, 1 or 2 rows; the app treats anything but exactly 1 as "not found".
-- ---------------------------------------------------------------------------
create or replace function public.auth_resolve_login(p_identifier text)
returns table (user_id uuid, login_email text, has_real_email boolean, is_active boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_id text := lower(btrim(coalesce(p_identifier, '')));
begin
  if v_id = '' then
    return;
  elsif position('@' in v_id) > 0 then
    return query
      select p.user_id, u.email::text, p.email is not null, p.status = 'active'
      from public.profiles p
      join auth.users u on u.id = p.user_id
      where lower(u.email) = v_id or p.email = v_id
      limit 2;
  else
    return query
      select p.user_id, u.email::text, p.email is not null, p.status = 'active'
      from public.profiles p
      join auth.users u on u.id = p.user_id
      where p.username = v_id
      limit 2;
  end if;
end;
$$;

-- Lock state for a key and recent failures from an IP (for the slowdown).
create or replace function public.auth_login_gate(
  p_key text,
  p_ip text,
  p_window_minutes integer default 15
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'lockedUntil', (
      select l.locked_until from public.login_locks l
      where l.key = p_key and l.unlocked_at is null and l.locked_until > now()
    ),
    'ipFailures', (
      select count(*) from public.login_attempts a
      where a.kind = 'login' and a.ip = p_ip and not a.success
        and a.at > now() - make_interval(mins => p_window_minutes)
    )
  );
$$;

-- Records one login attempt. On the p_max_failures-th failure inside the window
-- (counted since the last success or the end of the last lock) the key is locked
-- for p_lock_minutes. Audits login, failure and lock for known accounts.
create or replace function public.auth_login_record(
  p_key text,
  p_user_id uuid,
  p_ip text,
  p_success boolean,
  p_blocked boolean default false,
  p_max_failures integer default 5,
  p_window_minutes integer default 15,
  p_lock_minutes integer default 15
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := (select p.school_id from public.profiles p where p.user_id = p_user_id);
  v_since timestamptz;
  v_failures integer;
  v_locked_until timestamptz;
begin
  insert into public.login_attempts (school_id, user_id, kind, key, ip, success, blocked)
  values (v_school, p_user_id, 'login', p_key, p_ip, p_success and not p_blocked, p_blocked);

  if p_blocked then
    perform public.audit_for_user(p_user_id, 'login_blocked', p_ip);
    return jsonb_build_object('lockedUntil', (
      select l.locked_until from public.login_locks l
      where l.key = p_key and l.unlocked_at is null and l.locked_until > now()));
  end if;

  if p_success then
    perform public.audit_for_user(p_user_id, 'login', p_ip);
    return jsonb_build_object('lockedUntil', null);
  end if;

  perform public.audit_for_user(p_user_id, 'login_failed', p_ip);

  select greatest(
    now() - make_interval(mins => p_window_minutes),
    (select max(a.at) from public.login_attempts a
      where a.kind = 'login' and a.key = p_key and a.success),
    (select least(l.locked_until, coalesce(l.unlocked_at, l.locked_until))
      from public.login_locks l where l.key = p_key)
  ) into v_since;

  select count(*) into v_failures
  from public.login_attempts a
  where a.kind = 'login' and a.key = p_key and not a.success and not a.blocked
    and a.at > v_since;

  if v_failures >= p_max_failures then
    v_locked_until := now() + make_interval(mins => p_lock_minutes);
    insert into public.login_locks (key, school_id, user_id, locked_at, locked_until)
    values (p_key, v_school, p_user_id, now(), v_locked_until)
    on conflict (key) do update
      set school_id = excluded.school_id, user_id = excluded.user_id,
          locked_at = excluded.locked_at, locked_until = excluded.locked_until,
          unlocked_at = null, unlocked_by = null;
    perform public.audit_for_user(p_user_id, 'account_locked', p_ip, null,
      jsonb_build_object('locked_until', v_locked_until, 'failures', v_failures));
  end if;

  return jsonb_build_object('lockedUntil', v_locked_until);
end;
$$;

-- Forgot password: counts and records the request; false when over the limit
-- (the app still answers with the same message). Audited for known accounts.
create or replace function public.auth_forgot_password_allow(
  p_key text,
  p_user_id uuid,
  p_ip text,
  p_max_per_key integer default 3,
  p_max_per_ip integer default 10,
  p_window_minutes integer default 60
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_since timestamptz := now() - make_interval(mins => p_window_minutes);
  v_allowed boolean;
begin
  v_allowed :=
    (select count(*) from public.login_attempts a
      where a.kind = 'forgot_password' and a.key = p_key and a.at > v_since) < p_max_per_key
    and (select count(*) from public.login_attempts a
      where a.kind = 'forgot_password' and a.ip = p_ip and a.at > v_since) < p_max_per_ip;

  insert into public.login_attempts (school_id, user_id, kind, key, ip, success, blocked)
  values ((select p.school_id from public.profiles p where p.user_id = p_user_id),
          p_user_id, 'forgot_password', p_key, p_ip, v_allowed, not v_allowed);

  if v_allowed then
    perform public.audit_for_user(p_user_id, 'password_reset_requested', p_ip);
  end if;
  return v_allowed;
end;
$$;

-- Called by POST /auth/change-password after Supabase Auth saved the new password.
create or replace function public.complete_password_change(p_user_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_was boolean;
begin
  select p.must_change_password into v_was from public.profiles p where p.user_id = p_user_id;
  if not found then
    raise exception 'profile not found' using errcode = 'P0002';
  end if;
  update public.profiles
  set must_change_password = false, password_changed_at = now()
  where user_id = p_user_id;
  perform public.audit_for_user(p_user_id, 'password_changed', p_ip,
    jsonb_build_object('must_change_password', v_was),
    jsonb_build_object('must_change_password', false));
end;
$$;

-- Called by the email-link callback after Supabase Auth accepted a recovery link:
-- the user must now set a new password before anything else opens (FR-9).
create or replace function public.start_password_reset(p_user_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.profiles set must_change_password = true where user_id = p_user_id;
  if not found then
    raise exception 'profile not found' using errcode = 'P0002';
  end if;
  perform public.audit_for_user(p_user_id, 'password_reset_link_used', p_ip);
end;
$$;

-- Logout and other session events without a table change.
create or replace function public.log_auth_event(p_user_id uuid, p_action text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_action not in ('logout', 'session_expired') then
    raise exception 'unknown auth event %', p_action using errcode = '22023';
  end if;
  perform public.audit_for_user(p_user_id, p_action, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- GET /me. Works while must_change_password is set (the guard needs it);
-- returns null for an inactive or unknown user. Years by today's date in Nepal.
-- ---------------------------------------------------------------------------
create or replace function public.get_me()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with today as (select (now() at time zone 'Asia/Kathmandu')::date as d)
  select jsonb_build_object(
    'userId', p.user_id,
    'username', p.username,
    'fullName', p.full_name,
    'email', p.email,
    'mustChangePassword', p.must_change_password,
    'roles', coalesce((
      select jsonb_agg(r.role order by r.role)
      from public.user_roles r
      where r.user_id = p.user_id and r.school_id = p.school_id), '[]'::jsonb),
    'school', jsonb_build_object('id', s.id, 'name', s.name),
    'currentFiscalYear', (
      select jsonb_build_object('id', f.id, 'label', f.label_bs, 'status', f.status,
                                'startDate', f.start_date, 'endDate', f.end_date)
      from public.fiscal_years f, today
      where f.school_id = p.school_id and today.d between f.start_date and f.end_date
      order by f.start_date desc limit 1),
    'currentAcademicYear', (
      select jsonb_build_object('id', a.id, 'label', a.label_bs, 'status', a.status,
                                'startDate', a.start_date, 'endDate', a.end_date)
      from public.academic_years a, today
      where a.school_id = p.school_id and today.d between a.start_date and a.end_date
      order by a.start_date desc limit 1)
  )
  from public.profiles p
  join public.schools s on s.id = p.school_id
  where p.user_id = auth.uid() and p.status = 'active';
$$;

-- Login page: the school name before anyone signs in (one school per project).
create or replace function public.login_school_name()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select s.name from public.schools s order by s.created_at limit 1;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): closed by default; open only what each caller needs.
-- ---------------------------------------------------------------------------
revoke execute on function public.auth_school_id() from public, anon;
grant execute on function public.auth_school_id() to authenticated, service_role;

revoke execute on function public.audit_for_user(uuid, text, text, jsonb, jsonb)
  from public, anon, authenticated, service_role;

revoke execute on function public.auth_resolve_login(text) from public, anon, authenticated;
revoke execute on function public.auth_login_gate(text, text, integer) from public, anon, authenticated;
revoke execute on function public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer, integer)
  from public, anon, authenticated;
revoke execute on function public.auth_forgot_password_allow(text, uuid, text, integer, integer, integer)
  from public, anon, authenticated;
revoke execute on function public.complete_password_change(uuid, text) from public, anon, authenticated;
revoke execute on function public.log_auth_event(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.start_password_reset(uuid, text) from public, anon, authenticated;
revoke execute on function public.login_school_name() from public, anon, authenticated;

grant execute on function public.auth_resolve_login(text) to service_role;
grant execute on function public.auth_login_gate(text, text, integer) to service_role;
grant execute on function public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer, integer)
  to service_role;
grant execute on function public.auth_forgot_password_allow(text, uuid, text, integer, integer, integer)
  to service_role;
grant execute on function public.complete_password_change(uuid, text) to service_role;
grant execute on function public.log_auth_event(uuid, text, text) to service_role;
grant execute on function public.start_password_reset(uuid, text) to service_role;
grant execute on function public.login_school_name() to service_role;

revoke execute on function public.get_me() from public, anon;
grant execute on function public.get_me() to authenticated;
