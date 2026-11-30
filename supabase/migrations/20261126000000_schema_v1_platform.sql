-- T1.1 Schema v1 + RLS baseline (ARCHITECTURE §4.1, §4.2; SECURITY §3, §7).
-- Tables: schools, profiles, user_roles, audit_logs, academic_years, fiscal_years.
-- Helpers: auth_school_id(), has_role(), log_audit().
-- RLS is enabled on every table. Writes for app users come later through
-- SECURITY DEFINER functions (T1.3, T1.4); this migration grants app roles SELECT only.

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------
create type public.app_role as enum ('owner', 'manager', 'accountant', 'teacher');
create type public.user_status as enum ('active', 'inactive');
create type public.year_status as enum ('draft', 'open', 'closed');

-- Keeps updated_at current on every UPDATE.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke all on function public.set_updated_at() from public;

-- ---------------------------------------------------------------------------
-- schools (the tenant; its id is the school_id of every other table)
-- ---------------------------------------------------------------------------
create table public.schools (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 200),
  address text,
  phone text,
  email text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now()
);

create index schools_created_by_idx on public.schools (created_by);
create trigger schools_set_updated_at before update on public.schools
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- profiles (one per login; username unique per school, lowercase)
-- ---------------------------------------------------------------------------
create table public.profiles (
  user_id uuid primary key references auth.users (id),
  school_id uuid not null references public.schools (id),
  full_name text not null check (length(btrim(full_name)) between 1 and 200),
  username text not null check (username ~ '^[a-z0-9][a-z0-9._-]{1,49}$'),
  email text check (email is null or email = lower(email)),
  employee_id uuid, -- FK to employees is added in T1.7
  status public.user_status not null default 'active',
  must_change_password boolean not null default false,
  password_changed_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint profiles_school_username_key unique (school_id, username),
  -- Lets user_roles prove its school matches the user's school.
  constraint profiles_user_school_key unique (user_id, school_id)
);

create index profiles_school_id_idx on public.profiles (school_id);
create index profiles_created_by_idx on public.profiles (created_by);
create index profiles_employee_id_idx on public.profiles (employee_id);
create trigger profiles_set_updated_at before update on public.profiles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- user_roles (many roles per user)
-- ---------------------------------------------------------------------------
create table public.user_roles (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  user_id uuid not null,
  role public.app_role not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint user_roles_user_role_key unique (user_id, role),
  constraint user_roles_profile_fkey foreign key (user_id, school_id)
    references public.profiles (user_id, school_id)
);

create index user_roles_school_id_idx on public.user_roles (school_id);
create index user_roles_user_school_idx on public.user_roles (user_id, school_id);
create index user_roles_created_by_idx on public.user_roles (created_by);
create trigger user_roles_set_updated_at before update on public.user_roles
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- Years (BS labels, AD dates; ARCHITECTURE §4.2, §18)
-- ---------------------------------------------------------------------------
create table public.fiscal_years (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  label_bs text not null check (label_bs ~ '^[0-9]{4}/[0-9]{2}$'),
  start_date date not null,
  end_date date not null,
  status public.year_status not null default 'draft',
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint fiscal_years_dates_check check (end_date > start_date),
  constraint fiscal_years_school_label_key unique (school_id, label_bs),
  constraint fiscal_years_school_start_key unique (school_id, start_date)
);

create index fiscal_years_created_by_idx on public.fiscal_years (created_by);
create trigger fiscal_years_set_updated_at before update on public.fiscal_years
  for each row execute function public.set_updated_at();

create table public.academic_years (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  label_bs text not null check (label_bs ~ '^[0-9]{4}$'),
  start_date date not null,
  end_date date not null,
  status public.year_status not null default 'draft',
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint academic_years_dates_check check (end_date > start_date),
  constraint academic_years_school_label_key unique (school_id, label_bs),
  constraint academic_years_school_start_key unique (school_id, start_date)
);

create index academic_years_created_by_idx on public.academic_years (created_by);
create trigger academic_years_set_updated_at before update on public.academic_years
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- audit_logs (insert-only for everyone, including the Owner; SECURITY §7)
-- ---------------------------------------------------------------------------
create table public.audit_logs (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  user_id uuid references auth.users (id),
  action text not null check (length(action) between 1 and 60),
  table_name text not null check (length(table_name) between 1 and 63),
  record_id text,
  before jsonb,
  after jsonb,
  at timestamptz not null default now(),
  ip text
);

create index audit_logs_school_at_idx on public.audit_logs (school_id, at desc, id desc);
create index audit_logs_user_id_idx on public.audit_logs (user_id);

create or replace function public.audit_logs_block_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'audit_logs is insert-only' using errcode = '42501';
end;
$$;

revoke all on function public.audit_logs_block_change() from public;

-- Fires for every role, including service_role and postgres.
create trigger audit_logs_no_update before update or delete on public.audit_logs
  for each row execute function public.audit_logs_block_change();
create trigger audit_logs_no_truncate before truncate on public.audit_logs
  for each statement execute function public.audit_logs_block_change();

-- ---------------------------------------------------------------------------
-- Helpers (SECURITY §3). They read the caller from auth.uid(), never a parameter.
-- ---------------------------------------------------------------------------

-- School of the signed-in user; null when not signed in, no profile, or inactive.
create or replace function public.auth_school_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.school_id
  from public.profiles p
  where p.user_id = auth.uid() and p.status = 'active';
$$;

-- True when the signed-in, active user holds the role in their school.
create or replace function public.has_role(p_role public.app_role)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles r
    where r.user_id = auth.uid()
      and r.role = p_role
      and r.school_id = public.auth_school_id()
  );
$$;

-- Writes one audit entry for the signed-in user's school. Later SECURITY DEFINER
-- functions call this after each mutation. User, school, time and IP are taken
-- from the session, never from the caller.
create or replace function public.log_audit(
  p_action text,
  p_table_name text,
  p_record_id text default null,
  p_before jsonb default null,
  p_after jsonb default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_headers jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
  v_id bigint;
begin
  if v_school is null then
    raise exception 'not signed in to a school' using errcode = '42501';
  end if;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (
    v_school,
    auth.uid(),
    p_action,
    p_table_name,
    p_record_id,
    p_before,
    p_after,
    split_part(coalesce(v_headers ->> 'x-forwarded-for', v_headers ->> 'x-real-ip', ''), ',', 1)
  )
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.auth_school_id() from public, anon;
revoke all on function public.has_role(public.app_role) from public, anon;
revoke all on function public.log_audit(text, text, text, jsonb, jsonb) from public, anon;
grant execute on function public.auth_school_id() to authenticated, service_role;
grant execute on function public.has_role(public.app_role) to authenticated, service_role;
-- Not granted to authenticated: only later SECURITY DEFINER functions (owned by
-- postgres) call it, so users cannot write arbitrary audit text.
grant execute on function public.log_audit(text, text, text, jsonb, jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Grants: app users read only; the service role (seed, admin API) writes.
-- ---------------------------------------------------------------------------
revoke all on public.schools, public.profiles, public.user_roles, public.fiscal_years,
  public.academic_years, public.audit_logs from public, anon, authenticated;

grant select on public.schools, public.profiles, public.user_roles, public.fiscal_years,
  public.academic_years, public.audit_logs to authenticated;

grant select, insert, update, delete on public.schools, public.profiles, public.user_roles,
  public.fiscal_years, public.academic_years to service_role;
grant select, insert on public.audit_logs to service_role;

-- ---------------------------------------------------------------------------
-- Row Level Security: every policy starts with the caller's school.
-- ---------------------------------------------------------------------------
alter table public.schools enable row level security;
alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;
alter table public.fiscal_years enable row level security;
alter table public.academic_years enable row level security;
alter table public.audit_logs enable row level security;

create policy schools_select_own on public.schools
  for select to authenticated
  using (id = public.auth_school_id());

-- Own profile, or every profile of the school for the Owner (Account Access, T1.3).
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    school_id = public.auth_school_id()
    and (user_id = auth.uid() or public.has_role('owner'))
  );

create policy user_roles_select on public.user_roles
  for select to authenticated
  using (
    school_id = public.auth_school_id()
    and (user_id = auth.uid() or public.has_role('owner'))
  );

create policy fiscal_years_select on public.fiscal_years
  for select to authenticated
  using (school_id = public.auth_school_id());

create policy academic_years_select on public.academic_years
  for select to authenticated
  using (school_id = public.auth_school_id());

-- Only the Owner reads the audit trail (SECURITY §7).
create policy audit_logs_select_owner on public.audit_logs
  for select to authenticated
  using (school_id = public.auth_school_id() and public.has_role('owner'));
