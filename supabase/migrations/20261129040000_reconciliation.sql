-- T1.21 reconciliation checks (PRD §7 Integrity; ARCHITECTURE §18 readiness): the
-- ledger against the documents it came from, for the whole school as of a date.
-- - trial balance: total debit = total credit
-- - Student Receivable = open dues − unused advances (and per student)
-- - Supplier Payable = openings + posted purchases − posted payments (and per supplier)
-- - Inventory = stock value of every size
-- - Salary Payable = 0 until salary runs exist (T2.x adds runs and payments)
-- Read by Owner, Manager, Accountant (Trial balance screen, dashboard, year-end later).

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
    select 'salary_payable', 'Salary Payable = unpaid salary (no salary runs yet)',
      -public.account_balance_on(public.system_account((select id from sch), 'salary_payable'), (select d from sch)),
      0::bigint, null::bigint)
  select case when public.is_office() then jsonb_build_object(
    'as_of', (select d from sch),
    'ok', (select bool_and(ledger = docs and coalesce(parties, 0) = 0) from checks),
    'checks', (select jsonb_agg(jsonb_build_object('key', key, 'label', label, 'ledger_paisa', ledger,
        'documents_paisa', docs, 'difference_paisa', ledger - docs, 'parties_off', parties,
        'ok', ledger = docs and coalesce(parties, 0) = 0)) from checks)) end;
$$;

revoke execute on function public.reconciliation(date) from public, anon;
grant execute on function public.reconciliation(date) to authenticated;
