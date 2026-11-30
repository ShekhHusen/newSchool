-- T2.12 Phase 2 hardening (Done-when): a full Baisakh 2083 cycle — a staff holiday,
-- an approved 2-day leave, Unpaid Leave and Half Day marks, "Mark all" for every day,
-- structures, an advance, a bonus, the draft run, verify, Pay all — balances: the
-- trial balance and every reconciliation check are OK, Salary Payable is 0 after
-- paying, Employee Advances equals the advance left. Then the salary role matrix
-- (PRD §4): Manager views only, Teacher sees nothing of the office, Accountant cannot
-- approve. Pass = no error. Rolled back. Own ids only (school "Test School SR").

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
  ('5c000000-0000-0000-0000-000000000001', 'owner@sr.test'),
  ('5c000000-0000-0000-0000-000000000002', 'manager@sr.test'),
  ('5c000000-0000-0000-0000-000000000003', 'acct@sr.test'),
  ('5c000000-0000-0000-0000-000000000004', 'teacher@sr.test');
insert into public.schools (id, name) values ('5c111111-0000-0000-0000-000000000000', 'Test School SR');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on) values
  ('5c222222-0000-0000-0000-000000000001', '5c111111-0000-0000-0000-000000000000', 'SR-1', 'Gita Teacher', 'permanent', 'Teacher', '2020-01-01'),
  ('5c222222-0000-0000-0000-000000000002', '5c111111-0000-0000-0000-000000000000', 'SR-2', 'Hari Clerk', 'contract', 'Clerk', '2020-01-01'),
  ('5c222222-0000-0000-0000-000000000003', '5c111111-0000-0000-0000-000000000000', 'SR-3', 'Indra Helper', 'daily_wage', 'Helper', '2020-01-01');
insert into public.profiles (user_id, school_id, full_name, username, employee_id) values
  ('5c000000-0000-0000-0000-000000000001', '5c111111-0000-0000-0000-000000000000', 'SR Owner', 'srowner', null),
  ('5c000000-0000-0000-0000-000000000002', '5c111111-0000-0000-0000-000000000000', 'SR Manager', 'srmanager', null),
  ('5c000000-0000-0000-0000-000000000003', '5c111111-0000-0000-0000-000000000000', 'SR Acct', 'sracct', null),
  ('5c000000-0000-0000-0000-000000000004', '5c111111-0000-0000-0000-000000000000', 'SR Teacher', 'srteacher',
   '5c222222-0000-0000-0000-000000000001');
insert into public.user_roles (school_id, user_id, role) values
  ('5c111111-0000-0000-0000-000000000000', '5c000000-0000-0000-0000-000000000001', 'owner'),
  ('5c111111-0000-0000-0000-000000000000', '5c000000-0000-0000-0000-000000000002', 'manager'),
  ('5c111111-0000-0000-0000-000000000000', '5c000000-0000-0000-0000-000000000003', 'accountant'),
  ('5c111111-0000-0000-0000-000000000000', '5c000000-0000-0000-0000-000000000004', 'teacher');
insert into public.school_settings (school_id, key, value, effective_from) values
  ('5c111111-0000-0000-0000-000000000000', 'ssf_employee_percent', '11', '2020-01-01');
update public.attendance_types set is_active = true
where school_id = '5c111111-0000-0000-0000-000000000000' and code = 'HD';

do $$
declare
  c_school constant uuid := '5c111111-0000-0000-0000-000000000000';
  c_owner constant uuid := '5c000000-0000-0000-0000-000000000001';
  c_manager constant uuid := '5c000000-0000-0000-0000-000000000002';
  c_acct constant uuid := '5c000000-0000-0000-0000-000000000003';
  c_teacher constant uuid := '5c000000-0000-0000-0000-000000000004';
  c_e1 constant uuid := '5c222222-0000-0000-0000-000000000001';
  c_e2 constant uuid := '5c222222-0000-0000-0000-000000000002';
  c_e3 constant uuid := '5c222222-0000-0000-0000-000000000003';
  v_s date;
  v_e date;
  v_n integer;
  v_work date[];
  v_w integer;
  v_leave uuid;
  v_s1 uuid;
  v_s2 uuid;
  v_s3 uuid;
  v_adv uuid;
  v_d date;
  v_e2_basic bigint;
  v_e2_ssf bigint;
  v_e3_earned bigint;
  v_run uuid;
  v_res jsonb;
  v_sql text;
begin
  select start_date, end_date into v_s, v_e from public.bs_month_bounds(2083, 1::smallint);
  v_n := v_e - v_s + 1;

  -- Staff holiday on the 3rd working day (Manager, Communication > Events).
  select array_agg(d::date order by d) into v_work from generate_series(v_s, v_e, interval '1 day') d
  where not public.is_weekly_off(c_school, d::date);
  perform public.calendar_event_save(c_manager, null, jsonb_build_object('title', 'Staff holiday',
    'start_date', v_work[3], 'applies_to', 'staff'));
  select array_agg(d::date order by d) into v_work from generate_series(v_s, v_e, interval '1 day') d
  where public.day_off_reason(c_school, d::date, 'staff') is null;
  v_w := array_length(v_work, 1);

  -- Leave: the Teacher applies for 2 own working days; the Manager approves.
  v_leave := public.leave_apply(c_teacher, jsonb_build_object('applicant_kind', 'employee', 'employee_id', c_e1,
    'type_id', public.attendance_type_id(c_school, 'PL'), 'from_date', v_work[5], 'to_date', v_work[6], 'reason', 'Family function'));
  perform public.leave_decide(c_manager, v_leave, true, null);
  -- One Unpaid Leave for SR-2 and one Half Day for SR-3, then "Mark all" every day.
  perform public.employee_attendance_save(c_acct, v_work[8], jsonb_build_array(
    jsonb_build_object('employee_id', c_e2, 'type_id', public.attendance_type_id(c_school, 'UL')),
    jsonb_build_object('employee_id', c_e3, 'type_id', public.attendance_type_id(c_school, 'HD'))));
  for v_d in select d::date from generate_series(v_s, v_e, interval '1 day') d loop
    perform public.employee_attendance_fill(c_acct, v_d);
  end loop;
  perform pg_temp.ok('every day of Baisakh is marked for the three staff',
    (select count(*) = 3 * v_n from public.employee_attendance where school_id = c_school and date between v_s and v_e));
  perform pg_temp.ok('the approved leave shows Paid Leave on both days',
    (select count(*) = 2 from public.employee_attendance where employee_id = c_e1 and source = 'leave'
       and type_id = public.attendance_type_id(c_school, 'PL')));

  -- Salary setup (Accountant).
  v_s1 := public.salary_structure_save(c_acct, c_e1, v_s, 3000000,
    '[{"name":"Allowance","kind":"earning","amount_paisa":500000}]', false, false, 100000, null);
  v_s2 := public.salary_structure_save(c_acct, c_e2, v_s, 2000000,
    '[{"name":"Meal","kind":"deduction","amount_paisa":150000}]', true, false, 0, null);
  v_s3 := public.salary_structure_save(c_acct, c_e3, v_s, 100000, '[]', false, false, 0, null);
  v_adv := (public.give_advance(c_acct, c_e1, v_s - 10, 900000, 300000, null, null, 'cash', null, null, null,
    'sr-adv-0001', 'test back-date') ->> 'id')::uuid;
  perform public.salary_adjustment_save(c_acct, c_e1, 2083, 1, 'earning', 500000, 'New year bonus');

  -- The engine's numbers for this month (src/modules/salary/engine.ts rules):
  -- SR-1: all days paid (present, leave, days off): 35,000 + bonus 5,000 − tax 1,000 − advance 3,000 = 36,000.
  -- SR-2: one Unpaid Leave: basic 20,000 × (n−1)/n; SSF 11 % of that; meal 1,500 not prorated.
  -- SR-3 (daily): (working days − 1) + 0.5 × Rs. 1,000; holidays unpaid.
  v_e2_basic := public.round_half_up(2000000::numeric * (v_n - 1), v_n);
  v_e2_ssf := public.round_half_up(v_e2_basic * 11::numeric, 100);
  v_e3_earned := public.round_half_up(100000::numeric * ((v_w - 1) * 100 + 50), 100);
  v_run := public.save_salary_draft(c_acct, 2083, 1, 'bs_month_days', false, now(), jsonb_build_array(
    jsonb_build_object('employee_id', c_e1, 'structure_id', v_s1, 'pay_basis', 'monthly', 'basis_days', v_n,
      'payable_days', v_n, 'unmarked_days', 0, 'basic_paisa', 3000000, 'gross_paisa', 3500000, 'earned_paisa', 3500000,
      'onetime_earnings_paisa', 500000, 'employee_statutory_paisa', 0, 'tax_paisa', 100000, 'employer_statutory_paisa', 0,
      'fixed_deductions_paisa', 0, 'onetime_deductions_paisa', 0, 'advance_recovery_paisa', 300000, 'net_paisa', 3600000,
      'recoveries', jsonb_build_array(jsonb_build_object('advance_id', v_adv, 'amount_paisa', 300000))),
    jsonb_build_object('employee_id', c_e2, 'structure_id', v_s2, 'pay_basis', 'monthly', 'basis_days', v_n,
      'payable_days', v_n - 1, 'unmarked_days', 0, 'basic_paisa', 2000000, 'gross_paisa', 2000000,
      'earned_paisa', v_e2_basic, 'onetime_earnings_paisa', 0, 'employee_statutory_paisa', v_e2_ssf, 'tax_paisa', 0,
      'employer_statutory_paisa', 0, 'fixed_deductions_paisa', 150000, 'onetime_deductions_paisa', 0,
      'advance_recovery_paisa', 0, 'net_paisa', v_e2_basic - v_e2_ssf - 150000),
    jsonb_build_object('employee_id', c_e3, 'structure_id', v_s3, 'pay_basis', 'daily', 'basis_days', v_n,
      'payable_days', v_w - 0.5, 'unmarked_days', 0, 'basic_paisa', 100000, 'gross_paisa', 100000,
      'earned_paisa', v_e3_earned, 'onetime_earnings_paisa', 0, 'employee_statutory_paisa', 0, 'tax_paisa', 0,
      'employer_statutory_paisa', 0, 'fixed_deductions_paisa', 0, 'onetime_deductions_paisa', 0,
      'advance_recovery_paisa', 0, 'net_paisa', v_e3_earned)));

  -- Role matrix on the draft (PRD §4): Salary run generate/verify O/A, view M; payments O/A.
  foreach v_sql in array array[
    'select public.salary_structure_save(%1$L, %2$L, %3$L, 1, null, false, false, 0, null)',
    'select public.give_advance(%1$L, %2$L, %3$L, 1, 1, null, null, ''cash'', null, null, null, ''sr-role-01'', ''x'')',
    'select public.pause_advance_recovery(%1$L, %4$L, 2083, 5, ''role test'')',
    'select public.salary_adjustment_save(%1$L, %2$L, 2083, 1, ''earning'', 1, ''role test'')',
    'select public.salary_run_inputs(%1$L, 2083, 1)',
    'select public.save_salary_draft(%1$L, 2083, 1, ''bs_month_days'', false, now(), ''[]'')',
    'select public.salary_run_remark(%1$L, %5$L, %2$L, ''x'')',
    'select public.verify_salary_run(%1$L, %5$L)',
    'select public.pay_salary_all(%1$L, %5$L, %3$L, ''cash'', null, null, ''sr-role-02'', ''x'')'] loop
    perform pg_temp.ok('Manager and Teacher are refused: ' || left(v_sql, 45),
      pg_temp.state_of(format(v_sql, c_manager, c_e1, v_s, v_adv, v_run)) = '42501'
      and pg_temp.state_of(format(v_sql, c_teacher, c_e1, v_s, v_adv, v_run)) = '42501');
  end loop;

  v_res := public.verify_salary_run(c_acct, v_run);
  perform pg_temp.ok('Baisakh verified', v_res ->> 'status' = 'verified');
  perform pg_temp.ok('Accountant cannot approve or reject a run',
    pg_temp.state_of(format('select public.decide_salary_run(%L, %L, true)', c_acct, v_run)) = '42501');
  v_res := public.pay_salary_all(c_acct, v_run, v_e, 'cash', null, null, 'sr-payall-01', 'paid at month end');
  perform pg_temp.ok('Pay all paid the three employees',
    (v_res ->> 'payments')::integer = 3
    and (v_res ->> 'total_paisa')::bigint = 3600000 + (v_e2_basic - v_e2_ssf - 150000) + v_e3_earned);

  -- Balances (as the Accountant would see them on Reports > Trial balance).
  perform pg_temp.ok('trial balance and every reconciliation check are OK after the cycle',
    (pg_temp.as_user(c_acct, 'select public.reconciliation() ->> ''ok''')) = 'true',
    pg_temp.as_user(c_acct, 'select public.reconciliation()::text'));
  perform pg_temp.ok('Salary Payable is 0 once paid; Employee Advances = advance left',
    public.account_balance_on(public.system_account(c_school, 'salary_payable'), public.kathmandu_today()) = 0
    and public.account_balance_on(public.system_account(c_school, 'employee_advances'), public.kathmandu_today()) = 600000
    and public.advance_balance(v_adv) = 600000);
  perform pg_temp.ok('Salary Expense = earned + bonus; Statutory Payable = tax + SSF; Staff Recoveries = meal',
    public.account_balance_on(public.system_account(c_school, 'salary_expense'), v_e) = 3500000 + 500000 + v_e2_basic + v_e3_earned
    and -public.account_balance_on(public.system_account(c_school, 'statutory_payable'), v_e) = 100000 + v_e2_ssf
    and -public.account_balance_on(public.system_account(c_school, 'staff_recoveries'), v_e) = 150000);

  -- Reads: office yes, Teacher no (only My Account).
  foreach v_sql in array array[
    'select public.list_salary_structures()::text',
    'select public.list_advances()::text',
    'select public.list_salary_adjustments(2083, 1)::text',
    'select public.list_salary_runs()::text',
    'select public.salary_run_detail(2083, 1)::text',
    format('select public.list_salary_payments(%L, %L)::text', v_s, v_e)] loop
    perform pg_temp.ok('office reads, Teacher gets nothing: ' || left(v_sql, 45),
      pg_temp.as_user(c_owner, v_sql) is not null and pg_temp.as_user(c_manager, v_sql) is not null
      and pg_temp.as_user(c_acct, v_sql) is not null and pg_temp.as_user(c_teacher, v_sql) is null);
  end loop;
  -- T4.5 (D-127): the employee ledger is for the Owner and the Accountant only.
  v_sql := format('select public.ledger_lines(null, ''employee'', %L)::text', c_e2);
  perform pg_temp.ok('employee ledger: Owner and Accountant read, Manager and Teacher get nothing',
    pg_temp.as_user(c_owner, v_sql) is not null and pg_temp.as_user(c_acct, v_sql) is not null
    and pg_temp.as_user(c_manager, v_sql) is null and pg_temp.as_user(c_teacher, v_sql) is null);
  perform pg_temp.ok('Teacher reads own My Account; the office user without an employee sees "not linked"',
    (pg_temp.as_user(c_teacher, 'select public.my_salary_account() -> ''slips'' -> 0 ->> ''net_paisa''')) = '3600000'
    and (pg_temp.as_user(c_acct, 'select public.my_salary_account() ->> ''employee''')) is null);
end;
$$;

select 'salary_rehearsal.sql: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
