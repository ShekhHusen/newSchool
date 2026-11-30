-- T1.21 month rehearsal (Done-when): dues, collection, expense, purchase and supplier
-- payment, sale on account and for cash, stock adjustment, a reversal, day close; then
-- reconciliation() must say every check is OK (trial balance, Student Receivable =
-- dues, Supplier Payable = documents, Inventory = stock, Salary Payable = 0), and a
-- Teacher reads none of it. Pass = no error. Rolled back. Own ids only (school "Test School M").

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

create function pg_temp.msg_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlerrm;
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
  ('ee000000-0000-0000-0000-000000000001', 'owner@m.test'),
  ('ee000000-0000-0000-0000-000000000003', 'acct@m.test'),
  ('ee000000-0000-0000-0000-000000000004', 'teacher@m.test');
insert into public.schools (id, name) values ('ee111111-0000-0000-0000-000000000000', 'Test School M');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ee000000-0000-0000-0000-000000000001', 'ee111111-0000-0000-0000-000000000000', 'M Owner', 'mowner'),
  ('ee000000-0000-0000-0000-000000000003', 'ee111111-0000-0000-0000-000000000000', 'M Acct', 'macct'),
  ('ee000000-0000-0000-0000-000000000004', 'ee111111-0000-0000-0000-000000000000', 'M Teacher', 'mteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('ee111111-0000-0000-0000-000000000000', 'ee000000-0000-0000-0000-000000000001', 'owner'),
  ('ee111111-0000-0000-0000-000000000000', 'ee000000-0000-0000-0000-000000000003', 'accountant'),
  ('ee111111-0000-0000-0000-000000000000', 'ee000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'ee000000-0000-0000-0000-000000000001';
  t_acct constant uuid := 'ee000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'ee000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'ee111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_year uuid; v_class uuid; v_tuition uuid; v_head uuid; v_bank uuid; v_sup uuid; v_tie uuid; v_var uuid;
  v_s uuid[] := '{}'; v_i integer; v_pu jsonb; v_sale jsonb; v_rec jsonb; v_pay jsonb;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"M Class 5","display_order":5}');
  for v_i in 1..20 loop
    v_s := v_s || public.student_save(t_owner, null, format('{"student_no":"M-%s","joined_on":"2025-04-14","class_id":"%s","full_name":"Kid %s"}',
      v_i, v_class, v_i)::jsonb);
  end loop;
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"M Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"M Bank","bank_name":"M"}');
  v_head := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"M Power","kind":"expense"}');
  v_sup := public.supplier_save(t_acct, null, '{"name":"M Uniforms"}');
  v_tie := public.item_save(t_acct, null, '{"name":"M Tie","category":"Uniform","sale_price_paisa":15000}');
  v_var := (select id from public.item_variants where item_id = v_tie);

  -- Openings, dues for the month, collection (cash and bank, partial and advance).
  perform public.post_opening_balance(t_acct, 'cash', null, v_bs.start_date, 2000000, null, null, 'idem-m-open-cash');
  perform public.post_opening_balance(t_acct, 'student', v_s[1], v_bs.start_date, 120000, 'Old', null, 'idem-m-open-s1');
  perform public.post_opening_balance(t_acct, 'supplier', v_sup, v_bs.start_date, 300000, null, null, 'idem-m-open-sup');
  perform public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-m-dues');
  for v_i in 1..10 loop
    perform public.collect_payment(t_acct, v_s[v_i], v_today, case when v_i % 2 = 0 then 'bank' else 'cash' end,
      case when v_i % 2 = 0 then v_bank end, case when v_i = 3 then 700000 else 300000 end, 0, null, null,
      null, null, null, null, null, 'idem-m-pay-' || lpad(v_i::text, 4, '0'));
  end loop;
  -- Expense, purchase with stock, supplier payment with an allocation.
  perform public.post_voucher(t_acct, v_today, 'expense', 'NEA', v_head, 250000, 'cash', null, null, null, null, null, 'idem-m-pv-0001');
  v_pu := public.post_purchase(t_acct, v_sup, v_today, 'MU-9', jsonb_build_array(
    jsonb_build_object('description', 'Ties', 'quantity', 30, 'rate_paisa', 10000, 'variant_id', v_var)), 0, 0, null, 'idem-m-pu-0001');
  perform public.post_supplier_payment(t_acct, v_sup, v_today, 200000, 0, 'bank', v_bank, null, null,
    jsonb_build_array(jsonb_build_object('purchase_id', v_pu ->> 'id', 'amount_paisa', 200000)), 'idem-m-sp-0001');
  -- Sales on account and for cash; an adjustment out; one receipt reversed.
  v_sale := public.post_sale(t_acct, v_today, 'student', v_s[4], null, 'on_account', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_var, 'quantity', 2, 'rate_paisa', 15000)), 0, null, 'idem-m-sl-0001');
  perform public.post_sale(t_acct, v_today, 'student', v_s[3], null, 'on_account', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_var, 'quantity', 1, 'rate_paisa', 15000)), 0, null, 'idem-m-sl-0002');
  perform public.post_sale(t_acct, v_today, 'other', null, 'Visitor', 'cash', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_var, 'quantity', 3, 'rate_paisa', 15000)), 0, null, 'idem-m-sl-0003');
  perform public.post_stock_adjustment(t_acct, v_var, v_today, -1, null, 'Torn', 'idem-m-adj-0001');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.payments where idempotency_key = 'idem-m-pay-0005'), 'Wrong student');
  -- Close the day with the counted cash equal to the system.
  perform public.close_day(t_acct, v_today, public.account_balance_on(public.system_account(v_school, 'cash'), v_today),
    '[]', null, 'idem-m-close');

  v_rec := pg_temp.as_user(t_acct, 'select public.reconciliation()::text')::jsonb;
  perform pg_temp.ok('month rehearsal reconciles', (v_rec ->> 'ok')::boolean, v_rec::text);
  perform pg_temp.ok('all seven checks present (T2.12 Employee Advances, T4.1 Founders)', jsonb_array_length(v_rec -> 'checks') = 7);
  perform pg_temp.ok('Student Receivable = dues less advances (with an advance and a sale due)',
    (select (c ->> 'ok')::boolean and (c ->> 'ledger_paisa')::bigint > 0 from jsonb_array_elements(v_rec -> 'checks') c
     where c ->> 'key' = 'student_receivable'));
  perform pg_temp.ok('Supplier Payable = documents', (select (c ->> 'ledger_paisa')::bigint = 300000 + 300000 - 200000
     from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'supplier_payable'));
  perform pg_temp.ok('Inventory = stock (30 in, 6 sold, 1 torn)',
    (select stock_qty from public.item_variants where id = v_var) = 23
    and (select (c ->> 'ok')::boolean from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'inventory'));
  perform pg_temp.ok('Salary Payable is zero', (select (c ->> 'ledger_paisa')::bigint = 0
     from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'salary_payable'));
  perform pg_temp.ok('Day Book of the day matches the ledger cash',
    (pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb #>> '{position,cash_closing_paisa}')::bigint
      = public.account_balance_on(public.system_account(v_school, 'cash'), v_today));
  -- A broken link is caught: a due edited outside the posting functions.
  update public.dues set concession_paisa = concession_paisa + 100
  where id = (select id from public.dues where student_id = v_s[20] and status = 'open' limit 1);
  v_rec := pg_temp.as_user(t_owner, 'select public.reconciliation()::text')::jsonb;
  perform pg_temp.ok('a due changed by hand shows as a difference',
    not (v_rec ->> 'ok')::boolean and (select (c ->> 'difference_paisa')::bigint = 100 and (c ->> 'parties_off')::int = 1
      from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'student_receivable'), v_rec::text);
  perform pg_temp.ok('teacher reads no reconciliation',
    pg_temp.as_user(t_teacher, 'select coalesce(public.reconciliation()::text, ''null'')') = 'null');
end;
$$;

do $$
begin
  raise notice 'Month rehearsal: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
