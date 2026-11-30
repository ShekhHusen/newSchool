-- T2.7-T2.11 checks: salary structures (increment keeps history, 1st of a BS month, no
-- statutory without flags), advances (ledger, default start month, pause), one-time items,
-- draft checks (STALE, UNMARKED, wrong numbers refused), verify (journal balances, run
-- immutable), payments (part, Pay all, idempotent, Day Book), Owner approval, reversals,
-- My Account (own data only) and reconciliation. Pass = no error. Rolled back.
-- Own ids only (school "Test School SA").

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
  ('5a000000-0000-0000-0000-000000000001', 'owner@sa.test'),
  ('5a000000-0000-0000-0000-000000000002', 'manager@sa.test'),
  ('5a000000-0000-0000-0000-000000000003', 'acct@sa.test'),
  ('5a000000-0000-0000-0000-000000000004', 'teacher@sa.test');
insert into public.schools (id, name) values ('5a111111-0000-0000-0000-000000000000', 'Test School SA');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on) values
  ('5a222222-0000-0000-0000-000000000001', '5a111111-0000-0000-0000-000000000000', 'SA-1', 'Asha Teacher', 'permanent', 'Teacher', '2020-01-01'),
  ('5a222222-0000-0000-0000-000000000002', '5a111111-0000-0000-0000-000000000000', 'SA-2', 'Bikram Daily', 'daily_wage', 'Helper', '2020-01-01'),
  ('5a222222-0000-0000-0000-000000000003', '5a111111-0000-0000-0000-000000000000', 'SA-3', 'Chandra SSF', 'contract', 'Clerk', '2020-01-01');
insert into public.profiles (user_id, school_id, full_name, username, employee_id) values
  ('5a000000-0000-0000-0000-000000000001', '5a111111-0000-0000-0000-000000000000', 'SA Owner', 'saowner', null),
  ('5a000000-0000-0000-0000-000000000002', '5a111111-0000-0000-0000-000000000000', 'SA Manager', 'samanager', null),
  ('5a000000-0000-0000-0000-000000000003', '5a111111-0000-0000-0000-000000000000', 'SA Acct', 'saacct', null),
  ('5a000000-0000-0000-0000-000000000004', '5a111111-0000-0000-0000-000000000000', 'SA Teacher', 'sateacher',
   '5a222222-0000-0000-0000-000000000001');
insert into public.user_roles (school_id, user_id, role) values
  ('5a111111-0000-0000-0000-000000000000', '5a000000-0000-0000-0000-000000000001', 'owner'),
  ('5a111111-0000-0000-0000-000000000000', '5a000000-0000-0000-0000-000000000002', 'manager'),
  ('5a111111-0000-0000-0000-000000000000', '5a000000-0000-0000-0000-000000000003', 'accountant'),
  ('5a111111-0000-0000-0000-000000000000', '5a000000-0000-0000-0000-000000000004', 'teacher');
insert into public.school_settings (school_id, key, value, effective_from) values
  ('5a111111-0000-0000-0000-000000000000', 'ssf_employee_percent', '11', '2020-01-01'),
  ('5a111111-0000-0000-0000-000000000000', 'ssf_employer_percent', '20', '2020-01-01');

do $$
declare
  c_school constant uuid := '5a111111-0000-0000-0000-000000000000';
  c_owner constant uuid := '5a000000-0000-0000-0000-000000000001';
  c_manager constant uuid := '5a000000-0000-0000-0000-000000000002';
  c_acct constant uuid := '5a000000-0000-0000-0000-000000000003';
  c_teacher constant uuid := '5a000000-0000-0000-0000-000000000004';
  c_e1 constant uuid := '5a222222-0000-0000-0000-000000000001';
  c_e2 constant uuid := '5a222222-0000-0000-0000-000000000002';
  c_e3 constant uuid := '5a222222-0000-0000-0000-000000000003';
  v_s date;
  v_e date;
  v_js date;
  v_je date;
  v_s1 uuid;
  v_s2 uuid;
  v_s3 uuid;
  v_adv jsonb;
  v_adv_id uuid;
  v_pause uuid;
  v_item uuid;
  v_inputs jsonb;
  v_slips jsonb;
  v_run uuid;
  v_run2 uuid;
  v_res jsonb;
  v_entry uuid;
  v_slip1 uuid;
  v_slip2 uuid;
  v_pay jsonb;
  v_text text;
  v_n bigint;
begin
  select start_date, end_date into v_s, v_e from public.bs_month_bounds(2083, 1::smallint);
  select start_date, end_date into v_js, v_je from public.bs_month_bounds(2083, 2::smallint);

  -- ===== T2.7 salary structures =====
  v_s1 := public.salary_structure_save(c_acct, c_e1, v_s, 2500000,
    '[{"name":"Allowance","kind":"earning","amount_paisa":500000},{"name":"Meal","kind":"deduction","amount_paisa":150000}]',
    false, false, 0, null);
  perform pg_temp.ok('structure saved with monthly basis',
    (select pay_basis = 'monthly' and basic_paisa = 2500000 from public.salary_structures where id = v_s1));
  perform pg_temp.ok('a structure starts on the 1st of a BS month',
    pg_temp.state_of(format('select public.salary_structure_save(%L, %L, %L, 100, null, false, false, 0, null)',
      c_acct, c_e1, v_s + 1)) = '22023');
  perform pg_temp.ok('Manager and Teacher cannot save a structure',
    pg_temp.state_of(format('select public.salary_structure_save(%L, %L, %L, 100, null, false, false, 0, null)', c_manager, c_e1, v_s)) = '42501'
    and pg_temp.state_of(format('select public.salary_structure_save(%L, %L, %L, 100, null, false, false, 0, null)', c_teacher, c_e1, v_s)) = '42501');
  perform public.salary_structure_save(c_owner, c_e1, v_js, 2700000,
    '[{"name":"Allowance","kind":"earning","amount_paisa":500000},{"name":"Meal","kind":"deduction","amount_paisa":150000}]',
    false, false, 0, 'Increment');
  perform pg_temp.ok('an increment is a new row; history keeps both',
    (select count(*) = 2 from public.salary_structures where employee_id = c_e1)
    and (public.salary_structure_for(c_e1, v_s)).basic_paisa = 2500000
    and (public.salary_structure_for(c_e1, v_js)).basic_paisa = 2700000);
  perform pg_temp.ok('a daily-wage structure refuses earnings',
    pg_temp.state_of(format($q$select public.salary_structure_save(%L, %L, %L, 100000,
      '[{"name":"Bonus","kind":"earning","amount_paisa":100}]', false, false, 0, null)$q$, c_acct, c_e2, v_s)) = '22023');
  v_s2 := public.salary_structure_save(c_acct, c_e2, v_s, 100000,
    '[{"name":"Tea","kind":"deduction","amount_paisa":10000}]', false, false, 0, null);
  perform pg_temp.ok('daily wage structure has the daily basis',
    (select pay_basis = 'daily' from public.salary_structures where id = v_s2));
  v_s3 := public.salary_structure_save(c_acct, c_e3, v_s, 2000000, '[]', true, false, 0, null);
  perform pg_temp.ok('percent component is checked',
    pg_temp.state_of(format($q$select public.salary_structure_save(%L, %L, %L, 100,
      '[{"name":"X","kind":"earning","percent_bp":0}]', false, false, 0, null)$q$, c_acct, c_e3, v_js)) = '22023');
  perform pg_temp.ok('Manager reads the structure list; Teacher reads none',
    (pg_temp.as_user(c_manager, 'select (public.list_salary_structures() ->> ''total'')')::integer = 3)
    and pg_temp.as_user(c_teacher, 'select public.list_salary_structures()::text') is null
    and pg_temp.as_user(c_teacher, 'select count(*)::text from public.salary_structures') = '0');
  perform pg_temp.ok('monthly gross = basic + earnings',
    (pg_temp.as_user(c_acct, format('select public.salary_structure_history(%L) -> 1 ->> ''gross_paisa''', c_e1)))::bigint = 3000000);

  -- ===== T2.8 advances and one-time items =====
  v_adv := public.give_advance(c_acct, c_e1, v_s - 5, 600000, 200000, null, null, 'cash', null, null, 'Festival',
    'sa-adv-0001', 'test back-date');
  v_adv_id := (v_adv ->> 'id')::uuid;
  perform pg_temp.ok('advance number from the ADV series', v_adv ->> 'advance_no' like 'ADV-%');
  perform pg_temp.ok('recovery starts the month after the advance (Chaitra → Baisakh)',
    (select start_bs_year = 2083 and start_bs_month = 1 from public.employee_advances where id = v_adv_id));
  perform pg_temp.ok('advance posts Dr Employee Advances (employee) / Cr Cash',
    (select count(*) = 2 and bool_and(case when debit_paisa > 0
       then account_id = public.system_account(c_school, 'employee_advances') and party_id = c_e1
       else account_id = public.system_account(c_school, 'cash') end)
     from public.journal_lines where entry_id = (select journal_entry_id from public.employee_advances where id = v_adv_id)));
  perform pg_temp.ok('the same key gives the same advance',
    (public.give_advance(c_acct, c_e1, v_s - 5, 600000, 200000, null, null, 'cash', null, null, null, 'sa-adv-0001', 'x')
      ->> 'repeated')::boolean);
  perform pg_temp.ok('monthly recovery above the amount is refused',
    pg_temp.state_of(format('select public.give_advance(%L, %L, %L, 100, 200, null, null, ''cash'', null, null, null, ''sa-adv-0002'', ''x'')',
      c_acct, c_e1, v_s)) = '22023');
  perform pg_temp.ok('Manager and Teacher cannot give advances',
    pg_temp.state_of(format('select public.give_advance(%L, %L, %L, 100, 100, null, null, ''cash'', null, null, null, ''sa-adv-0003'', ''x'')',
      c_manager, c_e1, v_s)) = '42501');
  v_pause := public.pause_advance_recovery(c_acct, v_adv_id, 2083, 2, 'Festival month');
  perform pg_temp.ok('a pause needs a reason',
    pg_temp.state_of(format('select public.pause_advance_recovery(%L, %L, 2083, 3, '''')', c_acct, v_adv_id)) = '22023');
  perform public.salary_adjustment_save(c_acct, c_e1, 2083, 1, 'earning', 1000000, 'Dashain bonus');
  perform public.salary_adjustment_save(c_acct, c_e3, 2083, 1, 'deduction', 50000, 'Uniform');
  v_item := public.salary_adjustment_save(c_acct, c_e3, 2083, 1, 'earning', 999, 'Typo');
  perform public.salary_adjustment_cancel(c_acct, v_item, 'Entered by mistake');
  perform pg_temp.ok('a cancelled item stays, marked cancelled',
    (select status = 'cancelled' from public.salary_adjustments where id = v_item));
  perform pg_temp.ok('Manager reads one-time items; Teacher cannot',
    (pg_temp.as_user(c_manager, 'select public.list_salary_adjustments(2083, 1) ->> ''total''')) = '3'
    and pg_temp.as_user(c_teacher, 'select public.list_salary_adjustments(2083, 1)::text') is null);

  -- ===== T2.9 inputs and draft =====
  v_inputs := public.salary_run_inputs(c_acct, 2083, 1);
  perform pg_temp.ok('inputs list the three employees with structure, items and the advance',
    jsonb_array_length(v_inputs -> 'employees') = 3
    and (select jsonb_array_length(e -> 'advances') = 1 and jsonb_array_length(e -> 'adjustments') = 1
         and (e -> 'structure' ->> 'basic_paisa')::bigint = 2500000
         from jsonb_array_elements(v_inputs -> 'employees') e where e ->> 'id' = c_e1::text)
    and jsonb_array_length(v_inputs -> 'days') = v_e - v_s + 1);
  perform pg_temp.ok('Teacher cannot read the inputs',
    pg_temp.state_of(format('select public.salary_run_inputs(%L, 2083, 1)', c_teacher)) = '42501');

  -- Attendance: SA-1 and SA-2 every day; SA-3 misses two working days.
  insert into public.employee_attendance (school_id, employee_id, date, type_id, marked_by)
  select c_school, e.id, d::date,
         case when public.day_off_reason(c_school, d::date, 'staff') is null then public.attendance_type_id(c_school, 'P')
              else public.attendance_type_id(c_school, 'H') end, c_acct
  from generate_series(v_s, v_e, interval '1 day') d cross join (values (c_e1), (c_e2), (c_e3)) e(id)
  where not (e.id = c_e3 and d::date in (select x::date from generate_series(v_s, v_e, interval '1 day') x
                                          where public.day_off_reason(c_school, x::date, 'staff') is null
                                          order by x limit 2));

  v_slips := jsonb_build_array(
    jsonb_build_object('employee_id', c_e1, 'structure_id', v_s1, 'pay_basis', 'monthly', 'basis_days', v_e - v_s + 1,
      'payable_days', v_e - v_s + 1, 'unmarked_days', 0, 'basic_paisa', 2500000, 'gross_paisa', 3000000,
      'earned_paisa', 3000000, 'onetime_earnings_paisa', 1000000, 'employee_statutory_paisa', 0, 'tax_paisa', 0,
      'employer_statutory_paisa', 0, 'fixed_deductions_paisa', 150000, 'onetime_deductions_paisa', 0,
      'advance_recovery_paisa', 200000, 'net_paisa', 3650000, 'lines', '[]'::jsonb,
      'recoveries', jsonb_build_array(jsonb_build_object('advance_id', v_adv_id, 'advance_no', v_adv ->> 'advance_no', 'amount_paisa', 200000))),
    jsonb_build_object('employee_id', c_e2, 'structure_id', v_s2, 'pay_basis', 'daily', 'basis_days', v_e - v_s + 1,
      'payable_days', 27, 'unmarked_days', 0, 'basic_paisa', 100000, 'gross_paisa', 100000,
      'earned_paisa', 2700000, 'onetime_earnings_paisa', 0, 'employee_statutory_paisa', 0, 'tax_paisa', 0,
      'employer_statutory_paisa', 0, 'fixed_deductions_paisa', 10000, 'onetime_deductions_paisa', 0,
      'advance_recovery_paisa', 0, 'net_paisa', 2690000, 'lines', '[]'::jsonb, 'recoveries', '[]'::jsonb),
    jsonb_build_object('employee_id', c_e3, 'structure_id', v_s3, 'pay_basis', 'monthly', 'basis_days', v_e - v_s + 1,
      'payable_days', v_e - v_s - 1, 'unmarked_days', 2, 'basic_paisa', 2000000, 'gross_paisa', 2000000,
      'earned_paisa', 1870968, 'onetime_earnings_paisa', 0, 'employee_statutory_paisa', 205806, 'tax_paisa', 0,
      'employer_statutory_paisa', 0, 'fixed_deductions_paisa', 0, 'onetime_deductions_paisa', 50000,
      'advance_recovery_paisa', 0, 'net_paisa', 1615162, 'lines', '[]'::jsonb, 'recoveries', '[]'::jsonb));

  perform pg_temp.ok('draft: a wrong structure is STALE',
    pg_temp.msg_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct,
      jsonb_set(v_slips, '{0,structure_id}', to_jsonb(v_s3)))) like 'STALE:%');
  perform pg_temp.ok('draft: one-time items that differ are STALE',
    pg_temp.msg_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct,
      jsonb_set(jsonb_set(v_slips, '{0,onetime_earnings_paisa}', '0'), '{0,net_paisa}', '2650000'))) like 'STALE:%');
  perform pg_temp.ok('draft: fixed deductions must match the structure',
    pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct,
      jsonb_set(jsonb_set(v_slips, '{0,fixed_deductions_paisa}', '0'), '{0,net_paisa}', '3800000'))) = '23514');
  perform pg_temp.ok('draft: no statutory deduction for an employee without flags',
    pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct,
      jsonb_set(jsonb_set(v_slips, '{0,employee_statutory_paisa}', '100'), '{0,net_paisa}', '3649900'))) = '23514');
  perform pg_temp.ok('draft: recovery above the instalment is refused',
    pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct,
      jsonb_set(jsonb_set(jsonb_set(v_slips, '{0,advance_recovery_paisa}', '300000'), '{0,net_paisa}', '3550000'),
        '{0,recoveries,0,amount_paisa}', '300000'))) = '23514');
  perform pg_temp.ok('draft: the net must follow the formula',
    pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct,
      jsonb_set(v_slips, '{0,net_paisa}', '1'))) = '23514');
  perform pg_temp.ok('Manager cannot calculate',
    pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)',
      c_manager, v_slips)) = '42501');
  v_run := public.save_salary_draft(c_acct, 2083, 1, 'bs_month_days', false, now(), v_slips);
  perform pg_temp.ok('draft saved with three slips', (select count(*) = 3 from public.salary_slips where run_id = v_run));
  perform pg_temp.ok('unmarked days block verification',
    pg_temp.msg_of(format('select public.verify_salary_run(%L, %L)', c_acct, v_run)) like 'UNMARKED: 2 %');
  perform pg_temp.ok('Manager cannot verify',
    pg_temp.state_of(format('select public.verify_salary_run(%L, %L)', c_manager, v_run)) = '42501');

  -- Marking the two days later makes the draft stale.
  insert into public.employee_attendance (school_id, employee_id, date, type_id, marked_by, marked_at)
  select c_school, c_e3, x::date, public.attendance_type_id(c_school, 'P'), c_acct, now() + interval '1 second'
  from generate_series(v_s, v_e, interval '1 day') x
  where public.day_off_reason(c_school, x::date, 'staff') is null
    and not exists (select 1 from public.employee_attendance a where a.employee_id = c_e3 and a.date = x::date);
  perform pg_temp.ok('a change after the calculation makes the draft STALE',
    pg_temp.msg_of(format('select public.verify_salary_run(%L, %L)', c_acct, v_run)) like 'STALE:%');
  perform pg_temp.ok('the detail shows the draft as stale',
    (pg_temp.as_user(c_manager, 'select public.salary_run_detail(2083, 1) -> ''run'' ->> ''stale''')) = 'true');
  v_slips := jsonb_set(v_slips, '{2}', (v_slips -> 2) || jsonb_build_object('payable_days', v_e - v_s + 1,
    'unmarked_days', 0, 'earned_paisa', 2000000, 'employee_statutory_paisa', 220000, 'net_paisa', 1730000));
  v_run2 := public.save_salary_draft(c_acct, 2083, 1, 'bs_month_days', false, now() + interval '2 seconds', v_slips);
  perform pg_temp.ok('recalculation keeps the same run', v_run2 = v_run);
  perform public.salary_run_remark(c_acct, v_run, c_e1, 'Good work');

  -- ===== T2.10 verify =====
  v_res := public.verify_salary_run(c_acct, v_run);
  v_entry := (v_res ->> 'journal_entry_id')::uuid;
  perform pg_temp.ok('verified without Owner approval', v_res ->> 'status' = 'verified');
  perform pg_temp.ok('the entry is dated the last day of the month and balances',
    (select entry_date = v_e from public.journal_entries where id = v_entry)
    and (select sum(debit_paisa) = sum(credit_paisa) and sum(debit_paisa) = 8700000
         from public.journal_lines where entry_id = v_entry));
  perform pg_temp.ok('Dr Salary Expense = earned + one-time earnings',
    (select sum(debit_paisa) from public.journal_lines where entry_id = v_entry
       and account_id = public.system_account(c_school, 'salary_expense')) = 8700000);
  perform pg_temp.ok('Cr Salary Payable per employee (net)',
    (select count(*) = 3 and sum(credit_paisa) = 8070000 and bool_and(party_type = 'employee')
     from public.journal_lines where entry_id = v_entry and account_id = public.system_account(c_school, 'salary_payable')));
  perform pg_temp.ok('Cr Employee Advances (recovery), Statutory Payable (SSF), Staff Recoveries (deductions)',
    (select credit_paisa from public.journal_lines where entry_id = v_entry
       and account_id = public.system_account(c_school, 'employee_advances')) = 200000
    and (select credit_paisa from public.journal_lines where entry_id = v_entry
       and account_id = public.system_account(c_school, 'statutory_payable')) = 220000
    and (select credit_paisa from public.journal_lines where entry_id = v_entry
       and account_id = public.system_account(c_school, 'staff_recoveries')) = 210000);
  perform pg_temp.ok('the advance balance drops by the recovery', public.advance_balance(v_adv_id) = 400000);
  perform pg_temp.ok('a verified run cannot be recalculated, verified again or edited',
    pg_temp.msg_of(format('select public.save_salary_draft(%L, 2083, 1, ''bs_month_days'', false, now(), %L)', c_acct, v_slips)) like 'IN_USE:%'
    and pg_temp.msg_of(format('select public.verify_salary_run(%L, %L)', c_acct, v_run)) like 'IN_USE:%'
    and pg_temp.msg_of(format('select public.salary_run_remark(%L, %L, %L, ''x'')', c_acct, v_run, c_e1)) like 'IN_USE:%');
  perform pg_temp.ok('a verified month locks structures, items and pauses',
    pg_temp.msg_of(format('select public.salary_structure_save(%L, %L, %L, 1, null, false, false, 0, null)', c_acct, c_e1, v_s)) like 'IN_USE:%'
    and pg_temp.msg_of(format('select public.salary_adjustment_save(%L, %L, 2083, 1, ''earning'', 1, ''late item'')', c_acct, c_e1)) like 'IN_USE:%');
  perform pg_temp.ok('app roles cannot change slips or runs directly',
    pg_temp.as_user(c_acct, format('update public.salary_slips set net_paisa = 1 where run_id = %L returning 1', v_run)) like 'ERROR:%'
    and pg_temp.as_user(c_owner, format('update public.salary_runs set status = ''draft'' where id = %L returning 1', v_run)) like 'ERROR:%');

  -- ===== T2.10 payments =====
  select id into v_slip1 from public.salary_slips where run_id = v_run and employee_id = c_e1;
  select id into v_slip2 from public.salary_slips where run_id = v_run and employee_id = c_e2;
  perform pg_temp.ok('payment before the salary is credited is refused',
    pg_temp.state_of(format('select public.pay_salary(%L, %L, %L, 100, ''cash'', null, null, ''sa-pay-0000'', ''x'')',
      c_acct, v_slip1, v_e - 1)) = '22023');
  v_pay := public.pay_salary(c_acct, v_slip1, v_e, 1000000, 'cash', null, null, 'sa-pay-0001', 'paid at month end');
  perform pg_temp.ok('salary payment number from the SY series', v_pay ->> 'payment_no' like 'SY-%');
  perform pg_temp.ok('payment posts Dr Salary Payable (employee) / Cr Cash',
    (select count(*) = 2 and bool_and(case when debit_paisa > 0
       then account_id = public.system_account(c_school, 'salary_payable') and party_id = c_e1
       else account_id = public.system_account(c_school, 'cash') end)
     from public.journal_lines where entry_id = (select journal_entry_id from public.salary_payments
                                                 where id = (v_pay ->> 'id')::uuid)));
  perform pg_temp.ok('more than the unpaid salary is refused',
    pg_temp.state_of(format('select public.pay_salary(%L, %L, %L, 2650001, ''cash'', null, null, ''sa-pay-0002'', ''x'')',
      c_acct, v_slip1, v_e)) = '22023');
  perform pg_temp.ok('Manager cannot pay salary',
    pg_temp.state_of(format('select public.pay_salary(%L, %L, %L, 1, ''cash'', null, null, ''sa-pay-0003'', ''x'')',
      c_manager, v_slip1, v_e)) = '42501');
  v_res := public.pay_salary_all(c_acct, v_run, v_e, 'cash', null, null, 'sa-payall-01', 'paid at month end');
  perform pg_temp.ok('Pay all pays each unpaid employee once',
    (v_res ->> 'payments')::integer = 3 and (v_res ->> 'total_paisa')::bigint = 2650000 + 2690000 + 1730000);
  v_res := public.pay_salary_all(c_acct, v_run, v_e, 'cash', null, null, 'sa-payall-01', 'paid at month end');
  perform pg_temp.ok('Pay all again with the same key changes nothing',
    (v_res ->> 'payments')::integer = 0 and (select count(*) = 4 from public.salary_payments where run_id = v_run));
  perform pg_temp.ok('every slip paid: the run is paid',
    (select status = 'paid' from public.salary_runs where id = v_run));
  perform pg_temp.ok('Day Book lists the salary payments under expenses and payments',
    (pg_temp.as_user(c_acct, format($q$select count(*)::text from jsonb_array_elements(public.day_book(%L) -> 'vouchers' -> 'rows') r
                                       where r ->> 'kind' = 'salary'$q$, v_e)))::integer = 4
    and (pg_temp.as_user(c_acct, format('select public.day_book(%L) -> ''vouchers'' ->> ''total_paisa''', v_e)))::bigint = 8070000
    and (pg_temp.as_user(c_acct, format($q$select count(*)::text from jsonb_array_elements(public.day_book(%L) -> 'vouchers' -> 'rows') r
                                       where r ->> 'kind' = 'advance'$q$, v_s - 5)))::integer = 1);
  perform pg_temp.ok('a paid run cannot be reversed before its payments',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''wrong month'')', c_acct, v_entry)) = '23514');
  perform public.reverse_entry(c_acct, (select journal_entry_id from public.salary_payments where id = (v_pay ->> 'id')::uuid),
    'paid twice');
  perform pg_temp.ok('reversing a payment makes the salary unpaid again',
    (select paid_paisa = 2650000 from public.salary_slips where id = v_slip1)
    and (select status = 'verified' from public.salary_runs where id = v_run));
  perform pg_temp.ok('an advance with recoveries cannot be reversed',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''mistake'')', c_acct,
      (select journal_entry_id from public.employee_advances where id = v_adv_id))) = '23514');

  -- ===== T2.11 My Account =====
  perform pg_temp.ok('Teacher sees own slip, owed salary and advance balance',
    (pg_temp.as_user(c_teacher, 'select public.my_salary_account() ->> ''total''')) = '1'
    and (pg_temp.as_user(c_teacher, 'select public.my_salary_account() -> ''slips'' -> 0 ->> ''net_paisa''')) = '3650000'
    and (pg_temp.as_user(c_teacher, 'select public.my_salary_account() ->> ''salary_owed_paisa''')) = '1000000'
    and (pg_temp.as_user(c_teacher, 'select public.my_salary_account() ->> ''advance_balance_paisa''')) = '400000');
  perform pg_temp.ok('Teacher opens own payslip, not another person''s',
    pg_temp.as_user(c_teacher, format('select public.salary_slip_detail(%L) -> ''run'' ->> ''remark''', v_slip1)) = 'Good work'
    and pg_temp.as_user(c_teacher, format('select public.salary_slip_detail(%L)::text', v_slip2)) is null
    and pg_temp.as_user(c_teacher, format('select count(*)::text from public.salary_slips where id = %L', v_slip2)) = '0');
  perform pg_temp.ok('Teacher ledger: own lines only, closing = advance owed − salary owed',
    (pg_temp.as_user(c_teacher, format('select public.my_ledger(%L, %L) ->> ''closing_paisa''', v_s - 30, public.kathmandu_today())))::bigint
      = 400000 - 1000000);
  perform pg_temp.ok('Teacher cannot read runs or another ledger',
    pg_temp.as_user(c_teacher, 'select public.list_salary_runs()::text') is null
    and pg_temp.as_user(c_teacher, format('select public.ledger_lines(null, ''employee'', %L)::text', c_e2)) is null);
  perform pg_temp.ok('office employee ledger matches the run (Salary Payable and Advances)',
    (pg_temp.as_user(c_acct, format('select public.ledger_lines(null, ''employee'', %L) ->> ''closing_paisa''', c_e1)))::bigint
      = 400000 - 1000000
    and (pg_temp.as_user(c_owner, format('select public.ledger_lines(null, ''employee'', %L) ->> ''closing_paisa''', c_e2)))::bigint = 0
    -- T4.5 (D-127): the employee ledger is for the Owner and the Accountant only.
    and pg_temp.as_user(c_manager, format('select public.ledger_lines(null, ''employee'', %L)::text', c_e2)) is null);

  -- ===== Owner approval (Q10) and reversal of an unpaid run =====
  insert into public.school_settings (school_id, key, value, effective_from)
  values (c_school, 'owner_approval_reversals_salary', 'true', '2020-01-01');
  v_slips := jsonb_build_array(jsonb_build_object('employee_id', c_e1, 'structure_id', (public.salary_structure_for(c_e1, v_js)).id,
    'pay_basis', 'monthly', 'basis_days', v_je - v_js + 1, 'payable_days', v_je - v_js + 1, 'unmarked_days', 0,
    'basic_paisa', 2700000, 'gross_paisa', 3200000, 'earned_paisa', 3200000, 'onetime_earnings_paisa', 0,
    'employee_statutory_paisa', 0, 'tax_paisa', 0, 'employer_statutory_paisa', 0, 'fixed_deductions_paisa', 150000,
    'onetime_deductions_paisa', 0, 'advance_recovery_paisa', 200000, 'net_paisa', 2850000, 'lines', '[]'::jsonb,
    'recoveries', jsonb_build_array(jsonb_build_object('advance_id', v_adv_id, 'amount_paisa', 200000))));
  perform pg_temp.ok('a paused month recovers nothing',
    pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 2, ''bs_month_days'', true, now() + interval ''3 seconds'', %L)',
      c_acct, v_slips)) = '23514');
  v_slips := jsonb_set(jsonb_set(jsonb_set(v_slips, '{0,advance_recovery_paisa}', '0'), '{0,net_paisa}', '3050000'),
    '{0,recoveries}', '[]');
  v_run2 := public.save_salary_draft(c_acct, 2083, 2, 'bs_month_days', true, now() + interval '3 seconds', v_slips);
  v_res := public.verify_salary_run(c_acct, v_run2);
  perform pg_temp.ok('with Owner approval on, verify waits for the Owner and posts nothing',
    v_res ->> 'status' = 'awaiting_approval'
    and (select journal_entry_id is null and status = 'awaiting_approval' from public.salary_runs where id = v_run2));
  perform pg_temp.ok('a waiting month is locked for new items',
    pg_temp.msg_of(format('select public.salary_adjustment_save(%L, %L, 2083, 2, ''earning'', 1, ''late item'')', c_acct, c_e1)) like 'IN_USE:%');
  perform pg_temp.ok('only the Owner decides; rejecting needs a reason',
    pg_temp.state_of(format('select public.decide_salary_run(%L, %L, true)', c_acct, v_run2)) = '42501'
    and pg_temp.state_of(format('select public.decide_salary_run(%L, %L, false)', c_owner, v_run2)) = '22023');
  perform public.decide_salary_run(c_owner, v_run2, false, 'Check the meal charge');
  perform pg_temp.ok('rejected: back to draft with the note',
    (select status = 'draft' and rejection_note = 'Check the meal charge' from public.salary_runs where id = v_run2));
  perform public.verify_salary_run(c_acct, v_run2);
  v_res := public.decide_salary_run(c_owner, v_run2, true);
  perform pg_temp.ok('Owner approves: the journal posts and the Accountant stays the verifier',
    v_res ->> 'status' = 'verified'
    and (select verified_by = c_acct and approved_by = c_owner and journal_entry_id is not null
         from public.salary_runs where id = v_run2));
  perform pg_temp.ok('with approval on, the Accountant cannot reverse a run directly',
    pg_temp.msg_of(format('select public.reverse_entry(%L, %L, ''wrong'')', c_acct,
      (select journal_entry_id from public.salary_runs where id = v_run2))) like 'APPROVAL_PENDING:%');
  perform public.reverse_entry(c_owner, (select journal_entry_id from public.salary_runs where id = v_run2), 'wrong month');
  perform pg_temp.ok('a reversed run frees the month for a new draft',
    (select status = 'reversed' from public.salary_runs where id = v_run2)
    and pg_temp.state_of(format('select public.save_salary_draft(%L, 2083, 2, ''bs_month_days'', true, now() + interval ''4 seconds'', %L)',
      c_acct, v_slips)) = 'none');

  -- ===== reconciliation (T2.12) =====
  perform pg_temp.ok('reconciliation: Salary Payable and Employee Advances agree with the documents',
    (pg_temp.as_user(c_acct, $q$select bool_and((c ->> 'ok')::boolean)::text from jsonb_array_elements(public.reconciliation() -> 'checks') c
                                where c ->> 'key' in ('salary_payable', 'employee_advances', 'trial_balance')$q$)) = 'true');
  perform pg_temp.ok('employee delete is refused once salary records exist',
    pg_temp.state_of(format('select public.employee_delete(%L, %L)', c_owner, c_e2)) = '23514');
end;
$$;

select 'salary.sql: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
