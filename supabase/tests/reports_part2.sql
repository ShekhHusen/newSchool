-- T4.4b checks (D-126): trial balance balanced and equal to the ledger and trial_balance();
-- income and expense = the trial balance movements, surplus = income − expense; stock
-- ledger closing value = Inventory account; rights (Teacher, other school), filters, export
-- audit, grants. Own ids only ("Test School K"). Rolled back.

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
  ('f8000000-0000-0000-0000-000000000001', 'owner@k.test'),
  ('f8000000-0000-0000-0000-000000000002', 'manager@k.test'),
  ('f8000000-0000-0000-0000-000000000003', 'acct@k.test'),
  ('f8000000-0000-0000-0000-000000000004', 'teacher@k.test'),
  ('f8000000-0000-0000-0000-000000000005', 'owner@j.test');
insert into public.schools (id, name) values
  ('f8111111-0000-0000-0000-000000000000', 'Test School K'),
  ('f8222222-0000-0000-0000-000000000000', 'Test School J');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f8000000-0000-0000-0000-000000000001', 'f8111111-0000-0000-0000-000000000000', 'K Owner', 'kowner'),
  ('f8000000-0000-0000-0000-000000000002', 'f8111111-0000-0000-0000-000000000000', 'K Manager', 'kmanager'),
  ('f8000000-0000-0000-0000-000000000003', 'f8111111-0000-0000-0000-000000000000', 'K Acct', 'kacct'),
  ('f8000000-0000-0000-0000-000000000004', 'f8111111-0000-0000-0000-000000000000', 'K Teacher', 'kteacher'),
  ('f8000000-0000-0000-0000-000000000005', 'f8222222-0000-0000-0000-000000000000', 'J Owner', 'jowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000001', 'owner'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000002', 'manager'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000003', 'accountant'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000004', 'teacher'),
  ('f8222222-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'f8000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f8000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f8000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f8000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'f8000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'f8111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_from date; v_to date; v_args text;
  v_year uuid; v_class uuid; v_s1 uuid; v_s2 uuid; v_tuition uuid; v_bank uuid; v_donation uuid; v_power uuid;
  v_sup uuid; v_tie uuid; v_var uuid; v_shirt uuid; v_var2 uuid;
  v_r jsonb; v_tb jsonb; v_old jsonb;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_from := v_bs.start_date;
  v_to := v_today;
  v_args := format('%L::date, %L::date', v_from, v_to);

  -- Fake money: openings before the range; in the range dues, a receipt, a donation,
  -- an expense, a stock purchase, a cash sale and a stock adjustment out.
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"K Class 1","display_order":1}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"K-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Tb One"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"K-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Tb Two"}', v_class)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"K Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"K Bank","bank_name":"K"}');
  v_donation := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"K Donation","kind":"income"}');
  v_power := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"K Power","kind":"expense"}');
  v_sup := public.supplier_save(t_acct, null, '{"name":"K Uniforms"}');
  v_tie := public.item_save(t_acct, null, '{"name":"K Tie","category":"Uniform","sale_price_paisa":20000}');
  v_var := (select id from public.item_variants where item_id = v_tie);
  v_shirt := public.item_save(t_acct, null, '{"name":"K Shirt","category":"Uniform","sale_price_paisa":60000}');
  v_var2 := (select id from public.item_variants where item_id = v_shirt);

  perform public.post_opening_balance(t_acct, 'cash', null, v_from - 20, 5000000, null, null, 'idem-k-open-cash');
  perform public.post_opening_balance(t_acct, 'bank', v_bank, v_from - 20, 2000000, null, null, 'idem-k-open-bank');
  perform public.post_stock_opening(t_acct, v_var2, v_from - 20, 5, 50000, 'idem-k-open-shirt');
  perform public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-k-dues');
  perform public.collect_payment(t_acct, v_s1, v_today, 'cash', null, 300000, 0, null, null, null, null, null, null, null, 'idem-k-pay-0001');
  perform public.post_journal_receipt(t_acct, v_today, 'K Donor', null, null, v_donation, 1000000, 'cash', null, null, null, 'idem-k-jr-0001');
  perform public.post_voucher(t_acct, v_today, 'expense', 'NEA', v_power, 250000, 'cash', null, null, null, null, null, 'idem-k-pv-0001');
  perform public.post_purchase(t_acct, v_sup, v_today, 'KU-9', jsonb_build_array(
    jsonb_build_object('description', 'Ties', 'quantity', 20, 'rate_paisa', 15000, 'variant_id', v_var)), 0, 0, null, 'idem-k-pu-0001');
  perform public.post_sale(t_acct, v_today, 'other', null, 'Visitor', 'cash', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_var, 'quantity', 3, 'rate_paisa', 15000)), 0, null, 'idem-k-sl-0001');
  perform public.post_stock_adjustment(t_acct, v_var, v_today, -1, null, 'Torn', 'idem-k-adj-0001');

  -- 1. Trial balance: balanced, each row adds up, equals the ledger and the old trial_balance().
  v_tb := pg_temp.as_user(t_acct, format('select public.report_trial_balance(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('trial balance: closing debits = closing credits',
    (v_tb #>> '{totals,difference_paisa}')::bigint = 0
    and (v_tb #>> '{totals,closing_debit_paisa}')::bigint > 0, v_tb::text);
  perform pg_temp.ok('trial balance: range debits = range credits',
    (v_tb #>> '{totals,debit_paisa}')::bigint = (v_tb #>> '{totals,credit_paisa}')::bigint, v_tb::text);
  perform pg_temp.ok('trial balance rows: opening + debit − credit = closing = account ledger',
    not exists (select 1 from jsonb_array_elements(v_tb -> 'rows') r
      where (r ->> 'opening_paisa')::bigint + (r ->> 'debit_paisa')::bigint - (r ->> 'credit_paisa')::bigint
              <> (r ->> 'closing_paisa')::bigint
         or (r ->> 'closing_paisa')::bigint <> public.account_balance_on((r ->> 'id')::uuid, v_to)), v_tb::text);
  v_old := pg_temp.as_user(t_acct, format('select public.trial_balance(%L)::text', v_to))::jsonb;
  perform pg_temp.ok('closing debits = the T1.10 trial balance debit side',
    (v_tb #>> '{totals,closing_debit_paisa}')::bigint
      = (select coalesce(sum((r ->> 'balance_paisa')::bigint), 0) from jsonb_array_elements(v_old -> 'rows') r
         where (r ->> 'balance_paisa')::bigint > 0), v_old::text);
  perform pg_temp.ok('opening of the range = openings posted before it',
    (select (r ->> 'opening_paisa')::bigint from jsonb_array_elements(v_tb -> 'rows') r
     where r ->> 'id' = public.system_account(v_school, 'cash')::text) = 5000000, v_tb::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_trial_balance(%s, ''{"accountType":"income"}'')::text', v_args))::jsonb;
  perform pg_temp.ok('trial balance type filter',
    (v_r ->> 'total')::int >= 3 and not exists (select 1 from jsonb_array_elements(v_r -> 'rows') r where r ->> 'type' <> 'income')
    and (v_r #>> '{meta,filtered}')::boolean, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_trial_balance(%s, ''{}'', 2, 0)::text', v_args))::jsonb;
  perform pg_temp.ok('trial balance paged, totals over the whole filter',
    jsonb_array_length(v_r -> 'rows') = 2 and v_r -> 'totals' = v_tb -> 'totals', v_r::text);

  -- 2. Income and expense = the trial balance movements of income and expense accounts.
  v_r := pg_temp.as_user(t_manager, format('select public.report_income_expense(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('income: fees 10,000 + donation 10,000 + sales 450',
    (v_r #>> '{totals,income_paisa}')::bigint = 1000000 + 1000000 + 45000, v_r::text);
  perform pg_temp.ok('expense: power 2,500 + cost of sales 450 + stock written off 150',
    (v_r #>> '{totals,expense_paisa}')::bigint = 250000 + 45000 + 15000, v_r::text);
  perform pg_temp.ok('surplus = income − expense',
    (v_r #>> '{totals,surplus_paisa}')::bigint = 2045000 - 310000, v_r::text);
  perform pg_temp.ok('surplus = −(income + expense movements in the trial balance)',
    (v_r #>> '{totals,surplus_paisa}')::bigint
      = -(select sum((t ->> 'debit_paisa')::bigint - (t ->> 'credit_paisa')::bigint) from jsonb_array_elements(v_tb -> 'rows') t
          where t ->> 'type' in ('income', 'expense')), v_tb::text);
  perform pg_temp.ok('each income row = its account movement',
    not exists (select 1 from jsonb_array_elements(v_r -> 'rows') x
      where (x ->> 'amount_paisa')::bigint <> (select case when t ->> 'type' = 'income'
              then (t ->> 'credit_paisa')::bigint - (t ->> 'debit_paisa')::bigint
              else (t ->> 'debit_paisa')::bigint - (t ->> 'credit_paisa')::bigint end
            from jsonb_array_elements(v_tb -> 'rows') t where t ->> 'id' = x ->> 'id')), v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_income_expense(%s, ''{"accountType":"expense"}'')::text', v_args))::jsonb;
  perform pg_temp.ok('expense filter keeps the full surplus',
    not exists (select 1 from jsonb_array_elements(v_r -> 'rows') x where x ->> 'type' <> 'expense')
    and (v_r #>> '{totals,surplus_paisa}')::bigint = 1735000, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_income_expense(%L::date, %L::date)::text', v_from - 20, v_from - 1))::jsonb;
  perform pg_temp.ok('a range before the activity has no income or expense',
    (v_r ->> 'total')::int = 0 and (v_r #>> '{totals,surplus_paisa}')::bigint = 0, v_r::text);

  -- 3. Stock ledger: closing value = Inventory account; quantities add up.
  v_r := pg_temp.as_user(t_acct, format('select public.report_stock_ledger(%s)::text', v_args))::jsonb;
  perform pg_temp.ok('stock closing value = Inventory account',
    (v_r #>> '{totals,closing_value_paisa}')::bigint = (v_r #>> '{totals,inventory_account_paisa}')::bigint
    and (v_r #>> '{totals,closing_value_paisa}')::bigint = 5 * 50000 + 16 * 15000, v_r::text);
  perform pg_temp.ok('stock opening, in, out, closing quantities',
    (v_r #>> '{totals,opening_qty}')::int = 5 and (v_r #>> '{totals,in_qty}')::int = 20
    and (v_r #>> '{totals,out_qty}')::int = 4 and (v_r #>> '{totals,closing_qty}')::int = 21
    and (v_r #>> '{totals,opening_value_paisa}')::bigint + (v_r #>> '{totals,in_value_paisa}')::bigint
        - (v_r #>> '{totals,out_value_paisa}')::bigint = (v_r #>> '{totals,closing_value_paisa}')::bigint, v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_stock_ledger(%s, %L)::text', v_args, jsonb_build_object('variantId', v_var)))::jsonb;
  perform pg_temp.ok('one size: three movements, balance after the last = 16',
    (v_r ->> 'total')::int = 3 and (v_r -> 'rows' -> 2 ->> 'balance_qty')::int = 16
    and (v_r -> 'rows' -> 0 ->> 'in_qty')::int = 20 and (v_r #>> '{meta,variant}') like 'K Tie%', v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.report_stock_ledger(%s, ''{"q":"shirt"}'')::text', v_args))::jsonb;
  perform pg_temp.ok('stock search: shirt only (opening before the range, nothing moved in it)',
    (v_r ->> 'total')::int = 0 and (v_r #>> '{totals,closing_qty}')::int = 5, v_r::text);

  -- 4. Rights, input, export.
  perform pg_temp.ok('teacher refused',
    pg_temp.as_user(t_teacher, format('select public.report_trial_balance(%s)::text', v_args)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_income_expense(%s)::text', v_args)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_stock_ledger(%s)::text', v_args)) = 'ERROR:42501');
  perform pg_temp.ok('another school sees none of it',
    (pg_temp.as_user(t_other, format('select public.report_income_expense(%s)::text', v_args))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_user(t_other, format('select public.report_stock_ledger(%s)::text', v_args))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_user(t_other, format('select public.report_stock_ledger(%s, %L)::text', v_args,
          jsonb_build_object('variantId', v_var)))::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('bad filters refused',
    pg_temp.as_user(t_acct, format('select public.report_trial_balance(%s, ''{"accountType":"x"}'')::text', v_args)) = 'ERROR:22023'
    and pg_temp.as_user(t_acct, format('select public.report_income_expense(%s, ''{"accountType":"asset"}'')::text', v_args)) = 'ERROR:22023'
    and pg_temp.as_user(t_acct, format('select public.report_stock_ledger(%s, ''{"variantId":"x"}'')::text', v_args)) = 'ERROR:22023');
  perform public.report_export_log(t_manager, 'trial-balance', '{}', 1, 10);
  perform pg_temp.ok('export of the new reports audited; teacher refused',
    exists (select 1 from public.audit_logs where user_id = t_manager and record_id = 'trial-balance' and action = 'export')
    and pg_temp.state_of(format('select public.report_export_log(%L, ''stock-ledger'', ''{}'', 1, 0)', t_teacher)) = '42501');
  perform pg_temp.ok('grants: authenticated reads, anon nothing',
    has_function_privilege('authenticated', 'public.report_trial_balance(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.report_stock_ledger(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.report_roles(text)', 'EXECUTE'));
end;
$$;

select count(*) || ' report part 2 checks passed' as result from t_results;

rollback;
