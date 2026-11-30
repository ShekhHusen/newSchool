-- T1.10 checks: the ledger always balances. Unbalanced and one-line entries refused,
-- posted rows immutable, reverse makes the exact opposite and marks the original,
-- adjustment links with a reason, idempotency, closed day and back-dating rules, trial
-- balance equal, roles. Run: `pnpm db:test` or the SQL Editor. Rolled back. Own ids only.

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
  ('e6000000-0000-0000-0000-000000000001', 'owner@l.test'),
  ('e6000000-0000-0000-0000-000000000002', 'manager@l.test'),
  ('e6000000-0000-0000-0000-000000000003', 'acct@l.test'),
  ('e6000000-0000-0000-0000-000000000004', 'teacher@l.test');
insert into public.schools (id, name) values ('e6111111-0000-0000-0000-000000000000', 'Test School L');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e6000000-0000-0000-0000-000000000001', 'e6111111-0000-0000-0000-000000000000', 'L Owner', 'lowner'),
  ('e6000000-0000-0000-0000-000000000002', 'e6111111-0000-0000-0000-000000000000', 'L Manager', 'lmanager'),
  ('e6000000-0000-0000-0000-000000000003', 'e6111111-0000-0000-0000-000000000000', 'L Acct', 'lacct'),
  ('e6000000-0000-0000-0000-000000000004', 'e6111111-0000-0000-0000-000000000000', 'L Teacher', 'lteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e6111111-0000-0000-0000-000000000000', 'e6000000-0000-0000-0000-000000000001', 'owner'),
  ('e6111111-0000-0000-0000-000000000000', 'e6000000-0000-0000-0000-000000000002', 'manager'),
  ('e6111111-0000-0000-0000-000000000000', 'e6000000-0000-0000-0000-000000000003', 'accountant'),
  ('e6111111-0000-0000-0000-000000000000', 'e6000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e6000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e6000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e6000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e6000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e6111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_cash uuid := public.system_account('e6111111-0000-0000-0000-000000000000', 'cash');
  v_other uuid := public.system_account('e6111111-0000-0000-0000-000000000000', 'other_income');
  v_obe uuid := public.system_account('e6111111-0000-0000-0000-000000000000', 'opening_balance_equity');
  v_inv uuid := public.system_account('e6111111-0000-0000-0000-000000000000', 'inventory');
  v_pay uuid := public.system_account('e6111111-0000-0000-0000-000000000000', 'supplier_payable');
  v_e1 uuid; v_e2 uuid; v_rev uuid; v_adj uuid; v_j jsonb;
  v_lines jsonb;
begin
  v_lines := jsonb_build_array(jsonb_build_object('account_id', v_cash, 'debit_paisa', 150000),
                               jsonb_build_object('account_id', v_other, 'credit_paisa', 150000));
  -- 1. Balance.
  perform pg_temp.ok('unbalanced entry refused',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''Bad'', %L, ''idem-bad-0001'')', t_acct, v_today,
      jsonb_build_array(jsonb_build_object('account_id', v_cash, 'debit_paisa', 100),
                        jsonb_build_object('account_id', v_other, 'credit_paisa', 99)))) = '23514');
  perform pg_temp.ok('one-line entry refused',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''Bad'', %L, ''idem-bad-0002'')', t_acct, v_today,
      jsonb_build_array(jsonb_build_object('account_id', v_cash, 'debit_paisa', 100)))) = '22023');
  perform pg_temp.ok('a line with both sides refused',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''Bad'', %L, ''idem-bad-0003'')', t_acct, v_today,
      jsonb_build_array(jsonb_build_object('account_id', v_cash, 'debit_paisa', 100, 'credit_paisa', 100),
                        jsonb_build_object('account_id', v_other, 'credit_paisa', 0)))) = '22023');
  v_e1 := public.post_manual_journal(t_acct, v_today, 'Donation cash', v_lines, 'idem-ledger-0001', null, '198.51.100.99');
  perform pg_temp.ok('same idempotency key returns the same entry',
    public.post_manual_journal(t_acct, v_today, 'Donation cash', v_lines, 'idem-ledger-0001') = v_e1
    and (select count(*) from public.journal_entries where school_id = v_school) = 1);
  perform pg_temp.ok('the deferred trigger also refuses a hand-made unbalanced entry',
    pg_temp.state_of(format($q$
      with e as (insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type)
                 values (%L, %L, public.fiscal_year_for(%L, %L), 'x', 'manual') returning id)
      insert into public.journal_lines (school_id, entry_id, entry_date, account_id, debit_paisa)
      select %L, id, %L, %L, 5 from e; set constraints all immediate$q$,
      v_school, v_today, v_school, v_today, v_school, v_today, v_cash)) = '23514');

  -- 2. Immutability, for every role including the service role.
  perform pg_temp.ok('lines cannot be updated',
    pg_temp.state_of(format('update public.journal_lines set debit_paisa = 1 where entry_id = %L', v_e1)) = '42501');
  perform pg_temp.ok('lines cannot be deleted',
    pg_temp.state_of(format('delete from public.journal_lines where entry_id = %L', v_e1)) = '42501');
  perform pg_temp.ok('entries cannot be edited',
    pg_temp.state_of(format('update public.journal_entries set narration = ''x'' where id = %L', v_e1)) = '42501');
  perform pg_temp.ok('entries cannot be deleted',
    pg_temp.state_of(format('delete from public.journal_entries where id = %L', v_e1)) = '42501');
  perform pg_temp.ok('signed-in users cannot write lines',
    pg_temp.as_user(t_owner, format('insert into public.journal_lines (school_id, entry_id, entry_date, account_id, debit_paisa) values (%L, %L, %L, %L, 1)', v_school, v_e1, v_today, v_cash)) = 'ERROR:42501');

  -- 3. Reverse: opposite lines, original REVERSED, keeps its number; once only.
  v_rev := public.reverse_entry(t_acct, v_e1, 'Entered twice', null, '198.51.100.99');
  perform pg_temp.ok('original marked reversed and linked',
    (select status = 'reversed' and reversed_by = v_rev from public.journal_entries where id = v_e1));
  perform pg_temp.ok('reversal linked to the original',
    (select reversal_of = v_e1 from public.journal_entries where id = v_rev));
  perform pg_temp.ok('reversal lines are the exact opposite',
    (select bool_and(r.debit_paisa = o.credit_paisa and r.credit_paisa = o.debit_paisa)
     from public.journal_lines o join public.journal_lines r on r.account_id = o.account_id
     where o.entry_id = v_e1 and r.entry_id = v_rev));
  perform pg_temp.ok('cash back to zero', (select sum(debit_paisa - credit_paisa) from public.journal_lines where account_id = v_cash) = 0);
  perform pg_temp.ok('second reverse refused',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''again'')', t_acct, v_e1)) = '23514');
  perform pg_temp.ok('reversal of a reversal refused',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''again'')', t_acct, v_rev)) = '23514');
  perform pg_temp.ok('reason required',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, '''')', t_acct, v_rev)) = '22023');
  perform pg_temp.ok('manager cannot reverse',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''why not'')', t_manager, v_rev)) = '42501');

  -- 4. Adjustment: linked entry with reason.
  v_e2 := public.post_manual_journal(t_owner, v_today, 'Stock bought on credit',
    jsonb_build_array(jsonb_build_object('account_id', v_inv, 'debit_paisa', 50000),
                      jsonb_build_object('account_id', v_pay, 'credit_paisa', 50000)), 'idem-ledger-0002');
  v_adj := public.post_adjustment(t_acct, v_e2,
    jsonb_build_array(jsonb_build_object('account_id', v_pay, 'debit_paisa', 5000),
                      jsonb_build_object('account_id', v_inv, 'credit_paisa', 5000)), 'Supplier discount', null, 'idem-ledger-0003');
  perform pg_temp.ok('adjustment linked with its reason',
    (select adjustment_of = v_e2 and reason = 'Supplier discount' and source_type = 'adjustment' from public.journal_entries where id = v_adj));
  perform pg_temp.ok('the adjusted original stays posted', (select status = 'posted' from public.journal_entries where id = v_e2));

  -- 5. Dates: future refused, back-dated needs a reason, closed day locks cash only.
  perform pg_temp.ok('future date refused',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''x'', %L, ''idem-ledger-0004'')', t_acct, v_today + 1, v_lines)) = '22023');
  perform pg_temp.ok('back-dated without reason refused',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''x'', %L, ''idem-ledger-0005'')', t_acct, v_today - 1, v_lines)) = 'P0001');
  perform public.post_manual_journal(t_acct, v_today - 1, 'Late entry', v_lines, 'idem-ledger-0006', 'Forgot yesterday');
  insert into public.day_closes (school_id, close_date, cash_system_paisa, cash_counted_paisa, difference_paisa, closed_by)
  values (v_school, v_today - 1, 150000, 150000, 0, t_acct);
  perform pg_temp.ok('cash on a closed day refused (DAY_CLOSED)',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''x'', %L, ''idem-ledger-0007'', ''late'')', t_acct, v_today - 1, v_lines)) = 'P0001');
  perform pg_temp.ok('non-cash entry on a closed day accepted',
    pg_temp.state_of(format('select public.post_manual_journal(%L, %L, ''credit'', %L, ''idem-ledger-0008'', ''late bill'')', t_acct, v_today - 1,
      jsonb_build_array(jsonb_build_object('account_id', v_inv, 'debit_paisa', 1000),
                        jsonb_build_object('account_id', v_pay, 'credit_paisa', 1000)))) = 'none');

  -- 6. Reading and trial balance.
  v_j := pg_temp.as_user(t_manager, 'select public.trial_balance()::text')::jsonb;
  perform pg_temp.ok('trial balance is balanced',
    (v_j ->> 'total_debit_paisa') = (v_j ->> 'total_credit_paisa') and (v_j ->> 'total_debit_paisa')::bigint > 0, v_j::text);
  v_j := pg_temp.as_user(t_acct, format('select public.ledger_lines(%L)::text', v_cash))::jsonb;
  perform pg_temp.ok('cash ledger with running balance',
    (v_j ->> 'total')::int = 3 and (v_j ->> 'closing_paisa')::bigint = 150000, v_j::text);
  perform pg_temp.ok('teacher reads no ledger',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.journal_lines') = '0'
    and pg_temp.as_user(t_teacher, 'select coalesce(public.trial_balance()::text, ''null'')') = 'null');
  perform pg_temp.ok('post_journal closed to signed-in users',
    pg_temp.as_user(t_acct, format('select public.post_journal(%L, %L, %L, ''x'', ''manual'', null, %L)::text', v_school, t_acct, v_today, v_lines)) = 'ERROR:42501');
  perform pg_temp.ok('the whole school ledger balances',
    (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = v_school));
  perform pg_temp.ok('reverse and adjust audited',
    (select count(*) from public.audit_logs where school_id = v_school and action in ('reverse', 'adjust')) = 2);
end;
$$;

do $$
begin
  raise notice 'T1.10 ledger checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
