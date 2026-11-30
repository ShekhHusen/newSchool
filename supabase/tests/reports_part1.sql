-- T4.4a checks (D-125): each report reconciles on fake data — receipt / payment / sales /
-- purchase registers = the Day Book of the same range; Day Book cash and banks = ledger;
-- student ledger closing = due in outstanding = Student Receivable; employee ledger closing =
-- advances − salary payable, salary payable = the account; monthly report = registers; rights
-- (Teacher, other school), export audit, grants. Own ids only ("Test School P"). Rolled back.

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
  ('f7000000-0000-0000-0000-000000000001', 'owner@p.test'),
  ('f7000000-0000-0000-0000-000000000002', 'manager@p.test'),
  ('f7000000-0000-0000-0000-000000000003', 'acct@p.test'),
  ('f7000000-0000-0000-0000-000000000004', 'teacher@p.test'),
  ('f7000000-0000-0000-0000-000000000005', 'owner@o.test');
insert into public.schools (id, name) values
  ('f7111111-0000-0000-0000-000000000000', 'Test School P'),
  ('f7222222-0000-0000-0000-000000000000', 'Test School O');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on) values
  ('f7333333-0000-0000-0000-000000000001', 'f7111111-0000-0000-0000-000000000000', 'P-E1', 'Pay Teacher', 'permanent', 'Teacher', '2020-01-01');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f7000000-0000-0000-0000-000000000001', 'f7111111-0000-0000-0000-000000000000', 'P Owner', 'powner'),
  ('f7000000-0000-0000-0000-000000000002', 'f7111111-0000-0000-0000-000000000000', 'P Manager', 'pmanager'),
  ('f7000000-0000-0000-0000-000000000003', 'f7111111-0000-0000-0000-000000000000', 'P Acct', 'pacct'),
  ('f7000000-0000-0000-0000-000000000004', 'f7111111-0000-0000-0000-000000000000', 'P Teacher', 'pteacher'),
  ('f7000000-0000-0000-0000-000000000005', 'f7222222-0000-0000-0000-000000000000', 'O Owner', 'oowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000001', 'owner'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000002', 'manager'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000003', 'accountant'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000004', 'teacher'),
  ('f7222222-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'f7000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f7000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f7000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f7000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'f7000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'f7111111-0000-0000-0000-000000000000';
  v_emp constant uuid := 'f7333333-0000-0000-0000-000000000001';
  v_today date := public.kathmandu_today();
  v_bs record; v_from date; v_to date; v_d date; v_s date; v_e date; v_n integer;
  v_year uuid; v_class uuid; v_c2 uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid; v_tuition uuid; v_bank uuid;
  v_donation uuid; v_power uuid; v_sup uuid; v_tie uuid; v_var uuid; v_struct uuid; v_run uuid; v_pu jsonb;
  v_r jsonb; v_db jsonb; v_day jsonb; v_args text; v_pm record;
  v_sum_sr bigint := 0; v_sum_jr bigint := 0; v_sum_pay bigint := 0; v_sum_sale bigint := 0; v_sum_pu bigint := 0;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_from := v_bs.start_date - 3;  -- a range that starts in the month before
  v_to := v_today;
  v_args := format('%L::date, %L::date', v_from, v_to);

  -- Fake school money: openings, dues, receipts (one reversed), journal receipt, voucher,
  -- credit purchase, supplier payment, sales (cash and on account), salary and an advance.
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"P Class 1","display_order":1}');
  v_c2 := public.academic_save(t_owner, 'classes', null, '{"name":"P Class 2","display_order":2}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"P-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Rep One"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"P-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Rep Two"}', v_class)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"P-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Rep Three"}', v_c2)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"P Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_c2, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"P Bank","bank_name":"P"}');
  v_donation := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"P Donation","kind":"income"}');
  v_power := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"P Power","kind":"expense"}');
  v_sup := public.supplier_save(t_acct, null, '{"name":"P Uniforms"}');
  v_tie := public.item_save(t_acct, null, '{"name":"P Tie","category":"Uniform","sale_price_paisa":15000}');
  v_var := (select id from public.item_variants where item_id = v_tie);

  perform public.post_opening_balance(t_acct, 'cash', null, v_from - 10, 5000000, null, null, 'idem-p-open-cash');
  perform public.post_opening_balance(t_acct, 'bank', v_bank, v_from - 10, 2000000, null, null, 'idem-p-open-bank');
  perform public.post_opening_balance(t_acct, 'student', v_s1, v_from - 10, 200000, null, null, 'idem-p-open-s1');
  perform public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class, v_c2], v_bs.start_date + 9, '{}', null, 'idem-p-dues');
  perform public.collect_payment(t_acct, v_s1, v_today, 'cash', null, 300000, 0, null, null, null, null, null, null, null, 'idem-p-pay-0001');
  perform public.collect_payment(t_acct, v_s2, v_today, 'bank', v_bank, 500000, 0, null, null, null, null, null, null, null, 'idem-p-pay-0002');
  perform public.collect_payment(t_acct, v_s3, v_today, 'cash', null, 100000, 0, null, null, null, null, null, null, null, 'idem-p-pay-0003');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.payments where idempotency_key = 'idem-p-pay-0003'), 'Wrong student');
  perform public.post_journal_receipt(t_acct, v_today, 'P Donor', null, null, v_donation, 1000000, 'cash', null, null, null, 'idem-p-jr-0001');
  perform public.post_voucher(t_acct, v_today, 'expense', 'NEA', v_power, 250000, 'cash', null, null, null, null, null, 'idem-p-pv-0001');
  v_pu := public.post_purchase(t_acct, v_sup, v_today, 'PU-9', jsonb_build_array(
    jsonb_build_object('description', 'Ties', 'quantity', 20, 'rate_paisa', 15000, 'variant_id', v_var)), 0, 0, null, 'idem-p-pu-0001');
  perform public.post_supplier_payment(t_acct, v_sup, v_today, 200000, 0, 'bank', v_bank, null, null,
    jsonb_build_array(jsonb_build_object('purchase_id', v_pu ->> 'id', 'amount_paisa', 200000)), 'idem-p-sp-0001');
  perform public.post_sale(t_acct, v_today, 'other', null, 'Visitor', 'cash', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_var, 'quantity', 3, 'rate_paisa', 15000)), 0, null, 'idem-p-sl-0001');
  perform public.post_sale(t_acct, v_today, 'student', v_s2, null, 'on_account', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_var, 'quantity', 2, 'rate_paisa', 15000)), 0, null, 'idem-p-sl-0002');

  -- Salary: the run of the month before last, verified (Rs. 30,000 payable), then an advance
  -- of Rs. 5,000 today. That month is over (a run of a month not yet over cannot be
  -- verified) and lies wholly before v_from, so its attendance is outside the reports
  -- below; in Baisakh it is Phalgun of last BS year.
  select b.bs_year, m.n::smallint as month into v_pm
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where mb.end_date < v_from
  order by mb.end_date desc limit 1;
  select start_date, end_date into v_s, v_e from public.bs_month_bounds(v_pm.bs_year, v_pm.month);
  v_n := v_e - v_s + 1;
  for v_d in select d::date from generate_series(v_s, v_e, interval '1 day') d loop
    perform public.employee_attendance_fill(t_acct, v_d);
  end loop;
  v_struct := public.salary_structure_save(t_acct, v_emp, v_s, 3000000, '[]', false, false, 0, null);
  v_run := public.save_salary_draft(t_acct, v_pm.bs_year, v_pm.month, 'bs_month_days', false, now(), jsonb_build_array(
    jsonb_build_object('employee_id', v_emp, 'structure_id', v_struct, 'pay_basis', 'monthly', 'basis_days', v_n,
      'payable_days', v_n, 'unmarked_days', 0, 'basic_paisa', 3000000, 'gross_paisa', 3000000, 'earned_paisa', 3000000,
      'onetime_earnings_paisa', 0, 'employee_statutory_paisa', 0, 'tax_paisa', 0, 'employer_statutory_paisa', 0,
      'fixed_deductions_paisa', 0, 'onetime_deductions_paisa', 0, 'advance_recovery_paisa', 0, 'net_paisa', 3000000)));
  perform public.verify_salary_run(t_acct, v_run);
  perform public.give_advance(t_acct, v_emp, v_today, 500000, 100000, null, null, 'cash', null, null, null, 'idem-p-adv-0001');

  -- 1. Employee ledger closing = advances − salary payable; salary payable = the account.
  v_r := pg_temp.as_user(t_acct, format('select public.report_employee_ledger(%s, %L)::text', v_args,
    jsonb_build_object('employeeId', v_emp)))::jsonb;
  perform pg_temp.ok('employee ledger: salary payable = Salary Payable account (Rs. 30,000)',
    (v_r #>> '{totals,salary_payable_paisa}')::bigint = 3000000
    and (v_r #>> '{totals,salary_payable_paisa}')::bigint
        = -public.account_balance_on(public.system_account(v_school, 'salary_payable'), v_to), v_r::text);
  perform pg_temp.ok('employee ledger closing = advances − salary payable',
    (v_r #>> '{totals,closing_paisa}')::bigint = 500000 - 3000000
    and (v_r #>> '{totals,advances_paisa}')::bigint
        = public.account_balance_on(public.system_account(v_school, 'employee_advances'), v_to), v_r::text);
  perform public.pay_salary_all(t_acct, v_run, v_today, 'cash', null, null, 'idem-p-sal-0001', null);
  v_r := pg_temp.as_user(t_acct, format('select public.report_employee_ledger(%s, %L)::text', v_args,
    jsonb_build_object('employeeId', v_emp)))::jsonb;
  perform pg_temp.ok('after salary payment: payable 0 = account, closing = advance',
    (v_r #>> '{totals,salary_payable_paisa}')::bigint = 0
    and public.account_balance_on(public.system_account(v_school, 'salary_payable'), v_to) = 0
    and (v_r #>> '{totals,closing_paisa}')::bigint = 500000, v_r::text);
  perform pg_temp.ok('employee ledger needs an employee of the school',
    pg_temp.as_user(t_acct, format('select public.report_employee_ledger(%s)::text', v_args)) = 'ERROR:P0002');

  -- 2. Registers = Day Book for the same range (each day's day_book() summed).
  for v_d in select d::date from generate_series(v_from, v_to, interval '1 day') d loop
    v_day := pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_d))::jsonb;
    v_sum_sr := v_sum_sr + (v_day #>> '{student_receipts,total_paisa}')::bigint;
    v_sum_jr := v_sum_jr + (v_day #>> '{journal_receipts,total_paisa}')::bigint;
    v_sum_pay := v_sum_pay + (v_day #>> '{vouchers,total_paisa}')::bigint + (v_day #>> '{supplier_payments,total_paisa}')::bigint;
    v_sum_sale := v_sum_sale + (v_day #>> '{sales,total_paisa}')::bigint;
    v_sum_pu := v_sum_pu + (v_day #>> '{purchases,total_paisa}')::bigint;
  end loop;
  v_db := pg_temp.as_user(t_manager, format('select public.report_day_book(%s)::text', v_args))::jsonb;
  v_r := pg_temp.as_user(t_acct, format('select public.report_receipt_register(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('receipt register total = Day Book receipts (Rs. 8,000; reversed left out)',
    (v_r #>> '{totals,amount_paisa}')::bigint = 800000 and v_sum_sr = 800000
    and (v_db #>> '{totals,student_receipts_paisa}')::bigint = 800000
    and (v_r ->> 'total')::int = 3 and (v_r #>> '{totals,reversed}')::int = 1 and (v_r #>> '{totals,students}')::int = 2, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_payment_register(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('payment register total = Day Book expenses and payments',
    (v_r #>> '{totals,amount_paisa}')::bigint = v_sum_pay
    and v_sum_pay = 250000 + 200000 + 3000000 + 500000
    and (v_db #>> '{totals,payments_paisa}')::bigint = v_sum_pay, v_r::text || ' ' || v_sum_pay);
  v_r := pg_temp.as_user(t_acct, format('select public.report_sales_register(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('sales register total = Day Book sales (with on account)',
    (v_r #>> '{totals,amount_paisa}')::bigint = v_sum_sale and v_sum_sale = 75000
    and (v_r #>> '{totals,on_account_paisa}')::bigint = 30000
    and (v_db #>> '{totals,sales_on_account_paisa}')::bigint = 30000, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_purchase_register(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('purchase register total = Day Book purchases',
    (v_r #>> '{totals,amount_paisa}')::bigint = v_sum_pu and v_sum_pu = 300000
    and (v_db #>> '{totals,purchases_paisa}')::bigint = 300000, v_r::text);
  perform pg_temp.ok('Day Book journal receipts = the daily Day Books',
    (v_db #>> '{totals,journal_receipts_paisa}')::bigint = v_sum_jr and v_sum_jr = 1000000, v_db::text);
  perform pg_temp.ok('Day Book cash opening and closing = Cash in Hand ledger',
    (v_db #>> '{totals,cash_opening_paisa}')::bigint = public.account_balance_on(public.system_account(v_school, 'cash'), v_from - 1)
    and (v_db #>> '{totals,cash_closing_paisa}')::bigint = public.account_balance_on(public.system_account(v_school, 'cash'), v_to)
    and (v_db #>> '{totals,cash_closing_paisa}')::bigint
        = 5000000 + 300000 + 1000000 + 45000 - 250000 - 3000000 - 500000, v_db::text);
  perform pg_temp.ok('Day Book bank closing = bank ledger',
    (select (b ->> 'closing_paisa')::bigint = 2000000 + 500000 - 200000 from jsonb_array_elements(v_db #> '{meta,banks}') b
     where b ->> 'name' = 'P Bank'), v_db::text);
  perform pg_temp.ok('Day Book lists every document, paged',
    (v_db ->> 'total')::int = 3 + 1 + 4 + 2 + 1
    and jsonb_array_length((pg_temp.as_user(t_acct, format('select public.report_day_book(%s, ''{}'', 2, 0)::text', v_args))::jsonb) -> 'rows') = 2);
  v_r := pg_temp.as_user(t_acct, format('select public.report_day_book(%s, ''{"section":"payment"}'')::text', v_args))::jsonb;
  perform pg_temp.ok('Day Book section filter keeps the totals of the whole day book',
    (v_r ->> 'total')::int = 4 and (v_r #>> '{totals,student_receipts_paisa}')::bigint = 800000, v_r::text);

  -- 3. Student ledger closing = due in the outstanding report; outstanding = Student Receivable.
  v_r := pg_temp.as_user(t_acct, format('select public.report_outstanding(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('outstanding total = Student Receivable account',
    (v_r #>> '{totals,due_paisa}')::bigint = public.account_balance_on(public.system_account(v_school, 'student_receivable'), v_to)
    and (v_r ->> 'total')::int = 3, v_r::text);
  perform pg_temp.ok('student ledger closing = student due in outstanding (each student)',
    not exists (select 1 from jsonb_array_elements(v_r -> 'rows') o
      where (o ->> 'due_paisa')::bigint <> (pg_temp.as_user(t_acct, format('select public.report_student_ledger(%s, %L)::text',
        v_args, jsonb_build_object('studentId', o ->> 'id')))::jsonb #>> '{totals,closing_paisa}')::bigint)
    and (select (o ->> 'due_paisa')::bigint = 200000 + 500000 - 300000 from jsonb_array_elements(v_r -> 'rows') o
         where o ->> 'id' = v_s1::text)
    and (select (o ->> 'due_paisa')::bigint = 30000 from jsonb_array_elements(v_r -> 'rows') o where o ->> 'id' = v_s2::text), v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_outstanding(%L::date, %L::date)::text', v_from, v_from - 1 + 1))::jsonb;
  perform pg_temp.ok('outstanding as of an earlier date uses only lines up to then',
    (v_r #>> '{totals,due_paisa}')::bigint = public.account_balance_on(public.system_account(v_school, 'student_receivable'), v_from), v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_outstanding(%s, %L)::text', v_args, jsonb_build_object('classId', v_c2)))::jsonb;
  perform pg_temp.ok('outstanding class filter', (v_r ->> 'total')::int = 1 and v_r -> 'rows' -> 0 ->> 'id' = v_s3::text, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_student_ledger(%s, %L)::text', v_args, jsonb_build_object('studentId', v_s3)))::jsonb;
  perform pg_temp.ok('student ledger: opening, debits, credits, closing add up',
    (v_r #>> '{totals,opening_paisa}')::bigint + (v_r #>> '{totals,debit_paisa}')::bigint - (v_r #>> '{totals,credit_paisa}')::bigint
      = (v_r #>> '{totals,closing_paisa}')::bigint and (v_r #>> '{totals,closing_paisa}')::bigint = 500000
    and v_r #>> '{meta,student_no}' = 'P-3', v_r::text);

  -- 4. Filters, paging, monthly report.
  v_r := pg_temp.as_user(t_acct, format('select public.report_receipt_register(%s, ''{"method":"bank"}'')::text', v_args))::jsonb;
  perform pg_temp.ok('register method filter', (v_r ->> 'total')::int = 1 and (v_r #>> '{totals,amount_paisa}')::bigint = 500000, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_receipt_register(%s, %L)::text', v_args, jsonb_build_object('classId', v_c2)))::jsonb;
  perform pg_temp.ok('register class filter', (v_r ->> 'total')::int = 1 and (v_r #>> '{totals,amount_paisa}')::bigint = 0, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_payment_register(%s, ''{"kind":"salary"}'')::text', v_args))::jsonb;
  perform pg_temp.ok('payment register kind filter', (v_r #>> '{totals,amount_paisa}')::bigint = 3000000, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_payment_register(%s, ''{"q":"nea"}'', 1, 0)::text', v_args))::jsonb;
  perform pg_temp.ok('register search and page', (v_r ->> 'total')::int = 1 and jsonb_array_length(v_r -> 'rows') = 1, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_receipt_register(%s, ''{}'', 1, 1)::text', v_args))::jsonb;
  perform pg_temp.ok('paged register keeps the whole-filter totals',
    jsonb_array_length(v_r -> 'rows') = 1 and (v_r #>> '{totals,amount_paisa}')::bigint = 800000, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_monthly_report(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('monthly report: two BS months, totals = registers',
    (v_r ->> 'total')::int = 2 and (v_r #>> '{totals,fee_collected_paisa}')::bigint = 800000
    and (v_r #>> '{totals,payments_paisa}')::bigint = v_sum_pay and (v_r #>> '{totals,sales_paisa}')::bigint = 75000
    and (v_r #>> '{totals,purchases_paisa}')::bigint = 300000 and (v_r #>> '{totals,other_receipts_paisa}')::bigint = 1000000
    and (v_r #>> '{totals,dues_billed_paisa}')::bigint = 1500000
    and (v_r #>> '{totals,net_cash_flow_paisa}')::bigint = 800000 + 1000000 - v_sum_pay, v_r::text);

  -- 5. Rights and input.
  perform pg_temp.ok('teacher gets 42501 from every money report',
    pg_temp.as_user(t_teacher, format('select public.report_day_book(%s)::text', v_args)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_receipt_register(%s)::text', v_args)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_outstanding(%s)::text', v_args)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_monthly_report(%s)::text', v_args)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_student_ledger(%s, %L)::text', v_args, jsonb_build_object('studentId', v_s1))) = 'ERROR:42501');
  perform pg_temp.ok('manager and owner read the reports',
    (pg_temp.as_user(t_manager, format('select public.report_sales_register(%s)::text', v_args))::jsonb ->> 'total')::int = 2
    and (pg_temp.as_user(t_owner, format('select public.report_purchase_register(%s)::text', v_args))::jsonb ->> 'total')::int = 1);
  perform pg_temp.ok('another school sees none of this school''s money',
    (pg_temp.as_user(t_other, format('select public.report_day_book(%s)::text', v_args))::jsonb ->> 'total')::int = 0
    and pg_temp.as_user(t_other, format('select public.report_student_ledger(%s, %L)::text', v_args, jsonb_build_object('studentId', v_s1))) = 'ERROR:P0002'
    and pg_temp.as_user(t_other, format('select public.report_employee_ledger(%s, %L)::text', v_args, jsonb_build_object('employeeId', v_emp))) = 'ERROR:P0002');
  perform pg_temp.ok('a reversed range is refused',
    pg_temp.as_user(t_acct, format('select public.report_day_book(%L::date, %L::date)::text', v_to, v_from)) = 'ERROR:22023');
  perform pg_temp.ok('a bad filter id is refused',
    pg_temp.as_user(t_acct, format('select public.report_outstanding(%s, ''{"classId":"x"}'')::text', v_args)) = 'ERROR:22023');
  perform pg_temp.ok('attendance reports: teacher only own classes; office reads',
    pg_temp.as_user(t_teacher, format('select public.report_attendance(%s, %L)::text', v_args, jsonb_build_object('classId', v_class))) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_attendance(%s, ''{"kind":"employee"}'')::text', v_args)) = 'ERROR:42501'
    and (pg_temp.as_user(t_teacher, format('select public.report_class_attendance(%s)::text', v_args))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_user(t_acct, format('select public.report_attendance(%s, ''{"kind":"employee"}'')::text', v_args))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_user(t_acct, format('select public.report_class_attendance(%s)::text', v_args))::jsonb ->> 'total')::int = 0);

  -- 6. CSV export audit.
  perform public.report_export_log(t_acct, 'day-book', jsonb_build_object('from', v_from, 'to', v_to), 1, 11, '198.51.100.50');
  perform pg_temp.ok('export audited: who, report, filter, part',
    (select count(*) = 1 from public.audit_logs where school_id = v_school and action = 'export' and table_name = 'reports'
       and record_id = 'day-book' and user_id = t_acct and (after ->> 'part')::int = 1 and (after #>> '{filter,from}')::date = v_from));
  perform pg_temp.ok('teacher cannot export a money report',
    pg_temp.state_of(format('select public.report_export_log(%L, ''day-book'', ''{}'', 1, 0)', t_teacher)) = '42501');
  perform public.report_export_log(t_teacher, 'attendance', '{}', 1, 0);
  perform pg_temp.ok('teacher may export an attendance report (own classes)',
    exists (select 1 from public.audit_logs where user_id = t_teacher and record_id = 'attendance' and action = 'export'));
  perform pg_temp.ok('unknown report refused',
    pg_temp.state_of(format('select public.report_export_log(%L, ''salaries'', ''{}'', 1, 0)', t_owner)) = '22023');

  -- 7. Grants.
  perform pg_temp.ok('internal helpers and the export log are closed to app users',
    not has_function_privilege('authenticated', 'public.report_documents(uuid, date, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.report_register(text, date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.report_export_log(uuid, text, jsonb, integer, integer, text)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.report_day_book(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.report_day_book(date, date, jsonb, integer, integer)', 'EXECUTE'));
  perform pg_temp.ok('documents in another school are not mixed in',
    not exists (select 1 from public.report_documents('f7222222-0000-0000-0000-000000000000', v_from, v_to)));
end;
$$;

select count(*) || ' report checks passed' as result from t_results;

rollback;
