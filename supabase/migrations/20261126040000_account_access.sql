-- T1.3 Account Access (PRD FR-8, FR-9, FR-9a; ARCHITECTURE §19; SECURITY §2, §3).
-- The Owner manages logins. Supabase Auth (passwords, bans, two-factor) is changed by
-- the /api/v1/users route handlers through the admin API; every profile and role
-- change goes through the service-role functions below, which take the actor from
-- the route (who proved the session), re-check that the actor is an active Owner of
-- the same school, enforce the rules and write the audit log. The Owner's list reads
-- through list_accounts(), which checks has_role('owner') from auth.uid() itself.
-- All functions are closed by default and granted explicitly (D-072).

-- FIELDS §5: phone (optional, Configure).
alter table public.profiles
  add column phone text check (phone is null or length(phone) <= 20);

-- ---------------------------------------------------------------------------
-- Internal helpers (no grants)
-- ---------------------------------------------------------------------------

-- School of an active Owner (password already set); raises 42501 for anyone else.
create or replace function public.account_owner_school(p_actor uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid;
begin
  select p.school_id into v_school
  from public.profiles p
  join public.user_roles r on r.user_id = p.user_id and r.school_id = p.school_id
  where p.user_id = p_actor and p.status = 'active' and not p.must_change_password
    and r.role = 'owner';
  if v_school is null then
    raise exception 'only an active Owner can manage accounts' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

-- The target profile in the actor's school, as JSON for audit; raises P0002 otherwise
-- (a user of another school is "not found", never "forbidden").
create or replace function public.account_snapshot(p_school uuid, p_user_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  select jsonb_build_object(
    'username', p.username, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
    'status', p.status, 'must_change_password', p.must_change_password,
    'roles', coalesce((select jsonb_agg(r.role order by r.role) from public.user_roles r
                       where r.user_id = p.user_id and r.school_id = p.school_id), '[]'::jsonb))
  into v
  from public.profiles p
  where p.user_id = p_user_id and p.school_id = p_school;
  if v is null then
    raise exception 'account not found' using errcode = 'P0002';
  end if;
  return v;
end;
$$;

create or replace function public.active_owners_in(p_school uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(distinct p.user_id)::integer
  from public.profiles p
  join public.user_roles r on r.user_id = p.user_id and r.school_id = p.school_id
  where p.school_id = p_school and p.status = 'active' and r.role = 'owner';
$$;

create or replace function public.account_audit(
  p_school uuid, p_actor uuid, p_action text, p_user_id uuid,
  p_before jsonb, p_after jsonb, p_ip text
)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (p_school, p_actor, p_action, 'profiles', p_user_id::text, p_before, p_after, p_ip);
$$;

-- ---------------------------------------------------------------------------
-- Service-role functions called by the /api/v1/users routes
-- ---------------------------------------------------------------------------

-- New login (the auth user was just created by the route). Starts with
-- must_change_password: the temporary password works once (FR-9).
create or replace function public.account_create(
  p_actor uuid,
  p_user_id uuid,
  p_username text,
  p_full_name text,
  p_email text,
  p_phone text,
  p_roles public.app_role[],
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
  if coalesce(cardinality(p_roles), 0) = 0 then
    raise exception 'give at least one role' using errcode = '22023';
  end if;
  if 'owner' = any (p_roles) and p_email is null then
    raise exception 'an Owner needs a real email' using errcode = '22023';
  end if;

  insert into public.profiles (user_id, school_id, full_name, username, email, phone,
                               status, must_change_password, created_by)
  values (p_user_id, v_school, p_full_name, lower(p_username), lower(p_email), p_phone,
          'active', true, p_actor);
  insert into public.user_roles (school_id, user_id, role, created_by)
  select v_school, p_user_id, role, p_actor from unnest(p_roles) as role
  on conflict (user_id, role) do nothing;

  perform public.account_audit(v_school, p_actor, 'create', p_user_id, null,
    public.account_snapshot(v_school, p_user_id), p_ip);
end;
$$;

-- Name, email, phone and roles. The username never changes (it is the login).
create or replace function public.account_update(
  p_actor uuid,
  p_user_id uuid,
  p_full_name text,
  p_email text,
  p_phone text,
  p_roles public.app_role[],
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_before jsonb := public.account_snapshot(v_school, p_user_id);
  v_after jsonb;
begin
  if coalesce(cardinality(p_roles), 0) = 0 then
    raise exception 'give at least one role' using errcode = '22023';
  end if;
  if 'owner' = any (p_roles) and p_email is null then
    raise exception 'an Owner needs a real email' using errcode = '22023';
  end if;
  if v_before -> 'roles' ? 'owner' and not ('owner' = any (p_roles))
     and v_before ->> 'status' = 'active' and public.active_owners_in(v_school) <= 1 then
    raise exception 'the school must keep at least one active Owner' using errcode = '23514';
  end if;

  update public.profiles
  set full_name = p_full_name, email = lower(p_email), phone = p_phone
  where user_id = p_user_id and school_id = v_school;
  delete from public.user_roles
  where user_id = p_user_id and school_id = v_school and not (role = any (p_roles));
  insert into public.user_roles (school_id, user_id, role, created_by)
  select v_school, p_user_id, role, p_actor from unnest(p_roles) as role
  on conflict (user_id, role) do nothing;

  v_after := public.account_snapshot(v_school, p_user_id);
  if v_after is distinct from v_before then
    perform public.account_audit(v_school, p_actor, 'update', p_user_id, v_before, v_after, p_ip);
  end if;
end;
$$;

-- Deactivate or reactivate. Not yourself, and never the last active Owner.
create or replace function public.account_set_status(
  p_actor uuid,
  p_user_id uuid,
  p_status public.user_status,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_before jsonb := public.account_snapshot(v_school, p_user_id);
begin
  if p_user_id = p_actor and p_status = 'inactive' then
    raise exception 'you cannot deactivate your own account' using errcode = '23514';
  end if;
  if p_status = 'inactive' and v_before -> 'roles' ? 'owner'
     and v_before ->> 'status' = 'active' and public.active_owners_in(v_school) <= 1 then
    raise exception 'the school must keep at least one active Owner' using errcode = '23514';
  end if;
  if v_before ->> 'status' = p_status::text then
    return;
  end if;
  update public.profiles set status = p_status where user_id = p_user_id and school_id = v_school;
  perform public.account_audit(v_school, p_actor,
    case when p_status = 'inactive' then 'deactivate' else 'reactivate' end,
    p_user_id, jsonb_build_object('status', v_before ->> 'status'),
    jsonb_build_object('status', p_status), p_ip);
end;
$$;

-- Before the route sets a temporary password: the user must change it at next login.
-- Not for your own account (use the change-password screen).
create or replace function public.account_mark_password_reset(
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
    raise exception 'reset your own password from the sign-in screen' using errcode = '23514';
  end if;
  update public.profiles set must_change_password = true
  where user_id = p_user_id and school_id = v_school;
  -- The password itself is never written to the audit log.
  perform public.account_audit(v_school, p_actor, 'reset_password', p_user_id, null,
    jsonb_build_object('must_change_password', true), p_ip);
end;
$$;

-- Ends a login lock at once (D-073).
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
  v_until timestamptz;
begin
  perform public.account_snapshot(v_school, p_user_id);
  update public.login_locks
  set unlocked_at = now(), unlocked_by = p_actor
  where key = 'user:' || p_user_id::text and unlocked_at is null and locked_until > now()
  returning locked_until into v_until;
  if v_until is null then
    return false;
  end if;
  perform public.account_audit(v_school, p_actor, 'unlock', p_user_id,
    jsonb_build_object('locked_until', v_until), jsonb_build_object('locked_until', null), p_ip);
  return true;
end;
$$;

-- Before the route removes another Owner's two-factor factors (FR-9a).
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
  v_target jsonb := public.account_snapshot(v_school, p_user_id);
begin
  if p_user_id = p_actor then
    raise exception 'another Owner must reset your two-factor' using errcode = '23514';
  end if;
  if not (v_target -> 'roles' ? 'owner') then
    raise exception 'two-factor reset is for Owner accounts' using errcode = '23514';
  end if;
  perform public.account_audit(v_school, p_actor, 'reset_mfa', p_user_id, null, null, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Owner's views (signed-in, checked inside)
-- ---------------------------------------------------------------------------

-- Paged list for Account Access; null when the caller is not an Owner.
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
      select f.*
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
          'lockedUntil', (select l.locked_until from public.login_locks l
                          where l.key = 'user:' || pg.user_id::text and l.unlocked_at is null
                            and l.locked_until > now()),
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

-- For the "fewer than two Owners" warning (SECURITY §2); null for non-Owners.
create or replace function public.active_owner_count()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner')
              then public.active_owners_in(public.auth_school_id()) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.account_owner_school(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.account_snapshot(uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.active_owners_in(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.account_audit(uuid, uuid, text, uuid, jsonb, jsonb, text)
  from public, anon, authenticated, service_role;

revoke execute on function public.account_create(uuid, uuid, text, text, text, text, public.app_role[], text)
  from public, anon, authenticated;
revoke execute on function public.account_update(uuid, uuid, text, text, text, public.app_role[], text)
  from public, anon, authenticated;
revoke execute on function public.account_set_status(uuid, uuid, public.user_status, text)
  from public, anon, authenticated;
revoke execute on function public.account_mark_password_reset(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.account_unlock(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.account_mark_mfa_reset(uuid, uuid, text) from public, anon, authenticated;

grant execute on function public.account_create(uuid, uuid, text, text, text, text, public.app_role[], text)
  to service_role;
grant execute on function public.account_update(uuid, uuid, text, text, text, public.app_role[], text)
  to service_role;
grant execute on function public.account_set_status(uuid, uuid, public.user_status, text) to service_role;
grant execute on function public.account_mark_password_reset(uuid, uuid, text) to service_role;
grant execute on function public.account_unlock(uuid, uuid, text) to service_role;
grant execute on function public.account_mark_mfa_reset(uuid, uuid, text) to service_role;

revoke execute on function public.list_accounts(text, public.user_status, integer, integer) from public, anon;
revoke execute on function public.active_owner_count() from public, anon;
grant execute on function public.list_accounts(text, public.user_status, integer, integer) to authenticated;
grant execute on function public.active_owner_count() to authenticated;
