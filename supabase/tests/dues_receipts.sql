-- T1.11 / T1.13 / T1.14 checks: openings, dues generation (idempotent, plan +
-- concession + late fine, Student Receivable = sum of dues), student receipts (partial,
-- advance, discount, oldest first, one payment per key, gap-free numbers), reversal
-- gives the due back, closed day refuses cash, roles. The ledger balances throughout.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only.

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
  return sqlstate;
end;
$$;

-- Runs p_sql as a signed-in user; returns its text result, or 'ERROR:<sqlstate>'.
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
  ('e7000000-0000-0000-0000-000000000001', 'owner@d.test'),
  ('e7000000-0000-0000-0000-000000000002', 'manager@d.test'),
  ('e7000000-0000-0000-0000-000000000003', 'acct@d.test'),
  ('e7000000-0000-0000-0000-000000000004', 'teacher@d.test');
insert into public.schools (id, name) values ('e7111111-0000-0000-0000-000000000000', 'Test School D');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e7000000-0000-0000-0000-000000000001', 'e7111111-0000-0000-0000-000000000000', 'D Owner', 'downer'),
  ('e7000000-0000-0000-0000-000000000002', 'e7111111-0000-0000-0000-000000000000', 'D Manager', 'dmanager'),
  ('e7000000-0000-0000-0000-000000000003', 'e7111111-0000-0000-0000-000000000000', 'D Acct', 'dacct'),
  ('e7000000-0000-0000-0000-000000000004', 'e7111111-0000-0000-0000-000000000000', 'D Teacher', 'dteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e7111111-0000-0000-0000-000000000000', 'e7000000-0000-0000-0000-000000000001', 'owner'),
  ('e7111111-0000-0000-0000-000000000000', 'e7000000-0000-0000-0000-000000000002', 'manager'),
  ('e7111111-0000-0000-0000-000000000000', 'e7000000-0000-0000-0000-000000000003', 'accountant'),
  ('e7111111-0000-0000-0000-000000000000', 'e7000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e7000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e7000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e7000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e7000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e7111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_prev record;
  v_year uuid; v_class uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid; v_tuition uuid; v_bank uuid;
  v_j jsonb; v_p1 jsonb; v_p2 jsonb; v_entry uuid;
  v_sr uuid := public.system_account('e7111111-0000-0000-0000-000000000000', 'student_receivable');
  v_cash uuid := public.system_account('e7111111-0000-0000-0000-000000000000', 'cash');
begin
  -- Current and previous BS month from the calendar table.
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  select b.bs_year, m.n::smallint as month, mb.start_date into v_prev
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_bs.start_date - 1 between mb.start_date and mb.end_date;

  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"D Class 5","display_order":5}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"D-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Due One"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"D-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Due Two","opening_balance_paisa":120000,"opening_date":"2025-04-14","old_ledger_name":"Old D2"}', v_class)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"D-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Due Three"}', v_class)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Tuition"}');
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"D Bank","bank_name":"D Bank Ltd"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  -- The previous month may fall in the previous academic year: give it the same fee.
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
      'academic_year_id', public.academic_year_for(v_school, v_prev.start_date), 'class_id', v_class,
      'fee_head_id', v_tuition, 'bs_month', v_prev.month, 'amount_paisa', 500000))
    where public.academic_year_for(v_school, v_prev.start_date) <> v_year;
  perform public.money_master_save(t_acct, 'concessions', null, jsonb_build_object(
    'student_id', v_s3, 'concession_type', 'scholarship', 'value_kind', 'percent', 'percent_bp', 5000,
    'valid_from', '2025-04-14', 'reason', 'Half scholarship'));

  -- 1. Openings: student (from the admission form), cash and bank; trial balance equal.
  perform pg_temp.ok('student openings posted from the form', public.post_student_openings(t_acct) = 1);
  perform pg_temp.ok('opening due listed for the student',
    (select count(*) from public.dues where student_id = v_s2 and kind = 'opening' and amount_paisa = 120000) = 1);
  perform pg_temp.ok('opening in the student ledger',
    (select sum(debit_paisa - credit_paisa) from public.journal_lines where party_id = v_s2 and account_id = v_sr) = 120000);
  perform public.post_opening_balance(t_acct, 'cash', null, '2025-04-14', 2500000, null, null, 'idem-open-cash');
  perform public.post_opening_balance(t_owner, 'bank', v_bank, '2025-04-14', 10000000, null, null, 'idem-open-bank');
  perform pg_temp.ok('second cash opening refused',
    pg_temp.state_of(format('select public.post_opening_balance(%L, ''cash'', null, ''2025-04-14'', 1)', t_acct)) = '23514');
  perform pg_temp.ok('posted opening locks the admission field',
    pg_temp.state_of(format('select public.student_save(%L, %L, ''{"opening_balance_paisa":1}'')', t_owner, v_s2)) = '23514');
  v_j := pg_temp.as_user(t_acct, 'select public.trial_balance()::text')::jsonb;
  perform pg_temp.ok('trial balance balanced after openings',
    v_j ->> 'total_debit_paisa' = v_j ->> 'total_credit_paisa', v_j::text);

  -- 2. Dues: previous month then this month; twice = no duplicates.
  v_j := public.generate_dues(t_acct, v_prev.bs_year::smallint, v_prev.month, array[v_class], v_prev.start_date + 9, '{}', 'Prev month', 'idem-dues-prev');
  perform pg_temp.ok('previous month dues for 3 students', (v_j ->> 'students')::int = 3, v_j::text);
  v_j := public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-dues-now-1');
  perform pg_temp.ok('this month dues for 3 students', (v_j ->> 'dues')::int = 3, v_j::text);
  v_j := public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-dues-now-2');
  perform pg_temp.ok('second run creates nothing', (v_j ->> 'dues')::int = 0, v_j::text);
  perform pg_temp.ok('same key returns the same run',
    (public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-dues-now-1') ->> 'repeated')::boolean);
  perform pg_temp.ok('concession only for the scholarship student',
    (select sum(concession_paisa) from public.dues where student_id = v_s3 and kind = 'fee') = 500000
    and (select sum(concession_paisa) from public.dues where student_id = v_s1) = 0);
  perform pg_temp.ok('Student Receivable equals the sum of dues',
    (select sum(debit_paisa - credit_paisa) from public.journal_lines where account_id = v_sr)
    = (select sum(amount_paisa - concession_paisa - paid_paisa) from public.dues where school_id = v_school and status in ('open', 'partial')));
  perform pg_temp.ok('manager cannot generate dues',
    pg_temp.state_of(format('select public.generate_dues(%L, %s::smallint, %s::smallint, array[%L]::uuid[], %L)', t_manager, v_bs.bs_year, v_bs.month, v_class, v_bs.start_date + 9)) = '42501');

  -- 3. Receipt: Rs. 3,000 on Rs. 5,000 (student 1 has 2 months = 10,000; pay oldest first).
  v_p1 := public.collect_payment(t_acct, v_s1, v_today, 'cash', null, 300000, 0, null, null, 'Father', null, null, null, null, 'idem-pay-0001', null, '198.51.100.98');
  perform pg_temp.ok('oldest due paid first, Rs. 2,000 left on it',
    (select amount_paisa - paid_paisa from public.dues where student_id = v_s1 and period_start = v_prev.start_date) = 200000);
  perform pg_temp.ok('double click: same key, one payment',
    (public.collect_payment(t_acct, v_s1, v_today, 'cash', null, 300000, 0, null, null, 'Father', null, null, null, null, 'idem-pay-0001') ->> 'payment_id') = v_p1 ->> 'payment_id'
    and (select count(*) from public.payments where student_id = v_s1) = 1);
  v_p2 := public.collect_payment(t_owner, v_s2, v_today, 'bank', v_bank, 200000, 20000, 'Sibling goodwill', null, null, 'TXN-1', null, null, null, 'idem-pay-0002');
  perform pg_temp.ok('receipt numbers follow each other',
    (v_p1 ->> 'receipt_no') ~ '^SR-.+-000001$' and (v_p2 ->> 'receipt_no') ~ '^SR-.+-000002$', v_p1::text || v_p2::text);
  perform pg_temp.ok('bank receipt without a bank refused',
    pg_temp.state_of(format('select public.collect_payment(%L, %L, %L, ''bank'', null, 100, 0, null, null, null, null, null, null, null, ''idem-pay-0003'')', t_acct, v_s1, v_today)) = '22023');
  perform pg_temp.ok('discount without reason refused',
    pg_temp.state_of(format('select public.collect_payment(%L, %L, %L, ''cash'', null, 100, 50, null, null, null, null, null, null, null, ''idem-pay-0004'')', t_acct, v_s1, v_today)) = '22023');
  perform pg_temp.ok('failed receipts left no number gap',
    (public.collect_payment(t_acct, v_s3, v_today, 'cash', null, 300000, 0, null, null, null, null, null, null, null, 'idem-pay-0005') ->> 'receipt_no') ~ '-000003$');
  v_j := pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s3))::jsonb;
  perform pg_temp.ok('student 3 due 2,000', (v_j ->> 'due_paisa')::bigint = 200000, v_j::text);
  perform pg_temp.ok('manager cannot collect',
    pg_temp.state_of(format('select public.collect_payment(%L, %L, %L, ''cash'', null, 100, 0, null, null, null, null, null, null, null, ''idem-pay-0006'')', t_manager, v_s1, v_today)) = '42501');
  perform pg_temp.ok('teacher cannot collect',
    pg_temp.state_of(format('select public.collect_payment(%L, %L, %L, ''cash'', null, 100, 0, null, null, null, null, null, null, null, ''idem-pay-0007'')', t_teacher, v_s1, v_today)) = '42501');
  perform pg_temp.ok('teacher reads no receipts or dues',
    pg_temp.as_user(t_teacher, 'select (select count(*) from public.payments) + (select count(*) from public.dues)')::int = 0);

  -- 4. Advance: pay more than owed; the next dues use it.
  perform public.collect_payment(t_acct, v_s3, v_today, 'cash', null, 300000, 0, null, null, null, null, null, null, null, 'idem-pay-0008');
  v_j := pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s3))::jsonb;
  perform pg_temp.ok('advance of 1,000 after paying 3,000 on 2,000',
    (v_j ->> 'due_paisa')::bigint = 0 and (v_j ->> 'advance_paisa')::bigint = 100000
    and (v_j ->> 'ledger_balance_paisa')::bigint = -100000, v_j::text);

  -- 5. Reverse a receipt: the due comes back, both entries stay.
  v_entry := (select journal_entry_id from public.payments where id = (v_p1 ->> 'payment_id')::uuid);
  perform public.reverse_entry(t_acct, v_entry, 'Wrong student');
  perform pg_temp.ok('receipt reversed, keeps its number',
    (select status = 'reversed' and receipt_no = v_p1 ->> 'receipt_no' from public.payments where id = (v_p1 ->> 'payment_id')::uuid));
  perform pg_temp.ok('student 1 owes the full 10,000 again',
    (select sum(amount_paisa - concession_paisa - paid_paisa) from public.dues where student_id = v_s1 and status in ('open', 'partial')) = 1000000);
  perform pg_temp.ok('dues with receipts cannot be reversed first',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''undo dues'')', t_acct,
      (select journal_entry_id from public.dues where student_id = v_s2 and kind = 'fee' order by period_start limit 1))) = '23514');

  -- 6. Closed day: cash receipt refused, the ledger still balances.
  insert into public.day_closes (school_id, close_date, cash_system_paisa, cash_counted_paisa, difference_paisa, closed_by)
  values (v_school, v_today, 0, 0, 0, t_acct);
  perform pg_temp.ok('cash receipt on a closed day refused',
    pg_temp.state_of(format('select public.collect_payment(%L, %L, %L, ''cash'', null, 100, 0, null, null, null, null, null, null, null, ''idem-pay-0009'')', t_acct, v_s1, v_today)) = 'P0001');
  perform pg_temp.ok('dues still post on a closed day (no cash)',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''void dues'')', t_acct,
      (select journal_entry_id from public.dues where student_id = v_s1 and period_start = v_bs.start_date))) = 'none');
  perform pg_temp.ok('ledger balances', (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = v_school));
  perform pg_temp.ok('Student Receivable still equals dues minus advances',
    (select sum(debit_paisa - credit_paisa) from public.journal_lines where account_id = v_sr)
    = (select sum(amount_paisa - concession_paisa - paid_paisa) from public.dues where school_id = v_school and status in ('open', 'partial'))
      - (select coalesce(sum(u.left_paisa), 0) from public.students s cross join lateral public.student_unallocated(s.id) u where s.school_id = v_school));
  perform pg_temp.ok('receipt print data', pg_temp.as_user(t_manager, format('select public.receipt_print(%L) ->> ''receipt_no''', v_p2 ->> 'payment_id')) = v_p2 ->> 'receipt_no');
  -- Bills (D-052): one per student and month, posting nothing; again = no duplicates.
  perform pg_temp.ok('bills made for this month',
    public.generate_fee_bills(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class]) >= 2);
  perform pg_temp.ok('bills again make nothing',
    public.generate_fee_bills(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class]) = 0);
  perform pg_temp.ok('bill numbers from the BL series',
    (select bool_and(bill_no ~ '^BL-') from public.fee_bills where school_id = v_school));
  perform pg_temp.ok('bills print in chunks for the manager',
    (pg_temp.as_user(t_manager, format('select public.fee_bills_print(%s::smallint, %s::smallint) ->> ''total''', v_bs.bs_year, v_bs.month)))::int >= 2);
  perform pg_temp.ok('bills posted nothing',
    not exists (select 1 from public.journal_entries where school_id = v_school and source_type like '%bill%'));
  perform pg_temp.ok('receipt register totals', (pg_temp.as_user(t_acct, format('select public.list_payments(%L, %L) ->> ''total''', v_today, v_today)))::int = 4);
end;
$$;

do $$
begin
  raise notice 'Dues and receipt checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
