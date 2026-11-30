-- T1.15 / T1.19 checks: journal receipt and vouchers post and show in the Day Book and
-- ledger; an expense lowers the right bank; day close records a difference, locks cash
-- and bank (non-cash still allowed), only the Owner reopens; reversals in the Day Book.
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
  ('e8000000-0000-0000-0000-000000000001', 'owner@b.test'),
  ('e8000000-0000-0000-0000-000000000002', 'manager@b.test'),
  ('e8000000-0000-0000-0000-000000000003', 'acct@b.test'),
  ('e8000000-0000-0000-0000-000000000004', 'teacher@b.test');
insert into public.schools (id, name) values ('e8111111-0000-0000-0000-000000000000', 'Test School B');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e8000000-0000-0000-0000-000000000001', 'e8111111-0000-0000-0000-000000000000', 'B Owner', 'bowner'),
  ('e8000000-0000-0000-0000-000000000002', 'e8111111-0000-0000-0000-000000000000', 'B Manager', 'bmanager'),
  ('e8000000-0000-0000-0000-000000000003', 'e8111111-0000-0000-0000-000000000000', 'B Acct', 'bacct'),
  ('e8000000-0000-0000-0000-000000000004', 'e8111111-0000-0000-0000-000000000000', 'B Teacher', 'bteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e8111111-0000-0000-0000-000000000000', 'e8000000-0000-0000-0000-000000000001', 'owner'),
  ('e8111111-0000-0000-0000-000000000000', 'e8000000-0000-0000-0000-000000000002', 'manager'),
  ('e8111111-0000-0000-0000-000000000000', 'e8000000-0000-0000-0000-000000000003', 'accountant'),
  ('e8111111-0000-0000-0000-000000000000', 'e8000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e8000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e8000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e8000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e8000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e8111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bank1 uuid; v_bank2 uuid; v_donation uuid; v_power uuid; v_class uuid; v_student uuid;
  v_jr jsonb; v_pv jsonb; v_day jsonb; v_close uuid;
begin
  v_bank1 := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"B Bank One","bank_name":"One"}');
  v_bank2 := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"B Bank Two","bank_name":"Two"}');
  v_donation := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"Donation","kind":"income"}');
  v_power := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"Electricity","kind":"expense"}');
  perform public.post_opening_balance(t_acct, 'bank', v_bank2, v_today - 30, 5000000, null, null, 'idem-b-open-2');
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"B Class","display_order":1}');
  v_student := public.student_save(t_owner, null, format('{"student_no":"B-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Book Kid"}', v_class)::jsonb);

  -- 1. Journal receipt (donation, cash) and vouchers.
  v_jr := public.post_journal_receipt(t_acct, v_today, 'Ram Bahadur', '9800000000', null, v_donation, 1000000,
    'cash', null, null, 'Library donation', 'idem-b-jr-0001', null, '198.51.100.97');
  perform pg_temp.ok('journal receipt numbered JR-', (v_jr ->> 'receipt_no') ~ '^JR-.+-000001$', v_jr::text);
  -- T7.5 (D-143): the A4 journal receipt, office roles only.
  perform pg_temp.ok('journal receipt print for the Accountant',
    pg_temp.as_user(t_acct, format('select public.journal_receipt_print(%L) ->> ''received_from''', v_jr ->> 'id')) = 'Ram Bahadur');
  perform pg_temp.ok('journal receipt print: head, amount, method, narration, school',
    pg_temp.as_user(t_manager, format('select (r ->> ''head_name'') || ''|'' || (r ->> ''amount_paisa'') || ''|'' || (r ->> ''method'') || ''|'' || (r ->> ''narration'') || ''|'' || (r #>> ''{school,name}'') from public.journal_receipt_print(%L) r', v_jr ->> 'id'))
      = 'Donation|1000000|cash|Library donation|' || (select name from public.schools where id = v_school));
  perform pg_temp.ok('journal receipt print refused for a Teacher',
    pg_temp.as_user(t_teacher, format('select coalesce(public.journal_receipt_print(%L)::text, ''null'')', v_jr ->> 'id')) = 'null');
  perform pg_temp.ok('journal receipt print: unknown id is null',
    pg_temp.as_user(t_owner, 'select coalesce(public.journal_receipt_print(gen_random_uuid())::text, ''null'')') = 'null');
  perform pg_temp.ok('same key, one journal receipt',
    (public.post_journal_receipt(t_acct, v_today, 'Ram Bahadur', null, null, v_donation, 1000000, 'cash', null, null, null, 'idem-b-jr-0001') ->> 'id') = v_jr ->> 'id');
  perform pg_temp.ok('expense head refused on a journal receipt',
    pg_temp.state_of(format('select public.post_journal_receipt(%L, %L, ''X'', null, null, %L, 100, ''cash'', null, null, null, ''idem-b-jr-0002'')', t_acct, v_today, v_power)) = '22023');
  v_pv := public.post_voucher(t_acct, v_today, 'expense', 'NEA', v_power, 250000, 'bank', v_bank2, 'CHQ 12', 'Bill Mangsir', 'B-77', null, 'idem-b-pv-0001');
  perform pg_temp.ok('voucher numbered PV-', (v_pv ->> 'voucher_no') ~ '^PV-.+-000001$', v_pv::text);
  perform pg_temp.ok('the expense lowered bank two only',
    public.account_balance_on((select ledger_account_id from public.bank_accounts where id = v_bank2), v_today) = 5000000 - 250000
    and public.account_balance_on((select ledger_account_id from public.bank_accounts where id = v_bank1), v_today) = 0);
  perform pg_temp.ok('donation in the head ledger',
    public.account_balance_on((select account_id from public.income_expense_heads where id = v_donation), v_today) = -1000000);
  perform public.collect_payment(t_acct, v_student, v_today, 'cash', null, 150000, 0, null, null, null, null, null, null, null, 'idem-b-pay-0001');
  perform pg_temp.ok('manager cannot post a voucher',
    pg_temp.state_of(format('select public.post_voucher(%L, %L, ''expense'', ''X'', %L, 100, ''cash'', null, null, null, null, null, ''idem-b-pv-0002'')', t_manager, v_today, v_power)) = '42501');

  -- 2. Day Book of today.
  v_day := pg_temp.as_user(t_manager, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('student receipts: 1 student, Rs. 1,500',
    (v_day #>> '{student_receipts,students}')::int = 1 and (v_day #>> '{student_receipts,total_paisa}')::bigint = 150000, v_day::text);
  perform pg_temp.ok('journal receipts: Rs. 10,000 from Ram Bahadur',
    (v_day #>> '{journal_receipts,total_paisa}')::bigint = 1000000 and v_day::text like '%Ram Bahadur%');
  perform pg_temp.ok('vouchers: Rs. 2,500', (v_day #>> '{vouchers,total_paisa}')::bigint = 250000);
  perform pg_temp.ok('closing cash 11,500 and each bank shown',
    (v_day #>> '{position,cash_closing_paisa}')::bigint = 1150000 and jsonb_array_length(v_day #> '{position,banks}') = 2);
  perform pg_temp.ok('teacher gets no Day Book',
    pg_temp.as_user(t_teacher, format('select coalesce(public.day_book(%L)::text, ''null'')', v_today)) = 'null');

  -- 3. Close with a mismatch: note required, difference recorded, day locked.
  perform pg_temp.ok('mismatch without a note refused',
    pg_temp.state_of(format('select public.close_day(%L, %L, 1140000, ''[]'', null, ''idem-b-close-1'')', t_acct, v_today)) = '22023');
  v_close := public.close_day(t_acct, v_today, 1140000, '[]', 'Rs. 100 short, counted twice', 'idem-b-close-2');
  perform pg_temp.ok('difference recorded',
    (select difference_paisa = -10000 and cash_system_paisa = 1150000 from public.day_closes where id = v_close));
  perform pg_temp.ok('closed day refuses a cash journal receipt',
    pg_temp.state_of(format('select public.post_journal_receipt(%L, %L, ''Late'', null, null, %L, 100, ''cash'', null, null, null, ''idem-b-jr-0003'')', t_acct, v_today, v_donation)) = 'P0001');
  perform pg_temp.ok('closed day refuses a bank voucher too',
    pg_temp.state_of(format('select public.post_voucher(%L, %L, ''expense'', ''X'', %L, 100, ''bank'', %L, null, null, null, null, ''idem-b-pv-0003'')', t_acct, v_today, v_power, v_bank1)) = 'P0001');
  perform pg_temp.ok('non-cash entry still accepted on the closed day',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''credit bill'', %L, ''idem-b-man-0001'')', t_acct, v_today,
      jsonb_build_array(jsonb_build_object('account_id', public.system_account(v_school, 'inventory'), 'debit_paisa', 100),
                        jsonb_build_object('account_id', public.system_account(v_school, 'supplier_payable'), 'credit_paisa', 100)))) = 'none');
  perform pg_temp.ok('accountant cannot reopen', pg_temp.state_of(format('select public.reopen_day(%L, %L, ''need it'')', t_acct, v_today)) = '42501');
  perform pg_temp.ok('close is in the Day Book',
    (pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb #>> '{close,difference_paisa}')::bigint = -10000);

  -- 4. Owner reopens; reversing the voucher appears in the Day Book.
  perform public.reopen_day(t_owner, v_today, 'Late bank slip');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.vouchers where id = (v_pv ->> 'id')::uuid), 'Paid twice');
  v_day := pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('reversed voucher out of the total, reversal listed',
    (v_day #>> '{vouchers,total_paisa}')::bigint = 0 and jsonb_array_length(v_day -> 'reversals') = 1
    and v_day #>> '{vouchers,rows,0,status}' = 'reversed', v_day::text);
  perform pg_temp.ok('bank two back to its opening', public.account_balance_on((select ledger_account_id from public.bank_accounts where id = v_bank2), v_today) = 5000000);
  perform pg_temp.ok('ledger balances', (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = v_school));
  perform pg_temp.ok('close, reopen and postings audited',
    (select count(*) from public.audit_logs where school_id = v_school and action in ('close_day', 'reopen_day')) = 2
    and exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'vouchers'));
end;
$$;

do $$
begin
  raise notice 'Day Book checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
