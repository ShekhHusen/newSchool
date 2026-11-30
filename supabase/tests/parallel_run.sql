-- T7.6 parallel run (D-144) on fake data: the old software and SchoolFlow side by side.
-- A day with a student receipt, two journal receipts (cash and bank) and openings before it:
-- SchoolFlow's figures come from the ledger and the receipt tables (opening receipts not
-- counted); the Accountant enters the old software's figures; a bank figure off by Rs. 100
-- shows as "differs" until corrected; a day with nothing entered is "not entered", a day
-- with some figures "incomplete". Roles: Owner and Accountant enter; the Manager reads; the
-- Teacher and another school are refused. Own ids only ("Test School PR"). Rolled back.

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

-- One figure of a parallel_run_day() answer.
create function pg_temp.fig(p_day jsonb, p_key text, p_field text) returns text
language sql as $$
  select r ->> p_field from jsonb_array_elements(p_day -> 'rows') r where r ->> 'key' = p_key;
$$;

insert into auth.users (id, email) values
  ('fb000000-0000-0000-0000-000000000001', 'owner@pr.test'),
  ('fb000000-0000-0000-0000-000000000002', 'manager@pr.test'),
  ('fb000000-0000-0000-0000-000000000003', 'acct@pr.test'),
  ('fb000000-0000-0000-0000-000000000004', 'teacher@pr.test'),
  ('fb000000-0000-0000-0000-000000000006', 'owner@pq.test');
insert into public.schools (id, name) values
  ('fb111111-0000-0000-0000-000000000000', 'Test School PR'),
  ('fb222222-0000-0000-0000-000000000000', 'Test School PQ');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fb000000-0000-0000-0000-000000000001', 'fb111111-0000-0000-0000-000000000000', 'PR Owner', 'prowner'),
  ('fb000000-0000-0000-0000-000000000002', 'fb111111-0000-0000-0000-000000000000', 'PR Manager', 'prmanager'),
  ('fb000000-0000-0000-0000-000000000003', 'fb111111-0000-0000-0000-000000000000', 'PR Acct', 'pracct'),
  ('fb000000-0000-0000-0000-000000000004', 'fb111111-0000-0000-0000-000000000000', 'PR Teacher', 'prteacher'),
  ('fb000000-0000-0000-0000-000000000006', 'fb222222-0000-0000-0000-000000000000', 'PQ Owner', 'pqowner');
insert into public.user_roles (school_id, user_id, role) values
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000001', 'owner'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000002', 'manager'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000003', 'accountant'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000004', 'teacher'),
  ('fb222222-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000006', 'owner');

do $$
declare
  t_owner constant uuid := 'fb000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fb000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fb000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fb000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'fb000000-0000-0000-0000-000000000006';
  v_today date := public.kathmandu_today();
  v_bank uuid; v_head uuid; v_class uuid; v_student uuid; v_day jsonb; v_list jsonb; v_bank_key text;
begin
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"PR Fake Bank","bank_name":"Fake"}');
  v_bank_key := 'bank:' || v_bank;
  v_head := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"PR Donation","kind":"income"}');
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"PR Class 1","display_order":1}');
  v_student := public.student_save(t_owner, null, format('{"student_no":"PR-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Fake Pema"}', v_class)::jsonb);
  perform public.post_opening_balance(t_acct, 'cash', null, v_today - 30, 1000000, null, null, 'idem-pr-open-cash');
  perform public.post_opening_balance(t_acct, 'bank', v_bank, v_today - 30, 5000000, null, null, 'idem-pr-open-bank');
  perform public.post_opening_balance(t_acct, 'student', v_student, v_today - 30, 300000, null, null, 'idem-pr-open-s1');
  perform public.collect_payment(t_acct, v_student, v_today, 'cash', null, 150000, 0, null, null, null, null, null, null, null, 'idem-pr-pay-0001');
  perform public.post_journal_receipt(t_acct, v_today, 'Fake Donor', null, null, v_head, 100000, 'cash', null, null, null, 'idem-pr-jr-0001');
  perform public.post_journal_receipt(t_acct, v_today, 'Fake Trust', null, null, v_head, 200000, 'bank', v_bank, 'CHQ 9', null, 'idem-pr-jr-0002');

  -- 1. SchoolFlow's own figures.
  v_day := pg_temp.as_user(t_acct, format('select public.parallel_run_day(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('student receipts: 1 for Rs. 1,500 (the opening is not a receipt)',
    pg_temp.fig(v_day, 'student_receipts_count', 'new') = '1' and pg_temp.fig(v_day, 'student_receipts_total', 'new') = '150000', v_day::text);
  perform pg_temp.ok('journal receipts: 2 for Rs. 3,000',
    pg_temp.fig(v_day, 'journal_receipts_count', 'new') = '2' and pg_temp.fig(v_day, 'journal_receipts_total', 'new') = '300000');
  perform pg_temp.ok('cash at the end of the day = opening + student receipt + cash donation',
    pg_temp.fig(v_day, 'cash', 'new') = '1250000');
  perform pg_temp.ok('the bank = opening + cheque', pg_temp.fig(v_day, v_bank_key, 'new') = '5200000');
  perform pg_temp.ok('student dues = opening due - payment', pg_temp.fig(v_day, 'student_receivable', 'new') = '150000');
  perform pg_temp.ok('nothing entered yet: not entered, every figure missing (dues optional)',
    v_day ->> 'status' = 'not_entered' and pg_temp.fig(v_day, 'cash', 'status') = 'missing'
    and pg_temp.fig(v_day, 'student_receivable', 'status') = 'optional');

  -- 2. The Accountant enters the old software's figures; one bank figure is Rs. 100 off.
  perform public.parallel_run_set(t_acct, v_today, 'student_receipts_count', 1);
  perform public.parallel_run_set(t_acct, v_today, 'student_receipts_total', 150000);
  perform public.parallel_run_set(t_acct, v_today, 'journal_receipts_count', 2);
  perform public.parallel_run_set(t_acct, v_today, 'journal_receipts_total', 300000);
  perform public.parallel_run_set(t_acct, v_today, 'cash', 1250000);
  perform public.parallel_run_set(t_acct, v_today, v_bank_key, 5190000, 'Old book', '10.0.0.4');
  v_day := pg_temp.as_user(t_manager, format('select public.parallel_run_day(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('the Manager reads; the bank differs by Rs. 100 (10000 paisa), the rest match',
    v_day ->> 'status' = 'differs' and (v_day ->> 'differs')::int = 1 and (v_day ->> 'missing')::int = 0
    and pg_temp.fig(v_day, v_bank_key, 'difference') = '10000' and pg_temp.fig(v_day, v_bank_key, 'note') = 'Old book'
    and pg_temp.fig(v_day, 'cash', 'status') = 'match', v_day::text);
  perform public.parallel_run_set(t_owner, v_today, v_bank_key, 5200000, 'Cheque entered late in the old book');
  v_day := pg_temp.as_user(t_acct, format('select public.parallel_run_day(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('corrected by the Owner: the day matches (student dues optional)', v_day ->> 'status' = 'match', v_day::text);
  perform public.parallel_run_set(t_acct, v_today, 'student_receivable', 150000);
  v_day := pg_temp.as_user(t_acct, format('select public.parallel_run_day(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('month end: student dues entered and matching', pg_temp.fig(v_day, 'student_receivable', 'status') = 'match');

  -- 3. Other days and the list.
  perform public.parallel_run_set(t_acct, v_today - 2, 'cash', 1000000);
  v_list := pg_temp.as_user(t_acct, format('select public.parallel_run_days(%L, %L)::text', v_today - 2, v_today))::jsonb;
  perform pg_temp.ok('list: 3 days; match 1, not entered 1, incomplete 1',
    (v_list ->> 'total')::int = 3 and (v_list #>> '{counts,match}')::int = 1
    and (v_list #>> '{counts,not_entered}')::int = 1 and (v_list #>> '{counts,incomplete}')::int = 1, v_list::text);
  perform pg_temp.ok('list: newest first',
    (v_list #>> '{rows,0,day}')::date = v_today and (v_list #>> '{rows,2,day}')::date = v_today - 2);
  v_list := pg_temp.as_user(t_acct, format('select public.parallel_run_days(%L, %L, 1, 1)::text', v_today - 2, v_today))::jsonb;
  perform pg_temp.ok('list: server paging (page size 1, second row = yesterday, not entered)',
    jsonb_array_length(v_list -> 'rows') = 1 and (v_list #>> '{rows,0,day}')::date = v_today - 1
    and v_list #>> '{rows,0,status}' = 'not_entered' and (v_list ->> 'total')::int = 3);
  perform pg_temp.ok('list: at most 93 days',
    pg_temp.as_user(t_acct, format('select public.parallel_run_days(%L, %L)::text', v_today - 100, v_today)) = 'ERROR:22023');

  -- 4. Removing a figure, validation, roles.
  perform public.parallel_run_set(t_acct, v_today - 2, 'cash', null);
  perform pg_temp.ok('null removes the figure',
    not exists (select 1 from public.parallel_run_figures where day = v_today - 2 and key = 'cash'
                and school_id = 'fb111111-0000-0000-0000-000000000000'));
  perform pg_temp.ok('a future day, an unknown figure, a negative count and a long note are refused',
    pg_temp.state_of(format('select public.parallel_run_set(%L, %L, ''cash'', 1)', t_acct, v_today + 1)) = '22023'
    and pg_temp.state_of(format('select public.parallel_run_set(%L, %L, ''profit'', 1)', t_acct, v_today)) = '22023'
    and pg_temp.state_of(format('select public.parallel_run_set(%L, %L, ''student_receipts_count'', -1)', t_acct, v_today)) = '22023'
    and pg_temp.state_of(format('select public.parallel_run_set(%L, %L, ''cash'', 1, %L)', t_acct, v_today, repeat('x', 201))) = '22023');
  perform pg_temp.ok('Manager and Teacher cannot enter; another school cannot use this bank',
    pg_temp.state_of(format('select public.parallel_run_set(%L, %L, ''cash'', 1)', t_manager, v_today)) = '42501'
    and pg_temp.state_of(format('select public.parallel_run_set(%L, %L, ''cash'', 1)', t_teacher, v_today)) = '42501'
    and pg_temp.state_of(format('select public.parallel_run_set(%L, %L, %L, 1)', t_other, v_today, v_bank_key)) = 'P0002');
  perform pg_temp.ok('the Teacher cannot read; another school sees only its own (nothing entered)',
    pg_temp.as_user(t_teacher, format('select public.parallel_run_day(%L)::text', v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.parallel_run_days(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and (pg_temp.as_user(t_other, format('select public.parallel_run_day(%L)::text', v_today))::jsonb ->> 'status') = 'not_entered');
  perform pg_temp.ok('no direct table access for app users',
    pg_temp.as_user(t_owner, 'select count(*)::text from public.parallel_run_figures') = 'ERROR:42501');
  perform pg_temp.ok('parallel_run_set is service role only; the actuals helper is internal',
    not has_function_privilege('authenticated', 'public.parallel_run_set(uuid, date, text, bigint, text, text)', 'execute')
    and has_function_privilege('service_role', 'public.parallel_run_set(uuid, date, text, bigint, text, text)', 'execute')
    and not has_function_privilege('authenticated', 'public.parallel_run_actuals(uuid, date)', 'execute'));
  perform pg_temp.ok('every change audited with before and after',
    (select count(*) from public.audit_logs where table_name = 'parallel_run_figures'
       and school_id = 'fb111111-0000-0000-0000-000000000000') = 10
    and exists (select 1 from public.audit_logs where table_name = 'parallel_run_figures'
       and record_id = v_today::text || ' ' || v_bank_key and before ->> 'amount' = '5190000'
       and after ->> 'amount' = '5200000' and user_id = t_owner));
end;
$$;

select 'parallel_run: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
