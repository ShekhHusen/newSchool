-- T1.1 fix (D-072). Hosted Supabase grants EXECUTE on every new function in public to
-- anon and authenticated by default; 20261126000000 only revoked from PUBLIC (and anon),
-- so signed-in users could call log_audit() directly. This migration:
--   1. revokes EXECUTE from app roles on every function they must not call directly;
--   2. changes the default so future functions are closed until a migration grants them.

-- 1. Functions so far (checked: health_check, dev_demo_entries, set_updated_at,
--    audit_logs_block_change, auth_school_id, has_role, log_audit).

-- Called only by later SECURITY DEFINER functions and the service role.
revoke execute on function public.log_audit(text, text, text, jsonb, jsonb)
  from public, anon, authenticated;
grant execute on function public.log_audit(text, text, text, jsonb, jsonb) to service_role;

-- Trigger functions: run by their triggers, never called by users.
revoke execute on function public.set_updated_at() from public, anon, authenticated;
revoke execute on function public.audit_logs_block_change() from public, anon, authenticated;

-- RLS helpers: signed-in users only, not anon.
revoke execute on function public.auth_school_id() from public, anon;
revoke execute on function public.has_role(public.app_role) from public, anon;
grant execute on function public.auth_school_id() to authenticated, service_role;
grant execute on function public.has_role(public.app_role) to authenticated, service_role;

-- Dev-only demo list: service role only (already so; restated for the record).
revoke execute on function public.dev_demo_entries(date, date, text, integer, integer, date, integer)
  from public, anon, authenticated;

-- health_check() stays open to anon and authenticated on purpose: GET /api/health.

-- 2. Future functions created by postgres (our migrations): no EXECUTE for PUBLIC
--    anywhere, and none for anon or authenticated in public. Each migration that adds a
--    function grants exactly the roles that may call it (AGENT.md §5 Data and access).
alter default privileges for role postgres revoke execute on functions from public;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated;
