-- Used by GET /api/health to prove the app can reach the database.
-- Reads no table and returns no data.
create or replace function public.health_check()
returns text
language sql
stable
set search_path = ''
as $$
  select 'ok'::text;
$$;

revoke all on function public.health_check() from public;
grant execute on function public.health_check() to anon, authenticated;
