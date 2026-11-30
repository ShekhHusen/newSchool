-- T1.17 checks: suppliers, purchases, supplier payments (against a purchase or on
-- account), optional VAT and TDS, supplier openings, attachments, Day Book sections,
-- closed-day rule (credit purchase accepted, cash payment refused), reversals, rights.
-- Supplier balance equals the ledger. Run: `pnpm db:test` or the SQL Editor.
-- Pass = no error. Rolled back. Own ids only (school "Test School P").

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
  ('e9000000-0000-0000-0000-000000000001', 'owner@p.test'),
  ('e9000000-0000-0000-0000-000000000002', 'manager@p.test'),
  ('e9000000-0000-0000-0000-000000000003', 'acct@p.test'),
  ('e9000000-0000-0000-0000-000000000004', 'teacher@p.test');
insert into public.schools (id, name) values ('e9111111-0000-0000-0000-000000000000', 'Test School P');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e9000000-0000-0000-0000-000000000001', 'e9111111-0000-0000-0000-000000000000', 'P Owner', 'powner'),
  ('e9000000-0000-0000-0000-000000000002', 'e9111111-0000-0000-0000-000000000000', 'P Manager', 'pmanager'),
  ('e9000000-0000-0000-0000-000000000003', 'e9111111-0000-0000-0000-000000000000', 'P Acct', 'pacct'),
  ('e9000000-0000-0000-0000-000000000004', 'e9111111-0000-0000-0000-000000000000', 'P Teacher', 'pteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e9111111-0000-0000-0000-000000000000', 'e9000000-0000-0000-0000-000000000001', 'owner'),
  ('e9111111-0000-0000-0000-000000000000', 'e9000000-0000-0000-0000-000000000002', 'manager'),
  ('e9111111-0000-0000-0000-000000000000', 'e9000000-0000-0000-0000-000000000003', 'accountant'),
  ('e9111111-0000-0000-0000-000000000000', 'e9000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e9000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e9000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e9000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e9000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e9111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bank uuid; v_stationery uuid; v_repair uuid; v_sup uuid; v_sup2 uuid; v_unused uuid;
  v_pu1 jsonb; v_pu2 jsonb; v_pu3 jsonb; v_sp1 jsonb; v_sp2 jsonb; v_day jsonb; v_list jsonb;
  v_lines jsonb;
begin
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"P Bank","bank_name":"P"}');
  v_stationery := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"Stationery","kind":"expense"}');
  v_repair := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"Repairs","kind":"expense"}');
  perform public.post_opening_balance(t_acct, 'cash', null, v_today - 40, 10000000, null, null, 'idem-p-open-cash');
  perform public.post_opening_balance(t_acct, 'bank', v_bank, v_today - 40, 20000000, null, null, 'idem-p-open-bank');

  -- 1. Supplier master: O/A write, M reads, T nothing; duplicate names refused.
  v_sup := public.supplier_save(t_acct, null, '{"name":"Kathmandu Books","phone":"9800000001","pan_vat_no":"301234567"}');
  v_sup2 := public.supplier_save(t_owner, null, '{"name":"Uniform House"}');
  v_unused := public.supplier_save(t_acct, null, '{"name":"Never Used"}');
  perform pg_temp.ok('duplicate supplier name refused',
    pg_temp.state_of(format('select public.supplier_save(%L, null, ''{"name":" kathmandu books "}'')', t_acct)) = '23505');
  perform pg_temp.ok('manager cannot save a supplier',
    pg_temp.state_of(format('select public.supplier_save(%L, null, ''{"name":"M Sup"}'')', t_manager)) = '42501');
  perform pg_temp.ok('teacher cannot save a supplier',
    pg_temp.state_of(format('select public.supplier_save(%L, null, ''{"name":"T Sup"}'')', t_teacher)) = '42501');
  perform public.supplier_save(t_acct, v_sup, '{"contact_person":"Hari"}');
  perform pg_temp.ok('edit keeps other fields',
    (select name = 'Kathmandu Books' and contact_person = 'Hari' and phone = '9800000001' from public.suppliers where id = v_sup));
  perform pg_temp.ok('manager reads suppliers',
    (pg_temp.as_user(t_manager, 'select public.list_suppliers(null, false, 50, 0)::text')::jsonb ->> 'total')::int = 3);
  perform pg_temp.ok('teacher reads no suppliers',
    pg_temp.as_user(t_teacher, 'select coalesce(public.list_suppliers(null, false, 50, 0)::text, ''null'')') = 'null'
    and pg_temp.as_user(t_teacher, format('select count(*)::text from public.suppliers where school_id = %L', v_school)) = '0');

  -- 2. Supplier opening: school owes Rs. 5,000 (Cr Supplier Payable).
  perform public.post_opening_balance(t_acct, 'supplier', v_sup, v_today - 40, 500000, 'Old ledger KB', null, 'idem-p-open-sup');
  perform pg_temp.ok('supplier opening is a payable', public.supplier_ledger_balance(v_sup) = 500000);

  -- 3. Credit purchase with two lines, discount and VAT (VAT off first).
  v_lines := jsonb_build_array(
    jsonb_build_object('description', 'Exercise books', 'quantity', 100, 'rate_paisa', 5000, 'head_id', v_stationery),
    jsonb_build_object('description', 'Chalk boxes', 'quantity', 3, 'rate_paisa', 3333, 'head_id', v_stationery),
    jsonb_build_object('description', 'Desk repair', 'quantity', 1, 'rate_paisa', 100000, 'head_id', v_repair));
  perform pg_temp.ok('VAT refused while switched off',
    pg_temp.state_of(format('select public.post_purchase(%L, %L, %L, ''KB-1'', %L, 0, 1000, null, ''idem-p-pu-vat0'')',
      t_acct, v_sup, v_today, v_lines)) = '22023');
  insert into public.school_settings (school_id, key, value, effective_from, changed_by)
  values (v_school, 'vat_enabled', 'true', v_today, t_owner), (v_school, 'tds_enabled', 'true', v_today, t_owner);
  v_pu1 := public.post_purchase(t_acct, v_sup, v_today, 'KB-1', v_lines, 10001, 79000, 'Term books', 'idem-p-pu-0001');
  perform pg_temp.ok('purchase numbered PU-', (v_pu1 ->> 'purchase_no') ~ '^PU-.+-000001$', v_pu1::text);
  perform pg_temp.ok('same key gives the same purchase',
    (public.post_purchase(t_acct, v_sup, v_today, 'KB-1', v_lines, 10001, 79000, null, 'idem-p-pu-0001') ->> 'id') = v_pu1 ->> 'id');
  -- subtotal 5,00,000 + 9,999 + 1,00,000 = 6,09,999; less 10,001 + 79,000 VAT = 6,78,998
  perform pg_temp.ok('purchase total = lines - discount + VAT',
    (select subtotal_paisa = 609999 and total_paisa = 678998 from public.purchases where id = (v_pu1 ->> 'id')::uuid));
  perform pg_temp.ok('discount spread exactly over the lines',
    (select sum(net_paisa) = 609999 - 10001 from public.purchase_lines where purchase_id = (v_pu1 ->> 'id')::uuid));
  perform pg_temp.ok('ledger: Dr heads + VAT / Cr supplier payable',
    public.account_balance_on((select account_id from public.income_expense_heads where id = v_stationery), v_today)
    + public.account_balance_on((select account_id from public.income_expense_heads where id = v_repair), v_today) = 599998
    and public.account_balance_on(public.system_account(v_school, 'vat_receivable'), v_today) = 79000
    and public.supplier_ledger_balance(v_sup) = 500000 + 678998);
  perform pg_temp.ok('purchase did not touch cash or bank',
    not (select touches_cash_bank from public.journal_entries where id = (select journal_entry_id from public.purchases where id = (v_pu1 ->> 'id')::uuid)));
  perform pg_temp.ok('discount equal to the lines refused',
    pg_temp.state_of(format('select public.post_purchase(%L, %L, %L, null, %L, 609999, 0, null, ''idem-p-pu-bad1'')',
      t_acct, v_sup, v_today, v_lines)) = '22023');
  perform pg_temp.ok('income head refused on a purchase line',
    pg_temp.state_of(format('select public.post_purchase(%L, %L, %L, null, %L, 0, 0, null, ''idem-p-pu-bad2'')',
      t_acct, v_sup, v_today, jsonb_build_array(jsonb_build_object('quantity', 1, 'rate_paisa', 100,
        'head_id', public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"P Donation","kind":"income"}'))))) = '22023');
  perform pg_temp.ok('manager cannot post a purchase',
    pg_temp.state_of(format('select public.post_purchase(%L, %L, %L, null, %L, 0, 0, null, ''idem-p-pu-man1'')',
      t_manager, v_sup, v_today, v_lines)) = '42501');
  perform pg_temp.ok('back-dated purchase without a reason refused',
    pg_temp.state_of(format('select public.post_purchase(%L, %L, %L, null, %L, 0, 0, null, ''idem-p-pu-back'')',
      t_acct, v_sup2, v_today - 3, v_lines)) = 'P0001');

  -- 4. Supplier payments: against a purchase (with TDS) and on account.
  v_sp1 := public.post_supplier_payment(t_acct, v_sup, v_today, 300000, 3000, 'bank', v_bank, 'CHQ 9', null,
    jsonb_build_array(jsonb_build_object('purchase_id', v_pu1 ->> 'id', 'amount_paisa', 303000)), 'idem-p-sp-0001');
  perform pg_temp.ok('payment numbered SP-, fully allocated',
    (v_sp1 ->> 'payment_no') ~ '^SP-.+-000001$' and (v_sp1 ->> 'on_account_paisa')::bigint = 0, v_sp1::text);
  perform pg_temp.ok('purchase remaining after payment', public.purchase_remaining((v_pu1 ->> 'id')::uuid) = 678998 - 303000);
  perform pg_temp.ok('TDS payable and bank lowered by the net',
    public.account_balance_on(public.system_account(v_school, 'tds_payable'), v_today) = -3000
    and public.account_balance_on((select ledger_account_id from public.bank_accounts where id = v_bank), v_today) = 20000000 - 300000);
  perform pg_temp.ok('allocation above what is unpaid refused',
    pg_temp.state_of(format('select public.post_supplier_payment(%L, %L, %L, 900000, 0, ''cash'', null, null, null, %L, ''idem-p-sp-big'')',
      t_acct, v_sup, v_today, jsonb_build_array(jsonb_build_object('purchase_id', v_pu1 ->> 'id', 'amount_paisa', 900000)))) = '23514');
  perform pg_temp.ok('another supplier''s purchase refused',
    pg_temp.state_of(format('select public.post_supplier_payment(%L, %L, %L, 100, 0, ''cash'', null, null, null, %L, ''idem-p-sp-oth'')',
      t_acct, v_sup2, v_today, jsonb_build_array(jsonb_build_object('purchase_id', v_pu1 ->> 'id', 'amount_paisa', 100)))) = '22023');
  v_sp2 := public.post_supplier_payment(t_acct, v_sup, v_today, 200000, 0, 'cash', null, null, 'Advance', null, 'idem-p-sp-0002');
  perform pg_temp.ok('payment on account stays free', (v_sp2 ->> 'on_account_paisa')::bigint = 200000);
  perform public.allocate_supplier_payment(t_acct, (v_sp2 ->> 'id')::uuid,
    jsonb_build_array(jsonb_build_object('purchase_id', v_pu1 ->> 'id', 'amount_paisa', 150000)));
  perform pg_temp.ok('later allocation of the advance',
    public.supplier_payment_free((v_sp2 ->> 'id')::uuid) = 50000
    and public.purchase_remaining((v_pu1 ->> 'id')::uuid) = 678998 - 303000 - 150000);

  -- 5. Supplier balance equals the ledger (opening + purchases - payments incl. TDS).
  perform pg_temp.ok('supplier balance equals the ledger',
    public.supplier_ledger_balance(v_sup) = 500000 + 678998 - 303000 - 200000
    and (select coalesce(sum(total_paisa), 0) from public.purchases where supplier_id = v_sup and status = 'posted')
        + 500000 - (select coalesce(sum(amount_paisa + tds_paisa), 0) from public.supplier_payments where supplier_id = v_sup and status = 'posted')
        = public.supplier_ledger_balance(v_sup));
  v_list := pg_temp.as_user(t_manager, format('select public.list_purchases(%L, %L, null, null, 50, 0)::text', v_today - 1, v_today))::jsonb;
  perform pg_temp.ok('purchase register: total, VAT, unpaid',
    (v_list ->> 'total')::int = 1 and (v_list ->> 'total_paisa')::bigint = 678998 and (v_list ->> 'vat_paisa')::bigint = 79000
    and (v_list ->> 'unpaid_paisa')::bigint = 678998 - 453000, v_list::text);
  perform pg_temp.ok('supplier ledger via ledger_lines',
    (pg_temp.as_user(t_acct, format('select public.ledger_lines(null, ''supplier'', %L, null, null, 50, 0)::text', v_sup))::jsonb ->> 'total')::int = 4);

  -- 6. Day Book: purchases and supplier payments sections.
  v_day := pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('Day Book purchases section',
    (v_day #>> '{purchases,total_paisa}')::bigint = 678998 and jsonb_array_length(v_day #> '{purchases,rows}') = 1, v_day::text);
  perform pg_temp.ok('Day Book supplier payments section',
    (v_day #>> '{supplier_payments,total_paisa}')::bigint = 500000 and jsonb_array_length(v_day #> '{supplier_payments,rows}') = 2);

  -- 7. Closed day: a credit purchase dated in it is accepted and leaves cash and bank
  --    unchanged; a cash payment dated in it is refused.
  perform public.close_day(t_acct, v_today - 2,
    public.account_balance_on(public.system_account(v_school, 'cash'), v_today - 2), '[]', null, 'idem-p-close-1');
  v_pu2 := public.post_purchase(t_acct, v_sup2, v_today - 2, 'UH-7', jsonb_build_array(
    jsonb_build_object('description', 'Ties', 'quantity', 10, 'rate_paisa', 15000, 'head_id', v_stationery)),
    0, 0, null, 'idem-p-pu-0002', 'Bill came late');
  perform pg_temp.ok('credit purchase into a closed day accepted', (v_pu2 ->> 'purchase_no') is not null);
  perform pg_temp.ok('closed day cash and bank unchanged',
    (select cash_system_paisa from public.day_closes where school_id = v_school and close_date = v_today - 2 and reopened_at is null)
      = public.account_balance_on(public.system_account(v_school, 'cash'), v_today - 2)
    and (select (bank_snapshot -> 0 ->> 'closing_paisa')::bigint from public.day_closes where school_id = v_school and close_date = v_today - 2)
      = public.account_balance_on((select ledger_account_id from public.bank_accounts where id = v_bank), v_today - 2));
  perform pg_temp.ok('cash supplier payment into a closed day refused',
    pg_temp.state_of(format('select public.post_supplier_payment(%L, %L, %L, 1000, 0, ''cash'', null, null, null, null, ''idem-p-sp-closed'', ''late slip'')',
      t_acct, v_sup2, v_today - 2)) = 'P0001');

  -- 8. Reversal: a purchase reversal releases its allocations (payment on account again).
  v_pu3 := public.post_purchase(t_acct, v_sup2, v_today, null, jsonb_build_array(
    jsonb_build_object('description', 'Paint', 'quantity', 1, 'rate_paisa', 50000, 'head_id', v_repair)), 0, 0, null, 'idem-p-pu-0003');
  perform public.post_supplier_payment(t_acct, v_sup2, v_today, 50000, 0, 'cash', null, null, null,
    jsonb_build_array(jsonb_build_object('purchase_id', v_pu3 ->> 'id', 'amount_paisa', 50000)), 'idem-p-sp-0003');
  perform pg_temp.ok('manager cannot reverse a purchase',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''wrong bill'')', t_manager,
      (select journal_entry_id from public.purchases where id = (v_pu3 ->> 'id')::uuid))) = '42501');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.purchases where id = (v_pu3 ->> 'id')::uuid), 'Wrong supplier bill');
  perform pg_temp.ok('reversed purchase keeps its number, payment back on account',
    (select status = 'reversed' and purchase_no = v_pu3 ->> 'purchase_no' from public.purchases where id = (v_pu3 ->> 'id')::uuid)
    and public.supplier_payment_free((select id from public.supplier_payments where idempotency_key = 'idem-p-sp-0003')) = 50000);
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.supplier_payments where id = (v_sp2 ->> 'id')::uuid), 'Cash returned');
  perform pg_temp.ok('reversed supplier payment releases its allocation',
    public.purchase_remaining((v_pu1 ->> 'id')::uuid) = 678998 - 303000
    and (select status from public.supplier_payments where id = (v_sp2 ->> 'id')::uuid) = 'reversed');

  -- 9. Archive / delete rules.
  perform pg_temp.ok('used supplier cannot be deleted',
    pg_temp.state_of(format('select public.supplier_delete(%L, %L)', t_acct, v_sup)) = 'P0001');
  perform public.supplier_set_active(t_acct, v_sup2, false);
  perform pg_temp.ok('archived supplier refused on a new purchase',
    pg_temp.state_of(format('select public.post_purchase(%L, %L, %L, null, %L, 0, 0, null, ''idem-p-pu-arch'')',
      t_acct, v_sup2, v_today, v_lines)) = '22023');
  perform public.supplier_delete(t_acct, v_unused);
  perform pg_temp.ok('unused supplier deleted (soft)', (select deleted_at is not null from public.suppliers where id = v_unused));

  -- 10. Attachments: O/A add, at most 3, school folder only, M reads, removed softly.
  perform public.attachment_add(t_acct, 'purchase', (v_pu1 ->> 'id')::uuid, v_school || '/purchase/a1.pdf', 'bill.pdf', 'application/pdf', 1000);
  perform public.attachment_add(t_acct, 'purchase', (v_pu1 ->> 'id')::uuid, v_school || '/purchase/a2.jpg', 'bill.jpg', 'image/jpeg', 1000);
  perform public.attachment_add(t_owner, 'purchase', (v_pu1 ->> 'id')::uuid, v_school || '/purchase/a3.png', 'b.png', 'image/png', 1000);
  perform pg_temp.ok('fourth file refused',
    pg_temp.state_of(format('select public.attachment_add(%L, ''purchase'', %L, %L, ''x.pdf'', ''application/pdf'', 10)',
      t_acct, v_pu1 ->> 'id', v_school || '/purchase/a4.pdf')) = '23514');
  perform pg_temp.ok('file outside the school folder refused',
    pg_temp.state_of(format('select public.attachment_add(%L, ''voucher'', %L, ''other/voucher/x.pdf'', ''x.pdf'', ''application/pdf'', 10)',
      t_acct, v_pu1 ->> 'id')) in ('P0002', '22023'));
  perform pg_temp.ok('file over 2 MB refused',
    pg_temp.state_of(format('select public.attachment_add(%L, ''purchase'', %L, %L, ''x.pdf'', ''application/pdf'', 3000000)',
      t_acct, v_pu3 ->> 'id', v_school || '/purchase/big.pdf')) = '23514');
  perform pg_temp.ok('manager cannot attach',
    pg_temp.state_of(format('select public.attachment_add(%L, ''purchase'', %L, %L, ''x.pdf'', ''application/pdf'', 10)',
      t_manager, v_pu3 ->> 'id', v_school || '/purchase/m.pdf')) = '42501');
  perform pg_temp.ok('manager sees the 3 files',
    pg_temp.as_user(t_manager, format('select count(*)::text from public.attachments where owner_id = %L', v_pu1 ->> 'id')) = '3');
  perform public.attachment_remove(t_acct, (select id from public.attachments where path = v_school || '/purchase/a3.png'));
  perform pg_temp.ok('removed file hidden',
    pg_temp.as_user(t_manager, format('select count(*)::text from public.attachments where owner_id = %L', v_pu1 ->> 'id')) = '2');

  -- 11. Whole ledger balances; every change audited (own school only).
  perform pg_temp.ok('ledger balances', (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = v_school));
  perform pg_temp.ok('supplier, purchase, payment and file changes audited',
    (select count(distinct table_name) from public.audit_logs where school_id = v_school
     and table_name in ('suppliers', 'purchases', 'supplier_payments', 'attachments')) = 4
    and exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'supplier_payments' and action = 'allocate'));
  perform pg_temp.ok('teacher reads no purchases or payments',
    pg_temp.as_user(t_teacher, format('select count(*)::text from public.purchases where school_id = %L', v_school)) = '0'
    and pg_temp.as_user(t_teacher, format('select coalesce(public.list_supplier_payments(%L, %L, null, null, 50, 0)::text, ''null'')', v_today, v_today)) = 'null');
end;
$$;

do $$
begin
  raise notice 'Supplier and purchase checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
