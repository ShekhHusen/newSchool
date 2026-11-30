-- ONLY for a plain local Postgres (CI or an agent sandbox), never for Supabase.
-- Order: this file, every file in supabase/migrations, supabase/seed.sql, then
-- supabase/tests/rls_platform.sql (psql -v ON_ERROR_STOP=1 -f ...).
-- Recreates the tiny part of Supabase the migrations and tests rely on:
-- the anon/authenticated/service_role roles, auth.users and auth.uid().
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
end;
$$;

create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

create table if not exists auth.users (
  id uuid primary key,
  email text,
  last_sign_in_at timestamptz
);

-- As on Supabase: one non-SSO login per email. Without it a test that reuses a real
-- login's email (owner@demo.school and the like) passes locally and fails on the
-- hosted project, where the demo users exist.
alter table auth.users add column if not exists is_sso_user boolean not null default false;
create unique index if not exists users_email_partial_key on auth.users (email)
  where is_sso_user = false;

create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid;
$$;

grant execute on function auth.uid() to anon, authenticated, service_role;

-- Same default grants as hosted Supabase: every new table, sequence and function that
-- postgres creates in public is open to anon and authenticated unless a migration
-- revokes it. Without this, a missing revoke passes locally and fails on the dev DB.
alter default privileges for role postgres in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on sequences to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on functions to anon, authenticated, service_role;

-- T7.4 (D-142): the two-factor parts of Supabase Auth the migrations read.
-- auth.jwt() exactly as on Supabase: a token without "aal" is NOT taken as aal2, so the
-- two-factor gate stays shut. Every test token sets "aal" itself (aal2 for a fully
-- signed-in session); scripts/tests/db-test-tokens.test.ts checks that.
create or replace function auth.jwt()
returns jsonb
language sql
stable
as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')
  )::jsonb;
$$;

grant execute on function auth.jwt() to anon, authenticated, service_role;

do $$
begin
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace
                 where n.nspname = 'auth' and t.typname = 'factor_status') then
    create type auth.factor_status as enum ('unverified', 'verified');
  end if;
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace
                 where n.nspname = 'auth' and t.typname = 'factor_type') then
    create type auth.factor_type as enum ('totp', 'webauthn', 'phone');
  end if;
end;
$$;

-- As on Supabase: no column defaults, so a test row must give factor_type and both
-- timestamps (a row without them passed here and failed on the hosted project).
create table if not exists auth.mfa_factors (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  friendly_name text,
  factor_type auth.factor_type not null,
  status auth.factor_status not null,
  created_at timestamptz not null,
  updated_at timestamptz not null
);
-- As on Supabase (auth.mfa_factors has an index on user_id).
create index if not exists mfa_factors_user_id_idx on auth.mfa_factors (user_id);
