-- T5.4 Phase 5 hardening (D-131): role / portal matrix of every Phase 5 function (Owner,
-- Manager, Accountant, Teacher, portal user A, portal user B, another school, anon); grants
-- audit; secret scan (no key, OTP, code hash or token in audit rows or messages); OTP
-- brute-force and replay; SMS flood caps; Mock refused in production; offline pack holidays;
-- rehearsal (holiday, announcement by mock SMS, reminder by SMS, portal login through the mock
-- outbox, results only after publishing). Own ids only ("Test School H5"). Fake data and fake
-- keys only. Pass = no error. Rolled back.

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

-- Runs a write and always undoes it: 'ok' when it was allowed, else the SQLSTATE.
create function pg_temp.try_write(p_sql text) returns text
language plpgsql as $$
begin
  begin
    execute p_sql;
    raise exception 'ROLLBACK_OK' using errcode = 'P0099';
  exception when sqlstate 'P0099' then
    return 'ok';
  end;
exception when others then
  return sqlstate;
end;
$$;

-- A read as a signed-in user (authenticated + JWT sub) or as anon; ERROR:<state> when refused.
create function pg_temp.as_role(p_role text, p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', p_role, 'aal', 'aal2')::text end, true);
  begin
    if p_role = 'anon' then set local role anon; else set local role authenticated; end if;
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

-- A service-role call made as postgres: 'ok' or the SQLSTATE (the call is kept).
create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate;
end;
$$;

create function pg_temp.h(p text) returns text language sql as $$ select encode(sha256(convert_to(p, 'utf8')), 'hex') $$;

insert into auth.users (id, email) values
  ('fd000000-0000-0000-0000-000000000001', 'owner@h5.test'),
  ('fd000000-0000-0000-0000-000000000002', 'manager@h5.test'),
  ('fd000000-0000-0000-0000-000000000003', 'acct@h5.test'),
  ('fd000000-0000-0000-0000-000000000004', 'teacher@h5.test'),
  ('fd000000-0000-0000-0000-000000000005', 'owner@x5.test');
insert into public.schools (id, name, phone) values
  ('fd111111-0000-0000-0000-000000000000', 'Test School H5', '061-000555'),
  ('fd222222-0000-0000-0000-000000000000', 'Test School X5', null);
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fd000000-0000-0000-0000-000000000001', 'fd111111-0000-0000-0000-000000000000', 'H5 Owner', 'h5owner'),
  ('fd000000-0000-0000-0000-000000000002', 'fd111111-0000-0000-0000-000000000000', 'H5 Manager', 'h5manager'),
  ('fd000000-0000-0000-0000-000000000003', 'fd111111-0000-0000-0000-000000000000', 'H5 Acct', 'h5acct'),
  ('fd000000-0000-0000-0000-000000000004', 'fd111111-0000-0000-0000-000000000000', 'H5 Teacher', 'h5teacher'),
  ('fd000000-0000-0000-0000-000000000005', 'fd222222-0000-0000-0000-000000000000', 'X5 Owner', 'x5owner');
insert into public.user_roles (school_id, user_id, role) values
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000001', 'owner'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000002', 'manager'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000003', 'accountant'),
  ('fd111111-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000004', 'teacher'),
  ('fd222222-0000-0000-0000-000000000000', 'fd000000-0000-0000-0000-000000000005', 'owner');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on, phone) values
  ('fd333333-0000-0000-0000-000000000001', 'fd111111-0000-0000-0000-000000000000', 'H5-E1', 'H5 Class Teacher',
   'permanent', 'Teacher', '2020-01-01', '9804444005');

do $$
declare
  t_owner constant uuid := 'fd000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fd000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fd000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fd000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'fd000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'fd111111-0000-0000-0000-000000000000';
  v_xschool constant uuid := 'fd222222-0000-0000-0000-000000000000';
  c_a constant text := '9871111111';
  c_b constant text := '9872222222';
  v_fake_enc constant text := 'v1.FAKECIPHERTEXTH5ONLYFORTESTS.tag.data';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_year uuid; v_c uuid; v_sec uuid; v_a1 uuid; v_b1 uuid; v_x1 uuid; v_xc uuid; v_ev uuid; v_pub uuid;
  v_tok_a text := pg_temp.h('h5-token-a'); v_tok_b text := pg_temp.h('h5-token-b'); v_tok_x text := pg_temp.h('x5-token');
  v_sess_a uuid;
  v_actor record;
  v_row record;
  v_j jsonb; v_t text; v_n int; v_inv int; v_rl int; i int;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"H5 Class 6","display_order":6}');
  v_sec := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c)::jsonb);
  v_a1 := public.student_save(t_owner, null, format('{"student_no":"H5-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Hard Ana"}', v_c, v_sec)::jsonb,
    format('[{"relation":"father","full_name":"Father A","phone":"%s","is_primary":true}]', c_a)::jsonb);
  v_b1 := public.student_save(t_owner, null, format('{"student_no":"H5-2","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Hard Bee"}', v_c, v_sec)::jsonb,
    format('[{"relation":"mother","full_name":"Mother B","phone":"%s","is_primary":true}]', c_b)::jsonb);
  v_xc := public.academic_save(t_other, 'classes', null, '{"name":"X5 Class","display_order":1}');
  v_x1 := public.student_save(t_other, null, format('{"student_no":"X5-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Other Xavi"}', v_xc)::jsonb,
    format('[{"relation":"father","full_name":"Father A","phone":"%s","is_primary":true}]', c_a)::jsonb);
  perform public.post_opening_balance(t_acct, 'student', v_a1, v_today - 30, 250000, null, null, 'idem-h5-open-a1');

  -- SMS (mock) and the portal on, in both schools; sessions for A, B and X.
  perform public.sms_settings_save(t_owner, '{"provider":"mock","daily_cap":500,"minute_cap":30}', 'set', v_fake_enc, 'h5');
  perform public.sms_webhook_secret_set(t_owner, v_fake_enc);
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-h5"}');
  perform public.sms_settings_save(t_other, '{"provider":"mock"}', 'keep');
  perform public.portal_settings_save(t_other, '{"enabled":true,"school_code":"test-x5"}');

  -- 0. Mock provider refused for portal logins in production (the app passes false there).
  perform pg_temp.ok('production: mock provider = portal not available, no code made',
    public.portal_otp_request('test-h5', c_a, '10.5.0.1', pg_temp.h('1'), 'x', false) = 'unavailable'
    and public.portal_otp_verify('test-h5', c_a, pg_temp.h('1'), pg_temp.h('t'), '10.5.0.1', false) ->> 'status' = 'unavailable'
    and not exists (select 1 from public.portal_otps where school_id = v_school));

  -- Rehearsal 4 (portal login through the mock outbox): code request, worker sends with the
  -- mock (outbox), the guardian reads the code there and signs in.
  perform pg_temp.ok('code requested (mock allowed in development)',
    public.portal_otp_request('test-h5', c_a, '10.5.0.2', pg_temp.h('test-h5:246810'), 'SchoolFlow portal code: 246810. Valid for 5 minutes.', true) = 'sent');
  v_j := public.sms_worker_claim(v_school, 50);
  for v_row in select * from jsonb_array_elements(v_j -> 'messages') loop
    if public.sms_worker_result((v_row.value ->> 'id')::uuid, true, 'mock-' || (v_row.value ->> 'id')) = 'sent' then
      perform public.sms_mock_outbox_add(v_school, v_row.value ->> 'recipient', v_row.value ->> 'body');
    end if;
  end loop;
  v_t := pg_temp.as_role('authenticated', t_owner, 'select public.sms_mock_outbox_list()::text');
  perform pg_temp.ok('the code is in the mock outbox (Owner, development)', v_t like '%portal code: 246810%', v_t);
  perform pg_temp.ok('the queue no longer holds the code once sent',
    not exists (select 1 from public.outbound_messages where school_id = v_school and body like '%246810%'));
  perform pg_temp.ok('guardian A signs in with the code from the outbox',
    public.portal_otp_verify('test-h5', c_a, pg_temp.h('test-h5:246810'), v_tok_a, '10.5.0.2', true) ->> 'status' = 'ok');
  perform public.portal_otp_request('test-h5', c_b, '10.5.0.3', pg_temp.h('b-code'), 'code', true);
  perform public.portal_otp_verify('test-h5', c_b, pg_temp.h('b-code'), v_tok_b, '10.5.0.3', true);
  perform public.portal_otp_request('test-x5', c_a, '10.5.0.4', pg_temp.h('x-code'), 'code', true);
  perform pg_temp.ok('the same number in another school signs in there separately',
    public.portal_otp_verify('test-x5', c_a, pg_temp.h('x-code'), v_tok_x, '10.5.0.4', true) ->> 'status' = 'ok');
  v_sess_a := (select id from public.portal_sessions where token_hash = v_tok_a);

  -- 1. Matrix of the signed-in reads (authenticated functions).
  create temp table t_actor (name text, uid uuid, role text) on commit drop;
  insert into t_actor values ('owner', t_owner, 'authenticated'), ('manager', t_manager, 'authenticated'),
    ('accountant', t_acct, 'authenticated'), ('teacher', t_teacher, 'authenticated'),
    ('portal_a', v_sess_a, 'authenticated'), ('portal_b', (select id from public.portal_sessions where token_hash = v_tok_b), 'authenticated'),
    ('other', t_other, 'authenticated'), ('anon', null, 'anon');
  create temp table t_read (fn text, sql text, allowed text[]) on commit drop;
  insert into t_read values
    ('sms_settings_get', 'select public.sms_settings_get()::text', array['owner']),
    ('sms_status', 'select public.sms_status(true)::text', array['owner', 'manager', 'accountant']),
    ('sms_announcement_preview', 'select public.sms_announcement_preview(''{"kind":"guardians"}'')::text', array['owner', 'manager']),
    ('sms_opt_out_list', 'select public.sms_opt_out_list()::text', array['owner', 'manager']),
    ('sms_message_list', format('select public.sms_message_list(%L, %L)::text', v_today, v_today), array['owner', 'manager']),
    ('portal_settings_get', 'select public.portal_settings_get()::text', array['owner']),
    ('sms_mock_outbox_list', 'select public.sms_mock_outbox_list()::text', array['owner']),
    ('list_calendar_events', format('select public.list_calendar_events(%L, %L)::text', v_today, v_today), array['owner', 'manager', 'accountant', 'teacher']),
    ('new_year_holiday_drafts', format('select public.new_year_holiday_drafts(%L)::text', v_year), array['owner', 'manager']);
  for v_row in select r.fn, r.sql, r.allowed, a.name, a.uid, a.role from t_read r cross join t_actor a loop
    v_t := pg_temp.as_role(v_row.role, v_row.uid, v_row.sql);
    if v_row.name = any (v_row.allowed) then
      perform pg_temp.ok(format('%s: %s may read', v_row.fn, v_row.name), v_t is not null and v_t not like 'ERROR:%', v_t);
    elsif v_row.name = 'other' then
      -- Another school's Owner reads its own school only: nothing of school H5 comes back.
      perform pg_temp.ok(format('%s: another school sees nothing of H5', v_row.fn),
        v_t is null or (v_t not like '%Hard Ana%' and v_t not like '%9804444005%' and v_t not like '%H5%'
                        and v_t not like '%FAKECIPHERTEXT%'), v_t);
    else
      perform pg_temp.ok(format('%s: %s refused or empty', v_row.fn, v_row.name),
        v_t is null or v_t like 'ERROR:%' or v_t in ('[]', 'null')
        or (v_row.fn in ('new_year_holiday_drafts') and v_t is null), v_t);
    end if;
  end loop;

  -- 2. Matrix of the service-role writes: the actor is checked inside (each try rolled back).
  create temp table t_write (fn text, sql text, allowed text[]) on commit drop;
  insert into t_write values
    ('sms_settings_save', 'select public.sms_settings_save(%L, ''{"provider":"mock"}'', ''keep'')', array['owner', 'other']),
    ('sms_webhook_secret_set', 'select public.sms_webhook_secret_set(%L, ''v1.FAKECIPHERTEXTH5ONLYFORTESTS.x'')', array['owner', 'other']),
    ('sms_test_enqueue', 'select public.sms_test_enqueue(%L, ''9801111001'', ''idem-h5-test'', p_allow_mock => true)', array['owner', 'other']),
    ('sms_announcement_send', 'select public.sms_announcement_send(%L, ''{"kind":"staff"}'', ''Staff note'', ''idem-h5-ann-m'', p_allow_mock => true)', array['owner', 'manager']),
    ('sms_opt_out_add', 'select public.sms_opt_out_add(%L, ''9879999999'')', array['owner', 'manager', 'other']),
    ('reminder_sms_prepare', format('select public.reminder_sms_prepare(%%L, %L, p_allow_mock => true)', v_a1), array['owner', 'manager', 'accountant']),
    ('reminder_sms_enqueue', format('select public.reminder_sms_enqueue(%%L, %L, ''Pay'', 250000, ''idem-h5-rem-m'', p_allow_mock => true)', v_a1), array['owner', 'manager', 'accountant']),
    ('portal_settings_save', 'select public.portal_settings_save(%L, ''{"enabled":true,"school_code":"test-h5"}'')', array['owner']),
    ('portal_revoke_all', 'select public.portal_revoke_all(%L)', array['owner', 'other']),
    ('calendar_event_save', format('select public.calendar_event_save(%%L, null, %L)', jsonb_build_object('title', 'H5 Meeting', 'event_type', 'meeting', 'start_date', v_today, 'applies_to', 'all')), array['owner', 'manager', 'other']);
  for v_row in select w.fn, w.sql, w.allowed, a.name, a.uid from t_write w cross join t_actor a where a.name <> 'anon' loop
    v_t := pg_temp.try_write(format(v_row.sql, v_row.uid));
    if v_row.name = any (v_row.allowed) then
      perform pg_temp.ok(format('%s: %s allowed', v_row.fn, v_row.name), v_t = 'ok', v_t);
    elsif v_row.name = 'other' then
      -- Another school's Owner: refused, or it acted on its own school only (checked below).
      perform pg_temp.ok(format('%s: another school cannot act on H5', v_row.fn), v_t in ('42501', 'P0002', 'P0001', '23505', 'ok'), v_t);
    else
      perform pg_temp.ok(format('%s: %s refused', v_row.fn, v_row.name), v_t = '42501', v_t);
    end if;
  end loop;
  perform pg_temp.ok('another school''s Owner never reaches H5 children (reminder by SMS refused)',
    pg_temp.try_write(format('select public.reminder_sms_enqueue(%L, %L, ''Pay'', 250000, ''idem-h5-rem-x'', p_allow_mock => true)', t_other, v_a1)) in ('P0002', 'P0001'));

  -- 3. Portal functions: own children only (A, B, X), never staff, never anon.
  create temp table t_portal (fn text, sql text) on commit drop;
  insert into t_portal values
    ('portal_me', 'select public.portal_me(%L)::text'),
    ('portal_attendance', format('select public.portal_attendance(%%L, %L, %s::smallint, %s::smallint)::text', v_a1, v_bs.bs_year, v_bs.month)),
    ('portal_dues', format('select public.portal_dues(%%L, %L)::text', v_a1)),
    ('portal_receipts', format('select public.portal_receipts(%%L, %L)::text', v_a1)),
    ('portal_results', format('select public.portal_results(%%L, %L)::text', v_a1)),
    ('portal_events', format('select public.portal_events(%%L, %L, %L)::text', v_today, v_today));
  for v_row in select * from t_portal loop
    perform pg_temp.ok(v_row.fn || ': portal A reads own child', pg_temp.state_of(format(v_row.sql, v_tok_a)) = 'ok');
    if v_row.fn not in ('portal_me', 'portal_events') then
      perform pg_temp.ok(v_row.fn || ': portal B cannot read A''s child', pg_temp.state_of(format(v_row.sql, v_tok_b)) = 'P0002');
      perform pg_temp.ok(v_row.fn || ': same number in another school cannot read H5 child', pg_temp.state_of(format(v_row.sql, v_tok_x)) = 'P0002');
    end if;
    foreach v_t in array array[t_owner::text, t_manager::text, t_acct::text, t_teacher::text, t_other::text] loop
      perform pg_temp.ok(v_row.fn || ': staff login refused', pg_temp.as_role('authenticated', v_t::uuid, format(v_row.sql, v_tok_a)) = 'ERROR:42501');
    end loop;
    perform pg_temp.ok(v_row.fn || ': anon refused', pg_temp.as_role('anon', null, format(v_row.sql, v_tok_a)) = 'ERROR:42501');
    perform pg_temp.ok(v_row.fn || ': unknown token refused', pg_temp.state_of(format(v_row.sql, pg_temp.h('forged'))) = '28000');
  end loop;
  v_t := public.portal_me(v_tok_x)::text;
  perform pg_temp.ok('X session sees only the X5 child', v_t like '%Other Xavi%' and v_t not like '%Hard Ana%', v_t);

  -- 4. Grants audit of Phase 5.
  perform pg_temp.ok('Phase 5 tables: RLS on, school_id, nothing for anon, only SELECT for authenticated, settings/queue/portal closed',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in
      ('calendar_events', 'sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs', 'collection_reminders',
       'portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox'))
    and (select count(*) = 11 from information_schema.columns where table_schema = 'public' and column_name = 'school_id'
         and table_name in ('calendar_events', 'sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs',
           'collection_reminders', 'portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon'
         and table_name in ('calendar_events', 'sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs',
           'collection_reminders', 'portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'authenticated'
         and table_name in ('calendar_events', 'sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs',
           'collection_reminders', 'portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox')
         and (privilege_type <> 'SELECT' or table_name in ('sms_settings', 'outbound_messages', 'portal_settings', 'portal_otps',
              'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox'))));
  v_t := (select string_agg(p.proname, ', ' order by p.proname) from pg_proc p
          where p.pronamespace = 'public'::regnamespace
            and (p.proname like 'sms\_%' or p.proname like 'portal\_%' or p.proname like 'reminder\_sms%' or p.proname = 'marksheet_core')
            and has_function_privilege('authenticated', p.oid, 'EXECUTE'));
  perform pg_temp.ok('Phase 5 functions callable by authenticated = the reads that check the role inside',
    v_t = 'portal_settings_get, sms_announcement_preview, sms_message_list, sms_mock_outbox_list, sms_opt_out_list, sms_settings_get, sms_status', v_t);
  perform pg_temp.ok('no Phase 5 function is callable by anon',
    not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                and (p.proname like 'sms\_%' or p.proname like 'portal\_%' or p.proname like 'reminder\_sms%'
                     or p.proname like 'calendar\_event%' or p.proname = 'list_calendar_events' or p.proname like 'new\_year\_holiday%')
                and has_function_privilege('anon', p.oid, 'EXECUTE')));
  perform pg_temp.ok('Phase 5 sequences closed to app users',
    not has_sequence_privilege('anon', 'public.portal_login_attempts_id_seq', 'USAGE')
    and not has_sequence_privilege('authenticated', 'public.sms_mock_outbox_id_seq', 'USAGE'));

  -- 5. OTP brute force: at most 5 tries per code, 3 codes per 15 minutes, lock after 10 fails.
  perform public.portal_otp_request('test-h5', c_b, '10.6.0.1', pg_temp.h('real-b'), 'code', true);
  v_inv := 0; v_rl := 0;
  for i in 1..40 loop
    v_t := public.portal_otp_verify('test-h5', c_b, pg_temp.h('guess-' || i), pg_temp.h('bf' || i), '10.6.1.' || i, true) ->> 'status';
    if v_t = 'invalid' then v_inv := v_inv + 1; elsif v_t = 'rate_limited' then v_rl := v_rl + 1; end if;
    if i in (5, 9) then
      perform public.portal_otp_request('test-h5', c_b, '10.6.2.' || i, pg_temp.h('real-b' || i), 'code', true);
    end if;
  end loop;
  perform pg_temp.ok('40 guesses from 40 IPs: 10 counted, then locked', v_inv = 10 and v_rl = 30, v_inv || '/' || v_rl);
  perform pg_temp.ok('locked: even the right code is refused and no new code can be asked',
    public.portal_otp_verify('test-h5', c_b, pg_temp.h('real-b9'), pg_temp.h('bf-ok'), '10.6.3.1', true) ->> 'status' = 'rate_limited'
    and public.portal_otp_request('test-h5', c_b, '10.6.3.2', pg_temp.h('x'), 'x', true) = 'rate_limited');
  perform pg_temp.ok('B''s existing session is not touched by the lock', pg_temp.state_of(format('select public.portal_me(%L)', v_tok_b)) = 'ok');

  -- 6. Replay: a used code, a logged-out token, a revoked token.
  perform pg_temp.ok('a used code cannot sign in again',
    public.portal_otp_verify('test-h5', c_a, pg_temp.h('test-h5:246810'), pg_temp.h('replay'), '10.5.0.2', true) ->> 'status' = 'invalid');
  perform public.portal_logout(v_tok_b);
  perform pg_temp.ok('a logged-out token is refused', pg_temp.state_of(format('select public.portal_me(%L)', v_tok_b)) = '28000');

  -- 7. SMS flood caps.
  perform public.sms_settings_save(t_owner, '{"provider":"mock","daily_cap":500,"minute_cap":2}', 'keep');
  perform public.sms_announcement_send(t_manager, '{"kind":"guardians"}', 'Fake notice one.', 'idem-h5-ann-1', p_allow_mock => true);
  perform public.sms_announcement_send(t_manager, '{"kind":"staff"}', 'Fake notice two.', 'idem-h5-ann-2', p_allow_mock => true);
  v_n := (select count(*) from public.outbound_messages where school_id = v_school and last_attempt_at > now() - interval '1 minute');
  v_j := public.sms_worker_claim(v_school, 100);
  perform pg_temp.ok('per-minute cap: no more than the cap is tried in a minute',
    v_n + jsonb_array_length(v_j -> 'messages') <= greatest(v_n, 2), v_n || ' + ' || jsonb_array_length(v_j -> 'messages'));
  v_n := (select count(*) from public.outbound_messages where school_id = v_school and created_at >= public.sms_day_start());
  perform public.sms_settings_save(t_owner, jsonb_build_object('provider', 'mock', 'daily_cap', v_n + 1, 'minute_cap', 30), 'keep');
  perform pg_temp.ok('daily cap: an announcement that would pass it is refused whole',
    pg_temp.try_write(format('select public.sms_announcement_send(%L, ''{"kind":"guardians"}'', ''Again'', ''idem-h5-ann-3'', p_allow_mock => true)', t_owner)) = 'P0001');
  for i in 1..12 loop
    perform public.portal_otp_request('test-h5', '98800000' || lpad(i::text, 2, '0'), '10.7.7.7', pg_temp.h('f'), 'f', true);
  end loop;
  perform pg_temp.ok('portal codes cannot flood: one IP is limited to 10 requests in 15 minutes',
    (select count(*) from public.portal_login_attempts where ip = '10.7.7.7') = 10);
  perform public.sms_settings_save(t_owner, '{"provider":"mock","daily_cap":500,"minute_cap":30}', 'keep');

  -- 8. Rehearsal 1: a student holiday today: offline pack carries it, a mark is refused.
  v_ev := public.calendar_event_save(t_manager, null, jsonb_build_object('title', 'H5 Fake Festival',
    'event_type', 'holiday', 'start_date', v_today, 'end_date', v_today, 'applies_to', 'students'));
  v_t := pg_temp.as_role('authenticated', t_teacher, 'select public.my_offline_pack()::text');
  perform pg_temp.ok('offline pack carries the holiday for the device', v_t like '%H5 Fake Festival%', v_t);
  perform pg_temp.ok('a mark on the holiday is refused by the database (also from the offline sync)',
    pg_temp.try_write(format('insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id) '
      || 'select %L, %L, %L, %L, %L, id from public.attendance_types where school_id = %L and code = ''P''',
      v_school, v_a1, v_c, v_sec, v_today, v_school)) <> 'ok');
  perform pg_temp.ok('the portal shows the students'' holiday',
    public.portal_events(v_tok_a, v_today, v_today)::text like '%H5 Fake Festival%');

  -- Rehearsal 2: announcement by mock SMS goes queued -> sent -> delivered.
  v_j := public.sms_announcement_send(t_owner, '{"kind":"staff"}', 'Fake staff meeting at 3.', 'idem-h5-ann-4', p_allow_mock => true);
  v_t := (select id::text from public.outbound_messages where announcement_id = (v_j ->> 'id')::uuid);
  perform public.sms_worker_claim(v_school, 100);
  perform public.sms_worker_result(v_t::uuid, true, 'mock-' || v_t);
  perform public.sms_status_report(v_school, 'mock-' || v_t, 'delivered');
  perform pg_temp.ok('announcement delivered through the mock', (select status from public.outbound_messages where id = v_t::uuid) = 'delivered');

  -- Rehearsal 3: reminder by SMS (amount from the database), logged as SMS.
  v_j := public.reminder_sms_enqueue(t_acct, v_a1, 'Pay Rs. 2,500.00.', 250000, 'idem-h5-rem-1', p_allow_mock => true);
  perform pg_temp.ok('reminder by SMS queued and logged',
    exists (select 1 from public.collection_reminders where id = (v_j ->> 'reminder_id')::uuid and channel = 'sms' and amount_paisa = 250000));

  -- Rehearsal 5: results only after publishing.
  insert into public.result_publications (id, school_id, kind, academic_year_id, class_id, mode, status, summary)
  values ('fd444444-0000-0000-0000-000000000001', v_school, 'year', v_year, v_c, 'unweighted', 'unpublished',
          '{"exams":[],"bands":[],"settings":{"result_display":"both"}}');
  insert into public.student_results (school_id, publication_id, student_id, section_id, result, percentage, data)
  values (v_school, 'fd444444-0000-0000-0000-000000000001', v_a1, v_sec, 'PASS', 70, '{"full_name":"Hard Ana","subjects":[]}');
  perform pg_temp.ok('before publishing the portal shows no result', jsonb_array_length(public.portal_results(v_tok_a, v_a1)) = 0);
  v_pub := 'fd444444-0000-0000-0000-000000000002';
  insert into public.result_publications (id, school_id, kind, academic_year_id, class_id, mode, status, summary)
  values (v_pub, v_school, 'year', v_year, v_c, 'unweighted', 'published', '{"exams":[],"bands":[],"settings":{"result_display":"both"}}');
  insert into public.student_results (school_id, publication_id, student_id, section_id, result, percentage, data)
  values (v_school, v_pub, v_a1, v_sec, 'PASS', 72, '{"full_name":"Hard Ana","subjects":[]}');
  perform pg_temp.ok('after publishing it is shown and prints', jsonb_array_length(public.portal_results(v_tok_a, v_a1)) = 1
    and pg_temp.state_of(format('select public.portal_marksheet(%L, %L, %L)', v_tok_a, v_a1, v_pub)) = 'ok');

  -- 9. Secret scan: no key, code, code hash or token in audit rows, messages or errors.
  v_t := (select string_agg(coalesce(before::text, '') || coalesce(after::text, '') || coalesce(record_id, ''), ' ')
          from public.audit_logs where school_id in (v_school, v_xschool));
  perform pg_temp.ok('audit rows hold no key, OTP, code hash or session token',
    v_t not like '%FAKECIPHERTEXT%' and v_t not like '%246810%' and v_t not like '%' || pg_temp.h('test-h5:246810') || '%'
    and v_t not like '%' || v_tok_a || '%' and v_t not like '%' || v_tok_x || '%');
  perform pg_temp.ok('no OTP text left in the queue once sent, failed or expired',
    (select count(*) from public.outbound_messages where purpose = 'otp' and school_id = v_school
       and status <> 'queued' and body <> public.sms_otp_mask()) = 0);
  perform pg_temp.ok('message history and errors never show an OTP',
    pg_temp.as_role('authenticated', t_owner, format('select public.sms_message_list(%L, %L, p_limit => 100)::text', v_today, v_today)) not like '%portal code: 2%'
    and not exists (select 1 from public.outbound_messages where coalesce(error_text, '') ~ '[0-9]{6}'));
  perform pg_temp.ok('session and code tables hold only hashes',
    (select bool_and(token_hash ~ '^[0-9a-f]{64}$') from public.portal_sessions where school_id = v_school)
    and (select bool_and(code_hash ~ '^[0-9a-f]{64}$') from public.portal_otps where school_id = v_school));
end;
$$;

select count(*) || ' phase 5 hardening checks passed' as result from t_results;

rollback;
