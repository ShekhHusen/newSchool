-- Security hardening S5, D-156 (owner's approval 2026-11-29, option 1): development objects
-- stay in the schema (the same migrations everywhere) but are closed and empty on production.
-- - platform_flags.is_production: false everywhere until bootstrap_school() (the one-time
--   start of an EMPTY production project, D-145) sets it; nothing clears it.
-- - While it is true, inserts into dev_demo_contacts and sms_mock_outbox are refused for
--   every role.
-- - dev_demo_contacts: no SELECT for authenticated any more (the dev screen reads with the
--   service role, scoped to the caller's school).
-- - Cut-over: new check "Development tables are empty".
-- The development project must never have the flag: bootstrap refuses where a school
-- exists, and the demo seed makes one first.
-- Older migrations are not edited: bootstrap_school and cutover_readiness keep their bodies
-- under new names and get thin wrappers with the same signatures and grants.

-- ---------------------------------------------------------------------------
-- 1. The flag (one row, no app grant, can only go from false to true)
-- ---------------------------------------------------------------------------
create table public.platform_flags (
  id boolean primary key default true check (id),
  is_production boolean not null default false,
  production_since timestamptz,
  updated_at timestamptz not null default now()
);
insert into public.platform_flags (id) values (true);

alter table public.platform_flags enable row level security;
revoke all on public.platform_flags from public, anon, authenticated, service_role;

create or replace function public.platform_flags_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and old.is_production = new.is_production then
    return new;
  end if;
  if tg_op = 'UPDATE' and not old.is_production and new.is_production then
    new.production_since := now();
    new.updated_at := now();
    return new;
  end if;
  raise exception 'the production flag can only be set once and never cleared' using errcode = '42501';
end;
$$;

create trigger platform_flags_guard before update or delete on public.platform_flags
  for each row execute function public.platform_flags_guard();
create trigger platform_flags_no_insert before insert on public.platform_flags
  for each row execute function public.platform_flags_guard();
create trigger platform_flags_no_truncate before truncate on public.platform_flags
  for each statement execute function public.platform_flags_guard();

create or replace function public.platform_is_production()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select f.is_production from public.platform_flags f where f.id), false);
$$;

-- ---------------------------------------------------------------------------
-- 2. bootstrap_school(): same signature and checks; on success it sets the flag.
-- ---------------------------------------------------------------------------
alter function public.bootstrap_school(uuid, text, text, text, text, text, text, text)
  rename to bootstrap_school_body;
revoke execute on function public.bootstrap_school_body(uuid, text, text, text, text, text, text, text)
  from public, anon, authenticated, service_role;

create function public.bootstrap_school(
  p_owner_user uuid, p_owner_username text, p_owner_full_name text, p_owner_email text,
  p_school_name text, p_address text default null, p_phone text default null, p_school_email text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  v := public.bootstrap_school_body(p_owner_user, p_owner_username, p_owner_full_name, p_owner_email,
                                    p_school_name, p_address, p_phone, p_school_email);
  update public.platform_flags set is_production = true where id and not is_production;
  return v || jsonb_build_object('production', true);
end;
$$;

revoke execute on function public.bootstrap_school(uuid, text, text, text, text, text, text, text)
  from public, anon, authenticated;
grant execute on function public.bootstrap_school(uuid, text, text, text, text, text, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 3. Development tables refuse rows on production.
-- ---------------------------------------------------------------------------
create or replace function public.refuse_dev_rows_on_production()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.platform_is_production() then
    raise exception '% is a development table and takes no rows on production (D-156)', tg_table_name
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger dev_demo_contacts_not_on_production before insert on public.dev_demo_contacts
  for each row execute function public.refuse_dev_rows_on_production();
create trigger sms_mock_outbox_not_on_production before insert on public.sms_mock_outbox
  for each row execute function public.refuse_dev_rows_on_production();

drop policy dev_demo_contacts_select on public.dev_demo_contacts;
revoke select on public.dev_demo_contacts from authenticated;

-- ---------------------------------------------------------------------------
-- 4. Cut-over: "Development tables are empty".
-- ---------------------------------------------------------------------------
alter function public.cutover_readiness() rename to cutover_readiness_body;
revoke execute on function public.cutover_readiness_body() from public, anon, authenticated, service_role;

create function public.cutover_readiness()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v jsonb := public.cutover_readiness_body();
  v_contacts bigint;
  v_outbox bigint;
  v_checks jsonb;
begin
  if not coalesce((v ->> 'configured')::boolean, false) then
    return v;
  end if;
  select count(*) into v_contacts from public.dev_demo_contacts;
  select count(*) into v_outbox from public.sms_mock_outbox;
  v_checks := (v -> 'checks') || public.cutover_check('dev_tables', 'Development tables are empty',
    case when v_contacts + v_outbox = 0 then 'ok' else 'fail' end,
    case when v_contacts + v_outbox = 0 then 'dev_demo_contacts and sms_mock_outbox have no rows.'
         else v_contacts || ' demo contact(s) and ' || v_outbox
              || ' mock SMS row(s) found: this looks like a development project, not production.' end,
    0, v_contacts + v_outbox);
  return v || jsonb_build_object(
    'checks', v_checks,
    'ok', not exists (select 1 from jsonb_array_elements(v_checks) c where c ->> 'status' = 'fail'),
    'counts', jsonb_build_object(
      'ok', (select count(*) from jsonb_array_elements(v_checks) c where c ->> 'status' = 'ok'),
      'warn', (select count(*) from jsonb_array_elements(v_checks) c where c ->> 'status' = 'warn'),
      'fail', (select count(*) from jsonb_array_elements(v_checks) c where c ->> 'status' = 'fail')));
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Seed guard: what the demo seed scripts ask before they write (service role).
-- ---------------------------------------------------------------------------
create or replace function public.dev_seed_guard(p_demo_school uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'isProduction', public.platform_is_production(),
    'otherSchools', (select count(*) from public.schools s where s.id <> p_demo_school));
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.platform_flags_guard() from public, anon, authenticated, service_role;
revoke execute on function public.refuse_dev_rows_on_production() from public, anon, authenticated, service_role;
revoke execute on function public.platform_is_production() from public, anon, authenticated, service_role;
revoke execute on function public.cutover_readiness() from public, anon;
grant execute on function public.cutover_readiness() to authenticated;
revoke execute on function public.dev_seed_guard(uuid) from public, anon, authenticated;
grant execute on function public.dev_seed_guard(uuid) to service_role;
