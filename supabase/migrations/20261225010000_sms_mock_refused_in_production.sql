-- Phase 6 cleanup (G0b, owner decision on D-131): on the live app the MOCK provider is
-- refused for ALL sending (announcements, collection reminders, test-send and portal
-- codes), not only the portal. The database cannot know the deployment, so the app passes
-- p_allow_mock = (NODE_ENV <> 'production') and the default is false: a caller that
-- forgets it gets the safe, production answer. Development and the tests pass true.

-- Is a real send possible for this school? (provider set, and not Mock unless allowed)
create or replace function public.sms_sendable_for(p_school uuid, p_allow_mock boolean)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.provider <> 'none' and (coalesce(p_allow_mock, false) or s.provider <> 'mock')
                   from public.sms_settings s where s.school_id = p_school), false);
$$;

create or replace function public.sms_assert_sendable(p_school uuid, p_allow_mock boolean)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not coalesce(p_allow_mock, false)
     and exists (select 1 from public.sms_settings s where s.school_id = p_school and s.provider = 'mock') then
    raise exception 'SMS_DISABLED: SMS is off on the live app because the provider is Mock, which sends nothing real and works only in development and tests. The Owner can connect a real provider in Administration > SMS Settings'
      using errcode = 'P0001';
  end if;
  perform public.sms_assert_enabled(p_school);
end;
$$;

-- The T5.2 bodies stay as they are under an internal name (no app grant); the public
-- names become thin wrappers: role check first, then the Mock rule, then the old body.
alter function public.sms_test_enqueue(uuid, text, text, text) rename to sms_test_enqueue_body;
alter function public.sms_announcement_send(uuid, jsonb, text, text, text) rename to sms_announcement_send_body;
alter function public.reminder_sms_prepare(uuid, uuid) rename to reminder_sms_prepare_body;
alter function public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text) rename to reminder_sms_enqueue_body;

create function public.sms_test_enqueue(
  p_actor uuid, p_to text, p_key text, p_ip text default null, p_allow_mock boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.sms_assert_sendable(public.actor_school(p_actor, array['owner']::public.app_role[]), p_allow_mock);
  return public.sms_test_enqueue_body(p_actor, p_to, p_key, p_ip);
end;
$$;

create function public.sms_announcement_send(
  p_actor uuid, p_audience jsonb, p_body text, p_key text, p_ip text default null, p_allow_mock boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.sms_assert_sendable(
    public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]), p_allow_mock);
  return public.sms_announcement_send_body(p_actor, p_audience, p_body, p_key, p_ip);
end;
$$;

create function public.reminder_sms_prepare(p_actor uuid, p_student uuid, p_allow_mock boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform public.sms_assert_sendable(
    public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]), p_allow_mock);
  return public.reminder_sms_prepare_body(p_actor, p_student);
end;
$$;

create function public.reminder_sms_enqueue(
  p_actor uuid, p_student uuid, p_text text, p_amount_paisa bigint, p_key text, p_ip text default null,
  p_allow_mock boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.sms_assert_sendable(
    public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]), p_allow_mock);
  return public.reminder_sms_enqueue_body(p_actor, p_student, p_text, p_amount_paisa, p_key, p_ip);
end;
$$;

-- Is SMS on? Off with mock_blocked when the provider is Mock on the live app.
drop function public.sms_status();
create function public.sms_status(p_allow_mock boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_provider text;
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  v_provider := coalesce((select s.provider from public.sms_settings s where s.school_id = v_school), 'none');
  return jsonb_build_object('enabled', public.sms_sendable_for(v_school, p_allow_mock),
    'provider', v_provider,
    'mock_blocked', v_provider = 'mock' and not coalesce(p_allow_mock, false));
end;
$$;

-- D-072: closed first, then only the roles that may call.
revoke execute on function public.sms_sendable_for(uuid, boolean) from public, anon, authenticated, service_role;
revoke execute on function public.sms_assert_sendable(uuid, boolean) from public, anon, authenticated, service_role;
revoke execute on function public.sms_test_enqueue_body(uuid, text, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.sms_announcement_send_body(uuid, jsonb, text, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.reminder_sms_prepare_body(uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.reminder_sms_enqueue_body(uuid, uuid, text, bigint, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.sms_test_enqueue(uuid, text, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.sms_announcement_send(uuid, jsonb, text, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.reminder_sms_prepare(uuid, uuid, boolean) from public, anon, authenticated;
revoke execute on function public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.sms_status(boolean) from public, anon, authenticated;
grant execute on function public.sms_test_enqueue(uuid, text, text, text, boolean) to service_role;
grant execute on function public.sms_announcement_send(uuid, jsonb, text, text, text, boolean) to service_role;
grant execute on function public.reminder_sms_prepare(uuid, uuid, boolean) to service_role;
grant execute on function public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text, boolean) to service_role;
grant execute on function public.sms_status(boolean) to authenticated;
