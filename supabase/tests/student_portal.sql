-- T5.3 checks (D-130): student / guardian OTP portal. Portal off or SMS off = unavailable
-- (no code made); one answer for registered and unknown numbers; OTP hash only, 5 minutes,
-- single use, 5 tries; per-phone and per-IP limits, lock after repeated failures; own
-- session table; only the children of the number (IDOR matrix), published results only,
-- students' events only, parts switched off by the Owner; staff and portal identities never
-- cross; OTP text removed from the queue; grants. Own ids only ("Test School P"). Fake data.
-- Pass = no error. Rolled back.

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

-- Fake hashes: the app makes them with an HMAC; the database only compares.
create function pg_temp.h(p text) returns text language sql as $$ select encode(sha256(convert_to(p, 'utf8')), 'hex') $$;

insert into auth.users (id, email) values
  ('fc000000-0000-0000-0000-000000000001', 'owner@p.test'),
  ('fc000000-0000-0000-0000-000000000002', 'manager@p.test'),
  ('fc000000-0000-0000-0000-000000000003', 'acct@p.test'),
  ('fc000000-0000-0000-0000-000000000004', 'teacher@p.test'),
  ('fc000000-0000-0000-0000-000000000005', 'owner@pq.test');
insert into public.schools (id, name, phone) values
  ('fc111111-0000-0000-0000-000000000000', 'Test School P', '061-000333'),
  ('fc222222-0000-0000-0000-000000000000', 'Test School PQ', null);
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fc000000-0000-0000-0000-000000000001', 'fc111111-0000-0000-0000-000000000000', 'P Owner', 'powner'),
  ('fc000000-0000-0000-0000-000000000002', 'fc111111-0000-0000-0000-000000000000', 'P Manager', 'pmanager'),
  ('fc000000-0000-0000-0000-000000000003', 'fc111111-0000-0000-0000-000000000000', 'P Acct', 'pacct'),
  ('fc000000-0000-0000-0000-000000000004', 'fc111111-0000-0000-0000-000000000000', 'P Teacher', 'pteacher'),
  ('fc000000-0000-0000-0000-000000000005', 'fc222222-0000-0000-0000-000000000000', 'PQ Owner', 'pqowner');
insert into public.user_roles (school_id, user_id, role) values
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000001', 'owner'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000002', 'manager'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000003', 'accountant'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000004', 'teacher'),
  ('fc222222-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'fc000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fc000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fc000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fc000000-0000-0000-0000-000000000004';
  t_q_owner constant uuid := 'fc000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'fc111111-0000-0000-0000-000000000000';
  v_qschool constant uuid := 'fc222222-0000-0000-0000-000000000000';
  c_a constant text := '9811111111';   -- guardian of A1 and A2 (siblings)
  c_b constant text := '9822222222';   -- guardian of B1
  c_c constant text := '9844444444';   -- guardian of C1 (lock test)
  v_today date := public.kathmandu_today();
  v_bs record;
  v_year uuid; v_c1 uuid; v_sec uuid; v_a1 uuid; v_a2 uuid; v_b1 uuid; v_c1s uuid; v_q1 uuid; v_qc uuid;
  v_pub uuid; v_pub_off uuid; v_pub_b uuid; v_type uuid;
  v_j jsonb; v_t text; v_n int; i int;
  v_tok_a text := pg_temp.h('token-a'); v_tok_b text := pg_temp.h('token-b');
  v_sess uuid;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_c1 := public.academic_save(t_owner, 'classes', null, '{"name":"P Class 3","display_order":3}');
  v_sec := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c1)::jsonb);
  v_a1 := public.student_save(t_owner, null, format('{"student_no":"P-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Portal Ana"}', v_c1, v_sec)::jsonb,
    format('[{"relation":"father","full_name":"Father A","phone":"+977 %s","is_primary":true}]', c_a)::jsonb);
  v_a2 := public.student_save(t_owner, null, format('{"student_no":"P-2","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Portal Abi"}', v_c1, v_sec)::jsonb,
    format('[{"relation":"mother","full_name":"Mother A","phone":"9850000001","alt_phone":"%s","is_primary":true}]', c_a)::jsonb);
  v_b1 := public.student_save(t_owner, null, format('{"student_no":"P-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Portal Bee"}', v_c1, v_sec)::jsonb,
    format('[{"relation":"father","full_name":"Father B","phone":"%s","is_primary":true}]', c_b)::jsonb);
  v_c1s := public.student_save(t_owner, null, format('{"student_no":"P-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Portal Cee"}', v_c1)::jsonb,
    format('[{"relation":"father","full_name":"Father C","phone":"%s","is_primary":true}]', c_c)::jsonb);
  -- Another school has a student with guardian A's number too.
  v_qc := public.academic_save(t_q_owner, 'classes', null, '{"name":"Q Class","display_order":1}');
  v_q1 := public.student_save(t_q_owner, null, format('{"student_no":"Q-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Other School Kid"}', v_qc)::jsonb,
    format('[{"relation":"father","full_name":"Father A","phone":"%s","is_primary":true}]', c_a)::jsonb);

  -- Fake money: A1 owes 3,000 and paid 1,000; A2 owes 2,000; B1 owes 5,000.
  perform public.post_opening_balance(t_acct, 'student', v_a1, v_today - 20, 300000, null, null, 'idem-p-open-a1');
  perform public.post_opening_balance(t_acct, 'student', v_a2, v_today - 20, 200000, null, null, 'idem-p-open-a2');
  perform public.post_opening_balance(t_acct, 'student', v_b1, v_today - 20, 500000, null, null, 'idem-p-open-b1');
  perform public.collect_payment(t_acct, v_a1, v_today, 'cash', null, 100000, 0, null, null, null, null, null, null, null, 'idem-p-pay-a1');
  -- Attendance: A1 present on the first day of this month, absent on the second; B1 present.
  select id into v_type from public.attendance_types where school_id = v_school and code = 'P';
  insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id, remark)
  values (v_school, v_a1, v_c1, v_sec, v_bs.start_date, v_type, 'internal remark not for parents'),
         (v_school, v_b1, v_c1, v_sec, v_bs.start_date, v_type, null);
  insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id)
  select v_school, v_a1, v_c1, v_sec, v_bs.start_date + 1, id from public.attendance_types where school_id = v_school and code = 'A';
  -- Results: one published (A1 and B1), one unpublished (A1).
  insert into public.result_publications (id, school_id, kind, academic_year_id, class_id, mode, status, summary)
  values ('fc333333-0000-0000-0000-000000000001', v_school, 'year', v_year, v_c1, 'unweighted', 'published',
          '{"exams":[],"bands":[],"settings":{"result_display":"both"}}'),
         ('fc333333-0000-0000-0000-000000000002', v_school, 'year', v_year, v_c1, 'unweighted', 'unpublished',
          '{"exams":[],"bands":[],"settings":{"result_display":"both"}}');
  v_pub := 'fc333333-0000-0000-0000-000000000001';
  v_pub_off := 'fc333333-0000-0000-0000-000000000002';
  insert into public.student_results (school_id, publication_id, student_id, section_id, roll_no, result, percentage, data)
  values (v_school, v_pub, v_a1, v_sec, 1, 'PASS', 81.5, '{"full_name":"Portal Ana","subjects":[]}'),
         (v_school, v_pub, v_b1, v_sec, 3, 'FAIL', 30, '{"full_name":"Portal Bee","subjects":[]}'),
         (v_school, v_pub_off, v_a1, v_sec, 1, 'PASS', 99, '{"full_name":"Portal Ana","subjects":[]}');
  -- Events: All, Students, Staff-only, and a draft.
  insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday, applies_to, is_draft)
  values (v_school, 'Fake Sports Day', v_today, v_today, false, 'both', false),
         (v_school, 'Fake Student Picnic', v_today, v_today, false, 'students', false),
         (v_school, 'Fake Staff Meeting', v_today, v_today, false, 'staff', false),
         (v_school, 'Fake Draft Holiday', v_today, v_today, true, 'both', true);

  -- 1. Off: no portal settings / portal off / SMS off = unavailable, nothing created.
  perform pg_temp.ok('no portal settings: unavailable',
    public.portal_otp_request('test-p', c_a, '10.0.0.1', pg_temp.h('111111'), 'code 111111', true) = 'unavailable');
  perform pg_temp.ok('manager, accountant, teacher cannot change portal settings',
    pg_temp.state_of(format('select public.portal_settings_save(%L, ''{"enabled":true,"school_code":"test-p"}'')', t_manager)) = '42501'
    and pg_temp.state_of(format('select public.portal_settings_save(%L, ''{"enabled":true,"school_code":"test-p"}'')', t_acct)) = '42501'
    and pg_temp.state_of(format('select public.portal_settings_save(%L, ''{"enabled":true,"school_code":"test-p"}'')', t_teacher)) = '42501'
    and pg_temp.as_user(t_manager, 'select public.portal_settings_get()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.portal_settings_get()::text') = 'ERROR:42501');
  perform pg_temp.ok('bad portal code refused',
    pg_temp.state_of(format('select public.portal_settings_save(%L, ''{"school_code":"A B"}'')', t_owner)) = '22023');
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-p"}');
  perform pg_temp.ok('portal on but SMS off: unavailable, no code',
    public.portal_otp_request('test-p', c_a, '10.0.0.1', pg_temp.h('111111'), 'code 111111', true) = 'unavailable'
    and not exists (select 1 from public.portal_otps where school_id = v_school));
  perform pg_temp.ok('another school cannot take the same code',
    pg_temp.state_of(format('select public.portal_settings_save(%L, ''{"school_code":"test-p"}'')', t_q_owner)) = '23505');
  perform public.sms_settings_save(t_owner, '{"provider":"mock"}', 'keep');
  perform public.portal_settings_save(t_owner, '{"enabled":false,"school_code":"test-p"}');
  perform pg_temp.ok('portal switched off: unavailable',
    public.portal_otp_request('test-p', c_a, '10.0.0.1', pg_temp.h('111111'), 'code 111111', true) = 'unavailable');
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-p"}');
  perform pg_temp.ok('unknown portal code: unavailable',
    public.portal_otp_request('no-such-school', c_a, '10.0.0.1', pg_temp.h('111111'), 'x', true) = 'unavailable');

  -- 2. Request: one answer for every number; hash only; queued as otp.
  perform pg_temp.ok('registered number: sent',
    public.portal_otp_request('test-p', c_a, '10.0.0.1', pg_temp.h('111111'), 'SchoolFlow portal code: 111111', true) = 'sent');
  perform pg_temp.ok('unknown number gets the same answer and nothing is made',
    public.portal_otp_request('test-p', '9833333333', '10.0.0.1', pg_temp.h('222222'), 'code 222222', true) = 'sent'
    and public.portal_otp_request('test-p', 'garbage', '10.0.0.1', pg_temp.h('222222'), 'code 222222', true) = 'sent'
    and (select count(*) from public.portal_otps where school_id = v_school) = 1
    and (select count(*) from public.outbound_messages where school_id = v_school and purpose = 'otp') = 1);
  perform pg_temp.ok('the code is stored only as its hash, 5 minutes, linked to the queued SMS',
    (select code_hash = pg_temp.h('111111') and expires_at = now() + interval '5 minutes' and outbound_message_id is not null
     from public.portal_otps where school_id = v_school)
    and not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'portal_otps'
                    and column_name in ('code', 'otp', 'plain_code')));
  perform pg_temp.ok('the OTP SMS never shows in the history list',
    pg_temp.as_user(t_owner, format('select public.sms_message_list(%L, %L)::text', v_today, v_today)) not like '%code: 111111%');

  -- 3. Rate limits: 3 requests per number in 15 minutes, 10 per IP.
  perform public.portal_otp_request('test-p', '9833333333', '10.0.0.2', pg_temp.h('x'), 'x', true);
  perform public.portal_otp_request('test-p', '9833333333', '10.0.0.2', pg_temp.h('x'), 'x', true);
  perform pg_temp.ok('4th request for one number in 15 minutes: rate limited',
    public.portal_otp_request('test-p', '9833333333', '10.0.0.3', pg_temp.h('x'), 'x', true) = 'rate_limited');
  for i in 1..10 loop
    perform public.portal_otp_request('test-p', '98600000' || lpad(i::text, 2, '0'), '10.9.9.9', pg_temp.h('x'), 'x', true);
  end loop;
  perform pg_temp.ok('11th request from one IP: rate limited',
    public.portal_otp_request('test-p', '9860000099', '10.9.9.9', pg_temp.h('x'), 'x', true) = 'rate_limited');

  -- 4. Verify: wrong code, 5 tries, single use, expiry.
  v_j := public.portal_otp_verify('test-p', c_a, pg_temp.h('999999'), v_tok_a, '10.0.0.1', true);
  perform pg_temp.ok('wrong code: invalid, one try used', v_j ->> 'status' = 'invalid'
    and (select attempts from public.portal_otps where school_id = v_school and phone = c_a) = 1, v_j::text);
  perform pg_temp.ok('unknown number: the same invalid answer',
    public.portal_otp_verify('test-p', '9833333333', pg_temp.h('222222'), v_tok_a, '10.0.0.1', true) ->> 'status' = 'invalid');
  for i in 1..4 loop
    perform public.portal_otp_verify('test-p', c_a, pg_temp.h('99999' || i), v_tok_a, '10.0.0.1', true);
  end loop;
  perform pg_temp.ok('after 5 wrong tries even the right code is refused',
    public.portal_otp_verify('test-p', c_a, pg_temp.h('111111'), v_tok_a, '10.0.0.1', true) ->> 'status' = 'invalid'
    and (select dead_at is not null from public.portal_otps where school_id = v_school and phone = c_a));
  perform public.portal_otp_request('test-p', c_a, '10.0.0.4', pg_temp.h('333333'), 'code 333333', true);
  update public.portal_otps set expires_at = now() - interval '1 second' where school_id = v_school and phone = c_a and dead_at is null;
  perform pg_temp.ok('an expired code is refused',
    public.portal_otp_verify('test-p', c_a, pg_temp.h('333333'), v_tok_a, '10.0.0.4', true) ->> 'status' = 'invalid');
  perform public.portal_otp_request('test-p', c_a, '10.0.0.5', pg_temp.h('444444'), 'code 444444', true);
  perform pg_temp.ok('a new code dies the older ones',
    (select count(*) from public.portal_otps where school_id = v_school and phone = c_a and dead_at is null and used_at is null) = 1);
  v_j := public.portal_otp_verify('test-p', c_a, pg_temp.h('444444'), v_tok_a, '10.0.0.5', true);
  perform pg_temp.ok('right code: session made for the school''s session length', v_j ->> 'status' = 'ok'
    and (v_j ->> 'max_age_seconds')::int = 1800
    and exists (select 1 from public.portal_sessions where token_hash = v_tok_a and phone = c_a), v_j::text);
  perform pg_temp.ok('the same code again is refused (single use)',
    public.portal_otp_verify('test-p', c_a, pg_temp.h('444444'), pg_temp.h('token-a2'), '10.0.0.5', true) ->> 'status' = 'invalid');
  perform pg_temp.ok('login audited without phone or code',
    exists (select 1 from public.audit_logs where school_id = v_school and action = 'portal_login' and after ->> 'result' = 'success'
            and (after ->> 'children')::int = 2)
    and not exists (select 1 from public.audit_logs where school_id = v_school and action = 'portal_login'
                    and (coalesce(after::text, '') like '%' || c_a || '%' or coalesce(after::text, '') like '%444444%')));
  perform public.portal_otp_request('test-p', c_b, '10.0.0.6', pg_temp.h('555555'), 'code 555555', true);
  perform pg_temp.ok('guardian B signs in',
    public.portal_otp_verify('test-p', c_b, pg_temp.h('555555'), v_tok_b, '10.0.0.6', true) ->> 'status' = 'ok');

  -- 5. What the session sees: only the children of the number.
  v_j := public.portal_me(v_tok_a);
  perform pg_temp.ok('A sees A1 and A2 (siblings by phone and alternate phone), not B1, not the other school',
    jsonb_array_length(v_j -> 'children') = 2
    and v_j::text like '%' || v_a1 || '%' and v_j::text like '%' || v_a2 || '%'
    and v_j::text not like '%' || v_b1 || '%' and v_j::text not like '%' || v_q1 || '%', v_j::text);
  perform pg_temp.ok('no phone number in the answer (only the last 3 digits)',
    v_j::text not like '%' || c_a || '%' and v_j::text not like '%9850000001%' and v_j ->> 'phone_hint' like '%111', v_j::text);
  v_j := public.portal_attendance(v_tok_a, v_a1, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('attendance: month summary and days, no remark',
    jsonb_array_length(v_j -> 'days') = 2 and v_j::text not like '%internal remark%'
    and exists (select 1 from jsonb_array_elements(v_j -> 'summary') x where x ->> 'code' = 'P' and (x ->> 'days')::int = 1), v_j::text);
  v_j := public.portal_dues(v_tok_a);
  perform pg_temp.ok('family dues: A1 2,000 + A2 2,000 = 4,000 from the ledger',
    (v_j ->> 'family_due_paisa')::bigint = 400000 and jsonb_array_length(v_j -> 'children') = 2
    and (select bool_and((c ->> 'due_paisa')::bigint = public.student_outstanding_paisa(v_school, (c ->> 'student_id')::uuid))
         from jsonb_array_elements(v_j -> 'children') c), v_j::text);
  v_j := public.portal_receipts(v_tok_a);
  perform pg_temp.ok('receipts of the family only', (v_j ->> 'total')::int = 1
    and (v_j ->> 'total_paid_paisa')::bigint = 100000 and v_j::text not like '%remarks%', v_j::text);
  v_j := public.portal_results(v_tok_a, v_a1);
  perform pg_temp.ok('only the published result is listed', jsonb_array_length(v_j) = 1
    and v_j -> 0 ->> 'publication_id' = v_pub::text, v_j::text);
  v_j := public.portal_marksheet(v_tok_a, v_a1, v_pub);
  perform pg_temp.ok('marksheet from the stored snapshot, one student, audited as a portal print',
    jsonb_array_length(v_j -> 'students') = 1 and v_j -> 'students' -> 0 ->> 'full_name' = 'Portal Ana'
    and exists (select 1 from public.audit_logs where school_id = v_school and action = 'print' and user_id is null
                and (after ->> 'portal')::boolean), v_j::text);
  perform pg_temp.ok('an unpublished result is never shown',
    pg_temp.state_of(format('select public.portal_marksheet(%L, %L, %L)', v_tok_a, v_a1, v_pub_off)) = 'P0002');
  v_j := public.portal_events(v_tok_a, v_today, v_today);
  perform pg_temp.ok('events: All and Students only, no staff-only, no draft',
    (v_j ->> 'total')::int = 2 and v_j::text like '%Fake Student Picnic%' and v_j::text not like '%Fake Staff Meeting%'
    and v_j::text not like '%Fake Draft Holiday%', v_j::text);

  -- 6. IDOR matrix: every read with another family's or another school's child id.
  foreach v_t in array array[v_b1::text, v_c1s::text, v_q1::text, gen_random_uuid()::text] loop
    perform pg_temp.ok('A cannot read child ' || v_t,
      pg_temp.state_of(format('select public.portal_attendance(%L, %L, %s::smallint, %s::smallint)', v_tok_a, v_t, v_bs.bs_year, v_bs.month)) = 'P0002'
      and pg_temp.state_of(format('select public.portal_dues(%L, %L)', v_tok_a, v_t)) = 'P0002'
      and pg_temp.state_of(format('select public.portal_receipts(%L, %L)', v_tok_a, v_t)) = 'P0002'
      and pg_temp.state_of(format('select public.portal_results(%L, %L)', v_tok_a, v_t)) = 'P0002'
      and pg_temp.state_of(format('select public.portal_marksheet(%L, %L, %L)', v_tok_a, v_t, v_pub)) = 'P0002');
  end loop;
  perform pg_temp.ok('B cannot read A''s children',
    pg_temp.state_of(format('select public.portal_dues(%L, %L)', v_tok_b, v_a1)) = 'P0002'
    and pg_temp.state_of(format('select public.portal_marksheet(%L, %L, %L)', v_tok_b, v_a1, v_pub)) = 'P0002'
    and (public.portal_dues(v_tok_b) ->> 'family_due_paisa')::bigint = 500000);
  perform pg_temp.ok('a publication that also holds B1 still shows only A''s child',
    (select bool_and(x ->> 'full_name' = 'Portal Ana') from jsonb_array_elements(public.portal_marksheet(v_tok_a, v_a1, v_pub) -> 'students') x));
  perform pg_temp.ok('an unknown or made-up token is refused',
    pg_temp.state_of(format('select public.portal_me(%L)', pg_temp.h('nope'))) = '28000:PORTAL_SESSION'
    and pg_temp.state_of('select public.portal_me(null)') = '28000:PORTAL_SESSION');

  -- 7. Staff and portal never cross.
  perform pg_temp.ok('a staff login cannot call any portal function',
    pg_temp.as_user(t_owner, format('select public.portal_me(%L)::text', v_tok_a)) = 'ERROR:42501'
    and pg_temp.as_user(t_owner, format('select public.portal_dues(%L)::text', v_tok_a)) = 'ERROR:42501'
    and pg_temp.as_user(t_owner, format('select public.portal_otp_verify(''test-p'', %L, %L, %L, ''x'', true)::text', c_a, pg_temp.h('1'), pg_temp.h('2'))) = 'ERROR:42501');
  v_sess := (select id from public.portal_sessions where token_hash = v_tok_a);
  perform pg_temp.ok('a portal identity is refused by staff functions (no user, no role)',
    not exists (select 1 from auth.users where id = v_sess)
    and pg_temp.state_of(format('select public.sms_settings_save(%L, ''{"provider":"mock"}'', ''keep'')', v_sess)) = '42501'
    and pg_temp.state_of(format('select public.reminder_log_add(%L, %L, ''copy'')', v_sess, v_a1)) = '42501'
    and pg_temp.state_of(format('select public.portal_settings_save(%L, ''{"school_code":"test-p"}'')', v_sess)) = '42501'
    and pg_temp.as_user(v_sess, 'select public.outstanding_list()::text') = 'ERROR:42501'
    and pg_temp.as_user(v_sess, 'select count(*)::text from public.students') = '0');

  -- 8. Parts switched off; session ends (expiry, logout, revoke-all, portal off).
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-p","show_dues":false}');
  perform pg_temp.ok('dues switched off: dues and receipts refused, results still shown',
    pg_temp.state_of(format('select public.portal_dues(%L)', v_tok_a)) = 'P0001:PORTAL_SECTION_OFF'
    and pg_temp.state_of(format('select public.portal_receipts(%L)', v_tok_a)) = 'P0001:PORTAL_SECTION_OFF'
    and (public.portal_me(v_tok_a) -> 'show' ->> 'dues')::boolean = false
    and jsonb_array_length(public.portal_results(v_tok_a, v_a1)) = 1);
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-p"}');
  update public.portal_sessions set expires_at = now() - interval '1 second' where token_hash = v_tok_b;
  perform pg_temp.ok('expired session refused', pg_temp.state_of(format('select public.portal_me(%L)', v_tok_b)) = '28000:PORTAL_SESSION');
  perform public.portal_settings_save(t_owner, '{"enabled":false,"school_code":"test-p"}');
  perform pg_temp.ok('portal switched off ends sessions', pg_temp.state_of(format('select public.portal_me(%L)', v_tok_a)) = '28000:PORTAL_SESSION');
  perform public.portal_settings_save(t_owner, '{"enabled":true,"school_code":"test-p"}');
  perform pg_temp.ok('manager cannot revoke sessions', pg_temp.state_of(format('select public.portal_revoke_all(%L)', t_manager)) = '42501');
  perform pg_temp.ok('Owner revokes every session', public.portal_revoke_all(t_owner) = 1
    and pg_temp.state_of(format('select public.portal_me(%L)', v_tok_a)) = '28000:PORTAL_SESSION');
  perform public.portal_otp_request('test-p', c_b, '10.0.0.7', pg_temp.h('666666'), 'code 666666', true);
  perform public.portal_otp_verify('test-p', c_b, pg_temp.h('666666'), pg_temp.h('token-b2'), '10.0.0.7', true);
  perform public.portal_logout(pg_temp.h('token-b2'));
  perform pg_temp.ok('logout ends the session', pg_temp.state_of(format('select public.portal_me(%L)', pg_temp.h('token-b2'))) = '28000:PORTAL_SESSION');

  -- 9. Lock after 10 wrong codes in an hour (requests too); audited without the phone.
  perform public.portal_otp_request('test-p', c_c, '10.0.0.8', pg_temp.h('777777'), 'code 777777', true);
  for i in 1..10 loop
    perform public.portal_otp_verify('test-p', c_c, pg_temp.h('bad' || i), pg_temp.h('t'), '10.0.1.' || i, true);
  end loop;
  perform pg_temp.ok('locked: verify and request rate limited, from any IP',
    public.portal_otp_verify('test-p', c_c, pg_temp.h('777777'), pg_temp.h('t'), '10.0.2.1', true) ->> 'status' = 'rate_limited'
    and public.portal_otp_request('test-p', c_c, '10.0.2.2', pg_temp.h('x'), 'x', true) = 'rate_limited');
  perform pg_temp.ok('lock audited with counts only',
    exists (select 1 from public.audit_logs where school_id = v_school and action = 'portal_login' and after ->> 'result' = 'locked'));
  v_j := pg_temp.as_user(t_owner, 'select public.portal_settings_get()::text')::jsonb;
  perform pg_temp.ok('Owner sees login and failure counts', (v_j ->> 'logins_today')::int = 3
    and (v_j ->> 'failures_today')::int >= 17 and v_j::text not like '%' || c_a || '%', v_j::text);

  -- 10. OTP text leaves the queue once sent or expired.
  v_n := (select count(*) from public.outbound_messages where school_id = v_school and purpose = 'otp');
  perform pg_temp.ok('OTP messages queued', v_n >= 5);
  v_j := public.sms_worker_claim(v_school, 1);
  v_t := public.sms_worker_result((v_j -> 'messages' -> 0 ->> 'id')::uuid, true, 'mock-x');
  perform pg_temp.ok('sent OTP: text replaced by the mask',
    (select body = public.sms_otp_mask() from public.outbound_messages where id = (v_j -> 'messages' -> 0 ->> 'id')::uuid));
  update public.outbound_messages set created_at = now() - interval '6 minutes' where school_id = v_school and purpose = 'otp' and status = 'queued';
  v_n := public.sms_otp_expire();
  perform pg_temp.ok('queued OTPs older than 5 minutes fail with the text removed', v_n >= 1
    and not exists (select 1 from public.outbound_messages where school_id = v_school and purpose = 'otp'
                    and body <> public.sms_otp_mask()));
  perform pg_temp.ok('other messages still cannot change their text',
    pg_temp.state_of(format('update public.outbound_messages set body = public.sms_otp_mask() where id = %L',
      (public.sms_test_enqueue(t_owner, '9801111001', 'idem-p-test-1', p_allow_mock => true) ->> 'id'))) = '42501');

  -- 11. Mock outbox (Owner only).
  perform public.sms_mock_outbox_add(v_school, c_a, 'SchoolFlow portal code: 123456');
  perform pg_temp.ok('mock outbox: Owner reads it, others refused, other school sees none',
    pg_temp.as_user(t_owner, 'select public.sms_mock_outbox_list()::text') like '%123456%'
    and pg_temp.as_user(t_manager, 'select public.sms_mock_outbox_list()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_q_owner, 'select public.sms_mock_outbox_list()::text') = '[]');

  -- 12. Grants.
  perform pg_temp.ok('portal tables: RLS on, school_id, no rights for anon or authenticated',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in
      ('portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox'))
    and (select count(*) = 5 from information_schema.columns where table_schema = 'public' and column_name = 'school_id'
         and table_name in ('portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public'
         and grantee in ('anon', 'authenticated')
         and table_name in ('portal_settings', 'portal_otps', 'portal_sessions', 'portal_login_attempts', 'sms_mock_outbox')));
  perform pg_temp.ok('portal functions: service role only',
    (select bool_and(not has_function_privilege('authenticated', p.oid, 'EXECUTE') and not has_function_privilege('anon', p.oid, 'EXECUTE'))
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'portal\_%' and p.proname <> 'portal_settings_get')
    and has_function_privilege('service_role', 'public.portal_me(text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.marksheet_core(uuid, uuid, uuid, uuid, integer, integer)', 'EXECUTE'));
end;
$$;

select count(*) || ' portal checks passed' as result from t_results;

rollback;
