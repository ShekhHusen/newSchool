-- T1.11 / T1.16 checks: CSV import of openings (dry run changes nothing, any error
-- imports nothing, re-import skips), student and ledger adjustments linked to the
-- original with a reason (dues follow, Student Receivable = dues), reversing an
-- adjustment, and the Owner-approval setting for reversals and adjustments.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School C").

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

-- Receivable on the ledger vs open dues (minus advances) of one school.
create function pg_temp.receivable_gap(p_school uuid) returns bigint
language sql as $$
  select (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from public.journal_lines l
          where l.account_id = public.system_account(p_school, 'student_receivable'))
       - ((select coalesce(sum(amount_paisa - concession_paisa - paid_paisa), 0) from public.dues
           where school_id = p_school and status in ('open', 'partial'))
          - (select coalesce(sum(u.left_paisa), 0) from public.students s cross join lateral public.student_unallocated(s.id) u
             where s.school_id = p_school));
$$;

insert into auth.users (id, email) values
  ('eb000000-0000-0000-0000-000000000001', 'owner@c.test'),
  ('eb000000-0000-0000-0000-000000000002', 'manager@c.test'),
  ('eb000000-0000-0000-0000-000000000003', 'acct@c.test'),
  ('eb000000-0000-0000-0000-000000000004', 'teacher@c.test');
insert into public.schools (id, name) values ('eb111111-0000-0000-0000-000000000000', 'Test School C');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('eb000000-0000-0000-0000-000000000001', 'eb111111-0000-0000-0000-000000000000', 'C Owner', 'cowner'),
  ('eb000000-0000-0000-0000-000000000002', 'eb111111-0000-0000-0000-000000000000', 'C Manager', 'cmanager'),
  ('eb000000-0000-0000-0000-000000000003', 'eb111111-0000-0000-0000-000000000000', 'C Acct', 'cacct'),
  ('eb000000-0000-0000-0000-000000000004', 'eb111111-0000-0000-0000-000000000000', 'C Teacher', 'cteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('eb111111-0000-0000-0000-000000000000', 'eb000000-0000-0000-0000-000000000001', 'owner'),
  ('eb111111-0000-0000-0000-000000000000', 'eb000000-0000-0000-0000-000000000002', 'manager'),
  ('eb111111-0000-0000-0000-000000000000', 'eb000000-0000-0000-0000-000000000003', 'accountant'),
  ('eb111111-0000-0000-0000-000000000000', 'eb000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'eb000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'eb000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'eb000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'eb000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'eb111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_class uuid; v_s1 uuid; v_s2 uuid; v_bank uuid; v_sup uuid; v_tie uuid; v_stationery uuid; v_repairs uuid;
  v_rows jsonb; v_res jsonb; v_entry uuid; v_adj jsonb; v_adj2 jsonb; v_req uuid; v_pv jsonb; v_tb jsonb;
begin
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"C Class","display_order":1}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"C-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Ram C"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"C-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Sita C"}', v_class)::jsonb);
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"C Bank","bank_name":"C"}');
  v_sup := public.supplier_save(t_acct, null, '{"name":"C Books"}');
  v_tie := public.item_save(t_acct, null, '{"name":"C Tie","category":"Uniform"}');
  v_stationery := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"C Stationery","kind":"expense"}');
  v_repairs := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"C Repairs","kind":"expense"}');

  -- 1. Openings CSV import (rows already parsed by the app).
  v_rows := jsonb_build_array(
    jsonb_build_object('row', 2, 'party_type', 'cash', 'key', '', 'as_of', v_today - 10, 'amount_paisa', 2500000),
    jsonb_build_object('row', 3, 'party_type', 'bank', 'key', 'c bank', 'as_of', v_today - 10, 'amount_paisa', 10000000),
    jsonb_build_object('row', 4, 'party_type', 'student', 'key', 'c-1', 'as_of', v_today - 10, 'amount_paisa', 120000,
                       'old_ledger_name', 'Ram old'),
    jsonb_build_object('row', 5, 'party_type', 'supplier', 'key', 'C Books', 'as_of', v_today - 10, 'amount_paisa', 300000),
    jsonb_build_object('row', 6, 'party_type', 'stock', 'key', 'C Tie', 'as_of', v_today - 10, 'quantity', 10, 'rate_paisa', 10000),
    jsonb_build_object('row', 7, 'party_type', 'student', 'key', 'NOPE-9', 'as_of', v_today - 10, 'amount_paisa', 100));
  v_res := public.opening_import(t_acct, v_rows, true);
  perform pg_temp.ok('dry run reports the bad row, 5 good',
    (v_res ->> 'posted')::int = 5 and jsonb_array_length(v_res -> 'errors') = 1
    and (v_res #>> '{errors,0,row}')::int = 7 and v_res #>> '{errors,0,message}' like 'Student "NOPE-9" not found%', v_res::text);
  perform pg_temp.ok('dry run posted nothing',
    not exists (select 1 from public.opening_balances where school_id = v_school)
    and not exists (select 1 from public.journal_entries where school_id = v_school));
  v_res := public.opening_import(t_acct, v_rows, false);
  perform pg_temp.ok('real run with an error imports nothing',
    (v_res ->> 'posted')::int = 0 and not exists (select 1 from public.opening_balances where school_id = v_school));
  v_res := public.opening_import(t_acct, v_rows - 5, false, '198.51.100.7');
  perform pg_temp.ok('clean file imports every row', (v_res ->> 'posted')::int = 5, v_res::text);
  v_tb := pg_temp.as_user(t_acct, 'select public.trial_balance()::text')::jsonb;
  perform pg_temp.ok('trial balance balanced after openings',
    (v_tb ->> 'total_debit_paisa')::bigint = (v_tb ->> 'total_credit_paisa')::bigint, v_tb::text);
  perform pg_temp.ok('student opening is in dues and the ledger',
    (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 120000
    and (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'ledger_balance_paisa')::bigint = 120000);
  perform pg_temp.ok('supplier and stock openings in their ledgers',
    public.supplier_ledger_balance(v_sup) = 300000
    and (select stock_qty from public.item_variants where item_id = v_tie) = 10);
  v_res := public.opening_import(t_acct, v_rows - 5, false);
  perform pg_temp.ok('re-import skips what is posted', (v_res ->> 'posted')::int = 0 and jsonb_array_length(v_res -> 'skipped') = 5);
  perform pg_temp.ok('manager cannot import openings',
    pg_temp.state_of(format('select public.opening_import(%L, %L, true)', t_manager, v_rows)) = '42501');
  perform pg_temp.ok('each real import run audited (dry runs and refused runs are not)',
    (select count(*) from public.audit_logs where school_id = v_school
     and action = 'import' and table_name = 'opening_balances') = 2);

  -- 2. Student adjustment: reduce the opening due by Rs. 200, then add Rs. 50.
  v_entry := (select journal_entry_id from public.opening_balances where school_id = v_school and party_type = 'student');
  perform pg_temp.ok('adjustment needs a reason',
    pg_temp.state_of(format('select public.post_student_adjustment(%L, %L, %L, ''reduce'', 20000, null, '''', ''idem-c-adj-0'')',
      t_acct, v_entry, v_s1)) = '22023');
  perform pg_temp.ok('cannot reduce below zero',
    pg_temp.state_of(format('select public.post_student_adjustment(%L, %L, %L, ''reduce'', 120001, null, ''Too much'', ''idem-c-adj-big'')',
      t_acct, v_entry, v_s1)) = '23514');
  perform pg_temp.ok('manager cannot adjust',
    pg_temp.state_of(format('select public.post_student_adjustment(%L, %L, %L, ''reduce'', 100, null, ''Manager try'', ''idem-c-adj-m'')',
      t_manager, v_entry, v_s1)) = '42501');
  v_adj := public.post_student_adjustment(t_acct, v_entry, v_s1, 'reduce', 20000, null, 'Old ledger double counted', 'idem-c-adj-1');
  perform pg_temp.ok('same key, one adjustment',
    (public.post_student_adjustment(t_acct, v_entry, v_s1, 'reduce', 20000, null, 'Old ledger double counted', 'idem-c-adj-1') ->> 'id') = v_adj ->> 'id');
  perform pg_temp.ok('reduce lowers the due and is linked to the original',
    (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 100000
    and (select adjustment_of = v_entry and source_type = 'adjustment' and reason = 'Old ledger double counted'
         from public.journal_entries where id = (v_adj ->> 'journal_entry_id')::uuid));
  v_adj2 := public.post_student_adjustment(t_owner, v_entry, v_s1, 'increase', 5000, null, 'Late form fee missed', 'idem-c-adj-2');
  perform pg_temp.ok('increase adds a due', (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 105000);
  perform pg_temp.ok('Student Receivable = dues after adjustments', pg_temp.receivable_gap(v_school) = 0);
  perform public.reverse_entry(t_acct, (v_adj ->> 'journal_entry_id')::uuid, 'Was right after all');
  perform pg_temp.ok('reversing the reduction restores the due',
    (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 125000
    and (select status from public.entry_adjustments where id = (v_adj ->> 'id')::uuid) = 'reversed'
    and pg_temp.receivable_gap(v_school) = 0);
  perform public.reverse_entry(t_acct, (v_adj2 ->> 'journal_entry_id')::uuid, 'Fee waived');
  perform pg_temp.ok('reversing the increase voids its due',
    (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 120000
    and pg_temp.receivable_gap(v_school) = 0);

  -- 3. Ledger adjustment: move Rs. 100 from Repairs to Stationery on a voucher.
  v_pv := public.post_voucher(t_acct, v_today, 'expense', 'Shop', v_repairs, 50000, 'cash', null, null, null, null, null, 'idem-c-pv-0001');
  perform pg_temp.ok('control accounts refused',
    pg_temp.state_of(format('select public.post_ledger_adjustment(%L, %L, %L, %L, 100, null, ''wrong'', ''idem-c-ladj-x'')',
      t_acct, (select journal_entry_id from public.vouchers where id = (v_pv ->> 'id')::uuid),
      public.system_account(v_school, 'student_receivable'), public.system_account(v_school, 'other_expense'))) = '22023');
  perform public.post_ledger_adjustment(t_acct, (select journal_entry_id from public.vouchers where id = (v_pv ->> 'id')::uuid),
    (select account_id from public.income_expense_heads where id = v_stationery),
    (select account_id from public.income_expense_heads where id = v_repairs), 10000, null, 'Part was stationery', 'idem-c-ladj-1');
  perform pg_temp.ok('ledger adjustment moved the amount',
    public.account_balance_on((select account_id from public.income_expense_heads where id = v_repairs), v_today) = 40000
    and public.account_balance_on((select account_id from public.income_expense_heads where id = v_stationery), v_today) = 10000);
  perform pg_temp.ok('adjustment register (manager reads)',
    (pg_temp.as_user(t_manager, format('select public.list_adjustments(%L, %L, 50, 0)::text', v_today - 1, v_today))::jsonb ->> 'total')::int = 3);
  perform pg_temp.ok('entry search finds the voucher by number',
    (pg_temp.as_user(t_acct, format('select public.list_entries(%L, %L, %L, 50, 0)::text', v_today - 30, v_today, v_pv ->> 'voucher_no'))::jsonb ->> 'total')::int >= 1);
  perform pg_temp.ok('teacher reads no entries',
    pg_temp.as_user(t_teacher, format('select coalesce(public.list_entries(%L, %L, null, 50, 0)::text, ''null'')', v_today, v_today)) = 'null');

  -- 4. Owner approval on: the Accountant's reversal waits; the Owner approves or rejects.
  insert into public.school_settings (school_id, key, value, effective_from, changed_by)
  values (v_school, 'owner_approval_reversals_salary', 'true', v_today, t_owner);
  perform pg_temp.ok('accountant reversal refused while approval is on',
    pg_temp.msg_of(format('select public.reverse_entry(%L, %L, ''Paid twice'')', t_acct,
      (select journal_entry_id from public.vouchers where id = (v_pv ->> 'id')::uuid))) like 'APPROVAL_PENDING:%');
  perform pg_temp.ok('accountant adjustment refused while approval is on',
    pg_temp.msg_of(format('select public.post_student_adjustment(%L, %L, %L, ''reduce'', 100, null, ''Small fix'', ''idem-c-adj-3'')',
      t_acct, v_entry, v_s1)) like 'APPROVAL_PENDING:%');
  v_req := public.request_correction(t_acct, 'reverse', (select journal_entry_id from public.vouchers where id = (v_pv ->> 'id')::uuid),
    'Paid twice', '{}', 'idem-c-req-0001');
  perform pg_temp.ok('second request for the same reversal refused',
    pg_temp.state_of(format('select public.request_correction(%L, ''reverse'', %L, ''again'', ''{}'', ''idem-c-req-0002'')', t_acct,
      (select journal_entry_id from public.vouchers where id = (v_pv ->> 'id')::uuid))) = '23505');
  perform pg_temp.ok('accountant cannot approve',
    pg_temp.state_of(format('select public.decide_correction(%L, %L, true)', t_acct, v_req)) = '42501');
  perform pg_temp.ok('voucher still posted while waiting',
    (select status from public.vouchers where id = (v_pv ->> 'id')::uuid) = 'posted'
    and (pg_temp.as_user(t_owner, 'select public.list_correction_requests(''pending'', 50, 0)::text')::jsonb ->> 'total')::int = 1);
  perform public.decide_correction(t_owner, v_req, true, null);
  perform pg_temp.ok('approved: voucher reversed, request approved',
    (select status from public.vouchers where id = (v_pv ->> 'id')::uuid) = 'reversed'
    and (select status = 'approved' and result_entry_id is not null and decided_by = t_owner
         from public.correction_requests where id = v_req));
  v_req := public.request_correction(t_acct, 'student_adjustment', v_entry, 'Scholarship from old school',
    jsonb_build_object('student_id', v_s1, 'direction', 'reduce', 'amount_paisa', 10000), 'idem-c-req-0003');
  perform pg_temp.ok('reject needs a reason',
    pg_temp.state_of(format('select public.decide_correction(%L, %L, false, '''')', t_owner, v_req)) = '22023');
  perform public.decide_correction(t_owner, v_req, false, 'No proof given');
  perform pg_temp.ok('rejected: nothing posted',
    (select status from public.correction_requests where id = v_req) = 'rejected'
    and (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 120000);
  v_req := public.request_correction(t_acct, 'student_adjustment', v_entry, 'Scholarship approved',
    jsonb_build_object('student_id', v_s1, 'direction', 'reduce', 'amount_paisa', 10000), 'idem-c-req-0004');
  perform public.decide_correction(t_owner, v_req, true, 'ok');
  perform pg_temp.ok('approved adjustment posted by the Owner',
    (pg_temp.as_user(t_acct, format('select public.student_dues(%L)::text', v_s1))::jsonb ->> 'due_paisa')::bigint = 110000
    and pg_temp.receivable_gap(v_school) = 0);
  perform pg_temp.ok('owner reverses directly while approval is on',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''Owner fix'')', t_owner,
      (select result_entry_id from public.correction_requests where id = v_req))) = 'none');

  -- 5. Ledger whole; requests and decisions audited.
  perform pg_temp.ok('ledger balances', (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = v_school));
  perform pg_temp.ok('requests and decisions audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'correction_requests'
     and action in ('request', 'approve', 'reject')) = 6);
end;
$$;

do $$
begin
  raise notice 'Corrections and opening import checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
