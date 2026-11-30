-- Money setup checks (T1.11 banks, T1.12): chart of accounts per school, banks / heads /
-- fee heads with their own ledger account, class fee defaults, per-student plan lines,
-- concessions, the effective plan, roles (A edits, M views, T nothing), audit.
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
  ('e4000000-0000-0000-0000-000000000001', 'owner@m.test'),
  ('e4000000-0000-0000-0000-000000000002', 'manager@m.test'),
  ('e4000000-0000-0000-0000-000000000003', 'acct@m.test'),
  ('e4000000-0000-0000-0000-000000000004', 'teacher@m.test');
insert into public.schools (id, name) values ('e4111111-0000-0000-0000-000000000000', 'Test School M');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e4000000-0000-0000-0000-000000000001', 'e4111111-0000-0000-0000-000000000000', 'M Owner', 'mowner'),
  ('e4000000-0000-0000-0000-000000000002', 'e4111111-0000-0000-0000-000000000000', 'M Manager', 'mmanager'),
  ('e4000000-0000-0000-0000-000000000003', 'e4111111-0000-0000-0000-000000000000', 'M Acct', 'macct'),
  ('e4000000-0000-0000-0000-000000000004', 'e4111111-0000-0000-0000-000000000000', 'M Teacher', 'mteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e4111111-0000-0000-0000-000000000000', 'e4000000-0000-0000-0000-000000000001', 'owner'),
  ('e4111111-0000-0000-0000-000000000000', 'e4000000-0000-0000-0000-000000000002', 'manager'),
  ('e4111111-0000-0000-0000-000000000000', 'e4000000-0000-0000-0000-000000000003', 'accountant'),
  ('e4111111-0000-0000-0000-000000000000', 'e4000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e4000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e4000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e4000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e4000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e4111111-0000-0000-0000-000000000000';
  v_year uuid; v_class uuid; v_s1 uuid; v_s2 uuid;
  v_bank uuid; v_tuition uuid; v_computer uuid; v_head uuid; v_line uuid; v_conc uuid;
  v_j jsonb;
begin
  perform pg_temp.ok('26 system accounts created for a new school (T1.17 VAT Receivable, TDS Payable; T1.18 Stock Adjustments; T2.10 Staff Recoveries)',
    (select count(*) from public.accounts where school_id = v_school and is_system) = 26);
  v_year := public.academic_year_for(v_school, date '2026-11-25');
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"M Class 5","display_order":5}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"M-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Plan One"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"M-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Plan Two"}', v_class)::jsonb);

  -- 1. Bank account, head and fee heads: Accountant creates, each gets a ledger account.
  v_bank := public.money_master_save(t_acct, 'bank_accounts', null,
    '{"name":"NIC Current","bank_name":"NIC Asia","account_ref_masked":"****4321"}', '198.51.100.90');
  perform pg_temp.ok('bank has its ledger account under Bank',
    (select a.code = '1100-01' and a.type = 'asset' from public.bank_accounts b join public.accounts a on a.id = b.ledger_account_id where b.id = v_bank));
  v_head := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"Donation","kind":"income"}');
  perform pg_temp.ok('income head account under Other Income',
    (select a.code = '4200-01' from public.income_expense_heads h join public.accounts a on a.id = h.account_id where h.id = v_head));
  perform pg_temp.ok('head kind cannot change',
    pg_temp.state_of(format('select public.money_master_save(%L, ''income_expense_heads'', %L, ''{"kind":"expense"}'')', t_acct, v_head)) = '23514');
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Tuition","category":"tuition","display_order":1}');
  v_computer := public.money_master_save(t_owner, 'fee_heads', null, '{"name":"Computer","is_refundable":false,"display_order":2}');
  perform pg_temp.ok('fee head accounts under Fee Income',
    (select count(*) from public.accounts a join public.accounts p on p.id = a.parent_id
     where a.school_id = v_school and p.system_key = 'fee_income') = 2);
  perform public.money_master_save(t_acct, 'fee_heads', v_computer, '{"name":"Computer Lab"}');
  perform pg_temp.ok('renaming a fee head renames its account',
    (select a.name = 'Computer Lab' from public.fee_heads h join public.accounts a on a.id = h.income_account_id where h.id = v_computer));
  perform pg_temp.ok('manager cannot write money masters',
    pg_temp.state_of(format('select public.money_master_save(%L, ''fee_heads'', null, ''{"name":"X"}'')', t_manager)) = '42501');
  perform pg_temp.ok('teacher cannot write money masters',
    pg_temp.state_of(format('select public.money_master_save(%L, ''bank_accounts'', null, ''{"name":"X","bank_name":"Y"}'')', t_teacher)) = '42501');
  perform pg_temp.ok('save closed to signed-in users',
    pg_temp.as_user(t_acct, format('select public.money_master_save(%L, ''fee_heads'', null, ''{"name":"Z"}'')::text', t_acct)) = 'ERROR:42501');

  -- 2. Class defaults: tuition every month 5,000; computer 1,000 in month 8 only.
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  v_line := public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_computer, 'bs_month', 8, 'amount_paisa', 100000));
  perform pg_temp.ok('duplicate class line refused',
    pg_temp.state_of(format('select public.money_master_save(%L, ''fee_structure_lines'', null, %L)', t_acct,
      jsonb_build_object('academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 1))) = '23505');

  -- 3. Student 2 gets its own tuition (3,500) and a 10 % scholarship; student 1 keeps the default.
  perform public.money_master_save(t_acct, 'student_fee_plan_lines', null, jsonb_build_object(
    'student_id', v_s2, 'fee_head_id', v_tuition, 'amount_paisa', 350000, 'reason', 'Staff discount agreed'));
  v_conc := public.money_master_save(t_acct, 'concessions', null, jsonb_build_object(
    'student_id', v_s2, 'concession_type', 'scholarship', 'value_kind', 'percent', 'percent_bp', 1000,
    'valid_from', '2026-04-14', 'reason', 'Merit scholarship', 'sponsor_name', 'Rotary'));
  perform pg_temp.ok('student 1 month 8: 5,000 + 1,000, no concession',
    (select sum(net_paisa) = 600000 and sum(concession_paisa) = 0 from public.fee_plan_for(v_s1, v_year, 8::smallint)));
  perform pg_temp.ok('student 1 month 9: tuition only',
    (select sum(net_paisa) = 500000 and count(*) = 1 from public.fee_plan_for(v_s1, v_year, 9::smallint)));
  perform pg_temp.ok('student 2 month 8: 3,500 + 1,000 less 10 % = 4,050',
    (select sum(amount_paisa) = 450000 and sum(concession_paisa) = 45000 and sum(net_paisa) = 405000
     from public.fee_plan_for(v_s2, v_year, 8::smallint)));
  -- A fixed Rs. 300 without a head goes to tuition first.
  perform public.money_master_save(t_acct, 'concessions', null, jsonb_build_object(
    'student_id', v_s2, 'concession_type', 'sibling', 'value_kind', 'fixed', 'amount_paisa', 30000,
    'valid_from', '2026-04-14', 'reason', 'Second child'));
  perform pg_temp.ok('fixed concession spread from the first head',
    (select concession_paisa = 35000 + 30000 from public.fee_plan_for(v_s2, v_year, 8::smallint) where fee_head_id = v_tuition));
  perform pg_temp.ok('a concession never makes a head negative',
    not exists (select 1 from public.fee_plan_for(v_s2, v_year, 8::smallint) where net_paisa < 0));
  perform pg_temp.ok('student 1 unchanged by student 2 concessions',
    (select sum(net_paisa) = 600000 from public.fee_plan_for(v_s1, v_year, 8::smallint)));
  perform public.money_master_save(t_acct, 'concessions', v_conc, '{"is_active":false}');
  perform pg_temp.ok('switched-off concession no longer applies',
    (select sum(concession_paisa) = 30000 from public.fee_plan_for(v_s2, v_year, 8::smallint)));
  perform public.money_master_delete(t_acct, 'fee_structure_lines', v_line);
  perform pg_temp.ok('deleted class line no longer applies',
    (select count(*) = 1 from public.fee_plan_for(v_s1, v_year, 8::smallint)));
  perform pg_temp.ok('banks are switched off, not deleted',
    pg_temp.state_of(format('select public.money_master_delete(%L, ''bank_accounts'', %L)', t_acct, v_bank)) = '23514');

  -- 4. Reading: O/M/A see the masters and the plan screen; Teacher nothing.
  perform pg_temp.ok('manager reads fee heads',
    pg_temp.as_user(t_manager, 'select count(*)::text from public.fee_heads') = '2');
  perform pg_temp.ok('accountant reads accounts',
    pg_temp.as_user(t_acct, 'select (count(*) >= 26)::text from public.accounts') = 'true');
  perform pg_temp.ok('teacher reads no money master',
    pg_temp.as_user(t_teacher, 'select (select count(*) from public.fee_heads) + (select count(*) from public.bank_accounts) + (select count(*) from public.concessions)')::int = 0);
  v_j := pg_temp.as_user(t_manager, format('select public.student_fee_plan(%L, 8::smallint, ''2026-11-25'')::text', v_s2))::jsonb;
  perform pg_temp.ok('plan screen data for the manager',
    jsonb_array_length(v_j -> 'lines') = 1 and jsonb_array_length(v_j -> 'concessions') = 2
    and jsonb_array_length(v_j -> 'plan_lines') = 1, v_j::text);
  perform pg_temp.ok('plan screen closed to the teacher',
    pg_temp.as_user(t_teacher, format('select coalesce(public.student_fee_plan(%L, 8::smallint)::text, ''null'')', v_s2)) = 'null');
  perform pg_temp.ok('every change audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name in
      ('bank_accounts', 'income_expense_heads', 'fee_heads', 'fee_structure_lines', 'student_fee_plan_lines', 'concessions')) = 12);
  perform pg_temp.ok('month bounds of 2083 Mangsir',
    (select start_date = '2026-11-17' and end_date = '2026-12-15' from public.bs_month_bounds(2083, 8::smallint)));
end;
$$;

do $$
begin
  raise notice 'Money setup checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
