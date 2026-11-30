-- T7.4 Security review (D-142, SECURITY §2, PRD FR-9a).
--
-- 1. Two-factor gate in the database, not only in the app. A session must be at
--    Supabase's aal2 (password + authenticator code) when the user is an Owner, or when
--    the user has a verified authenticator (Accountant and others may enrol on their own).
--    Until then auth_school_id() is null, so has_role() is false and every RLS policy and
--    signed-in read function sees nothing: a stolen Owner password alone opens no data,
--    even when someone calls the database API directly with the public key.
-- 2. get_me() tells the app what is missing ("enroll" or "verify"); the middleware sends
--    the user to /two-factor and route guards refuse everything else.
-- 3. Audit entries for two-factor enrolment and verification (log_auth_event).
-- 4. Break-glass (docs/BREAK-GLASS.md): the maintainer's record of an emergency Owner
--    reset, service role only, audited without a signed-in user.

-- ---------------------------------------------------------------------------
-- 1. Two-factor state for get_me(). Internal (no grant).
-- ---------------------------------------------------------------------------
alter table public.profiles add column two_factor_required boolean not null default false;

create or replace function public.two_factor_state_of(p_user_id uuid, p_aal text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_aal = 'aal2' then 'ok'
    when not exists (select 1 from public.profiles p
                     where p.user_id = p_user_id and p.two_factor_required) then 'ok'
    when exists (select 1 from auth.mfa_factors f
                 where f.user_id = p_user_id and f.status = 'verified') then 'verify'
    else 'enroll'
  end;
$$;

revoke execute on function public.two_factor_state_of(uuid, text) from public, anon, authenticated, service_role;

-- Who needs an aal2 session, kept on the profile so the RLS helper stays one row lookup
-- (it runs for every row a policy checks; reading auth.mfa_factors there tripled its cost):
-- every Owner (trigger on user_roles), and anyone who finished enrolling through the app
-- (two_factor_attempt below); cleared by an Owner's Reset two-factor for a non-Owner.

update public.profiles p set two_factor_required = true
where exists (select 1 from public.user_roles r
              where r.user_id = p.user_id and r.school_id = p.school_id and r.role = 'owner')
   or exists (select 1 from auth.mfa_factors f where f.user_id = p.user_id and f.status = 'verified');

create or replace function public.profiles_two_factor_for_owners()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op in ('INSERT', 'UPDATE') and new.role = 'owner' then
    update public.profiles set two_factor_required = true
    where user_id = new.user_id and school_id = new.school_id and not two_factor_required;
  end if;
  -- A removed Owner role keeps the flag when an authenticator is still set up.
  if tg_op in ('DELETE', 'UPDATE') and old.role = 'owner' then
    update public.profiles p set two_factor_required = exists (
        select 1 from auth.mfa_factors f where f.user_id = p.user_id and f.status = 'verified')
      or exists (select 1 from public.user_roles r
                 where r.user_id = p.user_id and r.school_id = p.school_id and r.role = 'owner')
    where p.user_id = old.user_id and p.school_id = old.school_id;
  end if;
  return null;
end;
$$;

revoke execute on function public.profiles_two_factor_for_owners() from public, anon, authenticated, service_role;

create trigger user_roles_two_factor_for_owners
after insert or update or delete on public.user_roles
for each row execute function public.profiles_two_factor_for_owners();

-- RLS helper: no school while the password must be changed (T1.2) or while the session
-- still needs two-factor (T7.4). The token is read only for users who need aal2.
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
    and not p.must_change_password
    and (not p.two_factor_required or (auth.jwt() ->> 'aal') = 'aal2');
$$;

-- ---------------------------------------------------------------------------
-- 2. get_me() + twoFactor ("ok" | "enroll" | "verify"). Body as in T6.5.
-- ---------------------------------------------------------------------------
create or replace function public.get_me()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with today as (select public.kathmandu_today() as d)
  select jsonb_build_object(
    'userId', p.user_id,
    'username', p.username,
    'fullName', p.full_name,
    'email', p.email,
    'mustChangePassword', p.must_change_password,
    'twoFactor', public.two_factor_state_of(p.user_id, auth.jwt() ->> 'aal'),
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
      order by a.start_date desc limit 1),
    'settings', public.effective_settings(p.school_id, (select d from today)),
    'isWarden', exists (select 1 from public.warden_hostels_of(p.user_id)),
    'isHealthStaff', exists (select 1 from public.health_staff h where h.school_id = p.school_id
                             and h.user_id = p.user_id and h.removed_at is null)
  )
  from public.profiles p
  join public.schools s on s.id = p.school_id
  where p.user_id = auth.uid() and p.status = 'active';
$$;

revoke execute on function public.get_me() from public, anon;
grant execute on function public.get_me() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Auth events: + two-factor enrolled / verified (service role, as in T1.2).
-- ---------------------------------------------------------------------------
create or replace function public.log_auth_event(p_user_id uuid, p_action text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_action not in ('logout', 'session_expired', 'two_factor_enrolled', 'two_factor_verified') then
    raise exception 'unknown auth event %', p_action using errcode = '22023';
  end if;
  perform public.audit_for_user(p_user_id, p_action, p_ip);
end;
$$;

revoke execute on function public.log_auth_event(uuid, text, text) from public, anon, authenticated;
grant execute on function public.log_auth_event(uuid, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 4. Break-glass record (maintainer, service role only; docs/BREAK-GLASS.md).
--    The script removes the Owner's authenticators and sets a temporary password
--    through the Auth admin API, then calls this, which: checks the account is an
--    active Owner, makes the new password temporary (must change at first login),
--    lifts a login lock, and writes an audit entry with no signed-in user, the
--    reference agreed with the school and the reason. The Owners see it in the audit
--    trail (action break_glass).
-- ---------------------------------------------------------------------------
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
  -- The script checks first, before it touches the Auth account.
  if p_check_only then
    return jsonb_build_object('userId', v_profile.user_id, 'username', v_profile.username,
                              'schoolId', v_profile.school_id, 'checked', true);
  end if;

  update public.profiles set must_change_password = true, updated_at = now()
  where user_id = v_profile.user_id;
  update public.login_locks set unlocked_at = now()
  where key = 'user:' || v_profile.user_id::text and unlocked_at is null and locked_until > now();
  get diagnostics v_unlocked = row_count;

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

revoke execute on function public.break_glass_record(text, text, text, integer, boolean) from public, anon, authenticated;
grant execute on function public.break_glass_record(text, text, text, integer, boolean) to service_role;

-- ---------------------------------------------------------------------------
-- 5. Wrong authenticator codes count like wrong passwords (SECURITY §2 lockout): the
--    same key 'user:<id>', so 5 wrong codes in 15 minutes lock the login as well, and
--    the Owner's Unlock (T1.3) lifts both. Service role only; settings from T1.4.
-- ---------------------------------------------------------------------------
alter table public.login_attempts drop constraint if exists login_attempts_kind_check;
alter table public.login_attempts add constraint login_attempts_kind_check
  check (kind in ('login', 'forgot_password', 'two_factor'));

create or replace function public.two_factor_gate(p_user_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select l.locked_until from public.login_locks l
  where l.key = 'user:' || p_user_id::text and l.unlocked_at is null and l.locked_until > now();
$$;

create or replace function public.two_factor_attempt(
  p_user_id uuid,
  p_ip text,
  p_success boolean,
  p_enrolled boolean default false,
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
  v_key text := 'user:' || p_user_id::text;
  v_school uuid := (select p.school_id from public.profiles p where p.user_id = p_user_id);
  v_since timestamptz;
  v_failures integer;
  v_locked_until timestamptz;
begin
  if v_school is null then
    raise exception 'unknown user' using errcode = 'P0002';
  end if;
  insert into public.login_attempts (school_id, user_id, kind, key, ip, success)
  values (v_school, p_user_id, 'two_factor', v_key, p_ip, p_success);

  if p_success then
    -- From now on the database itself asks this user for aal2 (auth_school_id).
    update public.profiles set two_factor_required = true
    where user_id = p_user_id and not two_factor_required;
    perform public.audit_for_user(p_user_id,
      case when p_enrolled then 'two_factor_enrolled' else 'two_factor_verified' end, p_ip);
    return jsonb_build_object('lockedUntil', null);
  end if;

  perform public.audit_for_user(p_user_id, 'two_factor_failed', p_ip);
  select greatest(
    now() - make_interval(mins => p_window_minutes),
    (select max(a.at) from public.login_attempts a
      where a.kind = 'two_factor' and a.key = v_key and a.success),
    (select least(l.locked_until, coalesce(l.unlocked_at, l.locked_until))
      from public.login_locks l where l.key = v_key)
  ) into v_since;
  select count(*) into v_failures from public.login_attempts a
  where a.kind = 'two_factor' and a.key = v_key and not a.success and a.at > v_since;

  if v_failures >= p_max_failures then
    v_locked_until := now() + make_interval(mins => p_lock_minutes);
    insert into public.login_locks (key, school_id, user_id, locked_at, locked_until)
    values (v_key, v_school, p_user_id, now(), v_locked_until)
    on conflict (key) do update
      set school_id = excluded.school_id, user_id = excluded.user_id,
          locked_at = excluded.locked_at, locked_until = excluded.locked_until,
          unlocked_at = null, unlocked_by = null;
    perform public.audit_for_user(p_user_id, 'account_locked', p_ip, null,
      jsonb_build_object('locked_until', v_locked_until, 'failures', v_failures, 'kind', 'two_factor'));
  end if;
  return jsonb_build_object('lockedUntil', v_locked_until, 'failures', v_failures);
end;
$$;

revoke execute on function public.two_factor_gate(uuid) from public, anon, authenticated;
revoke execute on function public.two_factor_attempt(uuid, text, boolean, boolean, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.two_factor_gate(uuid) to service_role;
grant execute on function public.two_factor_attempt(uuid, text, boolean, boolean, integer, integer, integer)
  to service_role;

-- ---------------------------------------------------------------------------
-- 6. Reset two-factor (T1.3) for any account, not only Owners: an Accountant who chose
--    to enrol and lost the phone is reset by an Owner too. Never one's own.
-- ---------------------------------------------------------------------------
create or replace function public.account_mark_mfa_reset(
  p_actor uuid,
  p_user_id uuid,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
begin
  perform public.account_snapshot(v_school, p_user_id);
  if p_user_id = p_actor then
    raise exception 'another Owner must reset your two-factor' using errcode = '23514';
  end if;
  -- Owners stay required (they enrol again); others are back to password only.
  update public.profiles p set two_factor_required = exists (
    select 1 from public.user_roles r
    where r.user_id = p.user_id and r.school_id = p.school_id and r.role = 'owner')
  where p.user_id = p_user_id and p.school_id = v_school;
  perform public.account_audit(v_school, p_actor, 'reset_mfa', p_user_id, null, null, p_ip);
end;
$$;

revoke execute on function public.account_mark_mfa_reset(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.account_mark_mfa_reset(uuid, uuid, text) to service_role;
