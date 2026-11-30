-- T1.4 Organization and configuration (PRD §6.4, FR-1, FR-83, FR-89; ARCHITECTURE §4.1,
-- §4.2, §13, §18; D-021, D-038-D-041, D-056; Field Sheet approved 2026-11-25).
-- - schools: school profile fields and image paths (private bucket school-assets).
-- - bs_years: BS year -> AD start/end, generated from src/lib/dates-bs-data.ts (D-060);
--   a test keeps both equal. Shared reference data: the one table without school_id.
-- - school_settings: effective-dated overrides of the registry in src/config/settings.ts.
--   No row = the registry default. Values are validated by the app before saving.
-- - Years: fiscal_year_for / academic_year_for create a missing year just in time
--   (D-039); ensure_years_today() runs when an Owner or Accountant opens the app and
--   creates the next year as draft N days before year end (no cron, Field Sheet Q1).
-- All functions closed by default and granted explicitly (D-072).

-- ---------------------------------------------------------------------------
-- School profile (FIELDS §1)
-- ---------------------------------------------------------------------------
alter table public.schools
  add column registration_no text check (registration_no is null or length(registration_no) <= 50),
  add column website text check (website is null or length(website) <= 200),
  add column principal_name text check (principal_name is null or length(principal_name) <= 200),
  add column principal_designation text
    check (principal_designation is null or length(principal_designation) <= 100),
  add column school_code text check (school_code is null or length(school_code) <= 30),
  add column logo_path text check (logo_path is null or length(logo_path) <= 300),
  add column stamp_path text check (stamp_path is null or length(stamp_path) <= 300),
  add column signature_path text check (signature_path is null or length(signature_path) <= 300),
  add column updated_by uuid references auth.users (id);

create index schools_updated_by_idx on public.schools (updated_by);

-- Private bucket for logo, stamp and signature (Field Sheet Q3, D-051). Only the service
-- role reads and writes it; the app hands out short signed URLs. Skipped on a plain
-- Postgres without Supabase Storage (local tests).
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('school-assets', 'school-assets', false, 2097152, array['image/png', 'image/jpeg'])
    on conflict (id) do nothing;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- BS calendar years
-- ---------------------------------------------------------------------------
create table public.bs_years (
  bs_year integer primary key check (bs_year between 2000 and 2200),
  start_date date not null unique,
  end_date date not null unique,
  constraint bs_years_dates_check check (end_date > start_date)
);

alter table public.bs_years enable row level security;
revoke all on public.bs_years from public, anon, authenticated;
grant select on public.bs_years to authenticated, service_role;
create policy bs_years_select on public.bs_years for select to authenticated using (true);

insert into public.bs_years (bs_year, start_date, end_date) values
  (2000, '1943-04-14', '1944-04-12'),
  (2001, '1944-04-13', '1945-04-12'),
  (2002, '1945-04-13', '1946-04-12'),
  (2003, '1946-04-13', '1947-04-13'),
  (2004, '1947-04-14', '1948-04-12'),
  (2005, '1948-04-13', '1949-04-12'),
  (2006, '1949-04-13', '1950-04-12'),
  (2007, '1950-04-13', '1951-04-13'),
  (2008, '1951-04-14', '1952-04-12'),
  (2009, '1952-04-13', '1953-04-12'),
  (2010, '1953-04-13', '1954-04-12'),
  (2011, '1954-04-13', '1955-04-13'),
  (2012, '1955-04-14', '1956-04-12'),
  (2013, '1956-04-13', '1957-04-12'),
  (2014, '1957-04-13', '1958-04-12'),
  (2015, '1958-04-13', '1959-04-13'),
  (2016, '1959-04-14', '1960-04-12'),
  (2017, '1960-04-13', '1961-04-12'),
  (2018, '1961-04-13', '1962-04-12'),
  (2019, '1962-04-13', '1963-04-13'),
  (2020, '1963-04-14', '1964-04-12'),
  (2021, '1964-04-13', '1965-04-12'),
  (2022, '1965-04-13', '1966-04-12'),
  (2023, '1966-04-13', '1967-04-13'),
  (2024, '1967-04-14', '1968-04-12'),
  (2025, '1968-04-13', '1969-04-12'),
  (2026, '1969-04-13', '1970-04-13'),
  (2027, '1970-04-14', '1971-04-13'),
  (2028, '1971-04-14', '1972-04-12'),
  (2029, '1972-04-13', '1973-04-12'),
  (2030, '1973-04-13', '1974-04-13'),
  (2031, '1974-04-14', '1975-04-13'),
  (2032, '1975-04-14', '1976-04-12'),
  (2033, '1976-04-13', '1977-04-12'),
  (2034, '1977-04-13', '1978-04-13'),
  (2035, '1978-04-14', '1979-04-13'),
  (2036, '1979-04-14', '1980-04-12'),
  (2037, '1980-04-13', '1981-04-12'),
  (2038, '1981-04-13', '1982-04-13'),
  (2039, '1982-04-14', '1983-04-13'),
  (2040, '1983-04-14', '1984-04-12'),
  (2041, '1984-04-13', '1985-04-12'),
  (2042, '1985-04-13', '1986-04-13'),
  (2043, '1986-04-14', '1987-04-13'),
  (2044, '1987-04-14', '1988-04-12'),
  (2045, '1988-04-13', '1989-04-12'),
  (2046, '1989-04-13', '1990-04-13'),
  (2047, '1990-04-14', '1991-04-13'),
  (2048, '1991-04-14', '1992-04-12'),
  (2049, '1992-04-13', '1993-04-12'),
  (2050, '1993-04-13', '1994-04-13'),
  (2051, '1994-04-14', '1995-04-13'),
  (2052, '1995-04-14', '1996-04-12'),
  (2053, '1996-04-13', '1997-04-12'),
  (2054, '1997-04-13', '1998-04-13'),
  (2055, '1998-04-14', '1999-04-13'),
  (2056, '1999-04-14', '2000-04-12'),
  (2057, '2000-04-13', '2001-04-13'),
  (2058, '2001-04-14', '2002-04-13'),
  (2059, '2002-04-14', '2003-04-13'),
  (2060, '2003-04-14', '2004-04-12'),
  (2061, '2004-04-13', '2005-04-13'),
  (2062, '2005-04-14', '2006-04-13'),
  (2063, '2006-04-14', '2007-04-13'),
  (2064, '2007-04-14', '2008-04-12'),
  (2065, '2008-04-13', '2009-04-13'),
  (2066, '2009-04-14', '2010-04-13'),
  (2067, '2010-04-14', '2011-04-13'),
  (2068, '2011-04-14', '2012-04-12'),
  (2069, '2012-04-13', '2013-04-13'),
  (2070, '2013-04-14', '2014-04-13'),
  (2071, '2014-04-14', '2015-04-13'),
  (2072, '2015-04-14', '2016-04-12'),
  (2073, '2016-04-13', '2017-04-13'),
  (2074, '2017-04-14', '2018-04-13'),
  (2075, '2018-04-14', '2019-04-13'),
  (2076, '2019-04-14', '2020-04-12'),
  (2077, '2020-04-13', '2021-04-13'),
  (2078, '2021-04-14', '2022-04-13'),
  (2079, '2022-04-14', '2023-04-13'),
  (2080, '2023-04-14', '2024-04-12'),
  (2081, '2024-04-13', '2025-04-13'),
  (2082, '2025-04-14', '2026-04-13'),
  (2083, '2026-04-14', '2027-04-13');

-- Today in Nepal (all year and settings rules use the Nepal date).
create or replace function public.kathmandu_today()
returns date
language sql
stable
set search_path = ''
as $$
  select (now() at time zone 'Asia/Kathmandu')::date;
$$;

-- ---------------------------------------------------------------------------
-- Settings (ARCHITECTURE §13)
-- ---------------------------------------------------------------------------
create table public.school_settings (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  key text not null check (key ~ '^[a-z][a-z0-9_]{1,62}$'),
  value jsonb not null,
  effective_from date not null,
  changed_by uuid references auth.users (id),
  changed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint school_settings_key unique (school_id, key, effective_from)
);

create index school_settings_lookup_idx on public.school_settings (school_id, key, effective_from desc);
create index school_settings_changed_by_idx on public.school_settings (changed_by);
create trigger school_settings_set_updated_at before update on public.school_settings
  for each row execute function public.set_updated_at();

alter table public.school_settings enable row level security;
revoke all on public.school_settings from public, anon, authenticated;
grant select on public.school_settings to authenticated;
grant select, insert, update on public.school_settings to service_role;

-- Settings are not secret; every user of the school may read them (forms need them).
create policy school_settings_select on public.school_settings
  for select to authenticated
  using (school_id = public.auth_school_id());

-- { key: value } in force on p_on: per key the row with the latest effective_from
-- that is not after p_on. Keys without a row are left out (the app adds defaults).
create or replace function public.effective_settings(p_school uuid, p_on date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(s.key, s.value), '{}'::jsonb)
  from (
    select distinct on (key) key, value
    from public.school_settings
    where school_id = p_school and effective_from <= p_on
    order by key, effective_from desc
  ) s;
$$;

-- Signed-in user's school, as of p_on (default today).
create or replace function public.my_settings(p_on date default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.auth_school_id() is null then '{}'::jsonb
              else public.effective_settings(public.auth_school_id(),
                                             coalesce(p_on, public.kathmandu_today())) end;
$$;

-- Login screen and login route: there is no session yet (one school per project, D-074).
create or replace function public.login_settings()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.effective_settings(
    (select s.id from public.schools s order by s.created_at limit 1),
    public.kathmandu_today()), '{}'::jsonb);
$$;

-- Saves settings for the actor's school from today (Nepal date) forward; past rows stay,
-- so effective-dated history is kept (D-021). One audit row per changed key.
-- p_changes: [{ "key": "...", "value": <json> }, ...] already validated by the app.
create or replace function public.save_settings(p_actor uuid, p_changes jsonb, p_ip text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_today date := public.kathmandu_today();
  v_current jsonb := public.effective_settings(v_school, v_today);
  v_row record;
  v_changed integer := 0;
begin
  if jsonb_typeof(p_changes) <> 'array' then
    raise exception 'changes must be a list' using errcode = '22023';
  end if;
  for v_row in select * from jsonb_to_recordset(p_changes) as r(key text, value jsonb) loop
    if v_row.key is null or v_row.value is null then
      raise exception 'each change needs a key and a value' using errcode = '22023';
    end if;
    continue when v_current -> v_row.key is not distinct from v_row.value;
    insert into public.school_settings (school_id, key, value, effective_from, changed_by)
    values (v_school, v_row.key, v_row.value, v_today, p_actor)
    on conflict (school_id, key, effective_from) do update
      set value = excluded.value, changed_by = excluded.changed_by, changed_at = now();
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', 'school_settings', v_row.key,
            jsonb_build_object('value', v_current -> v_row.key),
            jsonb_build_object('value', v_row.value, 'effective_from', v_today), p_ip);
    v_changed := v_changed + 1;
  end loop;
  return v_changed;
end;
$$;

-- ---------------------------------------------------------------------------
-- School profile save (FIELDS §1). Images are uploaded by the route first; only
-- paths inside the school's own folder are accepted.
-- ---------------------------------------------------------------------------
create or replace function public.save_school_profile(p_actor uuid, p_values jsonb, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_allowed constant text[] := array['name', 'address', 'registration_no', 'phone', 'email',
    'website', 'principal_name', 'principal_designation', 'school_code',
    'logo_path', 'stamp_path', 'signature_path'];
  v_key text;
  v_before jsonb;
  v_after jsonb;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown school field %', v_key using errcode = '22023';
    end if;
    if v_key like '%_path' and p_values ->> v_key is not null
       and p_values ->> v_key not like v_school::text || '/%' then
      raise exception 'image is not in this school''s folder' using errcode = '22023';
    end if;
  end loop;
  if p_values ? 'name' and coalesce(btrim(p_values ->> 'name'), '') = '' then
    raise exception 'the school name is required' using errcode = '22023';
  end if;

  select to_jsonb(s) into v_before from public.schools s where s.id = v_school;
  update public.schools s set
    name = case when p_values ? 'name' then p_values ->> 'name' else s.name end,
    address = case when p_values ? 'address' then p_values ->> 'address' else s.address end,
    registration_no = case when p_values ? 'registration_no' then p_values ->> 'registration_no' else s.registration_no end,
    phone = case when p_values ? 'phone' then p_values ->> 'phone' else s.phone end,
    email = case when p_values ? 'email' then p_values ->> 'email' else s.email end,
    website = case when p_values ? 'website' then p_values ->> 'website' else s.website end,
    principal_name = case when p_values ? 'principal_name' then p_values ->> 'principal_name' else s.principal_name end,
    principal_designation = case when p_values ? 'principal_designation' then p_values ->> 'principal_designation' else s.principal_designation end,
    school_code = case when p_values ? 'school_code' then p_values ->> 'school_code' else s.school_code end,
    logo_path = case when p_values ? 'logo_path' then p_values ->> 'logo_path' else s.logo_path end,
    stamp_path = case when p_values ? 'stamp_path' then p_values ->> 'stamp_path' else s.stamp_path end,
    signature_path = case when p_values ? 'signature_path' then p_values ->> 'signature_path' else s.signature_path end,
    updated_by = p_actor
  where s.id = v_school;
  select to_jsonb(s) into v_after from public.schools s where s.id = v_school;

  -- Only the changed fields go into the audit entry.
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(v_allowed) as k
  where v_before -> k is distinct from v_after -> k;
  if v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', 'schools', v_school::text, v_before, v_after, p_ip);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Years (ARCHITECTURE §18, D-038, D-039)
-- ---------------------------------------------------------------------------

-- BS year containing an AD date; 22008 when the calendar table does not cover it.
create or replace function public.bs_year_bounds(p_date date)
returns public.bs_years
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.bs_years;
begin
  select * into v from public.bs_years y where p_date between y.start_date and y.end_date;
  if not found then
    raise exception 'date % is outside the supported BS calendar; add the year to the calendar table', p_date
      using errcode = '22008';
  end if;
  return v;
end;
$$;

-- Draft years turn open on their start date (D-039).
create or replace function public.open_due_years(p_school uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.fiscal_years set status = 'open'
  where school_id = p_school and status = 'draft' and start_date <= public.kathmandu_today();
  update public.academic_years set status = 'open'
  where school_id = p_school and status = 'draft' and start_date <= public.kathmandu_today();
$$;

-- The fiscal year of a date for a school, created on the spot when missing (D-039):
-- Baisakh 1 to the end of Chaitra, label "2083/84", draft until its start date.
create or replace function public.fiscal_year_for(p_school uuid, p_date date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_bs public.bs_years;
begin
  perform public.open_due_years(p_school);
  select f.id into v_id from public.fiscal_years f
  where f.school_id = p_school and p_date between f.start_date and f.end_date;
  if v_id is not null then
    return v_id;
  end if;
  v_bs := public.bs_year_bounds(p_date);
  insert into public.fiscal_years (school_id, label_bs, start_date, end_date, status)
  values (p_school, v_bs.bs_year || '/' || lpad(((v_bs.bs_year + 1) % 100)::text, 2, '0'),
          v_bs.start_date, v_bs.end_date,
          case when v_bs.start_date <= public.kathmandu_today() then 'open' else 'draft' end::public.year_status)
  on conflict (school_id, start_date) do nothing
  returning id into v_id;
  if v_id is null then
    select f.id into v_id from public.fiscal_years f
    where f.school_id = p_school and f.start_date = v_bs.start_date;
  else
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
    values (p_school, auth.uid(), 'create', 'fiscal_years', v_id::text,
            jsonb_build_object('start_date', v_bs.start_date, 'end_date', v_bs.end_date));
  end if;
  return v_id;
end;
$$;

create or replace function public.academic_year_for(p_school uuid, p_date date)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_bs public.bs_years;
begin
  perform public.open_due_years(p_school);
  select a.id into v_id from public.academic_years a
  where a.school_id = p_school and p_date between a.start_date and a.end_date;
  if v_id is not null then
    return v_id;
  end if;
  v_bs := public.bs_year_bounds(p_date);
  insert into public.academic_years (school_id, label_bs, start_date, end_date, status)
  values (p_school, v_bs.bs_year::text, v_bs.start_date, v_bs.end_date,
          case when v_bs.start_date <= public.kathmandu_today() then 'open' else 'draft' end::public.year_status)
  on conflict (school_id, start_date) do nothing
  returning id into v_id;
  if v_id is null then
    select a.id into v_id from public.academic_years a
    where a.school_id = p_school and a.start_date = v_bs.start_date;
  else
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
    values (p_school, auth.uid(), 'create', 'academic_years', v_id::text,
            jsonb_build_object('start_date', v_bs.start_date, 'end_date', v_bs.end_date));
  end if;
  return v_id;
end;
$$;

-- Called when an Owner or Accountant opens the app (no cron, Field Sheet Q1): makes
-- sure today's years exist and, within p_create_days of the year end (setting
-- next_year_create_days), creates the next ones as draft. Never fails the page: a
-- missing BS calendar year comes back as calendarMissing.
create or replace function public.ensure_years_today(p_create_days integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_today date := public.kathmandu_today();
  v_current uuid;
  v_end date;
  v_next jsonb := null;
begin
  if v_school is null or not (public.has_role('owner') or public.has_role('accountant')) then
    return null;
  end if;
  if p_create_days is null or p_create_days not between 1 and 60 then
    raise exception 'create days must be 1 to 60' using errcode = '22023';
  end if;
  begin
    v_current := public.fiscal_year_for(v_school, v_today);
    perform public.academic_year_for(v_school, v_today);
    select f.end_date into v_end from public.fiscal_years f where f.id = v_current;
    if v_today >= v_end - p_create_days then
      perform public.fiscal_year_for(v_school, v_end + 1);
      perform public.academic_year_for(v_school, v_end + 1);
      select jsonb_build_object('label', f.label_bs, 'status', f.status, 'startDate', f.start_date)
      into v_next from public.fiscal_years f
      where f.school_id = v_school and f.start_date = v_end + 1;
    end if;
  exception when sqlstate '22008' then
    return jsonb_build_object('calendarMissing', true, 'message', sqlerrm);
  end;
  return jsonb_build_object('calendarMissing', false, 'next', v_next);
end;
$$;

-- Year labels are editable by the Owner (FR-83); unique per school; audited.
create or replace function public.rename_year(
  p_actor uuid,
  p_kind text,
  p_year_id uuid,
  p_label text,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_old text;
  v_label text := btrim(coalesce(p_label, ''));
begin
  if length(v_label) not between 1 and 20 then
    raise exception 'the label must be 1 to 20 characters' using errcode = '22023';
  end if;
  if p_kind = 'fiscal' then
    select label_bs into v_old from public.fiscal_years where id = p_year_id and school_id = v_school;
    if not found then raise exception 'year not found' using errcode = 'P0002'; end if;
    update public.fiscal_years set label_bs = v_label where id = p_year_id;
  elsif p_kind = 'academic' then
    select label_bs into v_old from public.academic_years where id = p_year_id and school_id = v_school;
    if not found then raise exception 'year not found' using errcode = 'P0002'; end if;
    update public.academic_years set label_bs = v_label where id = p_year_id;
  else
    raise exception 'unknown year kind' using errcode = '22023';
  end if;
  if v_old is distinct from v_label then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', p_kind || '_years', p_year_id::text,
            jsonb_build_object('label_bs', v_old), jsonb_build_object('label_bs', v_label), p_ip);
  end if;
end;
$$;

-- Labels were limited to the "2083/84" and "2083" shapes in T1.1; FR-83 makes them free
-- text (1-20 characters, unique per school).
alter table public.fiscal_years drop constraint fiscal_years_label_bs_check;
alter table public.fiscal_years add constraint fiscal_years_label_bs_check
  check (length(btrim(label_bs)) between 1 and 20);
alter table public.academic_years drop constraint academic_years_label_bs_check;
alter table public.academic_years add constraint academic_years_label_bs_check
  check (length(btrim(label_bs)) between 1 and 20);

-- ---------------------------------------------------------------------------
-- GET /me gains the school's settings overrides (middleware session limits).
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
    'settings', public.effective_settings(p.school_id, (select d from today))
  )
  from public.profiles p
  join public.schools s on s.id = p.school_id
  where p.user_id = auth.uid() and p.status = 'active';
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.kathmandu_today() from public, anon, authenticated;
grant execute on function public.kathmandu_today() to service_role;

revoke execute on function public.effective_settings(uuid, date) from public, anon, authenticated, service_role;
revoke execute on function public.bs_year_bounds(date) from public, anon, authenticated, service_role;
revoke execute on function public.open_due_years(uuid) from public, anon, authenticated, service_role;

revoke execute on function public.fiscal_year_for(uuid, date) from public, anon, authenticated;
revoke execute on function public.academic_year_for(uuid, date) from public, anon, authenticated;
grant execute on function public.fiscal_year_for(uuid, date) to service_role;
grant execute on function public.academic_year_for(uuid, date) to service_role;

revoke execute on function public.save_settings(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.save_school_profile(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.rename_year(uuid, text, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.login_settings() from public, anon, authenticated;
grant execute on function public.save_settings(uuid, jsonb, text) to service_role;
grant execute on function public.save_school_profile(uuid, jsonb, text) to service_role;
grant execute on function public.rename_year(uuid, text, uuid, text, text) to service_role;
grant execute on function public.login_settings() to service_role;

revoke execute on function public.my_settings(date) from public, anon;
revoke execute on function public.ensure_years_today(integer) from public, anon;
grant execute on function public.my_settings(date) to authenticated;
grant execute on function public.ensure_years_today(integer) to authenticated;

revoke execute on function public.get_me() from public, anon;
grant execute on function public.get_me() to authenticated;
