-- T2.9 Salary engine and draft run; T2.10 Verify and pay salary, payslip
-- (PRD FR-53, §6.1; ARCHITECTURE §4.7, §5; FIELDS Entries §11; D-099 answers, D-100).
-- - The calculation is the pure TypeScript engine (src/modules/salary/engine.ts). The
--   server reads salary_run_inputs(), runs the engine and stores the result with
--   save_salary_draft(). The database re-checks what it can check exactly (structure in
--   force, one-time items, fixed deductions, tax, statutory flags, advance limits, the
--   net formula) and counts unmarked days itself.
-- - A draft is replaced on every recalculation. Verification refuses a STALE draft (any
--   input changed after the inputs were read), UNMARKED working days (unless the run
--   treats unmarked days as present, audited) and a NEGATIVE_NET slip.
-- - Verify posts one entry dated the last day of the BS month: Dr Salary Expense (earned
--   + one-time earnings + employer statutory share) / Cr Salary Payable (net, per
--   employee) / Cr Employee Advances (recovery, per employee) / Cr Statutory Payable
--   (SSF, PF, tax, employer share) / Cr Staff Recoveries (fixed and one-time deductions).
--   With the Owner-approval setting on, an Accountant's verify becomes a request; the
--   Owner approves (posts) or rejects (back to draft). A verified run is immutable;
--   reversing its entry (only while nothing is paid) sets it to reversed.
-- - Payment: Dr Salary Payable (party = employee) / Cr Cash or Bank, number from the
--   `salary_payment` series (SY-{FY}-000001), per employee or "Pay all"; part payments
--   allowed until the net is paid. Payments show in the Day Book section 3.

-- ---------------------------------------------------------------------------
-- Staff Recoveries (income) for non-statutory deductions (D-099 Q1)
-- ---------------------------------------------------------------------------
create or replace function public.ensure_system_accounts(p_school uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.accounts (school_id, code, name, type, is_system, system_key)
  select p_school, a.code, a.name, a.type::public.account_type, true, a.key
  from (values
    ('cash', '1000', 'Cash in Hand', 'asset'),
    ('bank', '1100', 'Bank', 'asset'),
    ('student_receivable', '1200', 'Student Receivable', 'asset'),
    ('employee_advances', '1300', 'Employee Advances', 'asset'),
    ('inventory', '1400', 'Inventory', 'asset'),
    ('vat_receivable', '1500', 'VAT Receivable', 'asset'),
    ('salary_payable', '2000', 'Salary Payable', 'liability'),
    ('statutory_payable', '2100', 'Statutory Payable', 'liability'),
    ('supplier_payable', '2200', 'Supplier Payable', 'liability'),
    ('tds_payable', '2300', 'TDS Payable', 'liability'),
    ('founder_capital', '3000', 'Founder Capital', 'equity'),
    ('founder_drawings', '3100', 'Founder Drawings', 'equity'),
    ('opening_balance_equity', '3200', 'Opening Balance Equity', 'equity'),
    ('accumulated_surplus', '3300', 'Accumulated Surplus', 'equity'),
    ('fee_income', '4000', 'Fee Income', 'income'),
    ('sales_income', '4100', 'Sales Income', 'income'),
    ('other_income', '4200', 'Other Income', 'income'),
    ('late_fine_income', '4300', 'Late Fine Income', 'income'),
    ('staff_recoveries', '4400', 'Staff Recoveries', 'income'),
    ('salary_expense', '5000', 'Salary Expense', 'expense'),
    ('concessions_allowed', '5100', 'Concessions Allowed', 'expense'),
    ('fee_adjustments', '5200', 'Fee Adjustments', 'expense'),
    ('other_expense', '5300', 'Other Expense', 'expense'),
    ('cost_of_sales', '5400', 'Cost of Goods Sold', 'expense'),
    ('cash_difference', '5500', 'Cash Over / Short', 'expense'),
    ('stock_adjustment', '5600', 'Stock Adjustments', 'expense')
  ) as a(key, code, name, type)
  on conflict do nothing;
end;
$$;
do $$ begin perform public.ensure_system_accounts(id) from public.schools; end $$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.salary_runs (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  bs_year integer not null,
  bs_month smallint not null check (bs_month between 1 and 12),
  period_start date not null,
  period_end date not null,
  status text not null default 'draft'
    check (status in ('draft', 'awaiting_approval', 'verified', 'paid', 'reversed')),
  basis text not null check (basis in ('bs_month_days', 'fixed_30', 'working_days')),
  treat_unmarked_present boolean not null default false,
  remarks jsonb not null default '{}'::jsonb check (jsonb_typeof(remarks) = 'object'),
  calculated_at timestamptz not null,
  calculated_by uuid references auth.users (id),
  requested_by uuid references auth.users (id),
  requested_at timestamptz,
  rejection_note text check (rejection_note is null or length(rejection_note) <= 300),
  verified_by uuid references auth.users (id),
  verified_at timestamptz,
  approved_by uuid references auth.users (id),
  journal_entry_id uuid references public.journal_entries (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index salary_runs_month_key on public.salary_runs (school_id, bs_year, bs_month) where status <> 'reversed';
create index salary_runs_school_idx on public.salary_runs (school_id, period_start desc);
create index salary_runs_entry_idx on public.salary_runs (journal_entry_id);
create index salary_runs_calculated_by_idx on public.salary_runs (calculated_by);
create index salary_runs_requested_by_idx on public.salary_runs (requested_by);
create index salary_runs_verified_by_idx on public.salary_runs (verified_by);
create index salary_runs_approved_by_idx on public.salary_runs (approved_by);
create trigger salary_runs_set_updated_at before update on public.salary_runs
  for each row execute function public.set_updated_at();

create table public.salary_slips (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  run_id uuid not null references public.salary_runs (id),
  employee_id uuid not null references public.employees (id),
  structure_id uuid not null references public.salary_structures (id),
  pay_basis text not null check (pay_basis in ('monthly', 'daily')),
  basis_days integer not null check (basis_days between 0 and 32),
  payable_days numeric(5, 2) not null check (payable_days between 0 and 32),
  unmarked_days integer not null default 0 check (unmarked_days between 0 and 32),
  basic_paisa bigint not null check (basic_paisa >= 0),
  gross_paisa bigint not null check (gross_paisa >= 0),
  earned_paisa bigint not null check (earned_paisa >= 0),
  onetime_earnings_paisa bigint not null default 0 check (onetime_earnings_paisa >= 0),
  employee_statutory_paisa bigint not null default 0 check (employee_statutory_paisa >= 0),
  tax_paisa bigint not null default 0 check (tax_paisa >= 0),
  employer_statutory_paisa bigint not null default 0 check (employer_statutory_paisa >= 0),
  fixed_deductions_paisa bigint not null default 0 check (fixed_deductions_paisa >= 0),
  onetime_deductions_paisa bigint not null default 0 check (onetime_deductions_paisa >= 0),
  advance_recovery_paisa bigint not null default 0 check (advance_recovery_paisa >= 0),
  net_paisa bigint not null,
  paid_paisa bigint not null default 0 check (paid_paisa >= 0),
  lines jsonb not null default '[]'::jsonb check (jsonb_typeof(lines) = 'array'),
  recoveries jsonb not null default '[]'::jsonb check (jsonb_typeof(recoveries) = 'array'),
  created_at timestamptz not null default now(),
  constraint salary_slips_key unique (run_id, employee_id),
  constraint salary_slips_net check (net_paisa = earned_paisa + onetime_earnings_paisa - employee_statutory_paisa
    - tax_paisa - fixed_deductions_paisa - onetime_deductions_paisa - advance_recovery_paisa),
  constraint salary_slips_paid check (paid_paisa <= greatest(net_paisa, 0))
);
create index salary_slips_school_idx on public.salary_slips (school_id, employee_id);
create index salary_slips_employee_idx on public.salary_slips (employee_id);
create index salary_slips_structure_idx on public.salary_slips (structure_id);

create table public.salary_payments (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  payment_no text not null,
  slip_id uuid not null references public.salary_slips (id),
  run_id uuid not null references public.salary_runs (id),
  employee_id uuid not null references public.employees (id),
  paid_on date not null,
  amount_paisa bigint not null check (amount_paisa > 0),
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet')),
  bank_account_id uuid references public.bank_accounts (id),
  reference text check (reference is null or length(reference) <= 100),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create unique index salary_payments_idem_key on public.salary_payments (school_id, idempotency_key);
create unique index salary_payments_no_key on public.salary_payments (school_id, payment_no);
create index salary_payments_school_date_idx on public.salary_payments (school_id, paid_on, payment_no);
create index salary_payments_slip_idx on public.salary_payments (slip_id);
create index salary_payments_run_idx on public.salary_payments (run_id);
create index salary_payments_employee_idx on public.salary_payments (employee_id);
create index salary_payments_bank_idx on public.salary_payments (bank_account_id);
create index salary_payments_entry_idx on public.salary_payments (journal_entry_id);
create index salary_payments_created_by_idx on public.salary_payments (created_by);

alter table public.salary_runs enable row level security;
alter table public.salary_slips enable row level security;
alter table public.salary_payments enable row level security;
revoke all on public.salary_runs, public.salary_slips, public.salary_payments from public, anon, authenticated;
grant select on public.salary_runs, public.salary_slips, public.salary_payments to authenticated;
grant select, insert, update, delete on public.salary_slips to service_role;
grant select, insert, update on public.salary_runs, public.salary_payments to service_role;
create policy salary_runs_select on public.salary_runs for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
-- Office reads every slip; an employee reads own slips of verified runs only (FR-54).
create policy salary_slips_select on public.salary_slips for select to authenticated
  using (school_id = (select public.auth_school_id())
         and ((select public.is_office())
              or (employee_id = (select p.employee_id from public.profiles p where p.user_id = (select auth.uid()))
                  and exists (select 1 from public.salary_runs r where r.id = run_id
                              and r.status in ('verified', 'paid', 'reversed')))));
create policy salary_payments_select on public.salary_payments for select to authenticated
  using (school_id = (select public.auth_school_id())
         and ((select public.is_office())
              or employee_id = (select p.employee_id from public.profiles p where p.user_id = (select auth.uid()))));

-- ---------------------------------------------------------------------------
-- Replace the T2.7/T2.8 placeholders now that runs exist
-- ---------------------------------------------------------------------------
create or replace function public.salary_month_locked(p_school uuid, p_bs_year integer, p_bs_month integer)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.salary_runs where school_id = p_school and bs_year = p_bs_year
                 and bs_month = p_bs_month and status in ('awaiting_approval', 'verified', 'paid'));
$$;

create or replace function public.salary_structure_used(p_structure uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.salary_slips s join public.salary_runs r on r.id = s.run_id
                 where s.structure_id = p_structure and r.status in ('awaiting_approval', 'verified', 'paid'));
$$;

create or replace function public.advance_recovered(p_advance uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum((x ->> 'amount_paisa')::bigint), 0)::bigint
  from public.salary_slips s
  join public.salary_runs r on r.id = s.run_id and r.status in ('verified', 'paid')
  cross join lateral jsonb_array_elements(s.recoveries) x
  where (x ->> 'advance_id')::uuid = p_advance;
$$;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Last day an employee is employed (null while active).
create or replace function public.employee_left_on(p_emp public.employees)
returns date
language sql
immutable
set search_path = ''
as $$
  select case when p_emp.status <> 'active' then p_emp.status_date end;
$$;

-- Working days (not a staff holiday or weekly off) inside the employment window that
-- have no attendance mark (PRD §6.1: these block verification).
create or replace function public.salary_unmarked_days(p_emp public.employees, p_start date, p_end date)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer
  from generate_series(greatest(p_start, p_emp.joined_on),
                       least(p_end, coalesce(public.employee_left_on(p_emp), p_end)), interval '1 day') d
  where public.day_off_reason(p_emp.school_id, d::date, 'staff') is null
    and not exists (select 1 from public.employee_attendance a where a.employee_id = p_emp.id and a.date = d::date);
$$;

-- Did any input of the month's salary change after p_at? (attendance, structures, one-time
-- items, advances and pauses, employees, holidays, settings, attendance types, other runs)
create or replace function public.salary_inputs_changed(p_run public.salary_runs, p_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.employee_attendance where school_id = p_run.school_id
                   and date between p_run.period_start and p_run.period_end and marked_at > p_at)
      or exists (select 1 from public.salary_structures where school_id = p_run.school_id and updated_at > p_at)
      or exists (select 1 from public.salary_adjustments where school_id = p_run.school_id and bs_year = p_run.bs_year
                   and bs_month = p_run.bs_month and updated_at > p_at)
      or exists (select 1 from public.employee_advances where school_id = p_run.school_id and updated_at > p_at)
      or exists (select 1 from public.advance_pauses where school_id = p_run.school_id and updated_at > p_at)
      or exists (select 1 from public.employees where school_id = p_run.school_id and updated_at > p_at)
      or exists (select 1 from public.calendar_events where school_id = p_run.school_id and updated_at > p_at)
      or exists (select 1 from public.school_settings where school_id = p_run.school_id and changed_at > p_at)
      or exists (select 1 from public.attendance_types where school_id = p_run.school_id and updated_at > p_at)
      or exists (select 1 from public.salary_runs where school_id = p_run.school_id and id <> p_run.id
                   and updated_at > p_at);
$$;

-- An integer or percent setting in force today (0 when never saved).
create or replace function public.setting_int(p_school uuid, p_key text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((public.effective_settings(p_school, public.kathmandu_today()) ->> p_key)::integer, 0);
$$;

-- ---------------------------------------------------------------------------
-- Inputs for the engine (Owner, Accountant). read_at is stored as calculated_at.
-- ---------------------------------------------------------------------------
create or replace function public.salary_run_inputs(p_actor uuid, p_bs_year integer, p_bs_month integer)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_start date;
  v_end date;
  v_month integer := p_bs_year * 12 + p_bs_month;
begin
  if p_bs_month not between 1 and 12 then
    raise exception 'choose a month' using errcode = '22023';
  end if;
  select start_date, end_date into v_start, v_end from public.bs_month_bounds(p_bs_year, p_bs_month::smallint);
  if v_start is null then
    raise exception 'the month is outside the supported calendar' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'read_at', now(),
    'bs_year', p_bs_year, 'bs_month', p_bs_month, 'period_start', v_start, 'period_end', v_end,
    'settings', public.effective_settings(v_school, public.kathmandu_today()),
    'run', (select jsonb_build_object('id', r.id, 'status', r.status, 'treat_unmarked_present', r.treat_unmarked_present)
            from public.salary_runs r where r.school_id = v_school and r.bs_year = p_bs_year
              and r.bs_month = p_bs_month and r.status <> 'reversed'),
    'days', (select jsonb_agg(jsonb_build_object('date', d::date,
                'off', public.day_off_reason(v_school, d::date, 'staff') is not null) order by d)
             from generate_series(v_start, v_end, interval '1 day') d),
    'employees', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'code', e.code, 'full_name', e.full_name, 'employment_type', e.employment_type,
        'joined_on', e.joined_on, 'left_on', public.employee_left_on(e),
        'structure', (select to_jsonb(s) - 'school_id' - 'created_by' - 'updated_by' - 'note'
                      from public.salary_structure_for(e.id, v_start) s where s.id is not null),
        'attendance', coalesce((select jsonb_agg(jsonb_build_object('date', a.date, 'factor', t.paid_fraction,
                          'holiday', t.code = 'H') order by a.date)
                        from public.employee_attendance a join public.attendance_types t on t.id = a.type_id
                        where a.employee_id = e.id and a.date between v_start and v_end), '[]'::jsonb),
        'adjustments', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind,
                          'amount_paisa', x.amount_paisa, 'reason', x.reason) order by x.created_at)
                        from public.salary_adjustments x where x.employee_id = e.id and x.bs_year = p_bs_year
                          and x.bs_month = p_bs_month and x.status = 'active'), '[]'::jsonb),
        'advances', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'advance_no', a.advance_no,
                          'given_on', a.given_on, 'monthly_recovery_paisa', a.monthly_recovery_paisa,
                          'balance_paisa', public.advance_balance(a.id),
                          'paused', exists (select 1 from public.advance_pauses p where p.advance_id = a.id
                                            and p.bs_year = p_bs_year and p.bs_month = p_bs_month and p.status = 'active'))
                          order by a.given_on, a.advance_no)
                        from public.employee_advances a where a.employee_id = e.id and a.status = 'posted'
                          and a.start_bs_year * 12 + a.start_bs_month <= v_month
                          and public.advance_balance(a.id) > 0), '[]'::jsonb))
        order by lower(e.full_name), e.id)
      from public.employees e
      where e.school_id = v_school and e.deleted_at is null and e.joined_on <= v_end
        and (e.status = 'active' or e.status_date >= v_start)), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Save the draft (Owner, Accountant). p_slips: engine output, one object per employee
-- with the slip columns (snake_case) plus lines and recoveries.
-- ---------------------------------------------------------------------------
create or replace function public.salary_check_slip(p_school uuid, p_run public.salary_runs, p_slip jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_emp public.employees;
  v_struct public.salary_structures;
  v_onetime_e bigint;
  v_onetime_d bigint;
  v_fixed bigint;
  v_before bigint;
  v_rec jsonb;
  v_rec_sum bigint := 0;
  v_adv public.employee_advances;
  v_paused boolean;
  v_code text;
begin
  select * into v_emp from public.employees
  where id = (p_slip ->> 'employee_id')::uuid and school_id = p_school and deleted_at is null;
  if v_emp.id is null then
    raise exception 'employee in the draft not found' using errcode = 'P0002';
  end if;
  v_code := v_emp.code;
  v_struct := public.salary_structure_for(v_emp.id, p_run.period_start);
  if v_struct.id is null or v_struct.id is distinct from (p_slip ->> 'structure_id')::uuid then
    raise exception 'STALE: the salary structure of % changed; calculate again', v_code using errcode = 'P0001';
  end if;
  select coalesce(sum(amount_paisa) filter (where kind = 'earning'), 0), coalesce(sum(amount_paisa) filter (where kind = 'deduction'), 0)
  into v_onetime_e, v_onetime_d
  from public.salary_adjustments where employee_id = v_emp.id and bs_year = p_run.bs_year and bs_month = p_run.bs_month
    and status = 'active';
  if v_onetime_e <> (p_slip ->> 'onetime_earnings_paisa')::bigint or v_onetime_d <> (p_slip ->> 'onetime_deductions_paisa')::bigint then
    raise exception 'STALE: one-time items of % changed; calculate again', v_code using errcode = 'P0001';
  end if;
  select coalesce(sum(case when c ? 'amount_paisa' then (c ->> 'amount_paisa')::bigint
                           else public.round_half_up(v_struct.basic_paisa * (c ->> 'percent_bp')::numeric, 10000) end), 0)
  into v_fixed from jsonb_array_elements(v_struct.components) c where c ->> 'kind' = 'deduction';
  if v_fixed <> (p_slip ->> 'fixed_deductions_paisa')::bigint then
    raise exception 'fixed deductions of % do not match the structure', v_code using errcode = '23514';
  end if;
  if v_struct.monthly_tax_paisa <> (p_slip ->> 'tax_paisa')::bigint then
    raise exception 'income tax of % does not match the structure', v_code using errcode = '23514';
  end if;
  if not (v_struct.ssf_opt_in or v_struct.pf_opt_in)
     and ((p_slip ->> 'employee_statutory_paisa')::bigint <> 0 or (p_slip ->> 'employer_statutory_paisa')::bigint <> 0) then
    raise exception '% has no SSF or PF; nothing statutory may be deducted', v_code using errcode = '23514';
  end if;
  if not public.setting_on(p_school, 'statutory_employer_share') and (p_slip ->> 'employer_statutory_paisa')::bigint <> 0 then
    raise exception 'the employer share is switched off' using errcode = '23514';
  end if;
  if v_struct.pay_basis = 'monthly' and (p_slip ->> 'earned_paisa')::bigint > public.salary_structure_gross(v_struct) then
    raise exception 'earned salary of % is above the monthly gross', v_code using errcode = '23514';
  end if;
  v_before := (p_slip ->> 'earned_paisa')::bigint + v_onetime_e - (p_slip ->> 'employee_statutory_paisa')::bigint
              - (p_slip ->> 'tax_paisa')::bigint - v_fixed - v_onetime_d;
  for v_rec in select * from jsonb_array_elements(coalesce(p_slip -> 'recoveries', '[]'::jsonb)) loop
    select * into v_adv from public.employee_advances
    where id = (v_rec ->> 'advance_id')::uuid and employee_id = v_emp.id and status = 'posted';
    if v_adv.id is null then
      raise exception 'an advance in the draft of % was not found', v_code using errcode = 'P0002';
    end if;
    select exists (select 1 from public.advance_pauses p where p.advance_id = v_adv.id and p.bs_year = p_run.bs_year
                   and p.bs_month = p_run.bs_month and p.status = 'active') into v_paused;
    if (v_rec ->> 'amount_paisa')::bigint <= 0 or (v_rec ->> 'amount_paisa')::bigint > v_adv.monthly_recovery_paisa
       or (v_rec ->> 'amount_paisa')::bigint > public.advance_balance(v_adv.id) or v_paused
       or v_adv.start_bs_year * 12 + v_adv.start_bs_month > p_run.bs_year * 12 + p_run.bs_month then
      raise exception 'advance recovery of % (%) is not allowed', v_code, v_adv.advance_no using errcode = '23514';
    end if;
    v_rec_sum := v_rec_sum + (v_rec ->> 'amount_paisa')::bigint;
  end loop;
  if v_rec_sum <> (p_slip ->> 'advance_recovery_paisa')::bigint or v_rec_sum > greatest(v_before, 0) then
    raise exception 'advance recovery of % is more than the net pay before recovery', v_code using errcode = '23514';
  end if;
end;
$$;

create or replace function public.save_salary_draft(
  p_actor uuid, p_bs_year integer, p_bs_month integer, p_basis text, p_treat_unmarked boolean,
  p_inputs_read_at timestamptz, p_slips jsonb, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_run public.salary_runs;
  v_start date;
  v_end date;
  v_slip jsonb;
  v_count integer := 0;
begin
  if p_basis not in ('bs_month_days', 'fixed_30', 'working_days') then
    raise exception 'unknown salary basis' using errcode = '22023';
  end if;
  if p_inputs_read_at is null or p_inputs_read_at > now() + interval '1 minute' then
    raise exception 'the calculation time is missing' using errcode = '22023';
  end if;
  if jsonb_typeof(p_slips) <> 'array' or jsonb_array_length(p_slips) > 2000 then
    raise exception 'the draft must be a list of at most 2,000 slips' using errcode = '22023';
  end if;
  select start_date, end_date into v_start, v_end from public.bs_month_bounds(p_bs_year, p_bs_month::smallint);
  if v_start is null then
    raise exception 'the month is outside the supported calendar' using errcode = '22023';
  end if;
  select * into v_run from public.salary_runs
  where school_id = v_school and bs_year = p_bs_year and bs_month = p_bs_month and status <> 'reversed' for update;
  if v_run.id is not null and v_run.status <> 'draft' then
    raise exception 'IN_USE: salary for % % is already % ; it cannot be recalculated', public.bs_month_name(p_bs_month),
      p_bs_year, replace(v_run.status, '_', ' ') using errcode = 'P0001';
  end if;
  if v_run.id is null then
    insert into public.salary_runs (school_id, bs_year, bs_month, period_start, period_end, basis,
      treat_unmarked_present, calculated_at, calculated_by)
    values (v_school, p_bs_year, p_bs_month, v_start, v_end, p_basis, coalesce(p_treat_unmarked, false),
      p_inputs_read_at, p_actor)
    returning * into v_run;
  else
    update public.salary_runs set basis = p_basis, treat_unmarked_present = coalesce(p_treat_unmarked, false),
      calculated_at = p_inputs_read_at, calculated_by = p_actor, rejection_note = null
    where id = v_run.id returning * into v_run;
    -- Draft slips are working rows of an unposted run; a recalculation replaces them.
    delete from public.salary_slips where run_id = v_run.id;
  end if;
  for v_slip in select * from jsonb_array_elements(p_slips) loop
    perform public.salary_check_slip(v_school, v_run, v_slip);
    insert into public.salary_slips (school_id, run_id, employee_id, structure_id, pay_basis, basis_days, payable_days,
      unmarked_days, basic_paisa, gross_paisa, earned_paisa, onetime_earnings_paisa, employee_statutory_paisa, tax_paisa,
      employer_statutory_paisa, fixed_deductions_paisa, onetime_deductions_paisa, advance_recovery_paisa, net_paisa,
      lines, recoveries)
    values (v_school, v_run.id, (v_slip ->> 'employee_id')::uuid, (v_slip ->> 'structure_id')::uuid,
      v_slip ->> 'pay_basis', (v_slip ->> 'basis_days')::integer, (v_slip ->> 'payable_days')::numeric,
      coalesce((v_slip ->> 'unmarked_days')::integer, 0), (v_slip ->> 'basic_paisa')::bigint,
      (v_slip ->> 'gross_paisa')::bigint, (v_slip ->> 'earned_paisa')::bigint,
      (v_slip ->> 'onetime_earnings_paisa')::bigint, (v_slip ->> 'employee_statutory_paisa')::bigint,
      (v_slip ->> 'tax_paisa')::bigint, (v_slip ->> 'employer_statutory_paisa')::bigint,
      (v_slip ->> 'fixed_deductions_paisa')::bigint, (v_slip ->> 'onetime_deductions_paisa')::bigint,
      (v_slip ->> 'advance_recovery_paisa')::bigint, (v_slip ->> 'net_paisa')::bigint,
      coalesce(v_slip -> 'lines', '[]'::jsonb), coalesce(v_slip -> 'recoveries', '[]'::jsonb));
    v_count := v_count + 1;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'calculate', 'salary_runs', v_run.id::text,
          jsonb_build_object('month', p_bs_year || '-' || p_bs_month, 'slips', v_count, 'basis', p_basis,
            'treat_unmarked_present', coalesce(p_treat_unmarked, false),
            'net_paisa', (select coalesce(sum(net_paisa), 0) from public.salary_slips where run_id = v_run.id)), p_ip);
  return v_run.id;
end;
$$;

-- Remark per employee on a draft run (FIELDS Entries §11, optional). Empty text removes it.
create or replace function public.salary_run_remark(
  p_actor uuid, p_run uuid, p_employee uuid, p_remark text, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_run public.salary_runs;
  v_text text := nullif(btrim(coalesce(p_remark, '')), '');
begin
  select * into v_run from public.salary_runs where id = p_run and school_id = v_school for update;
  if v_run.id is null then
    raise exception 'salary run not found' using errcode = 'P0002';
  end if;
  if v_run.status <> 'draft' then
    raise exception 'IN_USE: remarks can change only while the run is a draft' using errcode = 'P0001';
  end if;
  if length(coalesce(v_text, '')) > 200 then
    raise exception 'a remark has at most 200 characters' using errcode = '22023';
  end if;
  update public.salary_runs set remarks = case when v_text is null then remarks - p_employee::text
                                               else remarks || jsonb_build_object(p_employee::text, v_text) end
  where id = p_run;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'remark', 'salary_runs', p_run::text, jsonb_build_object('remark', v_run.remarks ->> p_employee::text),
          jsonb_build_object('employee_id', p_employee, 'remark', v_text), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Verify (T2.10)
-- ---------------------------------------------------------------------------
-- Checks before a run may post (also when the Owner approves a request).
create or replace function public.salary_run_ready(p_run public.salary_runs)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_unmarked integer;
  v_negative text;
begin
  if p_run.period_end > public.kathmandu_today() then
    raise exception 'the month is not over yet; verify on or after %', p_run.period_end using errcode = '22023';
  end if;
  if not exists (select 1 from public.salary_slips where run_id = p_run.id) then
    raise exception 'the run has no salary slips' using errcode = '22023';
  end if;
  if public.salary_inputs_changed(p_run, p_run.calculated_at) then
    raise exception 'STALE: attendance, salary data or settings changed after the calculation; calculate again'
      using errcode = 'P0001';
  end if;
  if not p_run.treat_unmarked_present then
    select coalesce(sum(public.salary_unmarked_days(e, p_run.period_start, p_run.period_end)), 0) into v_unmarked
    from public.salary_slips s join public.employees e on e.id = s.employee_id where s.run_id = p_run.id;
    if v_unmarked > 0 then
      raise exception 'UNMARKED: % working day(s) of attendance are not marked; mark them or choose "treat unmarked as present"',
        v_unmarked using errcode = 'P0001';
    end if;
  end if;
  select string_agg(e.code, ', ' order by e.code) into v_negative
  from public.salary_slips s join public.employees e on e.id = s.employee_id
  where s.run_id = p_run.id and s.net_paisa < 0;
  if v_negative is not null then
    raise exception 'NEGATIVE_NET: deductions are more than the pay of %; add a one-time earning or remove a deduction',
      v_negative using errcode = 'P0001';
  end if;
end;
$$;

-- Posts the verified run (internal). Lines per PRD §6.1 and D-099 Q1.
create or replace function public.salary_run_post(p_school uuid, p_actor uuid, p_run public.salary_runs,
  p_approved_by uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_lines jsonb;
  v_entry uuid;
  v_label text := public.bs_month_name(p_run.bs_month) || ' ' || p_run.bs_year;
  v_reason text;
begin
  -- Advance balances may have changed since the draft (another month verified meanwhile).
  if exists (select 1 from public.salary_slips s cross join lateral jsonb_array_elements(s.recoveries) x
             where s.run_id = p_run.id
               and (x ->> 'amount_paisa')::bigint > public.advance_balance((x ->> 'advance_id')::uuid)) then
    raise exception 'STALE: an advance balance changed; calculate again' using errcode = 'P0001';
  end if;
  select jsonb_agg(l) into v_lines from (
    select jsonb_build_object('account_id', public.system_account(p_school, 'salary_expense'),
             'debit_paisa', sum(earned_paisa + onetime_earnings_paisa + employer_statutory_paisa), 'memo', 'Salary ' || v_label) as l
    from public.salary_slips where run_id = p_run.id
    having sum(earned_paisa + onetime_earnings_paisa + employer_statutory_paisa) > 0
    union all
    select jsonb_build_object('account_id', public.system_account(p_school, 'salary_payable'), 'credit_paisa', s.net_paisa,
             'party_type', 'employee', 'party_id', s.employee_id, 'memo', 'Net salary ' || v_label)
    from public.salary_slips s where s.run_id = p_run.id and s.net_paisa > 0
    union all
    select jsonb_build_object('account_id', public.system_account(p_school, 'employee_advances'),
             'credit_paisa', s.advance_recovery_paisa, 'party_type', 'employee', 'party_id', s.employee_id,
             'memo', 'Advance recovery ' || v_label)
    from public.salary_slips s where s.run_id = p_run.id and s.advance_recovery_paisa > 0
    union all
    select jsonb_build_object('account_id', public.system_account(p_school, 'statutory_payable'),
             'credit_paisa', sum(employee_statutory_paisa + tax_paisa + employer_statutory_paisa),
             'memo', 'SSF, PF and tax ' || v_label)
    from public.salary_slips where run_id = p_run.id
    having sum(employee_statutory_paisa + tax_paisa + employer_statutory_paisa) > 0
    union all
    select jsonb_build_object('account_id', public.system_account(p_school, 'staff_recoveries'),
             'credit_paisa', sum(fixed_deductions_paisa + onetime_deductions_paisa), 'memo', 'Staff recoveries ' || v_label)
    from public.salary_slips where run_id = p_run.id
    having sum(fixed_deductions_paisa + onetime_deductions_paisa) > 0) x;
  if v_lines is null or jsonb_array_length(v_lines) < 2 then
    raise exception 'there is no salary to post in this run' using errcode = '22023';
  end if;
  if p_run.period_end < public.kathmandu_today() then
    v_reason := 'Salary of ' || v_label || ' is dated the last day of the month (FR-53)';
  end if;
  v_entry := public.post_journal(p_school, p_actor, p_run.period_end, 'Salary ' || v_label, 'salary_run', p_run.id,
    v_lines, 'salary:' || p_run.id::text, v_reason, 'SALARY-' || p_run.bs_year || '-' || lpad(p_run.bs_month::text, 2, '0'));
  update public.salary_runs set status = 'verified', journal_entry_id = v_entry,
    verified_by = coalesce(requested_by, p_actor), verified_at = now(), approved_by = p_approved_by
  where id = p_run.id;
  return v_entry;
end;
$$;

-- Accountant or Owner verifies. With Owner approval on, an Accountant's verify becomes a request.
create or replace function public.verify_salary_run(p_actor uuid, p_run uuid, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_run public.salary_runs;
  v_entry uuid;
begin
  select * into v_run from public.salary_runs where id = p_run and school_id = v_school for update;
  if v_run.id is null then
    raise exception 'salary run not found' using errcode = 'P0002';
  end if;
  if v_run.status <> 'draft' then
    raise exception 'IN_USE: this run is already %', replace(v_run.status, '_', ' ') using errcode = 'P0001';
  end if;
  perform public.salary_run_ready(v_run);
  if public.needs_owner_approval(v_school, p_actor) then
    update public.salary_runs set status = 'awaiting_approval', requested_by = p_actor, requested_at = now(),
      rejection_note = null where id = v_run.id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'request', 'salary_runs', v_run.id::text, jsonb_build_object('status', 'draft'),
            jsonb_build_object('status', 'awaiting_approval', 'treat_unmarked_present', v_run.treat_unmarked_present), p_ip);
    return jsonb_build_object('status', 'awaiting_approval');
  end if;
  v_entry := public.salary_run_post(v_school, p_actor, v_run, null);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'verify', 'salary_runs', v_run.id::text, jsonb_build_object('status', 'draft'),
          jsonb_build_object('status', 'verified', 'journal_entry_id', v_entry,
            'treat_unmarked_present', v_run.treat_unmarked_present), p_ip);
  return jsonb_build_object('status', 'verified', 'journal_entry_id', v_entry);
end;
$$;

-- Owner approves (posts) or rejects (back to draft, note required) a waiting run.
create or replace function public.decide_salary_run(
  p_actor uuid, p_run uuid, p_approve boolean, p_note text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_run public.salary_runs;
  v_entry uuid;
begin
  select * into v_run from public.salary_runs where id = p_run and school_id = v_school for update;
  if v_run.id is null then
    raise exception 'salary run not found' using errcode = 'P0002';
  end if;
  if v_run.status <> 'awaiting_approval' then
    raise exception 'this run is not waiting for approval' using errcode = '23514';
  end if;
  if not p_approve then
    if length(btrim(coalesce(p_note, ''))) < 3 then
      raise exception 'give a reason for rejecting' using errcode = '22023';
    end if;
    update public.salary_runs set status = 'draft', rejection_note = btrim(p_note) where id = v_run.id;
  else
    perform public.salary_run_ready(v_run);
    v_entry := public.salary_run_post(v_school, p_actor, v_run, p_actor);
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_approve then 'approve' else 'reject' end, 'salary_runs', v_run.id::text,
          jsonb_build_object('status', 'awaiting_approval'),
          jsonb_build_object('status', case when p_approve then 'verified' else 'draft' end,
            'journal_entry_id', v_entry, 'note', nullif(btrim(coalesce(p_note, '')), '')), p_ip);
  return jsonb_build_object('status', case when p_approve then 'verified' else 'draft' end, 'journal_entry_id', v_entry);
end;
$$;

-- ---------------------------------------------------------------------------
-- Pay (T2.10)
-- ---------------------------------------------------------------------------
create or replace function public.salary_run_refresh(p_run uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.salary_runs r set status = case
      when not exists (select 1 from public.salary_slips s where s.run_id = r.id and s.paid_paisa < greatest(s.net_paisa, 0))
        then 'paid' else 'verified' end
  where r.id = p_run and r.status in ('verified', 'paid');
$$;

create or replace function public.pay_salary(
  p_actor uuid, p_slip uuid, p_date date, p_amount bigint, p_method text, p_bank uuid, p_reference text,
  p_idempotency_key text, p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.salary_payments;
  v_slip public.salary_slips;
  v_run public.salary_runs;
  v_emp public.employees;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.salary_payments where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'payment_no', v_existing.payment_no, 'repeated', true);
  end if;
  select * into v_slip from public.salary_slips where id = p_slip and school_id = v_school for update;
  if v_slip.id is null then
    raise exception 'salary slip not found' using errcode = 'P0002';
  end if;
  select * into v_run from public.salary_runs where id = v_slip.run_id;
  if v_run.status not in ('verified', 'paid') then
    raise exception 'only a verified salary can be paid' using errcode = '23514';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  if p_amount > v_slip.net_paisa - v_slip.paid_paisa then
    raise exception 'the amount is more than the unpaid salary (% paisa)', v_slip.net_paisa - v_slip.paid_paisa
      using errcode = '22023';
  end if;
  if p_date < v_run.period_end then
    raise exception 'salary for % % can be paid from % (the day it is credited)', public.bs_month_name(v_run.bs_month),
      v_run.bs_year, v_run.period_end using errcode = '22023';
  end if;
  select * into v_emp from public.employees where id = v_slip.employee_id;
  v_no := public.next_document_no(v_school, 'salary_payment', p_date);
  v_entry := public.post_journal(v_school, p_actor, p_date,
    'Salary payment ' || v_no || ' · ' || v_emp.code || ' ' || v_emp.full_name || ' · '
      || public.bs_month_name(v_run.bs_month) || ' ' || v_run.bs_year, 'salary_payment', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', public.system_account(v_school, 'salary_payable'), 'debit_paisa', p_amount,
                         'party_type', 'employee', 'party_id', v_slip.employee_id),
      jsonb_build_object('account_id', public.money_account(v_school, p_method, p_bank), 'credit_paisa', p_amount)),
    'sy:' || p_idempotency_key, p_reason, v_no);
  insert into public.salary_payments (id, school_id, payment_no, slip_id, run_id, employee_id, paid_on, amount_paisa,
    method, bank_account_id, reference, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, v_slip.id, v_run.id, v_slip.employee_id, p_date, p_amount, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    v_entry, p_idempotency_key, p_actor);
  update public.salary_slips set paid_paisa = paid_paisa + p_amount where id = v_slip.id;
  perform public.salary_run_refresh(v_run.id);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'salary_payments', v_id::text,
          jsonb_build_object('payment_no', v_no, 'employee', v_emp.code, 'amount_paisa', p_amount, 'method', p_method,
            'date', p_date, 'month', v_run.bs_year || '-' || v_run.bs_month), p_ip);
  return jsonb_build_object('id', v_id, 'payment_no', v_no, 'repeated', false);
end;
$$;

-- Pay every unpaid slip of a verified run in full, by cash or one bank. Each employee
-- gets one payment with its own number; the batch key makes a repeat change nothing.
create or replace function public.pay_salary_all(
  p_actor uuid, p_run uuid, p_date date, p_method text, p_bank uuid, p_reference text,
  p_idempotency_key text, p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_slip record;
  v_count integer := 0;
  v_total bigint := 0;
  v_result jsonb;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.salary_runs where id = p_run and school_id = v_school) then
    raise exception 'salary run not found' using errcode = 'P0002';
  end if;
  for v_slip in select s.id, s.net_paisa - s.paid_paisa as due from public.salary_slips s
                join public.employees e on e.id = s.employee_id
                where s.run_id = p_run order by lower(e.full_name), e.id loop
    if v_slip.due > 0 or exists (select 1 from public.salary_payments where school_id = v_school
                                  and idempotency_key = 'all:' || md5(p_idempotency_key || v_slip.id::text)) then
      v_result := public.pay_salary(p_actor, v_slip.id, p_date, greatest(v_slip.due, 1), p_method, p_bank, p_reference,
        'all:' || md5(p_idempotency_key || v_slip.id::text), p_reason, p_ip);
      if not (v_result ->> 'repeated')::boolean then
        v_count := v_count + 1;
        v_total := v_total + v_slip.due;
      end if;
    end if;
  end loop;
  return jsonb_build_object('payments', v_count, 'total_paisa', v_total);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reversal hook: advances (T2.8), salary runs and salary payments
-- ---------------------------------------------------------------------------
create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay public.salary_payments;
begin
  perform public.on_entry_reversed_base(p_entry, p_actor);
  if p_entry.source_type = 'advance' then
    if public.advance_recovered(p_entry.source_id) > 0 then
      raise exception 'salary runs have recovered part of this advance; reverse those runs first' using errcode = '23514';
    end if;
    update public.employee_advances set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'salary_run' then
    if exists (select 1 from public.salary_payments where run_id = p_entry.source_id and status = 'posted') then
      raise exception 'salary of this run is paid; reverse the salary payments first' using errcode = '23514';
    end if;
    update public.salary_runs set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'salary_payment' then
    update public.salary_payments set status = 'reversed' where id = p_entry.source_id returning * into v_pay;
    update public.salary_slips set paid_paisa = paid_paisa - v_pay.amount_paisa where id = v_pay.slip_id;
    perform public.salary_run_refresh(v_pay.run_id);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Day Book: salary payments and advances join section 3 (expenses and payments)
-- ---------------------------------------------------------------------------
alter function public.day_book(date) rename to day_book_base;

create or replace function public.day_book(p_date date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (select public.day_book_base(p_date) as b),
  extra as (
    select p.payment_no as voucher_no, p.status, 'salary' as kind, p.method, bk.name as bank_name, p.amount_paisa,
           e.code || ' ' || e.full_name as paid_to, 'Salary' as head_name,
           public.bs_month_name(r.bs_month) || ' ' || r.bs_year as narration
    from public.salary_payments p join public.employees e on e.id = p.employee_id
    join public.salary_runs r on r.id = p.run_id
    left join public.bank_accounts bk on bk.id = p.bank_account_id
    where p.school_id = public.auth_school_id() and p.paid_on = p_date
    union all
    select a.advance_no, a.status, 'advance', a.method, bk.name, a.amount_paisa, e.code || ' ' || e.full_name,
           'Employee advance', a.reason
    from public.employee_advances a join public.employees e on e.id = a.employee_id
    left join public.bank_accounts bk on bk.id = a.bank_account_id
    where a.school_id = public.auth_school_id() and a.given_on = p_date)
  select case when (select b from base) is null then null else
    jsonb_set((select b from base), '{vouchers}', jsonb_build_object(
      'total_paisa', ((select b from base) -> 'vouchers' ->> 'total_paisa')::bigint
                     + (select coalesce(sum(amount_paisa), 0) from extra where status = 'posted'),
      'rows', ((select b from base) -> 'vouchers' -> 'rows')
              || coalesce((select jsonb_agg(to_jsonb(x) order by x.voucher_no) from extra x), '[]'::jsonb))) end;
$$;

-- ---------------------------------------------------------------------------
-- Reads
-- ---------------------------------------------------------------------------
create or replace function public.salary_run_totals(p_run uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('slips', count(*), 'gross_paisa', coalesce(sum(gross_paisa), 0),
    'earned_paisa', coalesce(sum(earned_paisa), 0), 'onetime_earnings_paisa', coalesce(sum(onetime_earnings_paisa), 0),
    'employee_statutory_paisa', coalesce(sum(employee_statutory_paisa), 0), 'tax_paisa', coalesce(sum(tax_paisa), 0),
    'employer_statutory_paisa', coalesce(sum(employer_statutory_paisa), 0),
    'other_deductions_paisa', coalesce(sum(fixed_deductions_paisa + onetime_deductions_paisa), 0),
    'advance_recovery_paisa', coalesce(sum(advance_recovery_paisa), 0), 'net_paisa', coalesce(sum(net_paisa), 0),
    'paid_paisa', coalesce(sum(paid_paisa), 0), 'unmarked_days', coalesce(sum(unmarked_days), 0),
    'negative', count(*) filter (where net_paisa < 0))
  from public.salary_slips where run_id = p_run;
$$;

-- Runs of the school, newest first (O/M/A).
create or replace function public.list_salary_runs(p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (select * from public.salary_runs where school_id = public.auth_school_id())
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'bs_year', x.bs_year, 'bs_month', x.bs_month,
        'status', x.status, 'period_end', x.period_end, 'calculated_at', x.calculated_at, 'verified_at', x.verified_at,
        'totals', public.salary_run_totals(x.id)) order by x.period_start desc, x.created_at desc)
      from (select * from f order by period_start desc, created_at desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- The live run of a BS month (or the latest reversed one) with a page of slips (O/M/A).
create or replace function public.salary_run_detail(
  p_bs_year integer, p_bs_month integer, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with r as (
    select * from public.salary_runs
    where school_id = public.auth_school_id() and bs_year = p_bs_year and bs_month = p_bs_month
    order by (status <> 'reversed') desc, created_at desc limit 1),
  f as (
    select s.*, e.code, e.full_name, e.designation, (select remarks ->> s.employee_id::text from r) as remark
    from public.salary_slips s join r on r.id = s.run_id join public.employees e on e.id = s.employee_id
    where nullif(btrim(coalesce(p_q, '')), '') is null or lower(e.full_name) like '%' || lower(btrim(p_q)) || '%'
          or lower(e.code) like '%' || lower(btrim(p_q)) || '%')
  select case when public.is_office() then jsonb_build_object(
    'run', (select to_jsonb(r) - 'school_id' - 'remarks' || jsonb_build_object(
              'stale', r.status = 'draft' and public.salary_inputs_changed(r, r.calculated_at),
              'entry_no', (select entry_no from public.journal_entries where id = r.journal_entry_id),
              'requested_by_name', (select full_name from public.profiles where user_id = r.requested_by),
              'verified_by_name', (select full_name from public.profiles where user_id = r.verified_by))
            from r),
    'totals', (select public.salary_run_totals(id) from r),
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' order by lower(x.full_name), x.id)
      from (select * from f order by lower(full_name), id
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- One payslip: office, or the employee's own slip of a verified run (else null = 404).
create or replace function public.salary_slip_detail(p_slip uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'slip', to_jsonb(s) - 'school_id',
    'run', jsonb_build_object('id', r.id, 'bs_year', r.bs_year, 'bs_month', r.bs_month, 'status', r.status,
             'period_start', r.period_start, 'period_end', r.period_end, 'basis', r.basis,
             'remark', r.remarks ->> s.employee_id::text),
    'employee', jsonb_build_object('id', e.id, 'code', e.code, 'full_name', e.full_name, 'designation', e.designation,
             'employment_type', e.employment_type),
    'school', (select jsonb_build_object('name', sc.name, 'address', sc.address) from public.schools sc where sc.id = s.school_id),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('payment_no', p.payment_no, 'paid_on', p.paid_on,
             'amount_paisa', p.amount_paisa, 'method', p.method, 'status', p.status) order by p.paid_on, p.payment_no)
           from public.salary_payments p where p.slip_id = s.id), '[]'::jsonb))
  from public.salary_slips s
  join public.salary_runs r on r.id = s.run_id
  join public.employees e on e.id = s.employee_id
  where s.id = p_slip and s.school_id = public.auth_school_id()
    and (public.is_office()
         or (s.employee_id = (select p.employee_id from public.profiles p where p.user_id = auth.uid())
             and r.status in ('verified', 'paid', 'reversed')));
$$;

-- Salary payment register (O/M/A), paged, totals over the range.
create or replace function public.list_salary_payments(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select p.id, p.payment_no, p.paid_on, p.amount_paisa, p.method, b.name as bank_name, p.reference, p.status,
           p.journal_entry_id, p.slip_id, e.code as employee_code, e.full_name as employee_name, r.bs_year, r.bs_month
    from public.salary_payments p join public.employees e on e.id = p.employee_id
    join public.salary_runs r on r.id = p.run_id
    left join public.bank_accounts b on b.id = p.bank_account_id
    where p.school_id = public.auth_school_id() and p.paid_on between p_from and p_to
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(p.payment_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(e.full_name) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.paid_on desc, x.payment_no desc)
      from (select * from f order by paid_on desc, payment_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- employee_delete: salary records and attendance also count as use.
create or replace function public.employee_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
begin
  select to_jsonb(e) into v_row from public.employees e
  where e.id = p_id and e.school_id = v_school and e.deleted_at is null;
  if v_row is null then
    raise exception 'employee not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.profiles where employee_id = p_id)
     or exists (select 1 from public.class_subjects where teacher_employee_id = p_id)
     or exists (select 1 from public.class_teachers where teacher_employee_id = p_id) then
    raise exception 'this employee is in use (login or teaching); deactivate instead' using errcode = '23514';
  end if;
  if exists (select 1 from public.employee_attendance where employee_id = p_id)
     or exists (select 1 from public.salary_structures where employee_id = p_id)
     or exists (select 1 from public.employee_advances where employee_id = p_id)
     or exists (select 1 from public.salary_adjustments where employee_id = p_id)
     or exists (select 1 from public.salary_slips where employee_id = p_id)
     or exists (select 1 from public.journal_lines where party_type = 'employee' and party_id = p_id) then
    raise exception 'this employee has attendance, salary or ledger records; deactivate instead' using errcode = '23514';
  end if;
  update public.employees set deleted_at = now(), updated_by = p_actor where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'delete', 'employees', p_id::text,
          jsonb_build_object('code', v_row ->> 'code', 'full_name', v_row ->> 'full_name'), null, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.salary_month_locked(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.salary_structure_used(uuid) from public, anon, authenticated;
revoke execute on function public.advance_recovered(uuid) from public, anon, authenticated;
revoke execute on function public.employee_left_on(public.employees) from public, anon, authenticated;
revoke execute on function public.salary_unmarked_days(public.employees, date, date) from public, anon, authenticated;
revoke execute on function public.salary_inputs_changed(public.salary_runs, timestamptz) from public, anon, authenticated;
revoke execute on function public.setting_int(uuid, text) from public, anon, authenticated;
revoke execute on function public.salary_run_inputs(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.salary_check_slip(uuid, public.salary_runs, jsonb) from public, anon, authenticated;
revoke execute on function public.save_salary_draft(uuid, integer, integer, text, boolean, timestamptz, jsonb, text)
  from public, anon, authenticated;
revoke execute on function public.salary_run_remark(uuid, uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.salary_run_ready(public.salary_runs) from public, anon, authenticated;
revoke execute on function public.salary_run_post(uuid, uuid, public.salary_runs, uuid) from public, anon, authenticated;
revoke execute on function public.verify_salary_run(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.decide_salary_run(uuid, uuid, boolean, text, text) from public, anon, authenticated;
revoke execute on function public.salary_run_refresh(uuid) from public, anon, authenticated;
revoke execute on function public.pay_salary(uuid, uuid, date, bigint, text, uuid, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.pay_salary_all(uuid, uuid, date, text, uuid, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.day_book_base(date) from public, anon, authenticated;
revoke execute on function public.salary_run_totals(uuid) from public, anon, authenticated;
revoke execute on function public.employee_delete(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.salary_run_inputs(uuid, integer, integer) to service_role;
grant execute on function public.save_salary_draft(uuid, integer, integer, text, boolean, timestamptz, jsonb, text) to service_role;
grant execute on function public.salary_run_remark(uuid, uuid, uuid, text, text) to service_role;
grant execute on function public.verify_salary_run(uuid, uuid, text) to service_role;
grant execute on function public.decide_salary_run(uuid, uuid, boolean, text, text) to service_role;
grant execute on function public.pay_salary(uuid, uuid, date, bigint, text, uuid, text, text, text, text) to service_role;
grant execute on function public.pay_salary_all(uuid, uuid, date, text, uuid, text, text, text, text) to service_role;
grant execute on function public.employee_delete(uuid, uuid, text) to service_role;

revoke execute on function public.day_book(date) from public, anon;
revoke execute on function public.list_salary_runs(integer, integer) from public, anon;
revoke execute on function public.salary_run_detail(integer, integer, text, integer, integer) from public, anon;
revoke execute on function public.salary_slip_detail(uuid) from public, anon;
revoke execute on function public.list_salary_payments(date, date, text, integer, integer) from public, anon;
grant execute on function public.day_book(date) to authenticated;
grant execute on function public.list_salary_runs(integer, integer) to authenticated;
grant execute on function public.salary_run_detail(integer, integer, text, integer, integer) to authenticated;
grant execute on function public.salary_slip_detail(uuid) to authenticated;
grant execute on function public.list_salary_payments(date, date, text, integer, integer) to authenticated;
