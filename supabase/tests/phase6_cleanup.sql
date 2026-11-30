-- Phase 6 cleanup (G0, D-132): (a) the old T5.3 portal signatures are gone and the portal still
-- works through the p_allow_mock versions; (b) on the live app (p_allow_mock false, the
-- default) the Mock provider is refused for ALL sending: test-send, announcements, collection
-- reminders and portal codes; sms_status says off with mock_blocked. A real (HTTP) provider is
-- not affected; development and tests (true) keep Mock. Role checks still come first.
-- Own ids only ("Test School G0"). Fake data and fake keys only. Pass = no error. Rolled back.

begin;

create temp table t_results (label text not null) on commit drop;

create function pg_temp.ok(p_label text, p_condition boolean, p_detail text default null)
returns void
language plpgsql as $$
begin
  if p_condition is distinct from true then
    raise exception 'FAIL: % %', p_label, coalesce('(' || p_detail || ')', '');
  end if;
  insert into t_results values (p_label);
end;
$$;

-- A service-role call made as postgres: 'ok' or 'SQLSTATE:CODE' (CODE = the "CODE:" prefix).
create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  begin
    set local role authenticated;
    execute p_sql into v;
    reset role;
  exception when others then
    reset role;
    v := 'ERROR:' || sqlstate;
  end;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;

create function pg_temp.h(p text) returns text language sql as $$ select encode(sha256(convert_to(p, 'utf8')), 'hex') $$;

insert into auth.users (id, email) values
  ('fe000000-0000-0000-0000-000000000001', 'owner@g0.test'),
  ('fe000000-0000-0000-0000-000000000002', 'manager@g0.test'),
  ('fe000000-0000-0000-0000-000000000003', 'acct@g0.test'),
  ('fe000000-0000-0000-0000-000000000004', 'teacher@g0.test');
insert into public.schools (id, name, phone) values
  ('fe111111-0000-0000-0000-000000000000', 'Test School G0', '061-000600');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fe000000-0000-0000-0000-000000000001', 'fe111111-0000-0000-0000-000000000000', 'G0 Owner', 'g0owner'),
  ('fe000000-0000-0000-0000-000000000002', 'fe111111-0000-0000-0000-000000000000', 'G0 Manager', 'g0manager'),
  ('fe000000-0000-0000-0000-000000000003', 'fe111111-0000-0000-0000-000000000000', 'G0 Acct', 'g0acct'),
  ('fe000000-0000-0000-0000-000000000004', 'fe111111-0000-0000-0000-000000000000', 'G0 Teacher', 'g0teacher');
insert into public.user_roles (school_id, user_id, role) values
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000001', 'owner'),
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000002', 'manager'),
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000003', 'accountant'),
  ('fe111111-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000004', 'teacher');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on, phone) values
  ('fe333333-0000-0000-0000-000000000001', 'fe111111-0000-0000-0000-000000000000', 'G0-E1', 'G0 Staff',
   'permanent', 'Teacher', '2020-01-01', '9804444600');

do $$
declare
  t_owner constant uuid := 'fe000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fe000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fe000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fe000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'fe111111-0000-0000-0000-000000000000';
  c_a constant text := '9876000001';
  v_fake_enc constant text := 'v1.FAKECIPHERTEXTG0ONLYFORTESTS.tag.data';
  v_today date := public.kathmandu_today();
  v_c uuid; v_a1 uuid;
  v_j jsonb; v_n int;
begin
  -- (a) old signatures gone, new ones present and service-role only.
  perform pg_temp.ok('old 5-argument portal_otp_request is gone',
    to_regprocedure('public.portal_otp_request(text, text, text, text, text)') is null);
  perform pg_temp.ok('old 5-argument portal_otp_verify is gone',
    to_regprocedure('public.portal_otp_verify(text, text, text, text, text)') is null);
  perform pg_temp.ok('old 1-argument portal_school_by_code is gone',
    to_regprocedure('public.portal_school_by_code(text)') is null);
  perform pg_temp.ok('one version of each portal entry point is left',
    (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('portal_otp_request', 'portal_otp_verify', 'portal_school_by_code')) = 3);
  perform pg_temp.ok('new versions with p_allow_mock exist; request/verify service role only',
    to_regprocedure('public.portal_school_by_code(text, boolean)') is not null
    and has_function_privilege('service_role', 'public.portal_otp_request(text, text, text, text, text, boolean)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.portal_otp_verify(text, text, text, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.portal_otp_request(text, text, text, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.portal_otp_verify(text, text, text, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.portal_school_by_code(text, boolean)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.portal_school_by_code(text, boolean)', 'EXECUTE'));

  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"G0 Class 5","display_order":5}');
  v_a1 := public.student_save(t_owner, null, format('{"student_no":"G0-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Clean Ana"}', v_c)::jsonb,
    format('[{"relation":"father","full_name":"Father G","phone":"%s","is_primary":true}]', c_a)::jsonb);
  perform public.post_opening_balance(t_acct, 'student', v_a1, v_today - 30, 150000, null, null, 'idem-g0-open-a1');
  perform public.sms_settings_save(t_owner, '{"provider":"mock","daily_cap":500,"minute_cap":30}', 'set', v_fake_enc, 'g0');
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-g0"}');

  -- The portal still works (development: Mock allowed).
  perform pg_temp.ok('portal: code request works with the new signature (development)',
    public.portal_otp_request('test-g0', c_a, '10.6.0.1', pg_temp.h('test-g0:135790'), 'SchoolFlow portal code: 135790.', true) = 'sent');
  perform pg_temp.ok('portal: sign-in works with the new signature (development)',
    public.portal_otp_verify('test-g0', c_a, pg_temp.h('test-g0:135790'), pg_temp.h('g0-token'), '10.6.0.1', true) ->> 'status' = 'ok');
  perform pg_temp.ok('portal: the session sees the child',
    (public.portal_me(pg_temp.h('g0-token')) -> 'children') @> format('[{"student_id":"%s"}]', v_a1)::jsonb);

  -- (b) live app (p_allow_mock false or left out): Mock refused for every send, nothing queued.
  v_n := (select count(*) from public.outbound_messages where school_id = v_school);
  perform pg_temp.ok('production: test-send with Mock refused (default argument)',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111601'', ''idem-g0-t1'')', t_owner)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('production: test-send with Mock refused (explicit false)',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111601'', ''idem-g0-t2'', null, false)', t_owner)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('production: announcement with Mock refused',
    pg_temp.state_of(format('select public.sms_announcement_send(%L, ''{"kind":"staff"}'', ''Fake note'', ''idem-g0-ann-1'')', t_manager)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('production: reminder prepare with Mock refused',
    pg_temp.state_of(format('select public.reminder_sms_prepare(%L, %L)', t_acct, v_a1)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('production: reminder by SMS with Mock refused',
    pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''Pay'', 150000, ''idem-g0-rem-1'', null, false)', t_acct, v_a1)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('production: portal code with Mock refused (unavailable)',
    public.portal_otp_request('test-g0', c_a, '10.6.0.2', pg_temp.h('x'), 'x', false) = 'unavailable');
  perform pg_temp.ok('production: nothing was queued by the refused sends',
    (select count(*) from public.outbound_messages where school_id = v_school) = v_n);
  begin
    perform public.sms_test_enqueue(t_owner, '9801111601', 'idem-g0-t3');
    raise exception 'FAIL: expected a refusal';
  exception when sqlstate 'P0001' then
    perform pg_temp.ok('refusal text explains Mock on the live app',
      sqlerrm like 'SMS_DISABLED:%live app%Mock%', sqlerrm);
  end;

  -- Status: off with mock_blocked on the live app, on in development; roles unchanged.
  v_j := pg_temp.as_user(t_manager, 'select public.sms_status()::text')::jsonb;
  perform pg_temp.ok('production status: off, provider mock, mock_blocked',
    not (v_j ->> 'enabled')::boolean and v_j ->> 'provider' = 'mock' and (v_j ->> 'mock_blocked')::boolean, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.sms_status(true)::text')::jsonb;
  perform pg_temp.ok('development status: on, not blocked',
    (v_j ->> 'enabled')::boolean and not (v_j ->> 'mock_blocked')::boolean, v_j::text);
  perform pg_temp.ok('teacher still refused sms_status', pg_temp.as_user(t_teacher, 'select public.sms_status()::text') = 'ERROR:42501');
  perform pg_temp.ok('roles first: accountant test-send 42501 / teacher reminder 42501 in production',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111601'', ''idem-g0-t4'')', t_acct)) = '42501'
    and pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''Pay'', 150000, ''idem-g0-rem-2'')', t_teacher, v_a1)) = '42501'
    and pg_temp.state_of(format('select public.sms_announcement_send(%L, ''{"kind":"staff"}'', ''x'', ''idem-g0-ann-2'')', t_acct)) = '42501');

  -- Development / tests keep Mock.
  perform pg_temp.ok('development: test-send with Mock queues',
    public.sms_test_enqueue(t_owner, '9801111601', 'idem-g0-t5', null, true) ->> 'status' = 'queued');
  perform pg_temp.ok('development: announcement with Mock queues',
    (public.sms_announcement_send(t_manager, '{"kind":"staff"}', 'Fake staff note.', 'idem-g0-ann-3', null, true) ->> 'queued')::int = 1);
  perform pg_temp.ok('development: reminder with Mock queues',
    public.reminder_sms_enqueue(t_acct, v_a1, 'Pay Rs. 1,500.00.', 150000, 'idem-g0-rem-3', null, true) ->> 'message_id' is not null);

  -- A real provider (HTTP) works on the live app.
  perform public.sms_settings_save(t_owner,
    '{"provider":"http","api_url":"https://sms.provider.invalid-g0.com/send","body_template":"{\"to\":\"{to}\",\"text\":\"{text}\"}"}',
    'keep');
  v_j := pg_temp.as_user(t_owner, 'select public.sms_status()::text')::jsonb;
  perform pg_temp.ok('production status with HTTP provider: on', (v_j ->> 'enabled')::boolean and not (v_j ->> 'mock_blocked')::boolean, v_j::text);
  perform pg_temp.ok('production: test-send with HTTP provider queues',
    public.sms_test_enqueue(t_owner, '9801111602', 'idem-g0-t6') ->> 'status' = 'queued');
  perform pg_temp.ok('production: portal works with HTTP provider',
    public.portal_otp_request('test-g0', c_a, '10.6.0.3', pg_temp.h('y'), 'y', false) = 'sent');

  -- Provider None stays the old SMS_DISABLED answer for both modes.
  perform public.sms_settings_save(t_owner, '{"provider":"none"}', 'keep');
  perform pg_temp.ok('provider none: refused in development too',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111601'', ''idem-g0-t7'', null, true)', t_owner)) = 'P0001:SMS_DISABLED');

  -- Grants: wrappers service role only; the old bodies have no app grant at all.
  perform pg_temp.ok('wrappers service role only; bodies closed to every app role',
    has_function_privilege('service_role', 'public.sms_test_enqueue(uuid, text, text, text, boolean)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.sms_announcement_send(uuid, jsonb, text, text, text, boolean)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.sms_test_enqueue(uuid, text, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.reminder_sms_prepare(uuid, uuid, boolean)', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.sms_test_enqueue_body(uuid, text, text, text)', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.sms_announcement_send_body(uuid, jsonb, text, text, text)', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.reminder_sms_prepare_body(uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('service_role', 'public.reminder_sms_enqueue_body(uuid, uuid, text, bigint, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.sms_assert_sendable(uuid, boolean)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.sms_status(boolean)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.sms_status(boolean)', 'EXECUTE')
    and to_regprocedure('public.sms_status()') is null);
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
