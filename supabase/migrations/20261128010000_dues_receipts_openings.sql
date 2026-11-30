-- T1.13 dues generation, T1.14 student receipts, T1.11 opening balances (ARCHITECTURE
-- §4.5, §5, §10; PRD FR-12, FR-14, FR-20, §6.2). Every money change posts through
-- post_journal() in the same transaction, so the ledger always balances and a failure
-- leaves nothing behind (receipt numbers included).
-- - dues: one row per student, fee head and BS month (kind fee), plus late fines,
--   opening balances and (later) sales on account. Unique per student/head/month, so a
--   second run creates nothing. Remaining = amount - concession - paid.
-- - Dues posting, one entry per student and run: Dr Student Receivable (net), Dr
--   Concessions Allowed (concession) / Cr each head's income account (gross); late fine
--   Cr Late Fine Income.
-- - Student receipt: Dr Cash or Bank (amount), Dr Concessions Allowed (discount) / Cr
--   Student Receivable (both); allocated oldest due first unless dues are chosen; the
--   rest is an advance that later dues use up automatically.
-- - Opening balance: against Opening Balance Equity (student, cash, bank, employee).

create table public.dues_runs (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  bs_year smallint not null,
  bs_month smallint not null check (bs_month between 1 and 12),
  period_start date not null,
  period_end date not null,
  due_date date not null,
  class_ids uuid[] not null,
  excluded_student_ids uuid[] not null default '{}',
  remarks text check (remarks is null or length(remarks) <= 300),
  students_count integer not null default 0,
  dues_count integer not null default 0,
  total_paisa bigint not null default 0,
  idempotency_key text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create unique index dues_runs_idem_key on public.dues_runs (school_id, idempotency_key) where idempotency_key is not null;
create index dues_runs_school_idx on public.dues_runs (school_id, period_start);
create index dues_runs_created_by_idx on public.dues_runs (created_by);

create table public.dues (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  kind text not null check (kind in ('fee', 'fine', 'opening', 'sale', 'adjustment')),
  fee_head_id uuid references public.fee_heads (id),
  label text not null check (length(label) between 1 and 200),
  bs_year smallint,
  bs_month smallint check (bs_month is null or bs_month between 1 and 12),
  period_start date not null,
  period_end date,
  due_date date not null,
  amount_paisa bigint not null check (amount_paisa > 0),
  concession_paisa bigint not null default 0 check (concession_paisa >= 0),
  paid_paisa bigint not null default 0 check (paid_paisa >= 0),
  status text not null default 'open' check (status in ('open', 'partial', 'paid', 'void')),
  dues_run_id uuid references public.dues_runs (id),
  journal_entry_id uuid references public.journal_entries (id),
  remarks text check (remarks is null or length(remarks) <= 300),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint dues_not_over check (concession_paisa + paid_paisa <= amount_paisa)
);
create unique index dues_fee_key on public.dues (student_id, fee_head_id, period_start)
  where kind = 'fee' and status <> 'void';
create unique index dues_fine_key on public.dues (student_id, period_start) where kind = 'fine' and status <> 'void';
create index dues_student_open_idx on public.dues (student_id, period_start, created_at) where status in ('open', 'partial');
create index dues_school_period_idx on public.dues (school_id, period_start);
create index dues_head_idx on public.dues (fee_head_id);
create index dues_run_idx on public.dues (dues_run_id);
create index dues_entry_idx on public.dues (journal_entry_id);
create index dues_created_by_idx on public.dues (created_by);
create trigger dues_set_updated_at before update on public.dues
  for each row execute function public.set_updated_at();

create table public.payments (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  receipt_no text not null,
  student_id uuid not null references public.students (id),
  paid_by_name text check (paid_by_name is null or length(paid_by_name) <= 200),
  paid_on date not null,
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet')),
  bank_account_id uuid references public.bank_accounts (id),
  reference text check (reference is null or length(reference) <= 100),
  cheque_date date,
  cheque_bank text check (cheque_bank is null or length(cheque_bank) <= 100),
  amount_paisa bigint not null check (amount_paisa >= 0),
  discount_paisa bigint not null default 0 check (discount_paisa >= 0),
  discount_reason text check (discount_reason is null or length(discount_reason) <= 300),
  remarks text check (remarks is null or length(remarks) <= 300),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint payments_something check (amount_paisa + discount_paisa > 0),
  constraint payments_discount_reason check (discount_paisa = 0 or length(btrim(coalesce(discount_reason, ''))) >= 3)
);
create unique index payments_idem_key on public.payments (school_id, idempotency_key);
create unique index payments_receipt_key on public.payments (school_id, receipt_no);
create index payments_school_date_idx on public.payments (school_id, paid_on, receipt_no);
create index payments_student_idx on public.payments (student_id, paid_on);
create index payments_bank_idx on public.payments (bank_account_id);
create index payments_entry_idx on public.payments (journal_entry_id);
create index payments_created_by_idx on public.payments (created_by);

create table public.payment_allocations (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  payment_id uuid not null references public.payments (id),
  due_id uuid not null references public.dues (id),
  amount_paisa bigint not null check (amount_paisa > 0),
  reversed_at timestamptz,
  created_at timestamptz not null default now()
);
create index payment_allocations_payment_idx on public.payment_allocations (payment_id);
create index payment_allocations_due_idx on public.payment_allocations (due_id);
create index payment_allocations_school_idx on public.payment_allocations (school_id);

create table public.opening_balances (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  party_type text not null check (party_type in ('student', 'cash', 'bank', 'employee')),
  party_id uuid,
  as_of date not null,
  amount_paisa bigint not null check (amount_paisa <> 0),
  old_ledger_name text check (old_ledger_name is null or length(old_ledger_name) <= 200),
  old_ledger_no text check (old_ledger_no is null or length(old_ledger_no) <= 50),
  journal_entry_id uuid not null references public.journal_entries (id),
  status public.entry_status not null default 'posted',
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
-- One live opening per party (cash: one per school).
create unique index opening_balances_party_key on public.opening_balances
  (school_id, party_type, coalesce(party_id, '00000000-0000-0000-0000-000000000000'::uuid)) where status = 'posted';
create index opening_balances_entry_idx on public.opening_balances (journal_entry_id);
create index opening_balances_created_by_idx on public.opening_balances (created_by);

alter table public.dues_runs enable row level security;
alter table public.dues enable row level security;
alter table public.payments enable row level security;
alter table public.payment_allocations enable row level security;
alter table public.opening_balances enable row level security;
revoke all on public.dues_runs, public.dues, public.payments, public.payment_allocations,
  public.opening_balances from public, anon, authenticated;
grant select on public.dues_runs, public.dues, public.payments, public.payment_allocations,
  public.opening_balances to authenticated;
grant select, insert, update on public.dues_runs, public.dues, public.payments, public.payment_allocations,
  public.opening_balances to service_role;
create policy dues_runs_select on public.dues_runs for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy dues_select on public.dues for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy payments_select on public.payments for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy payment_allocations_select on public.payment_allocations for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy opening_balances_select on public.opening_balances for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- Remaining and status of one due after a change.
create or replace function public.due_refresh(p_due uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.dues d set status = case
      when d.status = 'void' then 'void'
      when d.concession_paisa + d.paid_paisa >= d.amount_paisa then 'paid'
      when d.paid_paisa > 0 then 'partial' else 'open' end
  where d.id = p_due;
$$;

-- Unused credit of a student: posted receipts not yet allocated (advances).
create or replace function public.student_unallocated(p_student uuid)
returns table (payment_id uuid, left_paisa bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.amount_paisa + p.discount_paisa - coalesce((
           select sum(a.amount_paisa) from public.payment_allocations a
           where a.payment_id = p.id and a.reversed_at is null), 0)
  from public.payments p
  where p.student_id = p_student and p.status = 'posted'
    and p.amount_paisa + p.discount_paisa > coalesce((
           select sum(a.amount_paisa) from public.payment_allocations a
           where a.payment_id = p.id and a.reversed_at is null), 0)
  order by p.paid_on, p.created_at;
$$;

-- Allocates one payment's free amount to open dues: chosen ones first (in the given
-- order), then oldest first. Returns what was left unallocated.
create or replace function public.allocate_payment(p_payment uuid, p_due_ids uuid[] default null)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay public.payments;
  v_left bigint;
  v_due record;
  v_take bigint;
begin
  select * into v_pay from public.payments where id = p_payment;
  select left_paisa into v_left from public.student_unallocated(v_pay.student_id) where payment_id = p_payment;
  v_left := coalesce(v_left, 0);
  for v_due in
    select d.id, d.amount_paisa - d.concession_paisa - d.paid_paisa as remaining
    from public.dues d
    where d.student_id = v_pay.student_id and d.status in ('open', 'partial')
      and (p_due_ids is null or d.id = any (p_due_ids))
    order by array_position(p_due_ids, d.id) nulls last, d.period_start, d.created_at, d.id
    for update
  loop
    exit when v_left <= 0;
    v_take := least(v_left, v_due.remaining);
    continue when v_take <= 0;
    insert into public.payment_allocations (school_id, payment_id, due_id, amount_paisa)
    values (v_pay.school_id, p_payment, v_due.id, v_take);
    update public.dues set paid_paisa = paid_paisa + v_take where id = v_due.id;
    perform public.due_refresh(v_due.id);
    v_left := v_left - v_take;
  end loop;
  return v_left;
end;
$$;

-- Uses a student's advances on open dues (after dues, openings or sales on account).
create or replace function public.apply_student_credit(p_student uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay record;
begin
  for v_pay in select * from public.student_unallocated(p_student) loop
    perform public.allocate_payment(v_pay.payment_id, null);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- T1.13 Dues generation (month end), idempotent
-- ---------------------------------------------------------------------------
create or replace function public.generate_dues(
  p_actor uuid,
  p_bs_year smallint,
  p_bs_month smallint,
  p_class_ids uuid[],
  p_due_date date,
  p_exclude uuid[] default '{}',
  p_remarks text default null,
  p_idempotency_key text default null,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_start date;
  v_end date;
  v_year uuid;
  v_run uuid;
  v_settings jsonb;
  v_fine bigint := 0;
  v_grace integer := 15;
  v_student record;
  v_line record;
  v_new uuid[];
  v_lines jsonb;
  v_entry uuid;
  v_net bigint;
  v_conc bigint;
  v_students integer := 0;
  v_dues integer := 0;
  v_total bigint := 0;
  v_label text;
  v_month_name text;
begin
  if p_idempotency_key is not null then
    select id into v_run from public.dues_runs where school_id = v_school and idempotency_key = p_idempotency_key;
    if v_run is not null then
      return (select jsonb_build_object('run_id', id, 'students', students_count, 'dues', dues_count,
                                        'total_paisa', total_paisa, 'repeated', true)
              from public.dues_runs where id = v_run);
    end if;
  end if;
  select start_date, end_date into v_start, v_end from public.bs_month_bounds(p_bs_year, p_bs_month);
  if v_start is null then
    raise exception 'this BS month is outside the supported calendar' using errcode = '22023';
  end if;
  if v_start > public.kathmandu_today() then
    raise exception 'dues can be generated only for a month that has started' using errcode = '22023';
  end if;
  if coalesce(array_length(p_class_ids, 1), 0) = 0 then
    raise exception 'choose at least one class' using errcode = '22023';
  end if;
  if p_due_date is null or p_due_date < v_start then
    raise exception 'the due date must be inside or after the month' using errcode = '22023';
  end if;
  v_year := public.academic_year_for(v_school, v_start);
  v_month_name := (array['Baisakh', 'Jestha', 'Asar', 'Shrawan', 'Bhadra', 'Ashwin', 'Kartik', 'Mangsir',
                         'Poush', 'Magh', 'Falgun', 'Chaitra'])[p_bs_month];
  v_settings := public.effective_settings(v_school, public.kathmandu_today());
  if coalesce((v_settings ->> 'late_fine_enabled')::boolean, false) then
    v_fine := coalesce((v_settings ->> 'late_fine_rupees')::bigint, 0) * 100;
    v_grace := coalesce((v_settings ->> 'late_fine_grace_days')::integer, 15);
  end if;

  insert into public.dues_runs (school_id, bs_year, bs_month, period_start, period_end, due_date, class_ids,
    excluded_student_ids, remarks, idempotency_key, created_by)
  values (v_school, p_bs_year, p_bs_month, v_start, v_end, p_due_date, p_class_ids, coalesce(p_exclude, '{}'),
    nullif(btrim(coalesce(p_remarks, '')), ''), p_idempotency_key, p_actor)
  returning id into v_run;

  for v_student in
    select s.id, s.full_name, s.student_no from public.students s
    where s.school_id = v_school and s.deleted_at is null and s.status = 'active'
      and s.class_id = any (p_class_ids) and not (s.id = any (coalesce(p_exclude, '{}')))
      and s.joined_on <= v_end
    order by s.id
  loop
    v_new := '{}';
    for v_line in select * from public.fee_plan_for(v_student.id, v_year, p_bs_month) f where f.amount_paisa > 0 loop
      continue when exists (select 1 from public.dues d where d.student_id = v_student.id and d.kind = 'fee'
                            and d.fee_head_id = v_line.fee_head_id and d.period_start = v_start and d.status <> 'void');
      insert into public.dues (school_id, student_id, kind, fee_head_id, label, bs_year, bs_month, period_start,
        period_end, due_date, amount_paisa, concession_paisa, dues_run_id, remarks, created_by)
      values (v_school, v_student.id, 'fee', v_line.fee_head_id, v_line.fee_head_name || ' · ' || v_month_name || ' ' || p_bs_year,
        p_bs_year, p_bs_month, v_start, v_end, p_due_date, v_line.amount_paisa, v_line.concession_paisa, v_run,
        nullif(btrim(coalesce(p_remarks, '')), ''), p_actor)
      returning id into v_label;
      v_new := v_new || v_label::uuid;
    end loop;
    -- Late fine: earlier dues still unpaid after their due date plus the grace days.
    if v_fine > 0 and exists (
         select 1 from public.dues d where d.student_id = v_student.id and d.status in ('open', 'partial')
           and d.period_start < v_start and d.due_date + v_grace < p_due_date)
       and not exists (select 1 from public.dues d where d.student_id = v_student.id and d.kind = 'fine'
                       and d.period_start = v_start and d.status <> 'void') then
      insert into public.dues (school_id, student_id, kind, label, bs_year, bs_month, period_start, period_end,
        due_date, amount_paisa, dues_run_id, created_by)
      values (v_school, v_student.id, 'fine', 'Late fine · ' || v_month_name || ' ' || p_bs_year, p_bs_year,
        p_bs_month, v_start, v_end, p_due_date, v_fine, v_run, p_actor)
      returning id into v_label;
      v_new := v_new || v_label::uuid;
    end if;
    continue when array_length(v_new, 1) is null;

    select coalesce(sum(d.amount_paisa - d.concession_paisa), 0), coalesce(sum(d.concession_paisa), 0)
    into v_net, v_conc from public.dues d where d.id = any (v_new);
    select jsonb_agg(x) into v_lines from (
      select jsonb_build_object('account_id', public.system_account(v_school, 'student_receivable'),
        'debit_paisa', v_net, 'party_type', 'student', 'party_id', v_student.id) as x where v_net > 0
      union all
      select jsonb_build_object('account_id', public.system_account(v_school, 'concessions_allowed'),
        'debit_paisa', v_conc, 'party_type', 'student', 'party_id', v_student.id) where v_conc > 0
      union all
      select jsonb_build_object('account_id', coalesce(h.income_account_id, public.system_account(v_school, 'late_fine_income')),
        'credit_paisa', sum(d.amount_paisa), 'memo', coalesce(h.name, 'Late fine'))
      from public.dues d left join public.fee_heads h on h.id = d.fee_head_id
      where d.id = any (v_new)
      group by h.income_account_id, h.name) lines;
    v_entry := public.post_journal(v_school, p_actor, public.kathmandu_today(),
      'Dues ' || v_month_name || ' ' || p_bs_year || ' · ' || v_student.student_no || ' ' || v_student.full_name,
      'dues', v_run, v_lines, null, null, null);
    update public.dues set journal_entry_id = v_entry where id = any (v_new);
    perform public.apply_student_credit(v_student.id);
    v_students := v_students + 1;
    v_dues := v_dues + array_length(v_new, 1);
    v_total := v_total + v_net;
  end loop;

  update public.dues_runs set students_count = v_students, dues_count = v_dues, total_paisa = v_total
  where id = v_run;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'generate', 'dues_runs', v_run::text,
          jsonb_build_object('bs_year', p_bs_year, 'bs_month', p_bs_month, 'classes', array_length(p_class_ids, 1),
                             'students', v_students, 'dues', v_dues, 'total_paisa', v_total), p_ip);
  return jsonb_build_object('run_id', v_run, 'students', v_students, 'dues', v_dues, 'total_paisa', v_total,
                            'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- T1.14 Student receipt
-- ---------------------------------------------------------------------------
create or replace function public.collect_payment(
  p_actor uuid,
  p_student uuid,
  p_date date,
  p_method text,
  p_bank uuid,
  p_amount bigint,
  p_discount bigint,
  p_discount_reason text,
  p_due_ids uuid[],
  p_paid_by text,
  p_reference text,
  p_cheque_date date,
  p_cheque_bank text,
  p_remarks text,
  p_idempotency_key text,
  p_reason text default null,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.payments;
  v_student public.students;
  v_money uuid;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
  v_left bigint;
  v_lines jsonb;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.payments where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('payment_id', v_existing.id, 'receipt_no', v_existing.receipt_no, 'repeated', true);
  end if;
  select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if coalesce(p_amount, 0) < 0 or coalesce(p_discount, 0) < 0 or coalesce(p_amount, 0) + coalesce(p_discount, 0) <= 0 then
    raise exception 'enter the amount received' using errcode = '22023';
  end if;
  if coalesce(p_discount, 0) > 0 and length(btrim(coalesce(p_discount_reason, ''))) < 3 then
    raise exception 'give a reason for the discount' using errcode = '22023';
  end if;
  if coalesce(p_discount, 0) > 0 and coalesce(p_discount, 0) > coalesce((
       select sum(amount_paisa - concession_paisa - paid_paisa) from public.dues
       where student_id = p_student and status in ('open', 'partial')), 0) then
    raise exception 'the discount is more than the dues' using errcode = '22023';
  end if;
  v_money := case when coalesce(p_amount, 0) > 0 then public.money_account(v_school, p_method, p_bank) end;

  v_no := public.next_document_no(v_school, 'student_receipt', p_date);
  select jsonb_agg(x) into v_lines from (
    select jsonb_build_object('account_id', v_money, 'debit_paisa', p_amount) as x where coalesce(p_amount, 0) > 0
    union all
    select jsonb_build_object('account_id', public.system_account(v_school, 'concessions_allowed'),
      'debit_paisa', p_discount, 'party_type', 'student', 'party_id', p_student) where coalesce(p_discount, 0) > 0
    union all
    select jsonb_build_object('account_id', public.system_account(v_school, 'student_receivable'),
      'credit_paisa', coalesce(p_amount, 0) + coalesce(p_discount, 0), 'party_type', 'student', 'party_id', p_student)
  ) lines;
  v_entry := public.post_journal(v_school, p_actor, p_date,
    'Receipt ' || v_no || ' · ' || v_student.student_no || ' ' || v_student.full_name, 'payment', v_id, v_lines,
    'pay:' || p_idempotency_key, p_reason, v_no);
  insert into public.payments (id, school_id, receipt_no, student_id, paid_by_name, paid_on, method, bank_account_id,
    reference, cheque_date, cheque_bank, amount_paisa, discount_paisa, discount_reason, remarks, journal_entry_id,
    idempotency_key, created_by)
  values (v_id, v_school, v_no, p_student, nullif(btrim(coalesce(p_paid_by, '')), ''), p_date, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    p_cheque_date, nullif(btrim(coalesce(p_cheque_bank, '')), ''), coalesce(p_amount, 0), coalesce(p_discount, 0),
    nullif(btrim(coalesce(p_discount_reason, '')), ''), nullif(btrim(coalesce(p_remarks, '')), ''), v_entry,
    p_idempotency_key, p_actor);
  v_left := public.allocate_payment(v_id, p_due_ids);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'payments', v_id::text,
          jsonb_build_object('receipt_no', v_no, 'student_id', p_student, 'paid_on', p_date, 'method', p_method,
                             'amount_paisa', p_amount, 'discount_paisa', p_discount, 'advance_paisa', v_left), p_ip);
  return jsonb_build_object('payment_id', v_id, 'receipt_no', v_no, 'advance_paisa', v_left, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- T1.11 Opening balances (against Opening Balance Equity)
-- ---------------------------------------------------------------------------
-- p_amount > 0: the student / employee owes the school, or cash / bank holds money.
-- p_amount < 0: the school owes (student advance) or the account is overdrawn.
create or replace function public.post_opening_balance(
  p_actor uuid,
  p_party_type text,
  p_party_id uuid,
  p_as_of date,
  p_amount bigint,
  p_old_ledger_name text default null,
  p_old_ledger_no text default null,
  p_idempotency_key text default null,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_account uuid;
  v_party_type text;
  v_label text;
  v_entry uuid;
  v_id uuid := gen_random_uuid();
  v_abs bigint := abs(coalesce(p_amount, 0));
begin
  if p_idempotency_key is not null and exists (
       select 1 from public.journal_entries where school_id = v_school and idempotency_key = 'open:' || p_idempotency_key) then
    return (select o.id from public.opening_balances o join public.journal_entries e on e.id = o.journal_entry_id
            where e.idempotency_key = 'open:' || p_idempotency_key and e.school_id = v_school);
  end if;
  if coalesce(p_amount, 0) = 0 then
    raise exception 'enter an amount other than zero' using errcode = '22023';
  end if;
  if exists (select 1 from public.opening_balances where school_id = v_school and party_type = p_party_type
             and party_id is not distinct from p_party_id and status = 'posted') then
    raise exception 'an opening balance is already posted for this; reverse it first to change it' using errcode = '23514';
  end if;
  case p_party_type
    when 'student' then
      select public.system_account(v_school, 'student_receivable'), 'Opening · ' || s.student_no || ' ' || s.full_name
      into v_account, v_label from public.students s where s.id = p_party_id and s.school_id = v_school and s.deleted_at is null;
      v_party_type := 'student';
    when 'employee' then
      select public.system_account(v_school, 'employee_advances'), 'Opening · ' || e.code || ' ' || e.full_name
      into v_account, v_label from public.employees e where e.id = p_party_id and e.school_id = v_school and e.deleted_at is null;
      v_party_type := 'employee';
    when 'cash' then
      v_account := public.system_account(v_school, 'cash');
      v_label := 'Opening cash in hand';
    when 'bank' then
      select b.ledger_account_id, 'Opening · ' || b.name into v_account, v_label
      from public.bank_accounts b where b.id = p_party_id and b.school_id = v_school;
    else
      raise exception 'supplier and stock openings come with suppliers and inventory' using errcode = '22023';
  end case;
  if v_account is null then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  v_entry := public.post_journal(v_school, p_actor, p_as_of, v_label, 'opening', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', v_account, case when p_amount > 0 then 'debit_paisa' else 'credit_paisa' end, v_abs,
                         'party_type', v_party_type, 'party_id', case when v_party_type is not null then p_party_id end),
      jsonb_build_object('account_id', public.system_account(v_school, 'opening_balance_equity'),
                         case when p_amount > 0 then 'credit_paisa' else 'debit_paisa' end, v_abs)),
    case when p_idempotency_key is not null then 'open:' || p_idempotency_key end, 'Opening balance');
  insert into public.opening_balances (id, school_id, party_type, party_id, as_of, amount_paisa, old_ledger_name,
    old_ledger_no, journal_entry_id, created_by)
  values (v_id, v_school, p_party_type, case when p_party_type = 'cash' then null else p_party_id end, p_as_of, p_amount,
    nullif(btrim(coalesce(p_old_ledger_name, '')), ''), nullif(btrim(coalesce(p_old_ledger_no, '')), ''), v_entry, p_actor);
  -- A student's opening due appears in the dues list (oldest first); an advance waits.
  if p_party_type = 'student' and p_amount > 0 then
    insert into public.dues (school_id, student_id, kind, label, period_start, due_date, amount_paisa,
      journal_entry_id, created_by)
    values (v_school, p_party_id, 'opening', 'Opening balance' || coalesce(' (' || nullif(btrim(coalesce(p_old_ledger_name, '')), '') || ')', ''),
      p_as_of, p_as_of, p_amount, v_entry, p_actor);
  elsif p_party_type = 'student' then
    -- An advance from the old books works like an unallocated receipt.
    insert into public.payments (id, school_id, receipt_no, student_id, paid_on, method, amount_paisa,
      journal_entry_id, idempotency_key, remarks, created_by)
    values (gen_random_uuid(), v_school, 'OPENING-' || left(v_id::text, 8), p_party_id, p_as_of, 'cash', v_abs, v_entry,
      'opening:' || v_id::text, 'Opening advance', p_actor);
  end if;
  if p_party_type = 'student' then
    perform public.apply_student_credit(p_party_id);
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'opening_balances', v_id::text,
          jsonb_build_object('party_type', p_party_type, 'party_id', p_party_id, 'as_of', p_as_of,
                             'amount_paisa', p_amount, 'old_ledger_name', p_old_ledger_name), p_ip);
  return v_id;
end;
$$;

-- Posts every student opening typed on the admission form and not yet posted (O/A).
create or replace function public.post_student_openings(p_actor uuid, p_ip text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_student record;
  v_count integer := 0;
begin
  for v_student in
    select s.id, s.opening_balance_paisa, coalesce(s.opening_date, s.joined_on) as as_of, s.old_ledger_name
    from public.students s
    where s.school_id = v_school and s.deleted_at is null and s.opening_balance_paisa <> 0
      and not exists (select 1 from public.opening_balances o where o.party_type = 'student'
                      and o.party_id = s.id and o.status = 'posted')
    order by s.student_no
  loop
    perform public.post_opening_balance(p_actor, 'student', v_student.id, v_student.as_of,
      v_student.opening_balance_paisa, v_student.old_ledger_name, null, null, p_ip);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- Once a student's opening is posted, the admission form's opening fields are locked.
create or replace function public.students_lock_opening()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.opening_balance_paisa, new.opening_date) is distinct from (old.opening_balance_paisa, old.opening_date)
     and exists (select 1 from public.opening_balances o where o.party_type = 'student' and o.party_id = new.id
                 and o.status = 'posted') then
    raise exception 'the opening balance is already posted to the ledger; reverse it to change it'
      using errcode = '23514';
  end if;
  return new;
end;
$$;
create trigger students_lock_opening before update on public.students
  for each row execute function public.students_lock_opening();

-- ---------------------------------------------------------------------------
-- Reversal hooks (T1.16): a reversed receipt gives its dues back; reversed dues are
-- voided (only while nothing is paid against them); a reversed opening is released.
-- ---------------------------------------------------------------------------
create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alloc record;
begin
  if p_entry.source_type in ('payment', 'opening') then
    update public.payments set status = 'reversed'
    where (p_entry.source_type = 'payment' and id = p_entry.source_id) or journal_entry_id = p_entry.id;
    for v_alloc in select a.* from public.payment_allocations a join public.payments p on p.id = a.payment_id
                   where p.journal_entry_id = p_entry.id and a.reversed_at is null loop
      update public.payment_allocations set reversed_at = now() where id = v_alloc.id;
      update public.dues set paid_paisa = paid_paisa - v_alloc.amount_paisa where id = v_alloc.due_id;
      perform public.due_refresh(v_alloc.due_id);
    end loop;
  end if;
  if p_entry.source_type = 'dues' then
    if exists (select 1 from public.dues d join public.payment_allocations a on a.due_id = d.id and a.reversed_at is null
               where d.journal_entry_id = p_entry.id) then
      raise exception 'receipts are allocated to these dues; reverse those receipts first' using errcode = '23514';
    end if;
    update public.dues set status = 'void' where journal_entry_id = p_entry.id;
  elsif p_entry.source_type = 'opening' then
    if exists (select 1 from public.dues d join public.payment_allocations a on a.due_id = d.id and a.reversed_at is null
               where d.journal_entry_id = p_entry.id) then
      raise exception 'receipts are allocated to this opening due; reverse those receipts first' using errcode = '23514';
    end if;
    update public.dues set status = 'void' where journal_entry_id = p_entry.id;
    update public.opening_balances set status = 'reversed' where id = p_entry.source_id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M/A)
-- ---------------------------------------------------------------------------
-- Open dues of a student and the balance (positive = owes, negative = advance).
create or replace function public.student_dues(p_student uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() and exists (
      select 1 from public.students where id = p_student and school_id = public.auth_school_id()) then
    jsonb_build_object(
      'dues', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'label', d.label,
          'period_start', d.period_start, 'due_date', d.due_date, 'amount_paisa', d.amount_paisa,
          'concession_paisa', d.concession_paisa, 'paid_paisa', d.paid_paisa,
          'remaining_paisa', d.amount_paisa - d.concession_paisa - d.paid_paisa, 'status', d.status)
          order by d.period_start, d.created_at, d.id)
        from public.dues d where d.student_id = p_student and d.status in ('open', 'partial')), '[]'::jsonb),
      'due_paisa', (select coalesce(sum(d.amount_paisa - d.concession_paisa - d.paid_paisa), 0)
                    from public.dues d where d.student_id = p_student and d.status in ('open', 'partial')),
      'advance_paisa', (select coalesce(sum(left_paisa), 0) from public.student_unallocated(p_student)),
      'ledger_balance_paisa', (select coalesce(sum(l.debit_paisa - l.credit_paisa), 0) from public.journal_lines l
                               join public.accounts a on a.id = l.account_id and a.system_key = 'student_receivable'
                               where l.party_type = 'student' and l.party_id = p_student)) end;
$$;

-- Receipt print data (A4): school, student, lines paid, totals.
create or replace function public.receipt_print(p_payment uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then (
    select jsonb_build_object('receipt_no', p.receipt_no, 'paid_on', p.paid_on, 'method', p.method,
      'bank_name', b.name, 'reference', p.reference, 'paid_by_name', p.paid_by_name, 'remarks', p.remarks,
      'amount_paisa', p.amount_paisa, 'discount_paisa', p.discount_paisa, 'discount_reason', p.discount_reason,
      'status', p.status, 'student_no', s.student_no, 'student_name', s.full_name, 'class_name', c.name,
      'section_name', x.name, 'roll_no', s.roll_no, 'received_by', pr.full_name,
      'school', jsonb_build_object('name', sc.name, 'address', sc.address, 'phone', sc.phone),
      'lines', coalesce((select jsonb_agg(jsonb_build_object('label', d.label, 'amount_paisa', a.amount_paisa)
                          order by d.period_start, d.created_at)
                         from public.payment_allocations a join public.dues d on d.id = a.due_id
                         where a.payment_id = p.id), '[]'::jsonb),
      'advance_paisa', p.amount_paisa + p.discount_paisa - coalesce((select sum(a.amount_paisa)
                         from public.payment_allocations a where a.payment_id = p.id), 0),
      'balance_after_paisa', (select coalesce(sum(d.amount_paisa - d.concession_paisa - d.paid_paisa), 0)
                              from public.dues d where d.student_id = s.id and d.status in ('open', 'partial')))
    from public.payments p
    join public.students s on s.id = p.student_id
    join public.classes c on c.id = s.class_id
    left join public.sections x on x.id = s.section_id
    left join public.bank_accounts b on b.id = p.bank_account_id
    left join public.profiles pr on pr.user_id = p.created_by
    join public.schools sc on sc.id = p.school_id
    where p.id = p_payment and p.school_id = public.auth_school_id()) end;
$$;

-- Receipt register (O/M/A): paged by date, totals over the whole range (D-047).
create or replace function public.list_payments(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select p.*, s.student_no, s.full_name, c.name as class_name, b.name as bank_name
    from public.payments p
    join public.students s on s.id = p.student_id
    join public.classes c on c.id = s.class_id
    left join public.bank_accounts b on b.id = p.bank_account_id
    where p.school_id = public.auth_school_id() and p.paid_on between p_from and p_to
      and p.receipt_no not like 'OPENING-%'
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(p.receipt_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(s.student_no) like lower(btrim(p_q)) || '%' or lower(s.full_name) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'receipt_no', x.receipt_no, 'paid_on', x.paid_on,
        'student_no', x.student_no, 'student_name', x.full_name, 'class_name', x.class_name, 'method', x.method,
        'bank_name', x.bank_name, 'amount_paisa', x.amount_paisa, 'discount_paisa', x.discount_paisa,
        'status', x.status, 'journal_entry_id', x.journal_entry_id) order by x.paid_on desc, x.receipt_no desc)
      from (select * from f order by paid_on desc, receipt_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Dues runs (O/M/A) with what each created.
create or replace function public.list_dues_runs(p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from public.dues_runs where school_id = public.auth_school_id()),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) - 'school_id' - 'idempotency_key'
                        || jsonb_build_object('run_by', p.full_name) order by r.created_at desc)
      from (select * from public.dues_runs where school_id = public.auth_school_id()
            order by created_at desc offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) r
      left join public.profiles p on p.user_id = r.created_by), '[]'::jsonb)) end;
$$;

-- Opening balances list (O/M/A).
create or replace function public.list_openings(p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select o.*, coalesce(s.student_no || ' ' || s.full_name, e.code || ' ' || e.full_name, b.name, 'Cash in hand') as party_name,
           je.entry_no
    from public.opening_balances o
    left join public.students s on o.party_type = 'student' and s.id = o.party_id
    left join public.employees e on o.party_type = 'employee' and e.id = o.party_id
    left join public.bank_accounts b on o.party_type = 'bank' and b.id = o.party_id
    join public.journal_entries je on je.id = o.journal_entry_id
    where o.school_id = public.auth_school_id())
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'unposted_students', (select count(*) from public.students s where s.school_id = public.auth_school_id()
        and s.deleted_at is null and s.opening_balance_paisa <> 0
        and not exists (select 1 from public.opening_balances o where o.party_type = 'student' and o.party_id = s.id and o.status = 'posted')),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'party_type', x.party_type, 'party_name', x.party_name,
        'as_of', x.as_of, 'amount_paisa', x.amount_paisa, 'old_ledger_name', x.old_ledger_name, 'status', x.status,
        'entry_no', x.entry_no, 'journal_entry_id', x.journal_entry_id) order by x.created_at desc)
      from (select * from f order by created_at desc offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Grants (D-072)
revoke execute on function public.due_refresh(uuid) from public, anon, authenticated;
revoke execute on function public.student_unallocated(uuid) from public, anon, authenticated;
revoke execute on function public.allocate_payment(uuid, uuid[]) from public, anon, authenticated;
revoke execute on function public.apply_student_credit(uuid) from public, anon, authenticated;
revoke execute on function public.students_lock_opening() from public, anon, authenticated, service_role;
revoke execute on function public.generate_dues(uuid, smallint, smallint, uuid[], date, uuid[], text, text, text)
  from public, anon, authenticated;
revoke execute on function public.collect_payment(uuid, uuid, date, text, uuid, bigint, bigint, text, uuid[], text, text,
  date, text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.post_opening_balance(uuid, text, uuid, date, bigint, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.post_student_openings(uuid, text) from public, anon, authenticated;
grant execute on function public.generate_dues(uuid, smallint, smallint, uuid[], date, uuid[], text, text, text) to service_role;
grant execute on function public.collect_payment(uuid, uuid, date, text, uuid, bigint, bigint, text, uuid[], text, text,
  date, text, text, text, text, text) to service_role;
grant execute on function public.post_opening_balance(uuid, text, uuid, date, bigint, text, text, text, text) to service_role;
grant execute on function public.post_student_openings(uuid, text) to service_role;

revoke execute on function public.student_dues(uuid) from public, anon;
revoke execute on function public.receipt_print(uuid) from public, anon;
revoke execute on function public.list_payments(date, date, text, integer, integer) from public, anon;
revoke execute on function public.list_dues_runs(integer, integer) from public, anon;
revoke execute on function public.list_openings(integer, integer) from public, anon;
grant execute on function public.student_dues(uuid) to authenticated;
grant execute on function public.receipt_print(uuid) to authenticated;
grant execute on function public.list_payments(date, date, text, integer, integer) to authenticated;
grant execute on function public.list_dues_runs(integer, integer) to authenticated;
grant execute on function public.list_openings(integer, integer) to authenticated;
