-- T4.4a Reports part 1 (PRD §8, FR-81, FR-82, D-125).
-- Every report is one database function with the same shape:
--   report_<name>(p_from, p_to, p_filter jsonb, p_limit, p_offset) → { total, totals, rows, meta }
-- server-paged (max 100), totals over the whole filter, every figure computed here (the
-- app only formats). Money reports: Owner, Manager, Accountant. Attendance reports also
-- a Teacher for own classes (the T2.3 access rules). Reads are granted to authenticated
-- and check school and role inside; nothing is granted to anon.
-- - report_documents(): one internal list of money documents (student receipts, journal
--   receipts and founder capital, vouchers / supplier payments / salary payments /
--   advances / founder withdrawals, sales, purchases) with the same rules as the Day Book,
--   so the registers and the Day Book always agree.
-- - report_export_log(): every CSV part is audited (who, report, filter, part, rows).

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create or replace function public.report_roles(p_report text)
returns public.app_role[]
language sql
immutable
set search_path = ''
as $$
  select case when p_report in ('attendance', 'class-attendance')
              then array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]
              when p_report in ('student-ledger', 'employee-ledger', 'day-book', 'outstanding', 'monthly-report',
                                'receipt-register', 'payment-register', 'sales-register', 'purchase-register')
              then array['owner', 'manager', 'accountant']::public.app_role[]
         end;
$$;

-- The signed-in user's school when they may read money reports, else 42501.
create or replace function public.report_reader(p_from date, p_to date)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range (from is on or before to)' using errcode = '22023';
  end if;
  if p_to - p_from > 3660 then
    raise exception 'choose a range of at most ten years' using errcode = '22023';
  end if;
  return v_school;
end;
$$;

create or replace function public.report_limit(p_limit integer)
returns integer
language sql
immutable
set search_path = ''
as $$
  select least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

create or replace function public.report_text(p_filter jsonb, p_key text)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(btrim(coalesce(p_filter ->> p_key, '')), '');
$$;

create or replace function public.report_uuid(p_filter jsonb, p_key text)
returns uuid
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text := nullif(btrim(coalesce(p_filter ->> p_key, '')), '');
begin
  if v is null then
    return null;
  end if;
  if v !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'filter % is not valid', p_key using errcode = '22023';
  end if;
  return v::uuid;
end;
$$;

-- ---------------------------------------------------------------------------
-- One list of money documents (same rules as day_book()).
-- section: student_receipt | journal_receipt | payment | sale | purchase
-- ---------------------------------------------------------------------------
create or replace function public.report_documents(p_school uuid, p_from date, p_to date)
returns table (
  section text, kind text, doc_date date, doc_no text, status text, party text, party_no text,
  student_id uuid, class_id uuid, class_name text, section_name text, head text, method text, bank_name text,
  amount_paisa bigint, discount_paisa bigint, tax_paisa bigint, narration text
)
language sql
stable
security definer
set search_path = ''
as $$
  select 'student_receipt', 'receipt', p.paid_on, p.receipt_no, p.status::text, s.full_name, s.student_no,
         s.id, c.id, c.name, x.name, null::text, p.method, b.name, p.amount_paisa, p.discount_paisa, 0::bigint,
         p.remarks
  from public.payments p join public.students s on s.id = p.student_id join public.classes c on c.id = s.class_id
  left join public.sections x on x.id = s.section_id left join public.bank_accounts b on b.id = p.bank_account_id
  where p.school_id = p_school and p.paid_on between p_from and p_to and p.receipt_no not like 'OPENING-%'
  union all
  select 'journal_receipt', 'journal', r.received_on, r.receipt_no, r.status::text, r.received_from, null,
         null, null, null, null, h.name, r.method, b.name, r.amount_paisa, 0, 0, r.narration
  from public.journal_receipts r join public.income_expense_heads h on h.id = r.income_head_id
  left join public.bank_accounts b on b.id = r.bank_account_id
  where r.school_id = p_school and r.received_on between p_from and p_to
  union all
  select case when f.kind = 'capital_in' then 'journal_receipt' else 'payment' end,
         case when f.kind = 'capital_in' then 'founder_capital' else 'founder_withdrawal' end,
         f.entry_date, f.entry_no, f.status::text, o.name, null, null, null, null, null,
         case when f.kind = 'capital_in' then 'Founder capital' else 'Founder withdrawal' end,
         f.method, b.name, f.amount_paisa, 0, 0, f.narration
  from public.founder_entries f join public.founders o on o.id = f.founder_id
  left join public.bank_accounts b on b.id = f.bank_account_id
  where f.school_id = p_school and f.entry_date between p_from and p_to
  union all
  select 'payment', 'voucher_' || v.kind, v.voucher_date, v.voucher_no, v.status::text, v.paid_to, null,
         null, null, null, null, h.name, v.method, b.name, v.amount_paisa, 0, 0, v.narration
  from public.vouchers v join public.income_expense_heads h on h.id = v.head_id
  left join public.bank_accounts b on b.id = v.bank_account_id
  where v.school_id = p_school and v.voucher_date between p_from and p_to
  union all
  select 'payment', 'supplier_payment', p.paid_on, p.payment_no, p.status::text, s.name, null,
         null, null, null, null, 'Supplier payment', p.method, b.name, p.amount_paisa, 0, p.tds_paisa, null
  from public.supplier_payments p join public.suppliers s on s.id = p.supplier_id
  left join public.bank_accounts b on b.id = p.bank_account_id
  where p.school_id = p_school and p.paid_on between p_from and p_to
  union all
  select 'payment', 'salary', p.paid_on, p.payment_no, p.status::text, e.full_name, e.code,
         null, null, null, null, 'Salary', p.method, b.name, p.amount_paisa, 0, 0,
         public.bs_month_name(r.bs_month) || ' ' || r.bs_year
  from public.salary_payments p join public.employees e on e.id = p.employee_id
  join public.salary_runs r on r.id = p.run_id left join public.bank_accounts b on b.id = p.bank_account_id
  where p.school_id = p_school and p.paid_on between p_from and p_to
  union all
  select 'payment', 'advance', a.given_on, a.advance_no, a.status::text, e.full_name, e.code,
         null, null, null, null, 'Employee advance', a.method, b.name, a.amount_paisa, 0, 0, a.reason
  from public.employee_advances a join public.employees e on e.id = a.employee_id
  left join public.bank_accounts b on b.id = a.bank_account_id
  where a.school_id = p_school and a.given_on between p_from and p_to
  union all
  select 'sale', s.buyer_kind, s.sale_date, s.sale_no, s.status::text, s.buyer_name, st.student_no,
         s.student_id, c.id, c.name, x.name, null, s.method, b.name, s.total_paisa, s.discount_paisa, 0, s.remarks
  from public.sales s left join public.students st on st.id = s.student_id
  left join public.classes c on c.id = st.class_id left join public.sections x on x.id = st.section_id
  left join public.bank_accounts b on b.id = s.bank_account_id
  where s.school_id = p_school and s.sale_date between p_from and p_to
  union all
  select 'purchase', 'purchase', p.bill_date, p.purchase_no, p.status::text, s.name, p.supplier_bill_no,
         null, null, null, null, null, null, null, p.total_paisa, p.discount_paisa, p.vat_paisa, null
  from public.purchases p join public.suppliers s on s.id = p.supplier_id
  where p.school_id = p_school and p.bill_date between p_from and p_to;
$$;

-- A register over one section of report_documents(), filtered, paged, posted totals.
create or replace function public.report_register(
  p_section text, p_from date, p_to date, p_filter jsonb, p_limit integer, p_offset integer
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_q text := lower(public.report_text(p_filter, 'q'));
  v_method text := public.report_text(p_filter, 'method');
  v_kind text := public.report_text(p_filter, 'kind');
  v_class uuid := public.report_uuid(p_filter, 'classId');
  v_out jsonb;
begin
  with f as (
    select d.* from public.report_documents(v_school, p_from, p_to) d
    where d.section = p_section
      and (v_method is null or d.method = v_method)
      and (v_kind is null or d.kind = v_kind or d.kind = 'voucher_' || v_kind)
      and (v_class is null or d.class_id = v_class)
      and (v_q is null or lower(d.doc_no) like '%' || v_q || '%' or lower(coalesce(d.party, '')) like '%' || v_q || '%'
           or lower(coalesce(d.party_no, '')) like '%' || v_q || '%')
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'totals', (select jsonb_build_object(
        'amount_paisa', coalesce(sum(amount_paisa) filter (where status = 'posted'), 0),
        'discount_paisa', coalesce(sum(discount_paisa) filter (where status = 'posted'), 0),
        'tax_paisa', coalesce(sum(tax_paisa) filter (where status = 'posted'), 0),
        'on_account_paisa', coalesce(sum(amount_paisa) filter (where status = 'posted' and method = 'on_account'), 0),
        'posted', count(*) filter (where status = 'posted'),
        'reversed', count(*) filter (where status <> 'posted'),
        'students', count(distinct student_id) filter (where status = 'posted')) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) - 'student_id' - 'class_id' order by y.doc_date, y.doc_no)
      from (select * from f order by doc_date, doc_no
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) y), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Registers
-- ---------------------------------------------------------------------------
create or replace function public.report_receipt_register(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb language sql stable security definer set search_path = '' as $$
  select public.report_register('student_receipt', p_from, p_to, coalesce(p_filter, '{}'), p_limit, p_offset);
$$;

create or replace function public.report_payment_register(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb language sql stable security definer set search_path = '' as $$
  select public.report_register('payment', p_from, p_to, coalesce(p_filter, '{}'), p_limit, p_offset);
$$;

create or replace function public.report_sales_register(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb language sql stable security definer set search_path = '' as $$
  select public.report_register('sale', p_from, p_to, coalesce(p_filter, '{}'), p_limit, p_offset);
$$;

create or replace function public.report_purchase_register(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb language sql stable security definer set search_path = '' as $$
  select public.report_register('purchase', p_from, p_to, coalesce(p_filter, '{}'), p_limit, p_offset);
$$;

-- ---------------------------------------------------------------------------
-- Day Book over a range: section totals, every document (paged), cash and banks.
-- ---------------------------------------------------------------------------
create or replace function public.report_day_book(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_section text := public.report_text(p_filter, 'section');
  v_out jsonb;
begin
  with d as (select * from public.report_documents(v_school, p_from, p_to)),
  f as (select * from d where v_section is null or d.section = v_section),
  posted as (select * from d where status = 'posted'),
  ord as (select f.*, case f.section when 'student_receipt' then 1 when 'journal_receipt' then 2
                       when 'payment' then 3 when 'sale' then 4 else 5 end as section_order from f)
  select jsonb_build_object(
    'total', (select count(*) from f),
    'totals', jsonb_build_object(
      'student_receipts_paisa', (select coalesce(sum(amount_paisa), 0) from posted where section = 'student_receipt'),
      'students', (select count(distinct student_id) from posted where section = 'student_receipt'),
      'journal_receipts_paisa', (select coalesce(sum(amount_paisa), 0) from posted where section = 'journal_receipt'),
      'payments_paisa', (select coalesce(sum(amount_paisa), 0) from posted where section = 'payment'),
      'sales_paisa', (select coalesce(sum(amount_paisa), 0) from posted where section = 'sale'),
      'sales_on_account_paisa', (select coalesce(sum(amount_paisa), 0) from posted where section = 'sale' and method = 'on_account'),
      'purchases_paisa', (select coalesce(sum(amount_paisa), 0) from posted where section = 'purchase'),
      'cash_opening_paisa', public.account_balance_on(public.system_account(v_school, 'cash'), p_from - 1),
      'cash_closing_paisa', public.account_balance_on(public.system_account(v_school, 'cash'), p_to)),
    'meta', jsonb_build_object('banks', coalesce((select jsonb_agg(jsonb_build_object('name', b.name,
        'opening_paisa', public.account_balance_on(b.ledger_account_id, p_from - 1),
        'closing_paisa', public.account_balance_on(b.ledger_account_id, p_to)) order by b.name)
      from public.bank_accounts b where b.school_id = v_school
        and (b.is_active or exists (select 1 from public.journal_lines l where l.account_id = b.ledger_account_id))), '[]'::jsonb)),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) - 'student_id' - 'class_id' - 'section_order'
        order by y.doc_date, y.section_order, y.doc_no)
      from (select * from ord order by doc_date, section_order, doc_no
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) y), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Ledgers (wrap ledger_lines(): opening, running and closing balance)
-- ---------------------------------------------------------------------------
create or replace function public.report_student_ledger(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_student uuid := public.report_uuid(p_filter, 'studentId');
  v_meta jsonb;
  v_l jsonb;
begin
  select jsonb_build_object('student_id', s.id, 'student_no', s.student_no, 'full_name', s.full_name,
           'class_name', c.name, 'section_name', x.name)
  into v_meta
  from public.students s join public.classes c on c.id = s.class_id left join public.sections x on x.id = s.section_id
  where s.id = v_student and s.school_id = v_school;
  if v_meta is null then
    raise exception 'choose a student' using errcode = 'P0002';
  end if;
  v_l := public.ledger_lines(null, 'student', v_student, p_from, p_to, p_limit, p_offset);
  return jsonb_build_object('total', v_l -> 'total', 'rows', v_l -> 'rows', 'meta', v_meta,
    'totals', jsonb_build_object('opening_paisa', v_l -> 'opening_paisa', 'debit_paisa', v_l -> 'total_debit_paisa',
      'credit_paisa', v_l -> 'total_credit_paisa', 'closing_paisa', v_l -> 'closing_paisa'));
end;
$$;

-- Employee ledger: Employee Advances (debit = owed by the employee) and Salary Payable
-- (credit = owed to the employee). closing = advances − salary payable; both parts given.
create or replace function public.report_employee_ledger(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_employee uuid := public.report_uuid(p_filter, 'employeeId');
  v_meta jsonb;
  v_l jsonb;
begin
  select jsonb_build_object('employee_id', e.id, 'code', e.code, 'full_name', e.full_name, 'designation', e.designation)
  into v_meta from public.employees e where e.id = v_employee and e.school_id = v_school;
  if v_meta is null then
    raise exception 'choose an employee' using errcode = 'P0002';
  end if;
  v_l := public.ledger_lines(null, 'employee', v_employee, p_from, p_to, p_limit, p_offset);
  return jsonb_build_object('total', v_l -> 'total', 'rows', v_l -> 'rows', 'meta', v_meta,
    'totals', jsonb_build_object('opening_paisa', v_l -> 'opening_paisa', 'debit_paisa', v_l -> 'total_debit_paisa',
      'credit_paisa', v_l -> 'total_credit_paisa', 'closing_paisa', v_l -> 'closing_paisa',
      'salary_payable_paisa', (select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from public.journal_lines l
        where l.school_id = v_school and l.account_id = public.system_account(v_school, 'salary_payable')
          and l.party_type = 'employee' and l.party_id = v_employee and l.entry_date <= p_to),
      'advances_paisa', (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from public.journal_lines l
        where l.school_id = v_school and l.account_id = public.system_account(v_school, 'employee_advances')
          and l.party_type = 'employee' and l.party_id = v_employee and l.entry_date <= p_to)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Outstanding as of the end of the range (Student Receivable balance per student > 0).
-- ---------------------------------------------------------------------------
create or replace function public.report_outstanding(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_recv uuid := public.system_account(v_school, 'student_receivable');
  v_class uuid := public.report_uuid(p_filter, 'classId');
  v_section uuid := public.report_uuid(p_filter, 'sectionId');
  v_route uuid := public.report_uuid(p_filter, 'routeId');
  v_min bigint := nullif(public.report_text(p_filter, 'minPaisa'), '')::bigint;
  v_q text := lower(public.report_text(p_filter, 'q'));
  v_out jsonb;
begin
  with bal as (
    select l.party_id as student_id, sum(l.debit_paisa - l.credit_paisa)::bigint as due_paisa,
           sum(l.debit_paisa) filter (where l.entry_date >= p_from)::bigint as billed_paisa,
           sum(l.credit_paisa) filter (where l.entry_date >= p_from)::bigint as paid_paisa
    from public.journal_lines l
    where l.school_id = v_school and l.account_id = v_recv and l.party_type = 'student' and l.entry_date <= p_to
    group by l.party_id having sum(l.debit_paisa - l.credit_paisa) > 0),
  f as (
    select s.id, s.student_no, s.full_name, s.status::text as status, c.name as class_name, c.display_order,
           x.name as section_name, tr.name as route_name, b.due_paisa,
           coalesce(b.billed_paisa, 0) as billed_paisa, coalesce(b.paid_paisa, 0) as paid_paisa
    from bal b join public.students s on s.id = b.student_id and s.school_id = v_school and s.deleted_at is null
    join public.classes c on c.id = s.class_id left join public.sections x on x.id = s.section_id
    left join public.student_transport st on st.student_id = s.id and st.status = 'active'
    left join public.transport_routes tr on tr.id = st.route_id
    where (v_class is null or s.class_id = v_class) and (v_section is null or s.section_id = v_section)
      and (v_route is null or st.route_id = v_route) and (v_min is null or b.due_paisa >= v_min)
      and (v_q is null or lower(s.full_name) like '%' || v_q || '%' or lower(s.student_no) like '%' || v_q || '%'))
  select jsonb_build_object(
    'total', (select count(*) from f),
    'totals', (select jsonb_build_object('due_paisa', coalesce(sum(due_paisa), 0),
        'billed_paisa', coalesce(sum(billed_paisa), 0), 'paid_paisa', coalesce(sum(paid_paisa), 0)) from f),
    'meta', jsonb_build_object('as_of', p_to),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) - 'display_order' order by y.display_order, y.class_name, y.section_name, y.full_name, y.id)
      from (select * from f order by display_order, class_name, section_name, full_name, id
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) y), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Monthly report: one row per BS month touching the range (dates clipped to the range).
-- ---------------------------------------------------------------------------
create or replace function public.report_monthly_report(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_out jsonb;
begin
  with months as (
    select b.bs_year, m.n::smallint as bs_month, greatest(mb.start_date, p_from) as m_from,
           least(mb.end_date, p_to) as m_to
    from public.bs_years b cross join generate_series(1, 12) m(n)
    cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
    where mb.end_date >= p_from and mb.start_date <= p_to),
  d as (select * from public.report_documents(v_school, p_from, p_to) where status = 'posted'),
  r as (
    select mo.bs_year, mo.bs_month, public.bs_month_name(mo.bs_month) || ' ' || mo.bs_year as month_label,
           mo.m_from, mo.m_to,
           (select coalesce(sum(nd.amount_paisa - nd.concession_paisa), 0) from public.dues nd
            where nd.school_id = v_school and nd.kind in ('fee', 'fine') and nd.status <> 'void'
              and nd.bs_year = mo.bs_year and nd.bs_month = mo.bs_month)::bigint as dues_billed_paisa,
           coalesce(sum(d.amount_paisa) filter (where d.section = 'student_receipt'), 0)::bigint as fee_collected_paisa,
           coalesce(sum(d.amount_paisa) filter (where d.section = 'journal_receipt'), 0)::bigint as other_receipts_paisa,
           coalesce(sum(d.amount_paisa) filter (where d.section = 'payment'), 0)::bigint as payments_paisa,
           coalesce(sum(d.amount_paisa) filter (where d.section = 'sale'), 0)::bigint as sales_paisa,
           coalesce(sum(d.amount_paisa) filter (where d.section = 'purchase'), 0)::bigint as purchases_paisa
    from months mo left join d on d.doc_date between mo.m_from and mo.m_to
    group by mo.bs_year, mo.bs_month, mo.m_from, mo.m_to),
  r2 as (select r.*, fee_collected_paisa + other_receipts_paisa - payments_paisa as net_cash_flow_paisa from r)
  select jsonb_build_object(
    'total', (select count(*) from r2),
    'totals', (select jsonb_build_object(
        'dues_billed_paisa', coalesce(sum(dues_billed_paisa), 0), 'fee_collected_paisa', coalesce(sum(fee_collected_paisa), 0),
        'other_receipts_paisa', coalesce(sum(other_receipts_paisa), 0), 'payments_paisa', coalesce(sum(payments_paisa), 0),
        'sales_paisa', coalesce(sum(sales_paisa), 0), 'purchases_paisa', coalesce(sum(purchases_paisa), 0),
        'net_cash_flow_paisa', coalesce(sum(net_cash_flow_paisa), 0)) from r2),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.m_from)
      from (select * from r2 order by m_from
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) y), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Attendance (T2.3 functions; a Teacher sees own classes only, as there).
-- ---------------------------------------------------------------------------
create or replace function public.report_attendance(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_kind text := coalesce(public.report_text(p_filter, 'kind'), 'student');
begin
  if public.auth_school_id() is null then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range (from is on or before to)' using errcode = '22023';
  end if;
  return public.attendance_summary(v_kind, p_from, p_to, public.report_uuid(p_filter, 'classId'),
    public.report_uuid(p_filter, 'sectionId'), p_limit, p_offset);
end;
$$;

create or replace function public.report_class_attendance(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if public.auth_school_id() is null
     or not (public.is_office() or public.has_role('teacher')) then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range (from is on or before to)' using errcode = '22023';
  end if;
  return public.class_attendance_report(p_from, p_to, p_limit, p_offset);
end;
$$;

-- ---------------------------------------------------------------------------
-- CSV export audit (service role; the actor must hold a role of the report).
-- ---------------------------------------------------------------------------
create or replace function public.report_export_log(
  p_actor uuid, p_report text, p_filter jsonb, p_part integer, p_rows integer, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_roles public.app_role[] := public.report_roles(p_report);
  v_school uuid;
begin
  if v_roles is null then
    raise exception 'unknown report' using errcode = '22023';
  end if;
  v_school := public.actor_school(p_actor, v_roles);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'export', 'reports', p_report, null,
          jsonb_build_object('filter', coalesce(p_filter, '{}'::jsonb), 'part', p_part, 'rows', p_rows,
                             'format', 'csv'), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Indexes for the date-ranged documents (school, date).
-- ---------------------------------------------------------------------------
create index if not exists journal_receipts_school_date_idx on public.journal_receipts (school_id, received_on);
create index if not exists vouchers_school_date_idx on public.vouchers (school_id, voucher_date);
create index if not exists supplier_payments_school_date_idx on public.supplier_payments (school_id, paid_on);
create index if not exists salary_payments_school_date_idx on public.salary_payments (school_id, paid_on);
create index if not exists employee_advances_school_date_idx on public.employee_advances (school_id, given_on);
create index if not exists founder_entries_school_date_idx on public.founder_entries (school_id, entry_date);
create index if not exists sales_school_date_idx on public.sales (school_id, sale_date);
create index if not exists purchases_school_date_idx on public.purchases (school_id, bill_date);

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first; reads to authenticated; internal helpers to nobody.
-- ---------------------------------------------------------------------------
revoke execute on function public.report_roles(text) from public, anon, authenticated;
revoke execute on function public.report_reader(date, date) from public, anon, authenticated;
revoke execute on function public.report_limit(integer) from public, anon, authenticated;
revoke execute on function public.report_text(jsonb, text) from public, anon, authenticated;
revoke execute on function public.report_uuid(jsonb, text) from public, anon, authenticated;
revoke execute on function public.report_documents(uuid, date, date) from public, anon, authenticated;
revoke execute on function public.report_register(text, date, date, jsonb, integer, integer) from public, anon, authenticated;
revoke execute on function public.report_export_log(uuid, text, jsonb, integer, integer, text) from public, anon, authenticated;
grant execute on function public.report_export_log(uuid, text, jsonb, integer, integer, text) to service_role;

do $$
declare
  v_name text;
begin
  foreach v_name in array array['report_receipt_register', 'report_payment_register', 'report_sales_register',
    'report_purchase_register', 'report_day_book', 'report_student_ledger', 'report_employee_ledger',
    'report_outstanding', 'report_monthly_report', 'report_attendance', 'report_class_attendance'] loop
    execute format('revoke execute on function public.%I(date, date, jsonb, integer, integer) from public, anon, authenticated', v_name);
    execute format('grant execute on function public.%I(date, date, jsonb, integer, integer) to authenticated', v_name);
  end loop;
end;
$$;
