-- Security hardening S1 (D-152): log_audit() no longer reads the IP from the request
-- headers. The old body took the first X-Forwarded-For entry of the PostgREST request,
-- a value the caller (or, for browser calls, the end user) writes itself. No function
-- and no app code calls log_audit() today (checked 2026-11-28), so it is replaced with
-- the same rule as audit_for_user() and the other audited functions: the IP comes only
-- from p_ip, which the app takes from clientIp() (TRUSTED_PROXY).
-- The old migration (20261126000000) is not edited.

drop function public.log_audit(text, text, text, jsonb, jsonb);

create function public.log_audit(
  p_action text,
  p_table_name text,
  p_record_id text default null,
  p_before jsonb default null,
  p_after jsonb default null,
  p_ip text default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_id bigint;
begin
  if v_school is null then
    raise exception 'not signed in to a school' using errcode = '42501';
  end if;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, auth.uid(), p_action, p_table_name, p_record_id, p_before, p_after,
          nullif(left(btrim(coalesce(p_ip, '')), 100), ''))
  returning id into v_id;
  return v_id;
end;
$$;

-- D-072: closed by default; only later SECURITY DEFINER functions and the service role.
revoke execute on function public.log_audit(text, text, text, jsonb, jsonb, text)
  from public, anon, authenticated;
grant execute on function public.log_audit(text, text, text, jsonb, jsonb, text) to service_role;
