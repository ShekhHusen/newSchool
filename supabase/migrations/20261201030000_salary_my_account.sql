-- T2.11 My Account and employee ledger (PRD FR-54; D-100).
-- - my_salary_account(): the caller's own employee (from the login, no id accepted):
--   payslips of verified runs (paged), advances with balance, and what the school owes
--   (Salary Payable) and is owed (Employee Advances).
-- - my_ledger(): the caller's own ledger lines (Employee Advances and Salary Payable,
--   party = own employee) with opening, running and closing balance, paged.
-- - The office reads any employee's ledger with ledger_lines('employee', id) (T1.10).

create or replace function public.my_employee_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.employee_id from public.profiles p
  where p.user_id = auth.uid() and p.school_id = public.auth_school_id();
$$;

create or replace function public.my_salary_account(p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (select e.* from public.employees e where e.id = public.my_employee_id()),
  slips as (
    select s.id, r.bs_year, r.bs_month, r.status as run_status, r.period_end, s.payable_days, s.basis_days,
           s.earned_paisa, s.onetime_earnings_paisa, s.employee_statutory_paisa + s.tax_paisa as statutory_paisa,
           s.fixed_deductions_paisa + s.onetime_deductions_paisa as other_deductions_paisa,
           s.advance_recovery_paisa, s.net_paisa, s.paid_paisa
    from public.salary_slips s join public.salary_runs r on r.id = s.run_id
    where s.employee_id = (select id from me) and r.status in ('verified', 'paid', 'reversed')),
  lines as (
    select l.* from public.journal_lines l join public.accounts a on a.id = l.account_id
    where l.party_type = 'employee' and l.party_id = (select id from me)
      and a.system_key in ('employee_advances', 'salary_payable'))
  select case when (select id from me) is null then jsonb_build_object('employee', null) else jsonb_build_object(
    'employee', (select jsonb_build_object('code', code, 'full_name', full_name, 'designation', designation) from me),
    'salary_owed_paisa', (select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from lines l
                          join public.accounts a on a.id = l.account_id and a.system_key = 'salary_payable'),
    'advance_balance_paisa', (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from lines l
                              join public.accounts a on a.id = l.account_id and a.system_key = 'employee_advances'),
    'advances', coalesce((select jsonb_agg(jsonb_build_object('advance_no', a.advance_no, 'given_on', a.given_on,
        'amount_paisa', a.amount_paisa, 'monthly_recovery_paisa', a.monthly_recovery_paisa,
        'start_bs_year', a.start_bs_year, 'start_bs_month', a.start_bs_month, 'status', a.status,
        'balance_paisa', public.advance_balance(a.id)) order by a.given_on desc)
      from public.employee_advances a where a.employee_id = (select id from me)), '[]'::jsonb),
    'total', (select count(*) from slips),
    'slips', coalesce((select jsonb_agg(to_jsonb(x) order by x.bs_year desc, x.bs_month desc)
      from (select * from slips order by bs_year desc, bs_month desc
            offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.my_ledger(
  p_from date, p_to date, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (
    select l.*, e.entry_no, e.narration, e.document_no, e.status, e.source_type, a.name as account_name
    from public.journal_lines l
    join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.id = l.account_id
    where l.school_id = public.auth_school_id() and l.party_type = 'employee'
      and l.party_id = public.my_employee_id() and a.system_key in ('employee_advances', 'salary_payable')),
  opening as (select coalesce(sum(debit_paisa - credit_paisa), 0) as v from base where entry_date < p_from),
  ranged as (select * from base where entry_date between p_from and p_to),
  running as (select r.*, (select v from opening) + sum(r.debit_paisa - r.credit_paisa)
                over (order by r.entry_date, r.id) as balance from ranged r)
  select case when public.my_employee_id() is null then null else jsonb_build_object(
    'opening_paisa', (select v from opening),
    'total_debit_paisa', (select coalesce(sum(debit_paisa), 0) from ranged),
    'total_credit_paisa', (select coalesce(sum(credit_paisa), 0) from ranged),
    'closing_paisa', (select v from opening) + (select coalesce(sum(debit_paisa - credit_paisa), 0) from ranged),
    'total', (select count(*) from ranged),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'entry_id', x.entry_id, 'entry_no', x.entry_no,
      'entry_date', x.entry_date, 'narration', x.narration, 'document_no', x.document_no, 'account_name', x.account_name,
      'debit_paisa', x.debit_paisa, 'credit_paisa', x.credit_paisa, 'balance_paisa', x.balance, 'status', x.status,
      'source_type', x.source_type) order by x.entry_date, x.id)
      from (select * from running order by entry_date, id
            offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) x),
      '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- T2.12 reconciliation: Salary Payable = verified net − salary paid (and per employee);
-- Employee Advances = openings + advances − recoveries of verified runs (and per employee).
-- ---------------------------------------------------------------------------
create or replace function public.reconciliation(p_as_of date default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sch as (select public.auth_school_id() as id, coalesce(p_as_of, public.kathmandu_today()) as d),
  tb as (select coalesce(sum(l.debit_paisa), 0) as dr, coalesce(sum(l.credit_paisa), 0) as cr
         from public.journal_lines l, sch where l.school_id = sch.id and l.entry_date <= sch.d),
  stu as (
    select s.id,
      (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from public.journal_lines l
       where l.party_type = 'student' and l.party_id = s.id
         and l.account_id = public.system_account(s.school_id, 'student_receivable')) as ledger,
      (select coalesce(sum(d.amount_paisa - d.concession_paisa - d.paid_paisa), 0) from public.dues d
       where d.student_id = s.id and d.status in ('open', 'partial'))
      - (select coalesce(sum(u.left_paisa), 0) from public.student_unallocated(s.id) u) as docs
    from public.students s, sch where s.school_id = sch.id),
  sup as (
    select s.id, public.supplier_ledger_balance(s.id) as ledger,
      (select coalesce(sum(o.amount_paisa), 0) from public.opening_balances o
       where o.party_type = 'supplier' and o.party_id = s.id and o.status = 'posted')
      + (select coalesce(sum(p.total_paisa), 0) from public.purchases p where p.supplier_id = s.id and p.status = 'posted')
      - (select coalesce(sum(p.amount_paisa + p.tds_paisa), 0) from public.supplier_payments p
         where p.supplier_id = s.id and p.status = 'posted') as docs
    from public.suppliers s, sch where s.school_id = sch.id),
  emp as (
    select e.id,
      (select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from public.journal_lines l
       where l.party_type = 'employee' and l.party_id = e.id
         and l.account_id = public.system_account(e.school_id, 'salary_payable')) as pay_ledger,
      (select coalesce(sum(s.net_paisa - s.paid_paisa), 0) from public.salary_slips s
       join public.salary_runs r on r.id = s.run_id and r.status in ('verified', 'paid')
       where s.employee_id = e.id and s.net_paisa > 0) as pay_docs,
      (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from public.journal_lines l
       where l.party_type = 'employee' and l.party_id = e.id
         and l.account_id = public.system_account(e.school_id, 'employee_advances')) as adv_ledger,
      (select coalesce(sum(o.amount_paisa), 0) from public.opening_balances o
       where o.party_type = 'employee' and o.party_id = e.id and o.status = 'posted')
      + (select coalesce(sum(public.advance_balance(a.id)), 0) from public.employee_advances a
         where a.employee_id = e.id) as adv_docs
    from public.employees e, sch where e.school_id = sch.id),
  checks as (
    select 'trial_balance' as key, 'Trial balance: debit = credit' as label, (select dr from tb) as ledger,
           (select cr from tb) as docs, null::bigint as parties
    union all
    select 'student_receivable', 'Student Receivable = students'' dues less advances',
      public.account_balance_on(public.system_account((select id from sch), 'student_receivable'), (select d from sch)),
      (select coalesce(sum(docs), 0) from stu), (select count(*) from stu where ledger <> docs)
    union all
    select 'supplier_payable', 'Supplier Payable = openings + purchases − payments',
      -public.account_balance_on(public.system_account((select id from sch), 'supplier_payable'), (select d from sch)),
      (select coalesce(sum(docs), 0) from sup), (select count(*) from sup where ledger <> docs)
    union all
    select 'inventory', 'Inventory = stock value',
      public.account_balance_on(public.system_account((select id from sch), 'inventory'), (select d from sch)),
      (select coalesce(sum(v.stock_value_paisa), 0) from public.item_variants v where v.school_id = (select id from sch)),
      (select count(*) from public.item_variants v where v.school_id = (select id from sch) and v.stock_qty < 0)
    union all
    select 'salary_payable', 'Salary Payable = verified net salary − salary paid',
      -public.account_balance_on(public.system_account((select id from sch), 'salary_payable'), (select d from sch)),
      (select coalesce(sum(pay_docs), 0) from emp), (select count(*) from emp where pay_ledger <> pay_docs)
    union all
    select 'employee_advances', 'Employee Advances = openings + advances − recoveries',
      public.account_balance_on(public.system_account((select id from sch), 'employee_advances'), (select d from sch)),
      (select coalesce(sum(adv_docs), 0) from emp), (select count(*) from emp where adv_ledger <> adv_docs))
  select case when public.is_office() then jsonb_build_object(
    'as_of', (select d from sch),
    'ok', (select bool_and(ledger = docs and coalesce(parties, 0) = 0) from checks),
    'checks', (select jsonb_agg(jsonb_build_object('key', key, 'label', label, 'ledger_paisa', ledger,
        'documents_paisa', docs, 'difference_paisa', ledger - docs, 'parties_off', parties,
        'ok', ledger = docs and coalesce(parties, 0) = 0)) from checks)) end;
$$;

revoke execute on function public.my_employee_id() from public, anon, authenticated;
revoke execute on function public.my_salary_account(integer, integer) from public, anon;
revoke execute on function public.my_ledger(date, date, integer, integer) from public, anon;
revoke execute on function public.reconciliation(date) from public, anon;
grant execute on function public.my_salary_account(integer, integer) to authenticated;
grant execute on function public.my_ledger(date, date, integer, integer) to authenticated;
grant execute on function public.reconciliation(date) to authenticated;
