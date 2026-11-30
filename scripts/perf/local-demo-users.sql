-- LOCAL PostgreSQL only (speed measuring, owner's perf request 2026-11-29): the four demo
-- logins of scripts/demo-users.mjs with fixed ids, for a plain Postgres that has no
-- Supabase Auth (the local auth shim's auth.users). On the hosted dev project use
-- `pnpm db:seed` instead. Fake data only; safe to repeat. Run after the migrations and
-- supabase/seed.sql. Refuses a database with real Supabase Auth (auth.identities).

do $$
begin
  if to_regclass('auth.identities') is not null then
    raise exception 'this is a Supabase project: use pnpm db:seed there, not this local file';
  end if;
end;
$$;

insert into auth.users (id, email) values
  ('de000000-0000-4000-8000-000000000001', 'owner@demo.school'),
  ('de000000-0000-4000-8000-000000000002', 'manager@demo.school'),
  ('de000000-0000-4000-8000-000000000003', 'accountant@demo.school'),
  ('de000000-0000-4000-8000-000000000004', 'teacher@demo.school')
on conflict (id) do nothing;

insert into public.profiles (user_id, school_id, full_name, username, email, status) values
  ('de000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000001', 'Demo Owner', 'owner', 'owner@demo.school', 'active'),
  ('de000000-0000-4000-8000-000000000002', 'd0000000-0000-4000-8000-000000000001', 'Demo Manager', 'manager', 'manager@demo.school', 'active'),
  ('de000000-0000-4000-8000-000000000003', 'd0000000-0000-4000-8000-000000000001', 'Demo Accountant', 'accountant', 'accountant@demo.school', 'active'),
  ('de000000-0000-4000-8000-000000000004', 'd0000000-0000-4000-8000-000000000001', 'Demo Teacher', 'teacher', 'teacher@demo.school', 'active')
on conflict (user_id) do nothing;

insert into public.user_roles (school_id, user_id, role) values
  ('d0000000-0000-4000-8000-000000000001', 'de000000-0000-4000-8000-000000000001', 'owner'),
  ('d0000000-0000-4000-8000-000000000001', 'de000000-0000-4000-8000-000000000002', 'manager'),
  ('d0000000-0000-4000-8000-000000000001', 'de000000-0000-4000-8000-000000000003', 'accountant'),
  ('d0000000-0000-4000-8000-000000000001', 'de000000-0000-4000-8000-000000000004', 'teacher')
on conflict do nothing;
