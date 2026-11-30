-- T2.10 / D-099 Q1: the verify journal balances for every combination of credit lines.
-- Salary Payable (net) with or without Employee Advances (recovery), Statutory Payable
-- (SSF) and Staff Recoveries (fixed deduction): 8 combinations, one BS month each of
-- 2082; plus a net of zero (no Salary Payable line) and the employer share switched on.
-- Pass = no error. Rolled back. Own ids only (school "Test School SJ").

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

insert into auth.users (id, email) values ('5b000000-0000-0000-0000-000000000003', 'acct@sj.test');
insert into public.schools (id, name) values ('5b111111-0000-0000-0000-000000000000', 'Test School SJ');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('5b000000-0000-0000-0000-000000000003', '5b111111-0000-0000-0000-000000000000', 'SJ Acct', 'sjacct');
insert into public.user_roles (school_id, user_id, role) values
  ('5b111111-0000-0000-0000-000000000000', '5b000000-0000-0000-0000-000000000003', 'accountant');
insert into public.school_settings (school_id, key, value, effective_from) values
  ('5b111111-0000-0000-0000-000000000000', 'ssf_employee_percent', '11', '2020-01-01'),
  ('5b111111-0000-0000-0000-000000000000', 'ssf_employer_percent', '20', '2020-01-01');

-- Posts one run for one employee and returns its entry id.
create function pg_temp.run_one(p_month integer, p_adv boolean, p_stat boolean, p_rec bigint, p_employer boolean)
returns uuid
language plpgsql as $$
declare
  c_school constant uuid := '5b111111-0000-0000-0000-000000000000';
  c_acct constant uuid := '5b000000-0000-0000-0000-000000000003';
  v_emp uuid := gen_random_uuid();
  v_s date;
  v_e date;
  v_struct uuid;
  v_adv uuid;
  v_stat bigint := case when p_stat then 220000 else 0 end;
  v_employer bigint := case when p_stat and p_employer then 400000 else 0 end;
  v_recovery bigint := case when p_adv then 100000 else 0 end;
  v_net bigint;
  v_run uuid;
begin
  select start_date, end_date into v_s, v_e from public.bs_month_bounds(2082, p_month::smallint);
  insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on)
  values (v_emp, c_school, 'SJ-' || p_month, 'Combo ' || p_month, 'permanent', 'Staff', '2020-01-01');
  v_struct := public.salary_structure_save(c_acct, v_emp, v_s, 2000000,
    case when p_rec > 0 then jsonb_build_array(jsonb_build_object('name', 'Meal', 'kind', 'deduction', 'amount_paisa', p_rec))
         else '[]'::jsonb end, p_stat, false, 0, null);
  if p_adv then
    v_adv := (public.give_advance(c_acct, v_emp, v_s, 500000, 100000, 2082, p_month, 'cash', null, null, null,
      'sj-adv-' || p_month, 'test back-date') ->> 'id')::uuid;
  end if;
  v_net := 2000000 - v_stat - p_rec - v_recovery;
  v_run := public.save_salary_draft(c_acct, 2082, p_month, 'bs_month_days', true, now(), jsonb_build_array(jsonb_build_object(
    'employee_id', v_emp, 'structure_id', v_struct, 'pay_basis', 'monthly', 'basis_days', v_e - v_s + 1,
    'payable_days', v_e - v_s + 1, 'unmarked_days', 0, 'basic_paisa', 2000000, 'gross_paisa', 2000000,
    'earned_paisa', 2000000, 'onetime_earnings_paisa', 0, 'employee_statutory_paisa', v_stat, 'tax_paisa', 0,
    'employer_statutory_paisa', v_employer, 'fixed_deductions_paisa', p_rec, 'onetime_deductions_paisa', 0,
    'advance_recovery_paisa', v_recovery, 'net_paisa', v_net,
    'recoveries', case when p_adv then jsonb_build_array(jsonb_build_object('advance_id', v_adv, 'amount_paisa', v_recovery))
                       else '[]'::jsonb end)));
  return (public.verify_salary_run(c_acct, v_run) ->> 'journal_entry_id')::uuid;
end;
$$;

create function pg_temp.amount(p_entry uuid, p_key text, p_debit boolean) returns bigint
language sql as $$
  select coalesce(sum(case when p_debit then debit_paisa else credit_paisa end), 0)::bigint
  from public.journal_lines where entry_id = p_entry
    and account_id = public.system_account('5b111111-0000-0000-0000-000000000000', p_key);
$$;

do $$
declare
  v_entry uuid;
  v_i integer;
  v_adv boolean;
  v_stat boolean;
  v_rec bigint;
  v_lines integer;
begin
  for v_i in 0..7 loop
    v_adv := (v_i & 1) = 1;
    v_stat := (v_i & 2) = 2;
    v_rec := case when (v_i & 4) = 4 then 150000 else 0 end;
    v_entry := pg_temp.run_one(v_i + 1, v_adv, v_stat, v_rec, false);
    select count(*) into v_lines from public.journal_lines where entry_id = v_entry;
    perform pg_temp.ok(format('combination advance=%s statutory=%s recoveries=%s balances', v_adv, v_stat, v_rec > 0),
      (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where entry_id = v_entry)
      and pg_temp.amount(v_entry, 'salary_expense', true) = 2000000
      and pg_temp.amount(v_entry, 'salary_payable', false)
          = 2000000 - (case when v_stat then 220000 else 0 end) - v_rec - (case when v_adv then 100000 else 0 end)
      and pg_temp.amount(v_entry, 'employee_advances', false) = case when v_adv then 100000 else 0 end
      and pg_temp.amount(v_entry, 'statutory_payable', false) = case when v_stat then 220000 else 0 end
      and pg_temp.amount(v_entry, 'staff_recoveries', false) = v_rec
      and v_lines = 2 + v_adv::integer + v_stat::integer + (v_rec > 0)::integer,
      format('%s lines', v_lines));
  end loop;

  -- Net of zero: the whole pay goes to a deduction; no Salary Payable line.
  v_entry := pg_temp.run_one(9, false, false, 2000000, false);
  perform pg_temp.ok('net zero: Dr Salary Expense / Cr Staff Recoveries only',
    (select count(*) = 2 from public.journal_lines where entry_id = v_entry)
    and pg_temp.amount(v_entry, 'salary_payable', false) = 0
    and pg_temp.amount(v_entry, 'staff_recoveries', false) = 2000000);

  -- Employer share switched on: Dr Salary Expense and Cr Statutory Payable both grow by it.
  insert into public.school_settings (school_id, key, value, effective_from)
  values ('5b111111-0000-0000-0000-000000000000', 'statutory_employer_share', 'true', '2020-01-01');
  v_entry := pg_temp.run_one(10, true, true, 150000, true);
  perform pg_temp.ok('employer share: expense and statutory include it; all five lines balance',
    (select sum(debit_paisa) = sum(credit_paisa) and count(*) = 5 from public.journal_lines where entry_id = v_entry)
    and pg_temp.amount(v_entry, 'salary_expense', true) = 2400000
    and pg_temp.amount(v_entry, 'statutory_payable', false) = 620000
    and pg_temp.amount(v_entry, 'salary_payable', false) = 2000000 - 220000 - 150000 - 100000);
end;
$$;

select 'salary_journal.sql: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
