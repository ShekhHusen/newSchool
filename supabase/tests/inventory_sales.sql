-- T1.18 checks: items with size variants, opening stock, purchases with stock lines,
-- stock adjustments with a reason, sales to a student on account (adds to dues) and for
-- cash, stock never negative, used items archived not deleted, reversals move stock
-- back, Inventory account = stock value, Day Book sales section, rights.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School I").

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
  ('ea000000-0000-0000-0000-000000000001', 'owner@i.test'),
  ('ea000000-0000-0000-0000-000000000002', 'manager@i.test'),
  ('ea000000-0000-0000-0000-000000000003', 'acct@i.test'),
  ('ea000000-0000-0000-0000-000000000004', 'teacher@i.test');
insert into public.schools (id, name) values ('ea111111-0000-0000-0000-000000000000', 'Test School I');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ea000000-0000-0000-0000-000000000001', 'ea111111-0000-0000-0000-000000000000', 'I Owner', 'iowner'),
  ('ea000000-0000-0000-0000-000000000002', 'ea111111-0000-0000-0000-000000000000', 'I Manager', 'imanager'),
  ('ea000000-0000-0000-0000-000000000003', 'ea111111-0000-0000-0000-000000000000', 'I Acct', 'iacct'),
  ('ea000000-0000-0000-0000-000000000004', 'ea111111-0000-0000-0000-000000000000', 'I Teacher', 'iteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('ea111111-0000-0000-0000-000000000000', 'ea000000-0000-0000-0000-000000000001', 'owner'),
  ('ea111111-0000-0000-0000-000000000000', 'ea000000-0000-0000-0000-000000000002', 'manager'),
  ('ea111111-0000-0000-0000-000000000000', 'ea000000-0000-0000-0000-000000000003', 'accountant'),
  ('ea111111-0000-0000-0000-000000000000', 'ea000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'ea000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'ea000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'ea000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'ea000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'ea111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_tie uuid; v_tie_std uuid; v_shirt uuid; v_shirt_m uuid; v_shirt_l uuid; v_unused uuid;
  v_class uuid; v_student uuid; v_sup uuid;
  v_pu jsonb; v_sale1 jsonb; v_sale2 jsonb; v_due jsonb; v_day jsonb; v_stock jsonb;
begin
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"I Class","display_order":1}');
  v_student := public.student_save(t_owner, null, format('{"student_no":"I-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Shop Kid"}', v_class)::jsonb);
  v_sup := public.supplier_save(t_acct, null, '{"name":"Uniform House I"}');
  perform public.post_opening_balance(t_acct, 'cash', null, v_today - 30, 1000000, null, null, 'idem-i-open-cash');

  -- 1. Items: without sizes (one Standard variant) and with sizes.
  v_tie := public.item_save(t_acct, null, '{"name":"Tie","category":"Uniform","purchase_price_paisa":10000,"sale_price_paisa":15000,"reorder_level":5}');
  v_tie_std := (select id from public.item_variants where item_id = v_tie);
  perform pg_temp.ok('item without sizes gets one Standard variant with prices',
    (select count(*) = 1 and bool_and(label = 'Standard' and sale_price_paisa = 15000) from public.item_variants where item_id = v_tie));
  v_shirt := public.item_save(t_owner, null, '{"name":"T-shirt","category":"Uniform","has_variants":true,"unit":"pc"}');
  v_shirt_m := public.variant_save(t_acct, null, v_shirt, '{"label":"M","purchase_price_paisa":30000,"sale_price_paisa":45000}');
  v_shirt_l := public.variant_save(t_acct, null, v_shirt, '{"label":"L","purchase_price_paisa":32000,"sale_price_paisa":48000}');
  perform pg_temp.ok('duplicate size refused',
    pg_temp.state_of(format('select public.variant_save(%L, null, %L, ''{"label":"m"}'')', t_acct, v_shirt)) = '23505');
  perform pg_temp.ok('a size on an item without sizes refused',
    pg_temp.state_of(format('select public.variant_save(%L, null, %L, ''{"label":"XL"}'')', t_acct, v_tie)) = '23514');
  perform pg_temp.ok('manager cannot save an item',
    pg_temp.state_of(format('select public.item_save(%L, null, ''{"name":"Belt","category":"Uniform"}'')', t_manager)) = '42501');
  v_unused := public.item_save(t_acct, null, '{"name":"Jacket","category":"Uniform"}');
  perform pg_temp.ok('manager reads items, teacher does not',
    (pg_temp.as_user(t_manager, 'select public.list_items(null, null, false, 50, 0)::text')::jsonb ->> 'total')::int = 3
    and pg_temp.as_user(t_teacher, 'select coalesce(public.list_items(null, null, false, 50, 0)::text, ''null'')') = 'null');

  -- 2. Opening stock: 20 ties at Rs. 100 (Dr Inventory / Cr Opening Balance Equity).
  perform public.post_stock_opening(t_acct, v_tie_std, v_today - 30, 20, 10000, 'idem-i-open-tie');
  perform pg_temp.ok('opening stock in',
    (select stock_qty = 20 and stock_value_paisa = 200000 from public.item_variants where id = v_tie_std)
    and public.account_balance_on(public.system_account(v_school, 'inventory'), v_today) = 200000);
  perform pg_temp.ok('second opening for the same item refused',
    pg_temp.state_of(format('select public.post_stock_opening(%L, %L, %L, 1, 100)', t_acct, v_tie_std, v_today - 30)) = '23514');

  -- 3. Purchase with a stock line (Dr Inventory) and a 10-paisa discount.
  v_pu := public.post_purchase(t_acct, v_sup, v_today, 'UH-1', jsonb_build_array(
    jsonb_build_object('description', 'T-shirt M', 'quantity', 10, 'rate_paisa', 30000, 'variant_id', v_shirt_m),
    jsonb_build_object('description', 'T-shirt L', 'quantity', 5, 'rate_paisa', 32000, 'variant_id', v_shirt_l)),
    10, 0, null, 'idem-i-pu-0001');
  perform pg_temp.ok('purchase stock in at net cost',
    (select stock_qty from public.item_variants where id = v_shirt_m) = 10
    and (select stock_qty from public.item_variants where id = v_shirt_l) = 5
    and (select sum(stock_value_paisa) from public.item_variants where item_id = v_shirt) = 460000 - 10);
  perform pg_temp.ok('Inventory = stock value after purchase',
    public.account_balance_on(public.system_account(v_school, 'inventory'), v_today)
      = (select sum(stock_value_paisa) from public.item_variants where school_id = v_school));

  -- 4. Sale on account to the student adds to dues and reduces stock.
  v_sale1 := public.post_sale(t_acct, v_today, 'student', v_student, null, 'on_account', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_shirt_m, 'quantity', 2, 'rate_paisa', 45000),
                      jsonb_build_object('variant_id', v_tie_std, 'quantity', 1, 'rate_paisa', 15000)),
    0, 'Term uniform', 'idem-i-sl-0001');
  perform pg_temp.ok('sale numbered SL-', (v_sale1 ->> 'sale_no') ~ '^SL-.+-000001$', v_sale1::text);
  perform pg_temp.ok('same key gives the same sale',
    (public.post_sale(t_acct, v_today, 'student', v_student, null, 'on_account', null,
      jsonb_build_array(jsonb_build_object('variant_id', v_shirt_m, 'quantity', 2, 'rate_paisa', 45000)), 0, null, 'idem-i-sl-0001') ->> 'id') = v_sale1 ->> 'id');
  v_due := pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_student))::jsonb;
  perform pg_temp.ok('on-account sale is in the student''s dues',
    (v_due ->> 'due_paisa')::bigint = 105000 and v_due::text like '%Sale SL-%'
    and (v_due ->> 'ledger_balance_paisa')::bigint = 105000, v_due::text);
  perform pg_temp.ok('stock reduced by the sale',
    (select stock_qty from public.item_variants where id = v_shirt_m) = 8
    and (select stock_qty from public.item_variants where id = v_tie_std) = 19);
  perform pg_temp.ok('cost of goods sold at average cost',
    public.account_balance_on(public.system_account(v_school, 'cost_of_sales'), v_today)
      = (select cost_paisa from public.sales where id = (v_sale1 ->> 'id')::uuid)
    and (select cost_paisa from public.sales where id = (v_sale1 ->> 'id')::uuid) = 59999 + 10000, -- 2 of 10 shirts worth 2,99,993 → 59,998.6 → 59,999; 1 tie 10,000
    (select cost_paisa::text from public.sales where id = (v_sale1 ->> 'id')::uuid));
  perform pg_temp.ok('sales income credited',
    public.account_balance_on(public.system_account(v_school, 'sales_income'), v_today) = -105000);

  -- 5. Stock never goes negative.
  perform pg_temp.ok('selling more than in stock refused',
    pg_temp.msg_of(format('select public.post_sale(%L, %L, ''other'', null, ''Walk-in'', ''cash'', null, %L, 0, null, ''idem-i-sl-neg'')',
      t_acct, v_today, jsonb_build_array(jsonb_build_object('variant_id', v_shirt_l, 'quantity', 6, 'rate_paisa', 48000)))) like 'NEGATIVE_STOCK:%');
  perform pg_temp.ok('nothing left behind by the refused sale',
    (select stock_qty from public.item_variants where id = v_shirt_l) = 5
    and not exists (select 1 from public.sales where idempotency_key = 'idem-i-sl-neg'));
  perform pg_temp.ok('adjustment below zero refused',
    pg_temp.msg_of(format('select public.post_stock_adjustment(%L, %L, %L, -6, null, ''lost'', ''idem-i-adj-neg'')',
      t_acct, v_shirt_l, v_today)) like 'NEGATIVE_STOCK:%');
  perform pg_temp.ok('only a student buys on account',
    pg_temp.state_of(format('select public.post_sale(%L, %L, ''other'', null, ''X'', ''on_account'', null, %L, 0, null, ''idem-i-sl-oa'')',
      t_acct, v_today, jsonb_build_array(jsonb_build_object('variant_id', v_tie_std, 'quantity', 1, 'rate_paisa', 15000)))) = '22023');
  perform pg_temp.ok('manager cannot sell',
    pg_temp.state_of(format('select public.post_sale(%L, %L, ''other'', null, ''X'', ''cash'', null, %L, 0, null, ''idem-i-sl-man'')',
      t_manager, v_today, jsonb_build_array(jsonb_build_object('variant_id', v_tie_std, 'quantity', 1, 'rate_paisa', 15000)))) = '42501');

  -- 6. Cash sale to another buyer; adjustment with a reason.
  v_sale2 := public.post_sale(t_acct, v_today, 'other', null, 'Parent of I-9', 'cash', null,
    jsonb_build_array(jsonb_build_object('variant_id', v_tie_std, 'quantity', 2, 'rate_paisa', 15000)), 1000, null, 'idem-i-sl-0002');
  perform pg_temp.ok('cash sale raises cash by the net', public.account_balance_on(public.system_account(v_school, 'cash'), v_today) = 1000000 + 29000);
  perform pg_temp.ok('adjustment needs a reason',
    pg_temp.state_of(format('select public.post_stock_adjustment(%L, %L, %L, -1, null, '''', ''idem-i-adj-0000'')', t_acct, v_tie_std, v_today)) = '22023');
  perform public.post_stock_adjustment(t_acct, v_tie_std, v_today, -1, null, 'Damaged in store', 'idem-i-adj-0001');
  perform public.post_stock_adjustment(t_acct, v_shirt_l, v_today, 2, 32000, 'Found in count', 'idem-i-adj-0002');
  perform pg_temp.ok('adjustments move stock', (select stock_qty from public.item_variants where id = v_tie_std) = 16
    and (select stock_qty from public.item_variants where id = v_shirt_l) = 7);
  perform pg_temp.ok('Inventory = stock value after sales and adjustments',
    public.account_balance_on(public.system_account(v_school, 'inventory'), v_today)
      = (select sum(stock_value_paisa) from public.item_variants where school_id = v_school));

  -- 7. Stock ledger and stock report.
  perform pg_temp.ok('stock ledger of the tie',
    (pg_temp.as_user(t_manager, format('select public.stock_ledger(%L, %L, %L, 50, 0)::text', v_tie_std, v_today - 40, v_today))::jsonb ->> 'closing_qty')::int = 16);
  v_stock := pg_temp.as_user(t_manager, 'select public.list_stock(null, false, 50, 0)::text')::jsonb;
  perform pg_temp.ok('stock report value equals the Inventory account',
    (v_stock ->> 'total_value_paisa')::bigint = (v_stock ->> 'inventory_account_paisa')::bigint, v_stock::text);

  -- 8. Day Book sales section.
  v_day := pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('Day Book lists both sales',
    jsonb_array_length(v_day #> '{sales,rows}') = 2 and (v_day #>> '{sales,total_paisa}')::bigint = 105000 + 29000
    and (v_day #>> '{sales,on_account_paisa}')::bigint = 105000, v_day #>> '{sales}');

  -- 9. Delete and archive rules.
  perform pg_temp.ok('used item cannot be deleted',
    pg_temp.msg_of(format('select public.item_delete(%L, ''item'', %L)', t_acct, v_tie)) like 'IN_USE:%');
  perform public.item_set_active(t_acct, 'item', v_tie, false);
  perform pg_temp.ok('archived item refused on a sale',
    pg_temp.state_of(format('select public.post_sale(%L, %L, ''other'', null, ''X'', ''cash'', null, %L, 0, null, ''idem-i-sl-arch'')',
      t_acct, v_today, jsonb_build_array(jsonb_build_object('variant_id', v_tie_std, 'quantity', 1, 'rate_paisa', 15000)))) = '22023');
  perform public.item_set_active(t_acct, 'item', v_tie, true);
  perform public.item_delete(t_acct, 'item', v_unused);
  perform pg_temp.ok('unused item deleted softly', (select deleted_at is not null from public.items where id = v_unused));

  -- 10. Reversals: a sale back (stock in, due void); a receipt allocated to the sale's due
  --     becomes an advance; a purchase reversal takes the stock out again.
  perform public.collect_payment(t_acct, v_student, v_today, 'cash', null, 50000, 0, null, null, null, null, null, null, null, 'idem-i-pay-0001');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.sales where id = (v_sale1 ->> 'id')::uuid), 'Wrong size');
  v_due := pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_student))::jsonb;
  perform pg_temp.ok('reversed sale: due gone, payment is an advance',
    (v_due ->> 'due_paisa')::bigint = 0 and (v_due ->> 'advance_paisa')::bigint = 50000
    and (v_due ->> 'ledger_balance_paisa')::bigint = -50000, v_due::text);
  perform pg_temp.ok('reversed sale: stock back',
    (select stock_qty from public.item_variants where id = v_shirt_m) = 10
    and (select status from public.sales where id = (v_sale1 ->> 'id')::uuid) = 'reversed');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.purchases where id = (v_pu ->> 'id')::uuid), 'Returned to supplier');
  perform pg_temp.ok('reversed purchase: stock out again',
    (select stock_qty from public.item_variants where id = v_shirt_m) = 0
    and (select stock_qty from public.item_variants where id = v_shirt_l) = 2);
  perform pg_temp.ok('Inventory = stock value after reversals',
    public.account_balance_on(public.system_account(v_school, 'inventory'), v_today)
      = (select sum(stock_value_paisa) from public.item_variants where school_id = v_school));
  perform pg_temp.ok('Student Receivable equals open dues',
    (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from public.journal_lines l
     where l.account_id = public.system_account(v_school, 'student_receivable'))
    = (select coalesce(sum(amount_paisa - concession_paisa - paid_paisa), 0) from public.dues
       where school_id = v_school and status in ('open', 'partial'))
      - (select coalesce(sum(left_paisa), 0) from public.student_unallocated(v_student)));

  -- 11. Ledger whole; audited; teacher sees nothing.
  perform pg_temp.ok('ledger balances', (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = v_school));
  perform pg_temp.ok('items, sizes, sales and adjustments audited',
    (select count(distinct table_name) from public.audit_logs where school_id = v_school
     and table_name in ('items', 'item_variants', 'sales', 'stock_movements')) = 4);
  perform pg_temp.ok('teacher reads no stock or sales',
    pg_temp.as_user(t_teacher, format('select count(*)::text from public.stock_movements where school_id = %L', v_school)) = '0'
    and pg_temp.as_user(t_teacher, format('select coalesce(public.list_sales(%L, %L, null, 50, 0)::text, ''null'')', v_today, v_today)) = 'null');
end;
$$;

do $$
begin
  raise notice 'Inventory and sales checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
