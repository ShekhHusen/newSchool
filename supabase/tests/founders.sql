-- T4.1 checks (D-122): founders master, capital in and withdrawals through post_journal,
-- overdraw rules (founder balance and cash/bank), numbering, idempotency, back-dating,
-- reversal (REVERSED, overdraw on reversing capital, Owner approval), statement,
-- Day Book sections, reconciliation, rights and grants. Own ids only ("Test School F").
-- Pass = no error. Rolled back.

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

-- sqlstate, or sqlstate + ':' + the CODE prefix of a P0001 rule message.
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
  ('f4000000-0000-0000-0000-000000000001', 'owner@f.test'),
  ('f4000000-0000-0000-0000-000000000002', 'manager@f.test'),
  ('f4000000-0000-0000-0000-000000000003', 'acct@f.test'),
  ('f4000000-0000-0000-0000-000000000004', 'teacher@f.test'),
  ('f4000000-0000-0000-0000-000000000005', 'owner@g.test');
insert into public.schools (id, name) values
  ('f4111111-0000-0000-0000-000000000000', 'Test School F'),
  ('f4222222-0000-0000-0000-000000000000', 'Test School G');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f4000000-0000-0000-0000-000000000001', 'f4111111-0000-0000-0000-000000000000', 'F Owner', 'fowner'),
  ('f4000000-0000-0000-0000-000000000002', 'f4111111-0000-0000-0000-000000000000', 'F Manager', 'fmanager'),
  ('f4000000-0000-0000-0000-000000000003', 'f4111111-0000-0000-0000-000000000000', 'F Acct', 'facct'),
  ('f4000000-0000-0000-0000-000000000004', 'f4111111-0000-0000-0000-000000000000', 'F Teacher', 'fteacher'),
  ('f4000000-0000-0000-0000-000000000005', 'f4222222-0000-0000-0000-000000000000', 'G Owner', 'gowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f4111111-0000-0000-0000-000000000000', 'f4000000-0000-0000-0000-000000000001', 'owner'),
  ('f4111111-0000-0000-0000-000000000000', 'f4000000-0000-0000-0000-000000000002', 'manager'),
  ('f4111111-0000-0000-0000-000000000000', 'f4000000-0000-0000-0000-000000000003', 'accountant'),
  ('f4111111-0000-0000-0000-000000000000', 'f4000000-0000-0000-0000-000000000004', 'teacher'),
  ('f4222222-0000-0000-0000-000000000000', 'f4000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'f4000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f4000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f4000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f4000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'f4000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'f4111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bank uuid; v_a uuid; v_b uuid; v_unused uuid;
  v_e1 jsonb; v_e2 jsonb; v_e3 jsonb; v_e4 jsonb; v_e5 jsonb; v_e6 jsonb; v_e7 jsonb; v_req uuid;
  v_json jsonb; v_rec jsonb; v_entry uuid;
begin
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null, '{"name":"F Bank","bank_name":"F"}');

  -- 1. Master: Owner writes; others refused; duplicates and bad share refused; O/M/A read.
  v_a := public.founder_save(t_owner, null, '{"name":"Ram Founder","phone":"9800000011","share_percent":"60"}');
  v_b := public.founder_save(t_owner, null, '{"name":"Sita Founder","share_percent":40}');
  v_unused := public.founder_save(t_owner, null, '{"name":"Never Used"}');
  perform pg_temp.ok('accountant cannot save a founder',
    pg_temp.state_of(format('select public.founder_save(%L, null, ''{"name":"A F"}'')', t_acct)) = '42501');
  perform pg_temp.ok('manager cannot save a founder',
    pg_temp.state_of(format('select public.founder_save(%L, null, ''{"name":"M F"}'')', t_manager)) = '42501');
  perform pg_temp.ok('teacher cannot save a founder',
    pg_temp.state_of(format('select public.founder_save(%L, null, ''{"name":"T F"}'')', t_teacher)) = '42501');
  perform pg_temp.ok('duplicate founder name refused',
    pg_temp.state_of(format('select public.founder_save(%L, null, ''{"name":" ram founder "}'')', t_owner)) = '23505');
  perform pg_temp.ok('share above 100 refused',
    pg_temp.state_of(format('select public.founder_save(%L, null, ''{"name":"X","share_percent":101}'')', t_owner)) = '22023');
  perform public.founder_save(t_owner, v_a, '{"address":"Pokhara"}');
  perform pg_temp.ok('edit keeps other fields',
    (select name = 'Ram Founder' and address = 'Pokhara' and phone = '9800000011' and share_percent = 60
     from public.founders where id = v_a));
  perform pg_temp.ok('founder save is audited',
    (select count(*) from public.audit_logs where table_name = 'founders' and record_id = v_a::text) = 2);
  perform pg_temp.ok('owner and accountant read founders',
    (pg_temp.as_user(t_owner, 'select public.list_founders(null, false, 50, 0)::text')::jsonb ->> 'total')::int = 3
    and (pg_temp.as_user(t_acct, 'select public.list_founders(null, false, 50, 0)::text')::jsonb ->> 'total')::int = 3);
  -- T4.5 (D-127): the Manager reads no founder data (function and table).
  perform pg_temp.ok('manager reads no founders',
    pg_temp.as_user(t_manager, 'select coalesce(public.list_founders(null, false, 50, 0)::text, ''null'')') = 'null'
    and pg_temp.as_user(t_manager, format('select count(*)::text from public.founders where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('teacher reads no founders',
    pg_temp.as_user(t_teacher, 'select coalesce(public.list_founders(null, false, 50, 0)::text, ''null'')') = 'null'
    and pg_temp.as_user(t_teacher, format('select count(*)::text from public.founders where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('another school reads no founders',
    (pg_temp.as_user(t_other, 'select public.list_founders(null, false, 50, 0)::text')::jsonb ->> 'total')::int = 0);

  -- 2. Capital in: Ram Rs. 2,00,000 by bank and Rs. 50,000 cash; Sita Rs. 1,00,000 by bank.
  v_e1 := public.post_founder_entry(t_owner, v_a, v_today, 'capital_in', 20000000, 'bank', v_bank, 'CHQ-1', 'Start-up', 'idem-f-0001');
  v_e2 := public.post_founder_entry(t_owner, v_a, v_today, 'capital_in', 5000000, 'cash', null, null, null, 'idem-f-0002');
  v_e3 := public.post_founder_entry(t_owner, v_b, v_today, 'capital_in', 10000000, 'bank', v_bank, null, null, 'idem-f-0003');
  perform pg_temp.ok('founder entry numbered FE-', (v_e1 ->> 'entry_no') ~ '^FE-.+-000001$' and (v_e3 ->> 'entry_no') ~ '-000003$', v_e1::text);
  perform pg_temp.ok('same key gives the same entry',
    (public.post_founder_entry(t_owner, v_a, v_today, 'capital_in', 20000000, 'bank', v_bank, null, null, 'idem-f-0001') ->> 'id') = v_e1 ->> 'id'
    and (select count(*) from public.founder_entries where founder_id = v_a) = 2);
  v_entry := (select journal_entry_id from public.founder_entries where id = (v_e1 ->> 'id')::uuid);
  perform pg_temp.ok('capital in: Dr bank / Cr Founder Capital (party founder)',
    (select count(*) = 2
       and sum(debit_paisa) filter (where account_id = (select ledger_account_id from public.bank_accounts where id = v_bank)) = 20000000
       and sum(credit_paisa) filter (where account_id = public.system_account(v_school, 'founder_capital')
                                     and party_type = 'founder' and party_id = v_a) = 20000000
     from public.journal_lines where entry_id = v_entry));
  perform pg_temp.ok('entry source is the founder entry',
    (select source_type = 'founder_entry' and source_id = (v_e1 ->> 'id')::uuid and document_no = v_e1 ->> 'entry_no'
     from public.journal_entries where id = v_entry));
  perform pg_temp.ok('founder balance = capital in', public.founder_balance(v_a) = 25000000);

  -- 3. Only the Owner posts.
  perform pg_temp.ok('accountant cannot post a founder entry',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''cash'', null, null, null, ''idem-f-acct'')',
      t_acct, v_a, v_today)) = '42501');
  perform pg_temp.ok('manager cannot post a founder entry',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''cash'', null, null, null, ''idem-f-mgr1'')',
      t_manager, v_a, v_today)) = '42501');
  perform pg_temp.ok('teacher cannot post a founder entry',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''cash'', null, null, null, ''idem-f-tch1'')',
      t_teacher, v_a, v_today)) = '42501');
  perform pg_temp.ok('another school''s owner cannot post for this founder',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''cash'', null, null, null, ''idem-f-oth1'')',
      t_other, v_a, v_today)) = 'P0002');
  perform pg_temp.ok('bank method needs a bank account',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''bank'', null, null, null, ''idem-f-nob1'')',
      t_owner, v_a, v_today)) = '22023');
  perform pg_temp.ok('zero amount refused',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 0, ''cash'', null, null, null, ''idem-f-zero'')',
      t_owner, v_a, v_today)) = '22023');
  perform pg_temp.ok('future date refused',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''cash'', null, null, null, ''idem-f-futr'')',
      t_owner, v_a, v_today + 1)) = '22023');
  perform pg_temp.ok('back-dated without a reason refused (post_journal rule)',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''bank'', %L, null, null, ''idem-f-back'')',
      t_owner, v_a, v_today - 1, v_bank)) = 'P0001:BACKDATED');

  -- 4. Overdraw rules.
  perform pg_temp.ok('withdrawal above the founder balance refused',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''withdrawal'', 25000001, ''bank'', %L, null, null, ''idem-f-ovr1'')',
      t_owner, v_a, v_today, v_bank)) = 'P0001:OVERDRAWN');
  perform pg_temp.ok('cash withdrawal above cash in hand refused',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''withdrawal'', 5000001, ''cash'', null, null, null, ''idem-f-ovr2'')',
      t_owner, v_a, v_today)) = 'P0001:OVERDRAWN');
  v_e4 := public.post_founder_entry(t_owner, v_a, v_today, 'withdrawal', 3000000, 'cash', null, null, 'Personal', 'idem-f-0004');
  v_entry := (select journal_entry_id from public.founder_entries where id = (v_e4 ->> 'id')::uuid);
  perform pg_temp.ok('withdrawal: Dr Founder Drawings (party founder) / Cr Cash',
    (select sum(debit_paisa) filter (where account_id = public.system_account(v_school, 'founder_drawings')
                                     and party_id = v_a) = 3000000
        and sum(credit_paisa) filter (where account_id = public.system_account(v_school, 'cash')) = 3000000
     from public.journal_lines where entry_id = v_entry));
  perform pg_temp.ok('balance after withdrawal', public.founder_balance(v_a) = 22000000
    and public.account_balance_on(public.system_account(v_school, 'cash'), v_today) = 2000000);
  perform pg_temp.ok('founder entry is audited',
    exists (select 1 from public.audit_logs where table_name = 'founder_entries' and record_id = v_e4 ->> 'id'));

  -- 5. Lists and statement.
  v_json := pg_temp.as_user(t_acct, 'select public.list_founders(null, false, 50, 0)::text')::jsonb;
  perform pg_temp.ok('list shows capital in, withdrawn and balance',
    (select (r ->> 'capital_in_paisa')::bigint = 25000000 and (r ->> 'withdrawn_paisa')::bigint = 3000000
            and (r ->> 'balance_paisa')::bigint = 22000000 and (r ->> 'used')::boolean
     from jsonb_array_elements(v_json -> 'rows') r where r ->> 'id' = v_a::text)
    and (v_json ->> 'total_balance_paisa')::bigint = 32000000, v_json::text);
  v_json := pg_temp.as_user(t_acct, format('select public.list_founder_entries(%L, %L, null, null, 50, 0)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('entry register totals', (v_json ->> 'total')::int = 4
    and (v_json ->> 'capital_in_paisa')::bigint = 35000000 and (v_json ->> 'withdrawn_paisa')::bigint = 3000000
    and (v_json ->> 'total_paisa')::bigint = 32000000, v_json::text);
  v_json := pg_temp.as_user(t_acct, format('select public.founder_statement(%L, %L, %L, 2, 0)::text', v_a, v_today, v_today))::jsonb;
  perform pg_temp.ok('statement: paged lines, closing = −balance',
    (v_json ->> 'total')::int = 3 and jsonb_array_length(v_json -> 'rows') = 2
    and (v_json ->> 'closing_paisa')::bigint = -22000000 and (v_json ->> 'opening_paisa')::bigint = 0
    and (v_json ->> 'total_credit_paisa')::bigint = 25000000 and (v_json ->> 'total_debit_paisa')::bigint = 3000000
    and v_json -> 'founder' ->> 'name' = 'Ram Founder', v_json::text);
  perform pg_temp.ok('statement opening before the range',
    (pg_temp.as_user(t_owner, format('select public.founder_statement(%L, %L, %L, 50, 0)::text', v_a, v_today + 1, v_today + 1))::jsonb
       ->> 'opening_paisa')::bigint = -22000000);
  perform pg_temp.ok('manager gets no entries, statement or founder ledger lines',
    pg_temp.as_user(t_manager, format('select coalesce(public.list_founder_entries(%L, %L)::text, ''null'')', v_today, v_today)) = 'null'
    and pg_temp.as_user(t_manager, format('select coalesce(public.founder_statement(%L)::text, ''null'')', v_a)) = 'null'
    and pg_temp.as_user(t_manager, format('select coalesce(public.ledger_lines(null, ''founder'', %L)::text, ''null'')', v_a)) = 'null'
    and pg_temp.as_user(t_manager, format('select coalesce(public.ledger_lines(%L)::text, ''null'')',
          public.system_account(v_school, 'founder_capital'))) = 'null'
    and pg_temp.as_user(t_manager, 'select count(*)::text from public.founder_entries') = '0');
  perform pg_temp.ok('teacher and another school get no statement',
    pg_temp.as_user(t_teacher, format('select coalesce(public.founder_statement(%L)::text, ''null'')', v_a)) = 'null'
    and pg_temp.as_user(t_other, format('select coalesce(public.founder_statement(%L)::text, ''null'')', v_a)) = 'null');

  -- 6. Day Book and reconciliation.
  v_json := pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('Day Book: capital in under receipts, withdrawal under payments',
    (select count(*) from jsonb_array_elements(v_json -> 'journal_receipts' -> 'rows') r where r ->> 'head_name' = 'Founder capital') = 3
    and (v_json -> 'journal_receipts' ->> 'total_paisa')::bigint = 35000000
    and (select count(*) from jsonb_array_elements(v_json -> 'vouchers' -> 'rows') r
         where r ->> 'head_name' = 'Founder withdrawal' and r ->> 'paid_to' = 'Ram Founder') = 1
    and (v_json -> 'vouchers' ->> 'total_paisa')::bigint = 3000000
    and (v_json -> 'position' ->> 'cash_closing_paisa')::bigint = 2000000, v_json::text);
  v_rec := pg_temp.as_user(t_manager, 'select public.reconciliation()::text')::jsonb;
  perform pg_temp.ok('reconciliation has a founders check and is OK',
    (v_rec ->> 'ok')::boolean and (select (c ->> 'ok')::boolean and (c ->> 'ledger_paisa')::bigint = 32000000
      from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'founders'), v_rec::text);

  -- 7. Reversal.
  v_e5 := public.post_founder_entry(t_owner, v_b, v_today, 'withdrawal', 8000000, 'bank', v_bank, null, null, 'idem-f-0005');
  perform pg_temp.ok('reversing capital that is withdrawn is refused',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''wrong founder'')', t_owner,
      (select journal_entry_id from public.founder_entries where id = (v_e3 ->> 'id')::uuid))) = 'P0001:OVERDRAWN');
  perform pg_temp.ok('refused reversal left the entry posted',
    (select status = 'posted' from public.founder_entries where id = (v_e3 ->> 'id')::uuid));
  -- T4.5 (D-127): only the Owner reverses a founder entry, through any path.
  perform pg_temp.ok('accountant cannot reverse a founder entry',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''typed twice'')', t_acct,
      (select journal_entry_id from public.founder_entries where id = (v_e5 ->> 'id')::uuid))) = '42501'
    and (select status = 'posted' from public.founder_entries where id = (v_e5 ->> 'id')::uuid)
    and (select status = 'posted' from public.journal_entries
         where id = (select journal_entry_id from public.founder_entries where id = (v_e5 ->> 'id')::uuid)));
  perform public.reverse_entry(t_owner, (select journal_entry_id from public.founder_entries where id = (v_e5 ->> 'id')::uuid), 'typed twice');
  perform pg_temp.ok('reversed withdrawal shows REVERSED and gives the balance back',
    (select status = 'reversed' from public.founder_entries where id = (v_e5 ->> 'id')::uuid)
    and public.founder_balance(v_b) = 10000000);
  perform public.reverse_entry(t_owner, (select journal_entry_id from public.founder_entries where id = (v_e3 ->> 'id')::uuid), 'wrong founder');
  perform pg_temp.ok('capital in reversed after its withdrawal was', public.founder_balance(v_b) = 0
    and (select status = 'reversed' from public.founder_entries where id = (v_e3 ->> 'id')::uuid));
  v_rec := pg_temp.as_user(t_manager, 'select public.reconciliation()::text')::jsonb;
  perform pg_temp.ok('reconciliation still OK after reversals',
    (v_rec ->> 'ok')::boolean and (select (c ->> 'documents_paisa')::bigint = 22000000
      from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'founders'), v_rec::text);
  v_json := pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('Day Book totals leave reversed founder entries out',
    (v_json -> 'journal_receipts' ->> 'total_paisa')::bigint = 25000000
    and (v_json -> 'vouchers' ->> 'total_paisa')::bigint = 3000000, v_json::text);

  -- Owner approval for reversals (D-090 setting) applies to founder entries too.
  insert into public.school_settings (school_id, key, value, effective_from, changed_by)
  values (v_school, 'owner_approval_reversals_salary', 'true', v_today, t_owner);
  perform pg_temp.ok('accountant reversal waits for the Owner when approval is on',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''check approval'')', t_acct,
      (select journal_entry_id from public.founder_entries where id = (v_e4 ->> 'id')::uuid))) = 'P0001:APPROVAL_PENDING');
  -- The Accountant's request is posted only when the Owner approves (the reversal is the Owner's).
  v_e7 := public.post_founder_entry(t_owner, v_a, v_today, 'withdrawal', 1000, 'cash', null, null, null, 'idem-f-0007');
  v_req := public.request_correction(t_acct, 'reverse',
    (select journal_entry_id from public.founder_entries where id = (v_e7 ->> 'id')::uuid), 'typed by mistake', '{}', 'idem-f-req-0001');
  perform pg_temp.ok('the request alone reverses nothing',
    (select status = 'posted' from public.founder_entries where id = (v_e7 ->> 'id')::uuid));
  perform public.decide_correction(t_owner, v_req, true);
  perform pg_temp.ok('the Owner approving the request reverses the founder entry',
    (select status = 'reversed' from public.founder_entries where id = (v_e7 ->> 'id')::uuid));

  -- Founder Capital is party-controlled: the ledger Adjust screen refuses it.
  perform pg_temp.ok('ledger adjustment on Founder Capital refused',
    pg_temp.state_of(format('select public.post_ledger_adjustment(%L, %L, %L, %L, 100, null, ''move it'', ''idem-f-ladj'')',
      t_owner, (select journal_entry_id from public.founder_entries where id = (v_e4 ->> 'id')::uuid),
      public.system_account(v_school, 'founder_capital'), public.system_account(v_school, 'cash'))) = '22023');

  -- 8. A difference shows: a by-hand line on Founder Capital without a document.
  v_e6 := public.post_founder_entry(t_owner, v_a, v_today, 'withdrawal', 100, 'cash', null, null, null, 'idem-f-0006');
  update public.founder_entries set amount_paisa = 200 where id = (v_e6 ->> 'id')::uuid;
  v_rec := pg_temp.as_user(t_manager, 'select public.reconciliation()::text')::jsonb;
  perform pg_temp.ok('reconciliation flags a founder off by a document change',
    not (v_rec ->> 'ok')::boolean and (select (c ->> 'parties_off')::int = 1 and (c ->> 'difference_paisa')::bigint = 100
      from jsonb_array_elements(v_rec -> 'checks') c where c ->> 'key' = 'founders'), v_rec::text);
  update public.founder_entries set amount_paisa = 100 where id = (v_e6 ->> 'id')::uuid;

  -- 9. Archive and delete.
  perform pg_temp.ok('a used founder cannot be deleted',
    pg_temp.state_of(format('select public.founder_delete(%L, %L)', t_owner, v_a)) = 'P0001:IN_USE');
  perform public.founder_delete(t_owner, v_unused);
  perform pg_temp.ok('an unused founder is soft-deleted',
    (select deleted_at is not null from public.founders where id = v_unused));
  perform public.founder_set_active(t_owner, v_b, false);
  perform pg_temp.ok('archived founder gets no new entry',
    pg_temp.state_of(format('select public.post_founder_entry(%L, %L, %L, ''capital_in'', 100, ''cash'', null, null, null, ''idem-f-arch'')',
      t_owner, v_b, v_today)) = '22023');
  perform pg_temp.ok('archived founder hidden unless asked',
    (pg_temp.as_user(t_acct, 'select public.list_founders(null, false, 50, 0)::text')::jsonb ->> 'total')::int = 1
    and (pg_temp.as_user(t_acct, 'select public.list_founders(null, true, 50, 0)::text')::jsonb ->> 'total')::int = 2);
  perform pg_temp.ok('accountant cannot archive a founder',
    pg_temp.state_of(format('select public.founder_set_active(%L, %L, true)', t_acct, v_b)) = '42501');

  -- 10. Grants and table rights.
  perform pg_temp.ok('app roles cannot call the write functions',
    not has_function_privilege('authenticated', 'public.post_founder_entry(uuid, uuid, date, text, bigint, text, uuid, text, text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.founder_save(uuid, uuid, jsonb, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.founder_balance(uuid)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.list_founders(text, boolean, integer, integer)', 'EXECUTE'));
  perform pg_temp.ok('owner cannot change founder entries directly',
    pg_temp.as_user(t_owner, format('update public.founder_entries set amount_paisa = 1 where id = %L returning 1', v_e4 ->> 'id')) = 'ERROR:42501');
end;
$$;

select count(*) || ' founders checks passed' as result from t_results;

rollback;
