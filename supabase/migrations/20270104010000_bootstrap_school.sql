-- ---------------------------------------------------------------------------
-- T7.7 production bootstrap (docs/GO-LIVE.md §1): the school and its first Owner in an
-- EMPTY production project, once. Service role only (scripts/first-owner.mjs on the
-- maintainer's computer). Refused when any school exists (one school per project), so it
-- can never add a second school or run on the development project with its demo school.
-- The Owner gets a temporary password (must change it) and must enrol two-factor (the
-- user_roles trigger of T7.4). The school's accounts and attendance types come from the
-- schools triggers (T1.11, T2.1).
-- ---------------------------------------------------------------------------
create or replace function public.bootstrap_school(
  p_owner_user uuid, p_owner_username text, p_owner_full_name text, p_owner_email text,
  p_school_name text, p_address text default null, p_phone text default null, p_school_email text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid;
begin
  -- One bootstrap at a time.
  perform pg_advisory_xact_lock(hashtext('schoolflow_bootstrap_school'));
  if exists (select 1 from public.schools) then
    raise exception 'this project already has a school: bootstrap is only for an empty production project'
      using errcode = '23514';
  end if;
  if not exists (select 1 from auth.users where id = p_owner_user) then
    raise exception 'the Owner login does not exist in Supabase Auth' using errcode = 'P0002';
  end if;
  if p_owner_email is null or p_owner_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or p_owner_email ~* '@demo\.school$' then
    raise exception 'the Owner needs a real email (SECURITY §2)' using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_school_name, ''))) < 3 or p_school_name ~* 'demo' then
    raise exception 'give the school''s real name' using errcode = '22023';
  end if;

  insert into public.schools (name, address, phone, email)
  values (btrim(p_school_name), nullif(btrim(coalesce(p_address, '')), ''), nullif(btrim(coalesce(p_phone, '')), ''),
          nullif(lower(btrim(coalesce(p_school_email, ''))), ''))
  returning id into v_school;
  insert into public.profiles (user_id, school_id, full_name, username, email, must_change_password)
  values (p_owner_user, v_school, btrim(p_owner_full_name), lower(btrim(p_owner_username)), lower(btrim(p_owner_email)), true);
  insert into public.user_roles (school_id, user_id, role) values (v_school, p_owner_user, 'owner');
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, null, 'bootstrap', 'schools', v_school::text, null,
          jsonb_build_object('owner_username', lower(btrim(p_owner_username)), 'school', btrim(p_school_name)),
          'maintainer');
  return jsonb_build_object('schoolId', v_school, 'ownerUserId', p_owner_user);
end;
$$;

revoke execute on function public.bootstrap_school(uuid, text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.bootstrap_school(uuid, text, text, text, text, text, text, text) to service_role;
