-- T1.21 role matrix for Phase 1 money (PRD §4): every posting function refuses the
-- Manager and the Teacher (42501) before reading its arguments; the Owner-only ones
-- (reopen a day, decide a correction) refuse the Accountant too; every money read gives
-- a Teacher nothing; app users cannot write money tables directly (RLS + grants).
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School R").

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
  ('ed000000-0000-0000-0000-000000000001', 'owner@r.test'),
  ('ed000000-0000-0000-0000-000000000002', 'manager@r.test'),
  ('ed000000-0000-0000-0000-000000000003', 'acct@r.test'),
  ('ed000000-0000-0000-0000-000000000004', 'teacher@r.test');
insert into public.schools (id, name) values ('ed111111-0000-0000-0000-000000000000', 'Test School R');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ed000000-0000-0000-0000-000000000001', 'ed111111-0000-0000-0000-000000000000', 'R Owner', 'rowner'),
  ('ed000000-0000-0000-0000-000000000002', 'ed111111-0000-0000-0000-000000000000', 'R Manager', 'rmanager'),
  ('ed000000-0000-0000-0000-000000000003', 'ed111111-0000-0000-0000-000000000000', 'R Acct', 'racct'),
  ('ed000000-0000-0000-0000-000000000004', 'ed111111-0000-0000-0000-000000000000', 'R Teacher', 'rteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('ed111111-0000-0000-0000-000000000000', 'ed000000-0000-0000-0000-000000000001', 'owner'),
  ('ed111111-0000-0000-0000-000000000000', 'ed000000-0000-0000-0000-000000000002', 'manager'),
  ('ed111111-0000-0000-0000-000000000000', 'ed000000-0000-0000-0000-000000000003', 'accountant'),
  ('ed111111-0000-0000-0000-000000000000', 'ed000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_manager constant uuid := 'ed000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'ed000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'ed000000-0000-0000-0000-000000000004';
  v_today date := public.kathmandu_today();
  v_call text;
  v_actor uuid;
  v_read text;
  v_table text;
  -- %1$L = actor, %2$L = today. Arguments after the actor are dummies: the role check runs first.
  v_posters text[] := array[
    'select public.collect_payment(%1$L, null, %2$L, ''cash'', null, 1, 0, null, null, null, null, null, null, null, ''idem-r-0001'')',
    'select public.post_journal_receipt(%1$L, %2$L, ''x'', null, null, null, 1, ''cash'', null, null, null, ''idem-r-0002'')',
    'select public.post_voucher(%1$L, %2$L, ''expense'', ''x'', null, 1, ''cash'', null, null, null, null, null, ''idem-r-0003'')',
    'select public.generate_dues(%1$L, 2083::smallint, 1::smallint, ''{}''::uuid[], %2$L, ''{}''::uuid[], null, ''idem-r-0004'')',
    'select public.post_opening_balance(%1$L, ''cash'', null, %2$L, 1)',
    'select public.post_manual_journal(%1$L, %2$L, ''x'', ''[]'', ''idem-r-0005'')',
    'select public.close_day(%1$L, %2$L, 0, ''[]'', null, ''idem-r-0006'')',
    'select public.reverse_entry(%1$L, null, ''reason'')',
    'select public.money_master_save(%1$L, ''bank_accounts'', null, ''{}'')',
    'select public.supplier_save(%1$L, null, ''{}'')',
    'select public.supplier_set_active(%1$L, null, true)',
    'select public.supplier_delete(%1$L, null)',
    'select public.post_purchase(%1$L, null, %2$L, null, ''[]'', 0, 0, null, ''idem-r-0007'')',
    'select public.post_supplier_payment(%1$L, null, %2$L, 1, 0, ''cash'', null, null, null, null, ''idem-r-0008'')',
    'select public.allocate_supplier_payment(%1$L, null, ''[]'')',
    'select public.attachment_add(%1$L, ''purchase'', null, ''x'', ''x'', ''image/png'', 1)',
    'select public.attachment_remove(%1$L, null)',
    'select public.item_save(%1$L, null, ''{}'')',
    'select public.variant_save(%1$L, null, null, ''{}'')',
    'select public.item_set_active(%1$L, ''item'', null, true)',
    'select public.item_delete(%1$L, ''item'', null)',
    'select public.post_stock_opening(%1$L, null, %2$L, 1, 1)',
    'select public.post_stock_adjustment(%1$L, null, %2$L, 1, 1, ''reason'', ''idem-r-0009'')',
    'select public.post_sale(%1$L, %2$L, ''other'', null, ''x'', ''cash'', null, ''[]'', 0, null, ''idem-r-0010'')',
    'select public.post_student_adjustment(%1$L, null, null, ''reduce'', 1, null, ''reason'', ''idem-r-0011'')',
    'select public.post_ledger_adjustment(%1$L, null, null, null, 1, null, ''reason'', ''idem-r-0012'')',
    'select public.request_correction(%1$L, ''reverse'', null, ''reason'', ''{}'', ''idem-r-0013'')',
    'select public.opening_import(%1$L, ''[]'', true)'];
  v_owner_only text[] := array[
    'select public.reopen_day(%1$L, %2$L, ''reason'')',
    'select public.decide_correction(%1$L, null, true)'];
  v_readers text[] := array[
    'select public.trial_balance()', 'select public.ledger_lines(null, ''student'', null)',
    'select public.day_book(%2$L)', 'select public.list_payments(%2$L, %2$L)', 'select public.list_dues_runs()',
    'select public.list_openings()', 'select public.list_journal_receipts(%2$L, %2$L)', 'select public.list_vouchers(%2$L, %2$L)',
    'select public.list_suppliers()', 'select public.list_purchases(%2$L, %2$L)', 'select public.get_purchase(null)',
    'select public.list_supplier_payments(%2$L, %2$L)', 'select public.supplier_open_items(null)',
    'select public.list_items()', 'select public.list_variants(null)', 'select public.variant_lookup(null)',
    'select public.list_stock()', 'select public.stock_ledger(null, %2$L, %2$L)', 'select public.list_sales(%2$L, %2$L)',
    'select public.list_entries(%2$L, %2$L)', 'select public.list_adjustments(%2$L, %2$L)',
    'select public.list_correction_requests()', 'select public.adjustable_accounts()'];
  v_tables text[] := array['journal_entries', 'payments', 'vouchers', 'suppliers', 'purchases', 'supplier_payments',
    'items', 'item_variants', 'stock_movements', 'sales', 'entry_adjustments', 'correction_requests', 'attachments'];
begin
  foreach v_call in array v_posters loop
    foreach v_actor in array array[t_manager, t_teacher] loop
      perform pg_temp.ok('refused for M/T: ' || v_call,
        pg_temp.state_of(format(v_call, v_actor, v_today)) = '42501', format(v_call, v_actor, v_today));
    end loop;
  end loop;
  foreach v_call in array v_owner_only loop
    foreach v_actor in array array[t_manager, t_acct, t_teacher] loop
      perform pg_temp.ok('Owner only: ' || v_call, pg_temp.state_of(format(v_call, v_actor, v_today)) = '42501');
    end loop;
  end loop;
  foreach v_read in array v_readers loop
    perform pg_temp.ok('teacher reads nothing: ' || v_read,
      pg_temp.as_user(t_teacher, format('select coalesce((%s)::text, ''null'')', format(v_read, null, v_today))) = 'null',
      pg_temp.as_user(t_teacher, format('select coalesce((%s)::text, ''null'')', format(v_read, null, v_today))));
  end loop;
  foreach v_table in array v_tables loop
    perform pg_temp.ok('accountant cannot write ' || v_table || ' directly',
      pg_temp.as_user(t_acct, format('delete from public.%I where false returning 1', v_table)) like 'ERROR:42501'
      and pg_temp.as_user(t_acct, format('update public.%I set school_id = school_id where false returning 1', v_table)) like 'ERROR:42501');
  end loop;
  perform pg_temp.ok('teacher dashboard has no money',
    pg_temp.as_user(t_teacher, format('select public.dashboard(%L, %L)::text', v_today, v_today))::jsonb ->> 'role' = 'teacher');
end;
$$;

do $$
begin
  raise notice 'Phase 1 role matrix: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
