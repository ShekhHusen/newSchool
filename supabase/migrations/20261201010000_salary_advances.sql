-- T2.8 Advances and one-time items (PRD FR-52; FIELDS Entries §9, §10; D-099 Q8, Q9; D-100).
-- - employee_advances: Dr Employee Advances (party = employee) / Cr Cash or Bank, number
--   from the `advance` series (ADV-{FY}-000001). Monthly instalment; recovery starts the
--   BS month after the advance unless a start month is chosen. The balance is the amount
--   less the recoveries of verified salary runs (T2.10), so a reversed run gives it back.
-- - advance_pauses: the Accountant pauses one month's recovery with a reason (audited);
--   a pause can be withdrawn while that month's salary is not verified.
-- - salary_adjustments: one-time earnings (festival bonus, overtime) and deductions for
--   one BS month, with a reason; cancelled (not deleted) while the month is open.
-- - Number series types `advance` (ADV) and `salary_payment` (SY, used by T2.10).

-- ---------------------------------------------------------------------------
-- Number series: two new document types
-- ---------------------------------------------------------------------------
alter table public.number_series drop constraint number_series_document_type_check;
alter table public.number_series add constraint number_series_document_type_check check (document_type in (
  'student_no', 'student_receipt', 'journal_receipt', 'voucher', 'purchase', 'supplier_payment', 'sale', 'bill',
  'character_certificate', 'transfer_certificate', 'marksheet', 'advance', 'salary_payment'));

create or replace function public.default_series_prefix(p_type text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case p_type
    when 'student_receipt' then 'SR-{FY}-' when 'journal_receipt' then 'JR-{FY}-'
    when 'voucher' then 'PV-{FY}-' when 'purchase' then 'PU-{FY}-'
    when 'supplier_payment' then 'SP-{FY}-' when 'sale' then 'SL-{FY}-'
    when 'bill' then 'BL-{FY}-' when 'character_certificate' then 'CC-{FY}-'
    when 'transfer_certificate' then 'TC-{FY}-' when 'marksheet' then 'MS-{FY}-'
    when 'advance' then 'ADV-{FY}-' when 'salary_payment' then 'SY-{FY}-'
  end;
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.employee_advances (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  advance_no text not null,
  employee_id uuid not null references public.employees (id),
  given_on date not null,
  amount_paisa bigint not null check (amount_paisa between 1 and 100000000000),
  monthly_recovery_paisa bigint not null check (monthly_recovery_paisa > 0),
  start_bs_year integer not null,
  start_bs_month smallint not null check (start_bs_month between 1 and 12),
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet')),
  bank_account_id uuid references public.bank_accounts (id),
  reference text check (reference is null or length(reference) <= 100),
  reason text check (reason is null or length(reason) <= 300),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint employee_advances_recovery check (monthly_recovery_paisa <= amount_paisa)
);
create unique index employee_advances_idem_key on public.employee_advances (school_id, idempotency_key);
create unique index employee_advances_no_key on public.employee_advances (school_id, advance_no);
create index employee_advances_employee_idx on public.employee_advances (employee_id, given_on);
create index employee_advances_school_date_idx on public.employee_advances (school_id, given_on, advance_no);
create index employee_advances_bank_idx on public.employee_advances (bank_account_id);
create index employee_advances_entry_idx on public.employee_advances (journal_entry_id);
create index employee_advances_created_by_idx on public.employee_advances (created_by);
create trigger employee_advances_set_updated_at before update on public.employee_advances
  for each row execute function public.set_updated_at();

create table public.advance_pauses (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  advance_id uuid not null references public.employee_advances (id),
  bs_year integer not null,
  bs_month smallint not null check (bs_month between 1 and 12),
  reason text not null check (length(btrim(reason)) between 3 and 300),
  status text not null default 'active' check (status in ('active', 'cancelled')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index advance_pauses_key on public.advance_pauses (advance_id, bs_year, bs_month) where status = 'active';
create index advance_pauses_school_idx on public.advance_pauses (school_id, bs_year, bs_month);
create index advance_pauses_created_by_idx on public.advance_pauses (created_by);
create index advance_pauses_updated_by_idx on public.advance_pauses (updated_by);
create trigger advance_pauses_set_updated_at before update on public.advance_pauses
  for each row execute function public.set_updated_at();

create table public.salary_adjustments (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  employee_id uuid not null references public.employees (id),
  bs_year integer not null,
  bs_month smallint not null check (bs_month between 1 and 12),
  kind text not null check (kind in ('earning', 'deduction')),
  amount_paisa bigint not null check (amount_paisa between 1 and 100000000000),
  reason text not null check (length(btrim(reason)) between 3 and 300),
  status text not null default 'active' check (status in ('active', 'cancelled')),
  cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 300),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create index salary_adjustments_month_idx on public.salary_adjustments (school_id, bs_year, bs_month, employee_id);
create index salary_adjustments_employee_idx on public.salary_adjustments (employee_id);
create index salary_adjustments_created_by_idx on public.salary_adjustments (created_by);
create index salary_adjustments_updated_by_idx on public.salary_adjustments (updated_by);
create trigger salary_adjustments_set_updated_at before update on public.salary_adjustments
  for each row execute function public.set_updated_at();

alter table public.employee_advances enable row level security;
alter table public.advance_pauses enable row level security;
alter table public.salary_adjustments enable row level security;
revoke all on public.employee_advances, public.advance_pauses, public.salary_adjustments from public, anon, authenticated;
grant select on public.employee_advances, public.advance_pauses, public.salary_adjustments to authenticated;
grant select, insert, update on public.employee_advances, public.advance_pauses, public.salary_adjustments to service_role;
-- Office reads all; an employee reads own advances (My Account, T2.11).
create policy employee_advances_select on public.employee_advances for select to authenticated
  using (school_id = (select public.auth_school_id())
         and ((select public.is_office())
              or employee_id = (select p.employee_id from public.profiles p where p.user_id = (select auth.uid()))));
create policy advance_pauses_select on public.advance_pauses for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy salary_adjustments_select on public.salary_adjustments for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Amount recovered from an advance by salary runs that are verified (or paid). Until
-- runs exist (T2.9) nothing is recovered.
create or replace function public.advance_recovered(p_advance uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select 0::bigint;
$$;

create or replace function public.advance_balance(p_advance uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select case when a.status = 'posted' then a.amount_paisa - public.advance_recovered(a.id) else 0 end
  from public.employee_advances a where a.id = p_advance;
$$;

-- Refuses when the school's salary for the month is verified or waiting for approval.
create or replace function public.salary_month_open_check(p_school uuid, p_bs_year integer, p_bs_month integer)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if public.salary_month_locked(p_school, p_bs_year, p_bs_month) then
    raise exception 'IN_USE: salary for % % is already verified; use the next month', public.bs_month_name(p_bs_month),
      p_bs_year using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Give an advance (Owner, Accountant)
-- ---------------------------------------------------------------------------
create or replace function public.give_advance(
  p_actor uuid, p_employee uuid, p_date date, p_amount bigint, p_monthly bigint,
  p_start_year integer, p_start_month integer, p_method text, p_bank uuid, p_reference text,
  p_note text, p_idempotency_key text, p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.employee_advances;
  v_emp public.employees;
  v_month record;
  v_start_year integer;
  v_start_month integer;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.employee_advances where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'advance_no', v_existing.advance_no, 'repeated', true);
  end if;
  select * into v_emp from public.employees
  where id = p_employee and school_id = v_school and deleted_at is null and status = 'active';
  if v_emp.id is null then
    raise exception 'choose an active employee' using errcode = 'P0002';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  if coalesce(p_monthly, 0) <= 0 or p_monthly > p_amount then
    raise exception 'the monthly recovery must be above zero and not more than the amount' using errcode = '22023';
  end if;
  select * into v_month from public.bs_month_of(p_date);
  if v_month.bs_year is null then
    raise exception 'the date is outside the supported calendar' using errcode = '22023';
  end if;
  if p_start_year is null or p_start_month is null then
    v_start_year := case when v_month.bs_month = 12 then v_month.bs_year + 1 else v_month.bs_year end;
    v_start_month := case when v_month.bs_month = 12 then 1 else v_month.bs_month + 1 end;
  else
    v_start_year := p_start_year;
    v_start_month := p_start_month;
    if v_start_month not between 1 and 12
       or v_start_year * 12 + v_start_month < v_month.bs_year * 12 + v_month.bs_month then
      raise exception 'recovery cannot start before the month of the advance' using errcode = '22023';
    end if;
  end if;
  perform public.salary_month_open_check(v_school, v_start_year, v_start_month);
  v_no := public.next_document_no(v_school, 'advance', p_date);
  v_entry := public.post_journal(v_school, p_actor, p_date,
    'Advance ' || v_no || ' · ' || v_emp.code || ' ' || v_emp.full_name, 'advance', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', public.system_account(v_school, 'employee_advances'), 'debit_paisa', p_amount,
                         'party_type', 'employee', 'party_id', p_employee),
      jsonb_build_object('account_id', public.money_account(v_school, p_method, p_bank), 'credit_paisa', p_amount)),
    'adv:' || p_idempotency_key, p_reason, v_no);
  insert into public.employee_advances (id, school_id, advance_no, employee_id, given_on, amount_paisa,
    monthly_recovery_paisa, start_bs_year, start_bs_month, method, bank_account_id, reference, reason,
    journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_employee, p_date, p_amount, p_monthly, v_start_year, v_start_month, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    nullif(btrim(coalesce(p_note, '')), ''), v_entry, p_idempotency_key, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'employee_advances', v_id::text,
          jsonb_build_object('advance_no', v_no, 'employee', v_emp.code, 'amount_paisa', p_amount,
            'monthly_recovery_paisa', p_monthly, 'start', v_start_year || '-' || v_start_month,
            'method', p_method, 'date', p_date), p_ip);
  return jsonb_build_object('id', v_id, 'advance_no', v_no, 'repeated', false);
end;
$$;

-- Pause one month's recovery (Owner, Accountant), reason required; audited.
create or replace function public.pause_advance_recovery(
  p_actor uuid, p_advance uuid, p_bs_year integer, p_bs_month integer, p_reason text, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_adv public.employee_advances;
  v_id uuid;
begin
  select * into v_adv from public.employee_advances where id = p_advance and school_id = v_school and status = 'posted';
  if v_adv.id is null then
    raise exception 'advance not found' using errcode = 'P0002';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  if p_bs_month not between 1 and 12 then
    raise exception 'choose a month' using errcode = '22023';
  end if;
  perform public.salary_month_open_check(v_school, p_bs_year, p_bs_month);
  if exists (select 1 from public.advance_pauses where advance_id = p_advance and bs_year = p_bs_year
             and bs_month = p_bs_month and status = 'active') then
    raise exception 'recovery for this month is already paused' using errcode = '23505';
  end if;
  insert into public.advance_pauses (school_id, advance_id, bs_year, bs_month, reason, created_by, updated_by)
  values (v_school, p_advance, p_bs_year, p_bs_month, btrim(p_reason), p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'pause', 'advance_pauses', v_id::text,
          jsonb_build_object('advance_no', v_adv.advance_no, 'month', p_bs_year || '-' || p_bs_month,
            'reason', btrim(p_reason)), p_ip);
  return v_id;
end;
$$;

create or replace function public.cancel_advance_pause(p_actor uuid, p_pause uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_pause public.advance_pauses;
begin
  select * into v_pause from public.advance_pauses where id = p_pause and school_id = v_school and status = 'active';
  if v_pause.id is null then
    raise exception 'pause not found' using errcode = 'P0002';
  end if;
  perform public.salary_month_open_check(v_school, v_pause.bs_year, v_pause.bs_month);
  update public.advance_pauses set status = 'cancelled', updated_by = p_actor where id = p_pause;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'cancel', 'advance_pauses', p_pause::text, jsonb_build_object('status', 'active'),
          jsonb_build_object('status', 'cancelled'), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- One-time items (Owner, Accountant)
-- ---------------------------------------------------------------------------
create or replace function public.salary_adjustment_save(
  p_actor uuid, p_employee uuid, p_bs_year integer, p_bs_month integer, p_kind text, p_amount bigint,
  p_reason text, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_emp public.employees;
  v_id uuid;
begin
  select * into v_emp from public.employees where id = p_employee and school_id = v_school and deleted_at is null;
  if v_emp.id is null then
    raise exception 'employee not found' using errcode = 'P0002';
  end if;
  if p_kind not in ('earning', 'deduction') then
    raise exception 'choose earning or deduction' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  if p_bs_month not between 1 and 12 or not exists (select 1 from public.bs_month_bounds(p_bs_year, p_bs_month::smallint)) then
    raise exception 'choose a month inside the supported calendar' using errcode = '22023';
  end if;
  perform public.salary_month_open_check(v_school, p_bs_year, p_bs_month);
  insert into public.salary_adjustments (school_id, employee_id, bs_year, bs_month, kind, amount_paisa, reason,
    created_by, updated_by)
  values (v_school, p_employee, p_bs_year, p_bs_month, p_kind, p_amount, btrim(p_reason), p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'salary_adjustments', v_id::text,
          jsonb_build_object('employee', v_emp.code, 'month', p_bs_year || '-' || p_bs_month, 'kind', p_kind,
            'amount_paisa', p_amount, 'reason', btrim(p_reason)), p_ip);
  return v_id;
end;
$$;

create or replace function public.salary_adjustment_cancel(
  p_actor uuid, p_id uuid, p_reason text, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_row public.salary_adjustments;
begin
  select * into v_row from public.salary_adjustments where id = p_id and school_id = v_school and status = 'active';
  if v_row.id is null then
    raise exception 'item not found' using errcode = 'P0002';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  perform public.salary_month_open_check(v_school, v_row.bs_year, v_row.bs_month);
  update public.salary_adjustments set status = 'cancelled', cancel_reason = btrim(p_reason), updated_by = p_actor
  where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'cancel', 'salary_adjustments', p_id::text, jsonb_build_object('status', 'active'),
          jsonb_build_object('status', 'cancelled', 'reason', btrim(p_reason)), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (office)
-- ---------------------------------------------------------------------------
create or replace function public.list_advances(
  p_employee uuid default null, p_open_only boolean default false, p_q text default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select a.id, a.advance_no, a.employee_id, e.code as employee_code, e.full_name as employee_name, a.given_on,
           a.amount_paisa, a.monthly_recovery_paisa, a.start_bs_year, a.start_bs_month, a.method,
           b.name as bank_name, a.reference, a.reason, a.status, a.journal_entry_id,
           public.advance_recovered(a.id) as recovered_paisa, public.advance_balance(a.id) as balance_paisa,
           coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'bs_year', p.bs_year, 'bs_month', p.bs_month,
                       'reason', p.reason) order by p.bs_year, p.bs_month)
                     from public.advance_pauses p where p.advance_id = a.id and p.status = 'active'), '[]'::jsonb) as pauses
    from public.employee_advances a
    join public.employees e on e.id = a.employee_id
    left join public.bank_accounts b on b.id = a.bank_account_id
    where a.school_id = public.auth_school_id()
      and (p_employee is null or a.employee_id = p_employee)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(a.advance_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(e.full_name) like '%' || lower(btrim(p_q)) || '%' or lower(e.code) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f where not p_open_only or (status = 'posted' and balance_paisa > 0)),
    'total_balance_paisa', (select coalesce(sum(balance_paisa), 0) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.given_on desc, x.advance_no desc)
      from (select * from f where not p_open_only or (status = 'posted' and balance_paisa > 0)
            order by given_on desc, advance_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_salary_adjustments(
  p_bs_year integer, p_bs_month integer, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select s.id, s.employee_id, e.code as employee_code, e.full_name as employee_name, s.bs_year, s.bs_month, s.kind,
           s.amount_paisa, s.reason, s.status, s.cancel_reason, s.created_at
    from public.salary_adjustments s join public.employees e on e.id = s.employee_id
    where s.school_id = public.auth_school_id() and s.bs_year = p_bs_year and s.bs_month = p_bs_month)
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'earnings_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'active' and kind = 'earning'),
    'deductions_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'active' and kind = 'deduction'),
    'locked', public.salary_month_locked(public.auth_school_id(), p_bs_year, p_bs_month),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) order by lower(x.employee_name), x.created_at)
      from (select * from f order by lower(employee_name), created_at
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Active employees for the salary pick lists (O/M/A; max 20). The T1.6 employee_lookup
-- is Owner/Manager only, for teacher mapping.
create or replace function public.salary_employee_lookup(p_q text default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then coalesce((
    select jsonb_agg(jsonb_build_object('value', x.id, 'label', x.full_name || ' (' || x.code || ')'))
    from (
      select e.id, e.full_name, e.code from public.employees e
      where e.school_id = public.auth_school_id() and e.deleted_at is null and e.status = 'active'
        and (nullif(btrim(coalesce(p_q, '')), '') is null
             or lower(e.full_name) like '%' || lower(btrim(p_q)) || '%'
             or lower(e.code) like '%' || lower(btrim(p_q)) || '%')
      order by lower(e.full_name) limit 20) x), '[]'::jsonb) end;
$$;

-- ---------------------------------------------------------------------------
-- Reversal hook: the earlier documents stay in on_entry_reversed_base(); salary
-- documents are handled here (runs and payments join in T2.10).
-- ---------------------------------------------------------------------------
alter function public.on_entry_reversed(public.journal_entries, uuid) rename to on_entry_reversed_base;

create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.on_entry_reversed_base(p_entry, p_actor);
  if p_entry.source_type = 'advance' then
    if public.advance_recovered(p_entry.source_id) > 0 then
      raise exception 'salary runs have recovered part of this advance; reverse those runs first' using errcode = '23514';
    end if;
    update public.employee_advances set status = 'reversed' where id = p_entry.source_id;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.on_entry_reversed_base(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.advance_recovered(uuid) from public, anon, authenticated;
revoke execute on function public.advance_balance(uuid) from public, anon, authenticated;
revoke execute on function public.salary_month_open_check(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.give_advance(uuid, uuid, date, bigint, bigint, integer, integer, text, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.pause_advance_recovery(uuid, uuid, integer, integer, text, text) from public, anon, authenticated;
revoke execute on function public.cancel_advance_pause(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.salary_adjustment_save(uuid, uuid, integer, integer, text, bigint, text, text)
  from public, anon, authenticated;
revoke execute on function public.salary_adjustment_cancel(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.salary_employee_lookup(text) from public, anon;
grant execute on function public.salary_employee_lookup(text) to authenticated;
revoke execute on function public.list_advances(uuid, boolean, text, integer, integer) from public, anon;
revoke execute on function public.list_salary_adjustments(integer, integer, integer, integer) from public, anon;
grant execute on function public.give_advance(uuid, uuid, date, bigint, bigint, integer, integer, text, uuid, text, text, text, text, text)
  to service_role;
grant execute on function public.pause_advance_recovery(uuid, uuid, integer, integer, text, text) to service_role;
grant execute on function public.cancel_advance_pause(uuid, uuid, text) to service_role;
grant execute on function public.salary_adjustment_save(uuid, uuid, integer, integer, text, bigint, text, text) to service_role;
grant execute on function public.salary_adjustment_cancel(uuid, uuid, text, text) to service_role;
grant execute on function public.list_advances(uuid, boolean, text, integer, integer) to authenticated;
grant execute on function public.list_salary_adjustments(integer, integer, integer, integer) to authenticated;
