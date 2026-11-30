-- Security hardening S2 (D-153): the login lock is per (account, IP), with a soft
-- account-wide limit, instead of one lock per account that anyone could trigger.
-- - Hard lock: login_max_failures (5) failures from one IP in the window lock that
--   account from that IP only. Where the account signed in from that IP in the last
--   30 days (a "known place", e.g. the school's Wi-Fi), the lock comes after 10.
-- - IP "unknown" (no trusted proxy header, D-152): no per-IP lock and no IP count.
-- - Soft limit: from the 5th account-wide failure, the next password check waits
--   1, 2, 4 ... seconds (at most 60); known places are exempt.
-- - Two-factor locks (D-142) stay on the account key 'user:<id>' for every IP.
-- - Owner unlock and break-glass end every lock of the user and restart the counts.
-- - list_accounts shows where a user is locked, never the full IP.
-- Older migrations are not edited; locks that are active now stay until they expire.

-- ---------------------------------------------------------------------------
-- login_locks: which account and which IP a lock belongs to.
-- ---------------------------------------------------------------------------
alter table public.login_locks add column account_key text;
alter table public.login_locks add column ip text;
update public.login_locks set account_key = key where account_key is null;
create index login_locks_account_key_idx on public.login_locks (account_key);
-- Known place and per-IP counts look up (key, ip) among login attempts.
create index login_attempts_key_ip_at_idx on public.login_attempts (kind, key, ip, at desc);

-- ---------------------------------------------------------------------------
-- Internal helpers (no grant to any app role).
-- ---------------------------------------------------------------------------
create or replace function public.login_ip_known(p_ip text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(btrim(p_ip), '') not in ('', 'unknown');
$$;

-- Start of an IP for the Owner's screen: 203.0.113.x, or the /48 of an IPv6 then x.
create or replace function public.login_ip_hint(p_ip text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v inet;
begin
  begin
    v := btrim(p_ip)::inet;
  exception when others then
    return 'unknown';
  end;
  if family(v) = 4 then
    return regexp_replace(host(network(set_masklen(v, 24))), '\.0$', '.x');
  end if;
  return host(network(set_masklen(v, 48))) || 'x';
end;
$$;

-- True when the account signed in successfully from this exact IP within p_days.
create or replace function public.login_known_place(p_key text, p_ip text, p_days integer default 30)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.login_ip_known(p_ip) and exists (
    select 1 from public.login_attempts a
    where a.kind = 'login' and a.key = p_key and a.ip = p_ip and a.success
      and a.at > now() - make_interval(days => p_days));
$$;

-- Start of the soft (account-wide) count: window start, last success, last unlock.
create or replace function public.login_soft_since(p_key text, p_window_minutes integer)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(
    now() - make_interval(mins => p_window_minutes),
    (select max(a.at) from public.login_attempts a
      where a.kind = 'login' and a.key = p_key and a.success),
    (select max(l.unlocked_at) from public.login_locks l
      where l.key = p_key or l.account_key = p_key));
$$;

-- Seconds the next password check must wait (0 = none). Gap 2^(failures - max), max 60.
create or replace function public.login_wait_seconds(
  p_key text,
  p_ip text,
  p_window_minutes integer,
  p_max_failures integer,
  p_known_place_days integer,
  p_max_gap_seconds integer
)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_failures integer;
  v_last timestamptz;
  v_gap numeric;
begin
  if public.login_known_place(p_key, p_ip, p_known_place_days) then
    return 0;
  end if;
  select count(*), max(a.at) into v_failures, v_last
  from public.login_attempts a
  where a.kind = 'login' and a.key = p_key and not a.success and not a.blocked
    and a.at > public.login_soft_since(p_key, p_window_minutes);
  if v_failures < p_max_failures then
    return 0;
  end if;
  v_gap := least(p_max_gap_seconds, power(2, least(v_failures - p_max_failures, 20)));
  return greatest(0, ceil(extract(epoch from (v_last + make_interval(secs => v_gap) - now())))::integer);
end;
$$;

-- ---------------------------------------------------------------------------
-- Gate: is this (account, IP) locked, must it wait, and the IP's recent failures.
-- An account-wide lock (two-factor, D-142) still refuses on every IP.
-- ---------------------------------------------------------------------------
drop function public.auth_login_gate(text, text, integer);

create function public.auth_login_gate(
  p_key text,
  p_ip text,
  p_window_minutes integer default 15,
  p_max_failures integer default 5,
  p_known_place_days integer default 30,
  p_max_gap_seconds integer default 60
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_known_ip boolean := public.login_ip_known(p_ip);
  v_locked timestamptz;
begin
  select max(l.locked_until) into v_locked
  from public.login_locks l
  where l.unlocked_at is null and l.locked_until > now()
    and (l.key = p_key or (v_known_ip and l.key = p_key || '@' || p_ip));
  return jsonb_build_object(
    'lockedUntil', v_locked,
    'waitSeconds', case when v_locked is null then
      public.login_wait_seconds(p_key, p_ip, p_window_minutes, p_max_failures,
                                p_known_place_days, p_max_gap_seconds) else 0 end,
    'ipFailures', case when v_known_ip then (
      select count(*) from public.login_attempts a
      where a.kind = 'login' and a.ip = p_ip and not a.success
        and a.at > now() - make_interval(mins => p_window_minutes)) else 0 end
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Record one attempt. p_blocked: refused by a lock (audited login_blocked);
-- p_throttled: refused by the soft wait (kept as blocked, not audited, not counted).
-- A failure from a known IP locks (account, IP) at p_max_failures, or at
-- p_known_place_failures from a known place.
-- ---------------------------------------------------------------------------
drop function public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer, integer);

create function public.auth_login_record(
  p_key text,
  p_user_id uuid,
  p_ip text,
  p_success boolean,
  p_blocked boolean default false,
  p_max_failures integer default 5,
  p_window_minutes integer default 15,
  p_lock_minutes integer default 15,
  p_known_place_failures integer default 10,
  p_known_place_days integer default 30,
  p_throttled boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := (select p.school_id from public.profiles p where p.user_id = p_user_id);
  v_refused boolean := p_blocked or p_throttled;
  v_pair text := p_key || '@' || p_ip;
  v_known_place boolean;
  v_limit integer;
  v_since timestamptz;
  v_failures integer;
  v_locked_until timestamptz;
begin
  -- Known place is decided before this attempt is written.
  v_known_place := public.login_known_place(p_key, p_ip, p_known_place_days);

  insert into public.login_attempts (school_id, user_id, kind, key, ip, success, blocked)
  values (v_school, p_user_id, 'login', p_key, p_ip, p_success and not v_refused, v_refused);

  if p_throttled then
    return jsonb_build_object('lockedUntil', null);
  end if;

  if p_blocked then
    perform public.audit_for_user(p_user_id, 'login_blocked', p_ip);
    return jsonb_build_object('lockedUntil', (
      select max(l.locked_until) from public.login_locks l
      where l.unlocked_at is null and l.locked_until > now()
        and (l.key = p_key or l.key = v_pair)));
  end if;

  if p_success then
    perform public.audit_for_user(p_user_id, 'login', p_ip);
    return jsonb_build_object('lockedUntil', null);
  end if;

  perform public.audit_for_user(p_user_id, 'login_failed', p_ip);

  -- No trusted IP: never one shared bucket; only the soft account limit applies.
  if not public.login_ip_known(p_ip) then
    return jsonb_build_object('lockedUntil', null);
  end if;

  select greatest(
    now() - make_interval(mins => p_window_minutes),
    (select max(a.at) from public.login_attempts a
      where a.kind = 'login' and a.key = p_key and a.ip = p_ip and a.success),
    (select least(l.locked_until, coalesce(l.unlocked_at, l.locked_until))
      from public.login_locks l where l.key = v_pair),
    (select l.unlocked_at from public.login_locks l where l.key = p_key)
  ) into v_since;

  select count(*) into v_failures
  from public.login_attempts a
  where a.kind = 'login' and a.key = p_key and a.ip = p_ip and not a.success and not a.blocked
    and a.at > v_since;

  v_limit := case when v_known_place then p_known_place_failures else p_max_failures end;
  if v_failures >= v_limit then
    v_locked_until := now() + make_interval(mins => p_lock_minutes);
    insert into public.login_locks (key, account_key, ip, school_id, user_id, locked_at, locked_until)
    values (v_pair, p_key, p_ip, v_school, p_user_id, now(), v_locked_until)
    on conflict (key) do update
      set school_id = excluded.school_id, user_id = excluded.user_id,
          locked_at = excluded.locked_at, locked_until = excluded.locked_until,
          unlocked_at = null, unlocked_by = null;
    perform public.audit_for_user(p_user_id, 'account_locked', p_ip, null,
      jsonb_build_object('locked_until', v_locked_until, 'failures', v_failures,
                         'place', public.login_ip_hint(p_ip), 'known_place', v_known_place));
  end if;

  return jsonb_build_object('lockedUntil', v_locked_until);
end;
$$;

-- ---------------------------------------------------------------------------
-- Ends every lock of a user (D-073, D-153) and marks the account key, which
-- restarts the soft count and the two-factor count. Internal.
-- ---------------------------------------------------------------------------
create or replace function public.login_unlock_all(p_user_id uuid, p_actor uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text := 'user:' || p_user_id::text;
  v_n integer;
begin
  update public.login_locks
  set unlocked_at = now(), unlocked_by = p_actor
  where (key = v_key or account_key = v_key) and unlocked_at is null and locked_until > now();
  get diagnostics v_n = row_count;
  if v_n > 0 then
    insert into public.login_locks (key, account_key, school_id, user_id, locked_at, locked_until,
                                    unlocked_at, unlocked_by)
    select v_key, v_key, p.school_id, p_user_id, now(), now(), now(), p_actor
    from public.profiles p where p.user_id = p_user_id
    on conflict (key) do update
      set unlocked_at = now(), unlocked_by = p_actor,
          locked_until = least(public.login_locks.locked_until, now());
  end if;
  return v_n;
end;
$$;

-- Owner unlock (T1.3): same signature, rights and audit; now ends every place.
create or replace function public.account_unlock(
  p_actor uuid,
  p_user_id uuid,
  p_ip text default null
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_key text := 'user:' || p_user_id::text;
  v_until timestamptz;
  v_places integer;
begin
  perform public.account_snapshot(v_school, p_user_id);
  select max(l.locked_until), count(*) into v_until, v_places
  from public.login_locks l
  where (l.key = v_key or l.account_key = v_key) and l.unlocked_at is null and l.locked_until > now();
  if v_places = 0 then
    return false;
  end if;
  perform public.login_unlock_all(p_user_id, p_actor);
  perform public.account_audit(v_school, p_actor, 'unlock', p_user_id,
    jsonb_build_object('locked_until', v_until, 'places', v_places),
    jsonb_build_object('locked_until', null), p_ip);
  return true;
end;
$$;

-- Break-glass (D-142): unchanged except that it now lifts every lock of the Owner.
create or replace function public.break_glass_record(
  p_username text,
  p_reference text,
  p_reason text,
  p_removed_factors integer default 0,
  p_check_only boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_profile public.profiles%rowtype;
  v_unlocked integer;
begin
  if length(btrim(coalesce(p_reference, ''))) < 3 or length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'a reference (3+ characters) and a reason (10+ characters) are required'
      using errcode = '23514';
  end if;
  if (select count(*) from public.profiles p where p.username = lower(btrim(p_username))) > 1 then
    raise exception 'this username exists in more than one school' using errcode = '23514';
  end if;
  select * into v_profile from public.profiles p where p.username = lower(btrim(p_username));
  if not found then
    raise exception 'no account with this username' using errcode = 'P0002';
  end if;
  if v_profile.status <> 'active' or not exists (
    select 1 from public.user_roles r
    where r.user_id = v_profile.user_id and r.school_id = v_profile.school_id and r.role = 'owner'
  ) then
    raise exception 'break-glass is only for an active Owner account' using errcode = '23514';
  end if;
  if p_check_only then
    return jsonb_build_object('userId', v_profile.user_id, 'username', v_profile.username,
                              'schoolId', v_profile.school_id, 'checked', true);
  end if;

  update public.profiles set must_change_password = true, updated_at = now()
  where user_id = v_profile.user_id;
  v_unlocked := public.login_unlock_all(v_profile.user_id, null);

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_profile.school_id, null, 'break_glass', 'profiles', v_profile.user_id::text,
          jsonb_build_object('must_change_password', v_profile.must_change_password),
          jsonb_build_object('must_change_password', true,
                             'reference', left(btrim(p_reference), 100),
                             'reason', left(btrim(p_reason), 500),
                             'removed_factors', greatest(coalesce(p_removed_factors, 0), 0),
                             'unlocked', v_unlocked > 0),
          'maintainer');

  return jsonb_build_object('userId', v_profile.user_id, 'username', v_profile.username,
                            'schoolId', v_profile.school_id, 'checked', false, 'unlocked', v_unlocked > 0);
end;
$$;

-- ---------------------------------------------------------------------------
-- Account Access list: as before, plus where the user is locked (never the full IP).
-- ---------------------------------------------------------------------------
create or replace function public.account_lock_places(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'place', case
        when l.ip is null then 'every place'
        when public.login_known_place(l.account_key, l.ip) then 'this school''s network'
        else public.login_ip_hint(l.ip) end,
      'lockedUntil', l.locked_until) order by l.locked_until desc), '[]'::jsonb)
  from public.login_locks l
  where (l.key = 'user:' || p_user_id::text or l.account_key = 'user:' || p_user_id::text)
    and l.unlocked_at is null and l.locked_until > now();
$$;

create or replace function public.list_accounts(
  p_q text default null,
  p_status public.user_status default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_q text := nullif(lower(btrim(coalesce(p_q, ''))), '');
begin
  if v_school is null or not public.has_role('owner') then
    return null;
  end if;
  return (
    with filtered as (
      select p.*
      from public.profiles p
      where p.school_id = v_school
        and (p_status is null or p.status = p_status)
        and (v_q is null or p.username like '%' || v_q || '%'
             or lower(p.full_name) like '%' || v_q || '%'
             or coalesce(p.email, '') like '%' || v_q || '%')
    ),
    page as (
      select f.*, public.account_lock_places(f.user_id) as places
      from filtered f
      order by f.status, lower(f.full_name), f.user_id
      offset greatest(p_offset, 0)
      limit least(greatest(p_limit, 1), 100)
    )
    select jsonb_build_object(
      'rows', coalesce((
        select jsonb_agg(jsonb_build_object(
          'userId', pg.user_id,
          'username', pg.username,
          'fullName', pg.full_name,
          'email', pg.email,
          'phone', pg.phone,
          'status', pg.status,
          'mustChangePassword', pg.must_change_password,
          'roles', coalesce((select jsonb_agg(r.role order by r.role) from public.user_roles r
                             where r.user_id = pg.user_id and r.school_id = v_school), '[]'::jsonb),
          'lockedUntil', pg.places -> 0 ->> 'lockedUntil',
          'lockPlaces', pg.places,
          'lastSignInAt', (select u.last_sign_in_at from auth.users u where u.id = pg.user_id),
          'createdAt', pg.created_at
        ) order by pg.status, lower(pg.full_name), pg.user_id)
        from page pg), '[]'::jsonb),
      'total', (select count(*) from filtered),
      'activeOwners', public.active_owners_in(v_school)
    )
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): closed by default.
-- ---------------------------------------------------------------------------
revoke execute on function public.login_ip_known(text) from public, anon, authenticated, service_role;
revoke execute on function public.login_ip_hint(text) from public, anon, authenticated, service_role;
revoke execute on function public.login_known_place(text, text, integer) from public, anon, authenticated, service_role;
revoke execute on function public.login_soft_since(text, integer) from public, anon, authenticated, service_role;
revoke execute on function public.login_wait_seconds(text, text, integer, integer, integer, integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.login_unlock_all(uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.account_lock_places(uuid) from public, anon, authenticated, service_role;

revoke execute on function public.auth_login_gate(text, text, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.auth_login_gate(text, text, integer, integer, integer, integer) to service_role;
revoke execute on function public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer,
  integer, integer, integer, boolean) from public, anon, authenticated;
grant execute on function public.auth_login_record(text, uuid, text, boolean, boolean, integer, integer,
  integer, integer, integer, boolean) to service_role;

-- create or replace keeps the earlier grants of these; restated for clarity.
revoke execute on function public.account_unlock(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.account_unlock(uuid, uuid, text) to service_role;
revoke execute on function public.break_glass_record(text, text, text, integer, boolean) from public, anon, authenticated;
grant execute on function public.break_glass_record(text, text, text, integer, boolean) to service_role;
revoke execute on function public.list_accounts(text, public.user_status, integer, integer) from public, anon;
grant execute on function public.list_accounts(text, public.user_status, integer, integer) to authenticated;
