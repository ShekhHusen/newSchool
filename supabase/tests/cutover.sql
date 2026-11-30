-- T7.3 cut-over rehearsal (D-141) on fake data: a school goes live on Baisakh 1 with its
-- openings as of the Chaitra end before (here the 2082 → 2083 change of year, which the BS
-- calendar already has). The accountant imports the openings, enters the old system's control
-- totals and the old last number of each series; cutover_readiness() must find a wrong
-- figure, a series that would repeat a number, a demo login, one Owner only, entries dated
-- between the cut-off and go-live, a go-live year missing from the calendar (Baisakh 2084
-- today) and a mid-year start — and say ready once all is right. Roles: Owner and Accountant;
-- Manager, Teacher, another school refused. Own ids only ("Test School C7"). Rolled back.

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
  return 'ok';
exception when others then
  return sqlstate;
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

-- The status of one check in the readiness answer.
create function pg_temp.check_of(p_ready jsonb, p_key text) returns text
language sql as $$
  select c ->> 'status' from jsonb_array_elements(p_ready -> 'checks') c where c ->> 'key' = p_key;
$$;

insert into auth.users (id, email) values
  ('fc000000-0000-0000-0000-000000000001', 'owner@c7.test'),
  ('fc000000-0000-0000-0000-000000000002', 'manager@c7.test'),
  ('fc000000-0000-0000-0000-000000000003', 'acct@c7.test'),
  ('fc000000-0000-0000-0000-000000000004', 'teacher@c7.test'),
  ('fc000000-0000-0000-0000-000000000005', 'owner2@c7.test'),
  ('fc000000-0000-0000-0000-000000000006', 'owner@y8.test');
insert into public.schools (id, name) values
  ('fc111111-0000-0000-0000-000000000000', 'Test School C7'),
  ('fc222222-0000-0000-0000-000000000000', 'Test School Y8');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fc000000-0000-0000-0000-000000000001', 'fc111111-0000-0000-0000-000000000000', 'C7 Owner', 'c7owner'),
  ('fc000000-0000-0000-0000-000000000002', 'fc111111-0000-0000-0000-000000000000', 'C7 Manager', 'c7manager'),
  ('fc000000-0000-0000-0000-000000000003', 'fc111111-0000-0000-0000-000000000000', 'C7 Acct', 'c7acct'),
  ('fc000000-0000-0000-0000-000000000004', 'fc111111-0000-0000-0000-000000000000', 'C7 Teacher', 'c7teacher'),
  ('fc000000-0000-0000-0000-000000000006', 'fc222222-0000-0000-0000-000000000000', 'Y8 Owner', 'y8owner');
insert into public.user_roles (school_id, user_id, role) values
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000001', 'owner'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000002', 'manager'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000003', 'accountant'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000004', 'teacher'),
  ('fc222222-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000006', 'owner');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on) values
  ('fc333333-0000-0000-0000-000000000001', 'fc111111-0000-0000-0000-000000000000', 'C7-E1', 'Fake Cook', 'permanent', 'Cook', '2020-01-01');

do $$
declare
  t_owner constant uuid := 'fc000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fc000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fc000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fc000000-0000-0000-0000-000000000004';
  t_owner2 constant uuid := 'fc000000-0000-0000-0000-000000000005';
  t_other constant uuid := 'fc000000-0000-0000-0000-000000000006';
  v_school constant uuid := 'fc111111-0000-0000-0000-000000000000';
  v_cut date := (select end_date from public.bs_years where bs_year = 2082);
  v_live date := (select start_date from public.bs_years where bs_year = 2083);
  v_last date := (select max(end_date) from public.bs_years where month_days is not null);
  v_class uuid; v_bank uuid; v_sup uuid; v_item uuid; v_series uuid; v_res jsonb; v_ready jsonb; v_rows jsonb;
begin
  perform pg_temp.ok('the rehearsal years are in the calendar', v_cut is not null and v_live = v_cut + 1);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"C7 Class 5","display_order":5}');
  perform public.student_save(t_owner, null, format('{"student_no":"C7-1","joined_on":"2024-04-13","class_id":"%s","full_name":"Fake Aarav"}', v_class)::jsonb);
  perform public.student_save(t_owner, null, format('{"student_no":"C7-2","joined_on":"2024-04-13","class_id":"%s","full_name":"Fake Bina"}', v_class)::jsonb);
  perform public.student_save(t_owner, null, format('{"student_no":"C7-3","joined_on":"2024-04-13","class_id":"%s","full_name":"Fake Chetan"}', v_class)::jsonb);
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"C7 Fake Bank","bank_name":"Fake Bank Ltd"}');
  v_sup := public.supplier_save(t_acct, null, '{"name":"C7 Fake Books"}');
  v_item := public.item_save(t_acct, null, '{"name":"C7 Fake Tie","category":"Uniform"}');
  v_series := public.number_series_save(t_acct, null, '{"document_type":"student_receipt","kind":"alphanumeric",
    "prefix":"SR-","body_length":5,"start_no":1,"restart_each_year":false}');

  -- 1. Roles.
  perform pg_temp.ok('manager and teacher cannot set the cut-over; another school''s owner sets only its own',
    pg_temp.state_of(format('select public.cutover_save(%L, %L, %L)', t_manager, v_cut, v_live)) = '42501'
    and pg_temp.state_of(format('select public.cutover_control_set(%L, ''cash'', 1)', t_teacher)) = '42501'
    and pg_temp.state_of(format('select public.cutover_control_set(%L, %L, 1)', t_other, 'bank:' || v_bank)) = 'P0002');
  perform pg_temp.ok('readiness: manager and teacher refused; not configured says so',
    pg_temp.as_user(t_manager, 'select public.cutover_readiness()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.cutover_readiness()::text') = 'ERROR:42501'
    and not (pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb ->> 'configured')::boolean);
  perform pg_temp.ok('bad dates and unknown figures refused',
    pg_temp.state_of(format('select public.cutover_save(%L, %L, %L)', t_acct, v_live, v_cut)) = '22023'
    and pg_temp.state_of(format('select public.cutover_control_set(%L, ''profit'', 1)', t_acct)) = '22023');

  -- 2. The cut-over: dates, openings import as of the cut-off.
  perform public.cutover_save(t_acct, v_cut, v_live);
  v_rows := jsonb_build_array(
    jsonb_build_object('row', 2, 'party_type', 'cash', 'key', '', 'as_of', v_cut, 'amount_paisa', 2500000),
    jsonb_build_object('row', 3, 'party_type', 'bank', 'key', 'c7 fake bank', 'as_of', v_cut, 'amount_paisa', 10000000),
    jsonb_build_object('row', 4, 'party_type', 'student', 'key', 'C7-1', 'as_of', v_cut, 'amount_paisa', 120000),
    jsonb_build_object('row', 5, 'party_type', 'student', 'key', 'C7-2', 'as_of', v_cut, 'amount_paisa', 340000),
    jsonb_build_object('row', 6, 'party_type', 'student', 'key', 'C7-3', 'as_of', v_cut, 'amount_paisa', -50000),
    jsonb_build_object('row', 7, 'party_type', 'supplier', 'key', 'C7 Fake Books', 'as_of', v_cut, 'amount_paisa', 300000),
    jsonb_build_object('row', 8, 'party_type', 'employee', 'key', 'C7-E1', 'as_of', v_cut, 'amount_paisa', 80000),
    jsonb_build_object('row', 9, 'party_type', 'stock', 'key', 'C7 Fake Tie', 'as_of', v_cut, 'quantity', 10, 'rate_paisa', 10000));
  v_res := public.opening_import(t_acct, v_rows, false);
  perform pg_temp.ok('openings imported as of the cut-off', (v_res ->> 'posted')::int = 8, v_res::text);
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('before the control totals: dates, calendar, openings, trial balance ok; figures warn',
    pg_temp.check_of(v_ready, 'dates') = 'ok' and pg_temp.check_of(v_ready, 'calendar') = 'ok'
    and pg_temp.check_of(v_ready, 'openings') = 'ok' and pg_temp.check_of(v_ready, 'trial_balance') = 'ok'
    and pg_temp.check_of(v_ready, 'between') = 'ok' and pg_temp.check_of(v_ready, 'reconciliation') = 'ok'
    and pg_temp.check_of(v_ready, 'student_receivable') = 'warn' and pg_temp.check_of(v_ready, 'series:student_receipt') = 'warn'
    and pg_temp.check_of(v_ready, 'owners') = 'fail' and pg_temp.check_of(v_ready, 'demo_users') = 'ok', v_ready::text);

  -- 3. The accountant's figures from the old system; one is wrong by one rupee.
  perform public.cutover_control_set(t_acct, 'student_receivable', 410100, 'Old system: dues 4,600 less advance 500 (typo)');
  perform public.cutover_control_set(t_acct, 'cash', 2500000);
  perform public.cutover_control_set(t_acct, 'bank:' || v_bank, 10000000);
  perform public.cutover_control_set(t_acct, 'supplier_payable', 300000);
  perform public.cutover_control_set(t_acct, 'employee_advances', 80000);
  perform public.cutover_control_set(t_acct, 'inventory', 100000);
  perform public.cutover_control_set(t_acct, 'series:student_receipt', 1500);
  v_ready := pg_temp.as_user(t_owner, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('a figure off by one rupee fails with the difference; the others match',
    pg_temp.check_of(v_ready, 'student_receivable') = 'fail'
    and exists (select 1 from jsonb_array_elements(v_ready -> 'checks') c where c ->> 'key' = 'student_receivable'
                and (c ->> 'expected')::bigint = 410100 and (c ->> 'actual')::bigint = 410000 and c ->> 'detail' like '%-100 paisa%')
    and pg_temp.check_of(v_ready, 'cash') = 'ok' and pg_temp.check_of(v_ready, 'bank:' || v_bank) = 'ok'
    and pg_temp.check_of(v_ready, 'supplier_payable') = 'ok' and pg_temp.check_of(v_ready, 'employee_advances') = 'ok'
    and pg_temp.check_of(v_ready, 'inventory') = 'ok' and not (v_ready ->> 'ok')::boolean, v_ready::text);
  perform pg_temp.ok('a series that would repeat the old numbers fails',
    pg_temp.check_of(v_ready, 'series:student_receipt') = 'fail');
  perform public.cutover_control_set(t_acct, 'student_receivable', 410000, 'Corrected after checking the old ledger');
  perform public.number_series_save(t_acct, v_series, '{"start_no":1501}');

  -- 4. Demo data and a single Owner are caught.
  insert into auth.users (id, email) values ('fc000000-0000-0000-0000-000000000009', 'c7.fake.teacher@demo.school');
  insert into public.profiles (user_id, school_id, full_name, username, email)
  values ('fc000000-0000-0000-0000-000000000009', v_school, 'Demo Teacher', 'c7demo', 'c7.fake.teacher@demo.school');
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('a demo login fails; the corrected figure and the raised series pass',
    pg_temp.check_of(v_ready, 'demo_users') = 'fail' and pg_temp.check_of(v_ready, 'student_receivable') = 'ok'
    and pg_temp.check_of(v_ready, 'series:student_receipt') = 'ok', v_ready::text);
  delete from public.profiles where user_id = 'fc000000-0000-0000-0000-000000000009';
  insert into public.profiles (user_id, school_id, full_name, username)
  values (t_owner2, v_school, 'C7 Second Owner', 'c7owner2');
  insert into public.user_roles (school_id, user_id, role) values (v_school, t_owner2, 'owner');

  -- 5. Ready: every check ok, nothing failing.
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('READY: no check fails or warns',
    (v_ready ->> 'ok')::boolean and (v_ready -> 'counts' ->> 'fail')::int = 0 and (v_ready -> 'counts' ->> 'warn')::int = 0, v_ready::text);

  -- 6. Wrong set-ups are caught.
  perform public.cutover_save(t_acct, v_cut - 5, v_cut - 4);
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('openings dated after the cut-off fail; a go-live that is not Baisakh 1 warns (mid-year)',
    pg_temp.check_of(v_ready, 'openings') = 'fail' and pg_temp.check_of(v_ready, 'dates') = 'warn', v_ready::text);
  perform public.cutover_save(t_acct, v_cut - 10, v_cut + 1);
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('a go-live that is not the day after the cut-off fails; entries in between fail',
    pg_temp.check_of(v_ready, 'dates') = 'fail' and pg_temp.check_of(v_ready, 'between') = 'fail', v_ready::text);
  perform public.cutover_save(t_acct, v_last, v_last + 1);
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('go-live after the last BS year in the calendar fails with the year to add',
    pg_temp.check_of(v_ready, 'calendar') = 'fail'
    and exists (select 1 from jsonb_array_elements(v_ready -> 'checks') c where c ->> 'key' = 'calendar' and c ->> 'detail' like '%Chaitra%'), v_ready::text);

  -- 7. Audit, other school, grants.
  perform pg_temp.ok('settings and figures are audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'cutover_settings') = 4
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'cutover_control_totals') = 8);
  perform pg_temp.ok('another school sees nothing of this cut-over',
    not (pg_temp.as_user(t_other, 'select public.cutover_readiness()::text')::jsonb ->> 'configured')::boolean
    and pg_temp.as_user(t_other, format('select count(*)::text from public.cutover_control_totals where school_id = %L', v_school)) = '0'
    and pg_temp.as_user(t_manager, 'select count(*)::text from public.cutover_control_totals') = '0');
  perform pg_temp.ok('grants: writes service role only, readiness authenticated only, helper closed',
    not has_function_privilege('authenticated', 'public.cutover_save(uuid, date, date, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.cutover_control_set(uuid, text, bigint, text, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.cutover_control_set(uuid, text, bigint, text, text)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.cutover_readiness()', 'EXECUTE')
    and not has_function_privilege('anon', 'public.cutover_readiness()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.cutover_check(text, text, text, text, bigint, bigint)', 'EXECUTE')
    and not exists (select 1 from information_schema.role_table_grants where table_name in ('cutover_settings', 'cutover_control_totals')
         and ((grantee = 'authenticated' and privilege_type <> 'SELECT') or grantee = 'anon')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
