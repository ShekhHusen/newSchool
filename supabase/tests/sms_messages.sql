-- T5.2 checks (D-016, D-129): SMS disabled without a provider (no queue rows), Owner-only
-- settings and test-send, the key never returned or audited (only "key changed"), queue with
-- idempotency, worker claim / retry with backoff / caps, status only forward (webhook and poll),
-- announcements (audience counts, one number once, opt-outs skipped and counted), collection
-- reminder by SMS (amount read by the database), history with the OTP text hidden, roles and
-- grants. Own ids only ("Test School S"). Fake keys only. Pass = no error. Rolled back.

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

create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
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

insert into auth.users (id, email) values
  ('fb000000-0000-0000-0000-000000000001', 'owner@s.test'),
  ('fb000000-0000-0000-0000-000000000002', 'manager@s.test'),
  ('fb000000-0000-0000-0000-000000000003', 'acct@s.test'),
  ('fb000000-0000-0000-0000-000000000004', 'teacher@s.test'),
  ('fb000000-0000-0000-0000-000000000005', 'owner@t.test');
insert into public.schools (id, name, phone) values
  ('fb111111-0000-0000-0000-000000000000', 'Test School S', '061-000222'),
  ('fb222222-0000-0000-0000-000000000000', 'Test School T', null);
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fb000000-0000-0000-0000-000000000001', 'fb111111-0000-0000-0000-000000000000', 'S Owner', 'sowner'),
  ('fb000000-0000-0000-0000-000000000002', 'fb111111-0000-0000-0000-000000000000', 'S Manager', 'smanager'),
  ('fb000000-0000-0000-0000-000000000003', 'fb111111-0000-0000-0000-000000000000', 'S Acct', 'sacct'),
  ('fb000000-0000-0000-0000-000000000004', 'fb111111-0000-0000-0000-000000000000', 'S Teacher', 'steacher'),
  ('fb000000-0000-0000-0000-000000000005', 'fb222222-0000-0000-0000-000000000000', 'T Owner', 'towner');
insert into public.user_roles (school_id, user_id, role) values
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000001', 'owner'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000002', 'manager'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000003', 'accountant'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000004', 'teacher'),
  ('fb222222-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000005', 'owner');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on, phone) values
  ('fb333333-0000-0000-0000-000000000001', 'fb111111-0000-0000-0000-000000000000', 'S-E1', 'Sms Staff', 'permanent', 'Teacher', '2020-01-01', '9804444004');

do $$
declare
  t_owner constant uuid := 'fb000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fb000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fb000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fb000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'fb000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'fb111111-0000-0000-0000-000000000000';
  v_fake_enc constant text := 'v1.FAKECIPHERTEXTONLYFORTESTS.tag.data';
  v_mock jsonb := '{"provider":"mock","sender_id":"SCHOOL","daily_cap":500,"minute_cap":30}';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_c1 uuid; v_c2 uuid; v_sec uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid; v_s4 uuid; v_s5 uuid;
  v_j jsonb; v_id uuid; v_id2 uuid; v_t text; v_n int;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  perform public.academic_year_for(v_school, v_bs.start_date);
  v_c1 := public.academic_save(t_owner, 'classes', null, '{"name":"S Class 1","display_order":1}');
  v_c2 := public.academic_save(t_owner, 'classes', null, '{"name":"S Class 2","display_order":2}');
  v_sec := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c1)::jsonb);
  -- s1 and s2 are siblings with one number; s3's number will be opted out; s4 has a landline.
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"S-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Sms One"}', v_c1, v_sec)::jsonb,
    '[{"relation":"father","full_name":"Father One","phone":"+977-9801111001","is_primary":true}]'::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"S-2","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Sms Two"}', v_c1, v_sec)::jsonb,
    '[{"relation":"father","full_name":"Father One","phone":"9801111001","is_primary":true}]'::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"S-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Sms Three"}', v_c1)::jsonb,
    '[{"relation":"mother","full_name":"Mother Three","phone":"9802222002","is_primary":true}]'::jsonb);
  v_s4 := public.student_save(t_owner, null, format('{"student_no":"S-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Sms Four"}', v_c2)::jsonb,
    '[{"relation":"father","full_name":"Father Four","phone":"061-555555","is_primary":true}]'::jsonb);
  v_s5 := public.student_save(t_owner, null, format('{"student_no":"S-5","joined_on":"2025-04-14","class_id":"%s","full_name":"Sms Five"}', v_c2)::jsonb,
    '[{"relation":"father","full_name":"Father Five","phone":"9803333003","is_primary":true}]'::jsonb);
  perform public.post_opening_balance(t_acct, 'student', v_s1, v_today - 10, 250000, null, null, 'idem-s-open-1');
  perform public.post_opening_balance(t_acct, 'student', v_s3, v_today - 10, 100000, null, null, 'idem-s-open-3');
  perform public.post_opening_balance(t_acct, 'student', v_s4, v_today - 10, 100000, null, null, 'idem-s-open-4');

  -- 1. No provider: SMS is disabled everywhere and nothing is queued.
  v_j := pg_temp.as_user(t_acct, 'select public.sms_status(true)::text')::jsonb;
  perform pg_temp.ok('no provider: SMS disabled', not (v_j ->> 'enabled')::boolean and v_j ->> 'provider' = 'none', v_j::text);
  perform pg_temp.ok('disabled: test-send refused',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111001'', ''idem-s-test-0'', p_allow_mock => true)', t_owner)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('disabled: announcement refused',
    pg_temp.state_of(format('select public.sms_announcement_send(%L, ''{"kind":"guardians"}'', ''Hello'', ''idem-s-ann-0'', p_allow_mock => true)', t_manager)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('disabled: reminder by SMS refused',
    pg_temp.state_of(format('select public.reminder_sms_prepare(%L, %L, p_allow_mock => true)', t_acct, v_s1)) = 'P0001:SMS_DISABLED'
    and pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''x'', 250000, ''idem-s-rem-0'', p_allow_mock => true)', t_acct, v_s1)) = 'P0001:SMS_DISABLED');
  perform pg_temp.ok('disabled: no queue rows', not exists (select 1 from public.outbound_messages where school_id = v_school));
  perform pg_temp.ok('preview says disabled',
    not (pg_temp.as_user(t_manager, 'select public.sms_announcement_preview(''{"kind":"guardians"}'')::text')::jsonb ->> 'enabled')::boolean);

  -- 2. Settings: Owner only; the key is never returned; audit says only "key changed".
  perform pg_temp.ok('manager, accountant, teacher cannot save settings',
    pg_temp.state_of(format('select public.sms_settings_save(%L, %L, ''keep'')', t_manager, v_mock)) = '42501'
    and pg_temp.state_of(format('select public.sms_settings_save(%L, %L, ''keep'')', t_acct, v_mock)) = '42501'
    and pg_temp.state_of(format('select public.sms_settings_save(%L, %L, ''keep'')', t_teacher, v_mock)) = '42501');
  perform pg_temp.ok('manager, accountant, teacher cannot read settings',
    pg_temp.as_user(t_manager, 'select public.sms_settings_get()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_acct, 'select public.sms_settings_get()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.sms_settings_get()::text') = 'ERROR:42501');
  perform pg_temp.ok('http without a URL refused',
    pg_temp.state_of(format('select public.sms_settings_save(%L, ''{"provider":"http"}'', ''keep'')', t_owner)) = '22023');
  perform pg_temp.ok('caps outside the range refused',
    pg_temp.state_of(format('select public.sms_settings_save(%L, ''{"provider":"mock","daily_cap":0}'', ''keep'')', t_owner)) = '22023');
  v_j := public.sms_settings_save(t_owner, v_mock, 'set', v_fake_enc, 'zz', '127.0.0.1');
  perform pg_temp.ok('save answers without the key', v_j::text not like '%FAKECIPHERTEXT%' and not (v_j ? 'api_key_enc')
    and (v_j ->> 'key_saved')::boolean and v_j ->> 'key_last2' = 'zz', v_j::text);
  v_t := pg_temp.as_user(t_owner, 'select public.sms_settings_get()::text');
  perform pg_temp.ok('owner reads settings without the key', v_t not like '%FAKECIPHERTEXT%'
    and (v_t::jsonb ->> 'enabled')::boolean and v_t::jsonb ->> 'provider' = 'mock' and v_t::jsonb ->> 'key_last2' = 'zz', v_t);
  perform pg_temp.ok('stored key is the app-encrypted value',
    (select api_key_enc from public.sms_settings where school_id = v_school) = v_fake_enc);
  perform public.sms_settings_save(t_owner, v_mock || '{"sender_id":"SCHOOL2"}', 'keep');
  perform pg_temp.ok('keep leaves the key saved',
    (select api_key_enc = v_fake_enc and api_key_last2 = 'zz' from public.sms_settings where school_id = v_school));
  perform pg_temp.ok('audit rows never hold the key, first save says key changed',
    not exists (select 1 from public.audit_logs where school_id = v_school
                and (coalesce(before::text, '') like '%FAKECIPHERTEXT%' or coalesce(after::text, '') like '%FAKECIPHERTEXT%'))
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'sms_settings'
         and after ->> 'api_key' = 'key changed') = 1
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'sms_settings') = 2);
  perform pg_temp.ok('second save audits only the change',
    (select after = '{"sender_id":"SCHOOL2"}'::jsonb from public.audit_logs where school_id = v_school
     and table_name = 'sms_settings' order by id desc limit 1));
  perform pg_temp.ok('app users cannot read the settings or queue tables',
    pg_temp.as_user(t_owner, 'select count(*)::text from public.sms_settings') = 'ERROR:42501'
    and pg_temp.as_user(t_owner, 'select count(*)::text from public.outbound_messages') = 'ERROR:42501');
  perform pg_temp.ok('another school still has SMS off and sees no key',
    (pg_temp.as_user(t_other, 'select public.sms_settings_get()::text')::jsonb ->> 'enabled') = 'false'
    and (pg_temp.as_user(t_other, 'select public.sms_settings_get()::text')::jsonb ->> 'key_saved') = 'false');
  perform pg_temp.ok('status now enabled for O/M/A, teacher refused',
    (pg_temp.as_user(t_acct, 'select public.sms_status(true)::text')::jsonb ->> 'enabled')::boolean
    and pg_temp.as_user(t_teacher, 'select public.sms_status(true)::text') = 'ERROR:42501');

  -- 3. Test-send: Owner only, idempotent, rate limited.
  perform pg_temp.ok('manager cannot test-send',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111001'', ''idem-s-test-m'', p_allow_mock => true)', t_manager)) = '42501');
  perform pg_temp.ok('a landline is refused',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''061-555555'', ''idem-s-test-x'', p_allow_mock => true)', t_owner)) = '22023');
  v_j := public.sms_test_enqueue(t_owner, '9801111001', 'idem-s-test-1', p_allow_mock => true);
  v_id := (v_j ->> 'id')::uuid;
  perform pg_temp.ok('test message queued', v_j ->> 'status' = 'queued' and v_j ->> 'recipient' = '9801111001', v_j::text);
  perform pg_temp.ok('same key = same message (double click)',
    (public.sms_test_enqueue(t_owner, '9801111001', 'idem-s-test-1', p_allow_mock => true) ->> 'id')::uuid = v_id
    and (select count(*) from public.outbound_messages where school_id = v_school) = 1);
  perform public.sms_test_enqueue(t_owner, '9801111001', 'idem-s-test-2', p_allow_mock => true);
  perform public.sms_test_enqueue(t_owner, '9801111001', 'idem-s-test-3', p_allow_mock => true);
  perform pg_temp.ok('fourth test in 10 minutes is rate limited',
    pg_temp.state_of(format('select public.sms_test_enqueue(%L, ''9801111001'', ''idem-s-test-4'', p_allow_mock => true)', t_owner)) = 'P0001:RATE_LIMITED');

  -- 4. Worker: claim, sent, delivered by poll / webhook; status only forward.
  v_j := public.sms_worker_claim('fb222222-0000-0000-0000-000000000000', 50);
  perform pg_temp.ok('claim for another school takes nothing of this school', jsonb_array_length(v_j -> 'messages') = 0);
  v_j := public.sms_worker_claim(v_school, 1);
  perform pg_temp.ok('claim takes one due message with the provider config',
    jsonb_array_length(v_j -> 'messages') = 1 and v_j -> 'providers' -> v_school::text ->> 'provider' = 'mock'
    and (v_j -> 'messages' -> 0 ->> 'attempts')::int = 1, v_j::text);
  v_id := (v_j -> 'messages' -> 0 ->> 'id')::uuid;
  perform pg_temp.ok('a claimed (leased) message is not claimed again',
    not exists (select 1 from jsonb_array_elements(public.sms_worker_claim(v_school, 1) -> 'messages') m
                where (m ->> 'id')::uuid = v_id));
  v_t := public.sms_worker_result(v_id, true, 'mock-' || v_id);
  perform pg_temp.ok('result ok = sent', v_t = 'sent'
    and (select status = 'sent' and sent_at is not null from public.outbound_messages where id = v_id));
  perform pg_temp.ok('a second result for the same message is ignored (never sent twice)',
    public.sms_worker_result(v_id, true, 'mock-again') = 'ignored'
    and (select provider_message_id = 'mock-' || v_id from public.outbound_messages where id = v_id));
  perform pg_temp.ok('mock messages are listed for the status poll',
    exists (select 1 from jsonb_array_elements(public.sms_worker_poll_list(v_school)) m where (m ->> 'id')::uuid = v_id));
  v_t := public.sms_status_report(v_school, 'mock-' || v_id, 'delivered');
  perform pg_temp.ok('delivery report moves sent to delivered', v_t = 'updated'
    and (select status = 'delivered' and delivered_at is not null from public.outbound_messages where id = v_id));
  perform pg_temp.ok('a late or replayed report never downgrades',
    public.sms_status_report(v_school, 'mock-' || v_id, 'sent') = 'ignored'
    and public.sms_status_report(v_school, 'mock-' || v_id, 'failed') = 'ignored'
    and (select status from public.outbound_messages where id = v_id) = 'delivered');
  perform pg_temp.ok('another school cannot update this message',
    public.sms_status_report('fb222222-0000-0000-0000-000000000000', 'mock-' || v_id, 'failed') = 'not_found');
  perform pg_temp.ok('a direct downgrade is refused by the table',
    pg_temp.state_of(format('update public.outbound_messages set status = ''queued'' where id = %L', v_id)) = '23514');
  perform pg_temp.ok('the text cannot be changed and messages cannot be deleted',
    pg_temp.state_of(format('update public.outbound_messages set body = ''x'' where id = %L', v_id)) = '42501'
    and pg_temp.state_of(format('delete from public.outbound_messages where id = %L', v_id)) = '42501');

  -- 5. Retry with backoff and a cap.
  select id into v_id2 from public.outbound_messages where school_id = v_school and status = 'queued'
    and locked_until is not null limit 1;
  v_t := public.sms_worker_result(v_id2, false, null, 'provider busy', true);
  perform pg_temp.ok('a failed try is retried later (backoff)', v_t = 'retry'
    and (select status = 'queued' and next_attempt_at > now() and locked_until is null and error_text = 'provider busy'
         from public.outbound_messages where id = v_id2));
  perform pg_temp.ok('not claimed again before the backoff ends',
    not exists (select 1 from jsonb_array_elements(public.sms_worker_claim(v_school, 50) -> 'messages') m
                where (m ->> 'id')::uuid = v_id2));
  update public.outbound_messages set attempts = max_attempts where id = v_id2;
  v_t := public.sms_worker_result(v_id2, false, null, 'provider busy', true);
  perform pg_temp.ok('after the last attempt it is failed', v_t = 'failed'
    and (select status = 'failed' and failed_at is not null from public.outbound_messages where id = v_id2));
  perform pg_temp.ok('a permanent error fails at once',
    (select public.sms_worker_result(m.id, false, null, 'bad number', false) from public.outbound_messages m
     where m.school_id = v_school and m.status = 'queued' limit 1) = 'failed');

  -- 6. Per-minute cap: tries in the last minute count against it.
  perform public.sms_settings_save(t_owner, v_mock || '{"minute_cap":3}', 'keep');
  perform public.sms_announcement_send(t_owner, '{"kind":"staff"}', 'Staff meeting at 3 PM.', 'idem-s-ann-staff', p_allow_mock => true);
  perform pg_temp.ok('per-minute cap reached: nothing more is claimed this minute',
    jsonb_array_length(public.sms_worker_claim(v_school, 50) -> 'messages') = 0
    and exists (select 1 from public.outbound_messages where school_id = v_school and purpose = 'announcement' and status = 'queued'));
  perform public.sms_settings_save(t_owner, v_mock, 'keep');

  -- 7. Opt-outs (Owner, Manager).
  perform pg_temp.ok('teacher and accountant cannot change the do-not-SMS list',
    pg_temp.state_of(format('select public.sms_opt_out_add(%L, ''9802222002'')', t_teacher)) = '42501'
    and pg_temp.state_of(format('select public.sms_opt_out_add(%L, ''9802222002'')', t_acct)) = '42501');
  v_j := public.sms_opt_out_add(t_manager, '00977 980-2222002', 'Parent asked');
  perform pg_temp.ok('number stored in the short form', v_j ->> 'phone' = '9802222002', v_j::text);
  perform pg_temp.ok('the same number twice is refused',
    pg_temp.state_of(format('select public.sms_opt_out_add(%L, ''9802222002'')', t_owner)) = '23505');
  perform pg_temp.ok('list for O/M, teacher refused, other school empty',
    (pg_temp.as_user(t_manager, 'select public.sms_opt_out_list()::text')::jsonb ->> 'total')::int = 1
    and pg_temp.as_user(t_teacher, 'select public.sms_opt_out_list()::text') = 'ERROR:42501'
    and (pg_temp.as_user(t_other, 'select public.sms_opt_out_list()::text')::jsonb ->> 'total')::int = 0);

  -- 8. Announcements: counts, one number once, opted out skipped and counted.
  v_j := pg_temp.as_user(t_manager, 'select public.sms_announcement_preview(''{"kind":"guardians"}'')::text')::jsonb;
  perform pg_temp.ok('all guardians: 5 students, 3 numbers, 1 shared, 1 opted out, 1 without mobile, 2 will get it',
    (v_j ->> 'people')::int = 5 and (v_j ->> 'numbers')::int = 3 and (v_j ->> 'shared')::int = 1
    and (v_j ->> 'opted_out')::int = 1 and (v_j ->> 'no_mobile')::int = 1 and (v_j ->> 'will_send')::int = 2
    and v_j ->> 'label' = 'All guardians', v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.sms_announcement_preview(''{"kind":"class","classId":"%s"}'')::text', v_c1))::jsonb;
  perform pg_temp.ok('one class', (v_j ->> 'people')::int = 3 and (v_j ->> 'will_send')::int = 1
    and v_j ->> 'label' = 'Guardians of S Class 1', v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.sms_announcement_preview(''{"kind":"section","classId":"%s","sectionId":"%s"}'')::text', v_c1, v_sec))::jsonb;
  perform pg_temp.ok('one section: two siblings, one number', (v_j ->> 'people')::int = 2 and (v_j ->> 'numbers')::int = 1
    and (v_j ->> 'will_send')::int = 1, v_j::text);
  perform pg_temp.ok('accountant and teacher cannot preview or send',
    pg_temp.as_user(t_acct, 'select public.sms_announcement_preview(''{"kind":"guardians"}'')::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.sms_announcement_preview(''{"kind":"guardians"}'')::text') = 'ERROR:42501'
    and pg_temp.state_of(format('select public.sms_announcement_send(%L, ''{"kind":"guardians"}'', ''Hi'', ''idem-s-ann-t'', p_allow_mock => true)', t_teacher)) = '42501');
  perform pg_temp.ok('another school''s class is not found',
    pg_temp.as_user(t_other, format('select public.sms_announcement_preview(''{"kind":"class","classId":"%s"}'')::text', v_c1)) = 'ERROR:P0002');
  v_j := public.sms_announcement_send(t_manager, '{"kind":"guardians"}', 'School is closed tomorrow.', 'idem-s-ann-1', p_allow_mock => true);
  v_id := (v_j ->> 'id')::uuid;
  perform pg_temp.ok('announcement queued once per number',
    (v_j ->> 'queued')::int = 2 and (v_j ->> 'opted_out')::int = 1
    and (select count(*) from public.outbound_messages where announcement_id = v_id) = 2
    and (select count(distinct recipient) from public.outbound_messages where announcement_id = v_id) = 2
    and not exists (select 1 from public.outbound_messages where announcement_id = v_id and recipient = '9802222002'), v_j::text);
  perform pg_temp.ok('same key again returns the first result, nothing new',
    (public.sms_announcement_send(t_manager, '{"kind":"guardians"}', 'School is closed tomorrow.', 'idem-s-ann-1', p_allow_mock => true) ->> 'repeated')::boolean
    and (select count(*) from public.outbound_messages where announcement_id = v_id) = 2
    and (select count(*) from public.sms_announcements where school_id = v_school) = 2);
  perform pg_temp.ok('announcement audited without the phone list',
    (select after ->> 'queued' = '2' from public.audit_logs where table_name = 'sms_announcements' and record_id = v_id::text));
  v_n := (select count(*) from public.outbound_messages where school_id = v_school and created_at >= public.sms_day_start());
  perform public.sms_settings_save(t_owner, v_mock || jsonb_build_object('daily_cap', v_n + 1), 'keep');
  perform pg_temp.ok('daily cap refuses an announcement that would pass it',
    pg_temp.state_of(format('select public.sms_announcement_send(%L, ''{"kind":"guardians"}'', ''Again'', ''idem-s-ann-2'', p_allow_mock => true)', t_owner)) = 'P0001:SMS_DAILY_CAP');
  perform public.sms_settings_save(t_owner, v_mock, 'keep');

  -- 9. Collection reminder by SMS: amount read by the database; logged with channel sms.
  perform pg_temp.ok('teacher cannot send a reminder by SMS',
    pg_temp.state_of(format('select public.reminder_sms_prepare(%L, %L, p_allow_mock => true)', t_teacher, v_s1)) = '42501');
  v_j := public.reminder_sms_prepare(t_acct, v_s1, p_allow_mock => true);
  perform pg_temp.ok('prepare reads the due from the ledger', (v_j ->> 'due_paisa')::bigint = 250000, v_j::text);
  perform pg_temp.ok('a different amount than the database is refused',
    pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''Pay Rs. 1'', 100, ''idem-s-rem-1'', p_allow_mock => true)', t_acct, v_s1)) = 'P0001:AMOUNT_CHANGED');
  v_j := public.reminder_sms_enqueue(t_acct, v_s1, 'Pay Rs. 2,500.00 please.', 250000, 'idem-s-rem-1', p_allow_mock => true);
  perform pg_temp.ok('reminder queued and logged (channel sms, amount from the database)',
    not (v_j ->> 'repeated')::boolean
    and (select channel = 'sms' and amount_paisa = 250000 and outbound_message_id = (v_j ->> 'message_id')::uuid
         from public.collection_reminders where id = (v_j ->> 'reminder_id')::uuid)
    and (select purpose = 'reminder' and recipient = '9801111001' from public.outbound_messages
         where id = (v_j ->> 'message_id')::uuid), v_j::text);
  perform pg_temp.ok('same key: no second SMS and no second log row',
    (public.reminder_sms_enqueue(t_acct, v_s1, 'Pay Rs. 2,500.00 please.', 250000, 'idem-s-rem-1', p_allow_mock => true) ->> 'repeated')::boolean
    and (select count(*) from public.collection_reminders where student_id = v_s1) = 1);
  perform pg_temp.ok('opted-out guardian refused',
    pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''Pay'', 100000, ''idem-s-rem-3'', p_allow_mock => true)', t_manager, v_s3)) = 'P0001:OPTED_OUT');
  perform pg_temp.ok('landline guardian refused',
    pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''Pay'', 100000, ''idem-s-rem-4'', p_allow_mock => true)', t_owner, v_s4)) = 'P0001:NO_MOBILE');
  perform pg_temp.ok('student with nothing due refused',
    pg_temp.state_of(format('select public.reminder_sms_enqueue(%L, %L, ''Pay'', 0, ''idem-s-rem-5'', p_allow_mock => true)', t_owner, v_s5)) = 'P0001:NOTHING_DUE');
  perform pg_temp.ok('the reminder log shows the SMS',
    exists (select 1 from jsonb_array_elements(pg_temp.as_user(t_acct, format('select public.reminder_log_list(%L, %L)::text', v_today, v_today))::jsonb -> 'rows') r
            where r ->> 'channel' = 'sms'));

  -- 10. History (O/M), OTP text never shown, status filter, server paged.
  insert into public.outbound_messages (school_id, recipient, body, purpose, idempotency_key)
  values (v_school, '9805555005', 'Your code is 123456', 'otp', 'otp:fake-test-0001');
  v_j := pg_temp.as_user(t_manager, format('select public.sms_message_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('history lists every message of the day with counts',
    (v_j ->> 'total')::int = (select count(*) from public.outbound_messages where school_id = v_school)
    and (v_j -> 'counts' ->> 'delivered')::int = 1, v_j::text);
  perform pg_temp.ok('OTP text is hidden in the list',
    v_j::text not like '%123456%'
    and (select (r ->> 'body_hidden')::boolean and r ->> 'body' is null from jsonb_array_elements(v_j -> 'rows') r
         where r ->> 'purpose' = 'otp'), v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.sms_message_list(%L, %L, ''failed'')::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('status filter', (v_j ->> 'total')::int = 2
    and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'status' <> 'failed'), v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.sms_message_list(%L, %L, p_limit => 1000)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('page size capped at 100', jsonb_array_length(v_j -> 'rows') <= 100);
  perform pg_temp.ok('accountant and teacher cannot read history; other school sees none',
    pg_temp.as_user(t_acct, format('select public.sms_message_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.sms_message_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and (pg_temp.as_user(t_other, format('select public.sms_message_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0);

  -- 11. Webhook secret (Owner) and lookup.
  v_t := (select webhook_id::text from public.sms_settings where school_id = v_school);
  perform pg_temp.ok('no webhook secret yet: lookup finds nothing', public.sms_webhook_lookup(v_t::uuid) is null);
  perform pg_temp.ok('manager cannot set the webhook secret',
    pg_temp.state_of(format('select public.sms_webhook_secret_set(%L, %L)', t_manager, v_fake_enc)) = '42501');
  v_j := public.sms_webhook_secret_set(t_owner, v_fake_enc);
  perform pg_temp.ok('secret saved, never returned', (v_j ->> 'webhook_secret_saved')::boolean and v_j::text not like '%FAKECIPHERTEXT%');
  perform pg_temp.ok('lookup gives the school', public.sms_webhook_lookup(v_t::uuid) ->> 'school_id' = v_school::text);
  perform pg_temp.ok('secret change audited without the secret',
    exists (select 1 from public.audit_logs where school_id = v_school and after ->> 'webhook_secret' = 'secret changed')
    and not exists (select 1 from public.audit_logs where school_id = v_school and coalesce(after::text, '') like '%FAKECIPHERTEXT%'));

  -- 12. Remove from the do-not-SMS list.
  v_id := (select id from public.sms_opt_outs where school_id = v_school and removed_at is null);
  perform pg_temp.ok('other school cannot remove it',
    pg_temp.state_of(format('select public.sms_opt_out_remove(%L, %L)', t_other, v_id)) = 'P0002');
  perform public.sms_opt_out_remove(t_owner, v_id);
  perform pg_temp.ok('removed number gets SMS again',
    (pg_temp.as_user(t_manager, 'select public.sms_announcement_preview(''{"kind":"guardians"}'')::text')::jsonb ->> 'will_send')::int = 3);

  -- 13. Grants.
  perform pg_temp.ok('T5.2 tables: RLS on, school_id, no anon, no write for authenticated, no read of settings/queue',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in
      ('sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs'))
    and (select count(*) = 4 from information_schema.columns where table_schema = 'public' and column_name = 'school_id'
         and table_name in ('sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon'
         and table_name in ('sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'authenticated'
         and (privilege_type <> 'SELECT' or table_name in ('sms_settings', 'outbound_messages'))
         and table_name in ('sms_settings', 'outbound_messages', 'sms_announcements', 'sms_opt_outs')));
  perform pg_temp.ok('write and worker functions are closed to app users',
    not has_function_privilege('authenticated', 'public.sms_settings_save(uuid, jsonb, text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.sms_test_enqueue(uuid, text, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.sms_worker_claim(uuid, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.sms_status_report(uuid, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.sms_webhook_lookup(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.sms_status(boolean)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.sms_worker_claim(uuid, integer)', 'EXECUTE'));
end;
$$;

select count(*) || ' sms checks passed' as result from t_results;

rollback;
