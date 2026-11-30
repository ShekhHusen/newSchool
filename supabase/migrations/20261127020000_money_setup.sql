-- Money setup masters (T1.11 bank accounts part, T1.12; ARCHITECTURE §4.4-4.5, FIELDS
-- §20-26). Nothing here posts to the ledger: the journal tables and posting functions
-- come with T1.10 (Part B). What is here:
-- - accounts: chart of accounts with the system accounts of ARCHITECTURE §4.4, created
--   for every school (existing ones now, new ones by trigger). Bank accounts, income and
--   expense heads and fee heads each get their own ledger account automatically.
-- - bank_accounts, income_expense_heads, fee_heads, fee_structure_lines (class default
--   per head and BS month), student_fee_plan_lines (per-student amount), concessions.
-- - fee_plan_for(student, academic year, month): the effective plan used by the screen
--   and later by dues generation (T1.13): class default, student override, concession.
-- Rights (PRD §4): Owner and Accountant write; Manager views; Teacher nothing.
-- D-057 stays open: the refundable flag is stored, every fee head posts as income.

create type public.account_type as enum ('asset', 'liability', 'equity', 'income', 'expense');

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  code text not null check (code ~ '^[0-9][0-9-]{0,19}$'),
  name text not null check (length(btrim(name)) between 1 and 150),
  type public.account_type not null,
  parent_id uuid references public.accounts (id),
  is_system boolean not null default false,
  system_key text check (system_key is null or system_key ~ '^[a-z_]{1,40}$'),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index accounts_school_code_key on public.accounts (school_id, code);
create unique index accounts_school_system_key on public.accounts (school_id, system_key)
  where system_key is not null;
create index accounts_parent_idx on public.accounts (parent_id);
create index accounts_created_by_idx on public.accounts (created_by);
create index accounts_updated_by_idx on public.accounts (updated_by);
create trigger accounts_set_updated_at before update on public.accounts
  for each row execute function public.set_updated_at();

-- System accounts (ARCHITECTURE §4.4). Safe to call again.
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
    ('salary_payable', '2000', 'Salary Payable', 'liability'),
    ('statutory_payable', '2100', 'Statutory Payable', 'liability'),
    ('supplier_payable', '2200', 'Supplier Payable', 'liability'),
    ('founder_capital', '3000', 'Founder Capital', 'equity'),
    ('founder_drawings', '3100', 'Founder Drawings', 'equity'),
    ('opening_balance_equity', '3200', 'Opening Balance Equity', 'equity'),
    ('accumulated_surplus', '3300', 'Accumulated Surplus', 'equity'),
    ('fee_income', '4000', 'Fee Income', 'income'),
    ('sales_income', '4100', 'Sales Income', 'income'),
    ('other_income', '4200', 'Other Income', 'income'),
    ('late_fine_income', '4300', 'Late Fine Income', 'income'),
    ('salary_expense', '5000', 'Salary Expense', 'expense'),
    ('concessions_allowed', '5100', 'Concessions Allowed', 'expense'),
    ('fee_adjustments', '5200', 'Fee Adjustments', 'expense'),
    ('other_expense', '5300', 'Other Expense', 'expense'),
    ('cost_of_sales', '5400', 'Cost of Goods Sold', 'expense'),
    ('cash_difference', '5500', 'Cash Over / Short', 'expense')
  ) as a(key, code, name, type)
  on conflict do nothing;
end;
$$;

create or replace function public.schools_add_accounts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.ensure_system_accounts(new.id);
  return new;
end;
$$;
create trigger schools_add_accounts after insert on public.schools
  for each row execute function public.schools_add_accounts();
do $$ begin perform public.ensure_system_accounts(id) from public.schools; end $$;

-- The system account with this key (raises when missing).
create or replace function public.system_account(p_school uuid, p_key text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  select id into v_id from public.accounts where school_id = p_school and system_key = p_key;
  if v_id is null then
    raise exception 'system account % is missing', p_key using errcode = 'P0002';
  end if;
  return v_id;
end;
$$;

-- A new child account under a system account: code "<parent>-01", "-02", ...
create or replace function public.add_child_account(
  p_school uuid, p_actor uuid, p_parent_key text, p_name text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent public.accounts;
  v_next integer;
  v_id uuid;
begin
  select * into v_parent from public.accounts
  where school_id = p_school and system_key = p_parent_key for update;
  if v_parent.id is null then
    raise exception 'system account % is missing', p_parent_key using errcode = 'P0002';
  end if;
  select coalesce(max((substring(code from '-(\d+)$'))::integer), 0) + 1 into v_next
  from public.accounts where parent_id = v_parent.id;
  insert into public.accounts (school_id, code, name, type, parent_id, created_by, updated_by)
  values (p_school, v_parent.code || '-' || lpad(v_next::text, 2, '0'), btrim(p_name),
          v_parent.type, v_parent.id, p_actor, p_actor)
  returning id into v_id;
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Masters
-- ---------------------------------------------------------------------------
create table public.bank_accounts (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  bank_name text not null check (length(btrim(bank_name)) between 1 and 100),
  account_ref_masked text check (account_ref_masked is null or account_ref_masked ~ '^[*xX0-9 -]{0,30}$'),
  ledger_account_id uuid not null references public.accounts (id),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index bank_accounts_school_name_key on public.bank_accounts (school_id, lower(name));
create unique index bank_accounts_ledger_key on public.bank_accounts (ledger_account_id);
create index bank_accounts_created_by_idx on public.bank_accounts (created_by);
create index bank_accounts_updated_by_idx on public.bank_accounts (updated_by);

create table public.income_expense_heads (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  kind text not null check (kind in ('income', 'expense')),
  account_id uuid not null references public.accounts (id),
  head_group text check (head_group is null or length(head_group) <= 50),
  default_payment_method text check (default_payment_method is null
    or default_payment_method in ('cash', 'bank', 'cheque', 'ewallet')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index income_expense_heads_name_key on public.income_expense_heads (school_id, kind, lower(name));
create index income_expense_heads_account_idx on public.income_expense_heads (account_id);
create index income_expense_heads_created_by_idx on public.income_expense_heads (created_by);
create index income_expense_heads_updated_by_idx on public.income_expense_heads (updated_by);

create table public.fee_heads (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  income_account_id uuid not null references public.accounts (id),
  category text check (category is null or category in
    ('tuition', 'admission', 'exam', 'transport', 'hostel', 'computer', 'library', 'sports', 'other')),
  is_refundable boolean,
  default_frequency text check (default_frequency is null
    or default_frequency in ('monthly', 'yearly', 'one_time')),
  display_order smallint not null default 0 check (display_order between 0 and 999),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index fee_heads_school_name_key on public.fee_heads (school_id, lower(name));
create index fee_heads_account_idx on public.fee_heads (income_account_id);
create index fee_heads_created_by_idx on public.fee_heads (created_by);
create index fee_heads_updated_by_idx on public.fee_heads (updated_by);

-- Class default per head, per BS month (null = every month), per academic year.
create table public.fee_structure_lines (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  fee_head_id uuid not null references public.fee_heads (id),
  bs_month smallint check (bs_month is null or bs_month between 1 and 12),
  amount_paisa bigint not null check (amount_paisa between 0 and 100000000000),
  due_day smallint check (due_day is null or due_day between 1 and 32),
  applies_to text not null default 'all' check (applies_to in ('all', 'new', 'old')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  deleted_at timestamptz
);
create unique index fee_structure_lines_key on public.fee_structure_lines
  (academic_year_id, class_id, fee_head_id, coalesce(bs_month, 0), applies_to) where deleted_at is null;
create index fee_structure_lines_school_idx on public.fee_structure_lines (school_id, academic_year_id, class_id);
create index fee_structure_lines_class_idx on public.fee_structure_lines (class_id);
create index fee_structure_lines_head_idx on public.fee_structure_lines (fee_head_id);
create index fee_structure_lines_created_by_idx on public.fee_structure_lines (created_by);
create index fee_structure_lines_updated_by_idx on public.fee_structure_lines (updated_by);

-- Per-student amount for a head (null month = every month); replaces the class default.
create table public.student_fee_plan_lines (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  fee_head_id uuid not null references public.fee_heads (id),
  bs_month smallint check (bs_month is null or bs_month between 1 and 12),
  amount_paisa bigint not null check (amount_paisa between 0 and 100000000000),
  reason text not null check (length(btrim(reason)) between 3 and 300),
  valid_from date,
  valid_to date,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  deleted_at timestamptz,
  constraint student_fee_plan_lines_dates check (valid_to is null or valid_from is null or valid_to >= valid_from)
);
create unique index student_fee_plan_lines_key on public.student_fee_plan_lines
  (student_id, fee_head_id, coalesce(bs_month, 0)) where deleted_at is null;
create index student_fee_plan_lines_school_idx on public.student_fee_plan_lines (school_id);
create index student_fee_plan_lines_head_idx on public.student_fee_plan_lines (fee_head_id);
create index student_fee_plan_lines_created_by_idx on public.student_fee_plan_lines (created_by);
create index student_fee_plan_lines_updated_by_idx on public.student_fee_plan_lines (updated_by);

create table public.concessions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  concession_type text not null check (concession_type in ('discount', 'scholarship', 'sibling', 'staff_child')),
  fee_head_id uuid references public.fee_heads (id),
  value_kind text not null check (value_kind in ('fixed', 'percent')),
  amount_paisa bigint check (amount_paisa is null or amount_paisa between 1 and 100000000000),
  -- Percent in basis points: 1250 = 12.50 %.
  percent_bp integer check (percent_bp is null or percent_bp between 1 and 10000),
  valid_from date not null,
  valid_to date,
  reason text not null check (length(btrim(reason)) between 3 and 300),
  is_active boolean not null default true,
  approved_by text check (approved_by is null or length(approved_by) <= 100),
  sponsor_name text check (sponsor_name is null or length(sponsor_name) <= 200),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  deleted_at timestamptz,
  constraint concessions_value check (
    (value_kind = 'fixed' and amount_paisa is not null and percent_bp is null)
    or (value_kind = 'percent' and percent_bp is not null and amount_paisa is null)),
  constraint concessions_dates check (valid_to is null or valid_to >= valid_from)
);
create index concessions_student_idx on public.concessions (student_id) where deleted_at is null;
create index concessions_school_idx on public.concessions (school_id);
create index concessions_head_idx on public.concessions (fee_head_id);
create index concessions_created_by_idx on public.concessions (created_by);
create index concessions_updated_by_idx on public.concessions (updated_by);

create trigger bank_accounts_set_updated_at before update on public.bank_accounts
  for each row execute function public.set_updated_at();
create trigger income_expense_heads_set_updated_at before update on public.income_expense_heads
  for each row execute function public.set_updated_at();
create trigger fee_heads_set_updated_at before update on public.fee_heads
  for each row execute function public.set_updated_at();
create trigger fee_structure_lines_set_updated_at before update on public.fee_structure_lines
  for each row execute function public.set_updated_at();
create trigger student_fee_plan_lines_set_updated_at before update on public.student_fee_plan_lines
  for each row execute function public.set_updated_at();
create trigger concessions_set_updated_at before update on public.concessions
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- RLS: Owner, Manager, Accountant read their school; no direct writes.
-- ---------------------------------------------------------------------------
create or replace function public.is_office()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.has_role('owner') or public.has_role('manager') or public.has_role('accountant');
$$;

alter table public.accounts enable row level security;
alter table public.bank_accounts enable row level security;
alter table public.income_expense_heads enable row level security;
alter table public.fee_heads enable row level security;
alter table public.fee_structure_lines enable row level security;
alter table public.student_fee_plan_lines enable row level security;
alter table public.concessions enable row level security;
revoke all on public.accounts, public.bank_accounts, public.income_expense_heads, public.fee_heads,
  public.fee_structure_lines, public.student_fee_plan_lines, public.concessions from public, anon, authenticated;
grant select on public.accounts, public.bank_accounts, public.income_expense_heads, public.fee_heads,
  public.fee_structure_lines, public.student_fee_plan_lines, public.concessions to authenticated;
grant select, insert, update on public.accounts, public.bank_accounts, public.income_expense_heads,
  public.fee_heads, public.fee_structure_lines, public.student_fee_plan_lines, public.concessions to service_role;
create policy accounts_select on public.accounts for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy bank_accounts_select on public.bank_accounts for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy income_expense_heads_select on public.income_expense_heads for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy fee_heads_select on public.fee_heads for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy fee_structure_lines_select on public.fee_structure_lines for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy student_fee_plan_lines_select on public.student_fee_plan_lines for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy concessions_select on public.concessions for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Writes (Owner, Accountant), audited. One function for the six masters, like
-- academic_save: only the listed keys, references checked in the same school.
-- ---------------------------------------------------------------------------
create or replace function public.money_master_save(
  p_actor uuid,
  p_kind text,
  p_id uuid,
  p_values jsonb,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_allowed text[];
  v_key text;
  v_id uuid := p_id;
  v_before jsonb;
  v_after jsonb;
  v_merged jsonb;
begin
  v_allowed := case p_kind
    when 'bank_accounts' then array['name', 'bank_name', 'account_ref_masked', 'is_active']
    when 'income_expense_heads' then array['name', 'kind', 'head_group', 'default_payment_method', 'is_active']
    when 'fee_heads' then array['name', 'category', 'is_refundable', 'default_frequency', 'display_order', 'is_active']
    when 'fee_structure_lines' then array['academic_year_id', 'class_id', 'fee_head_id', 'bs_month',
      'amount_paisa', 'due_day', 'applies_to']
    when 'student_fee_plan_lines' then array['student_id', 'fee_head_id', 'bs_month', 'amount_paisa',
      'reason', 'valid_from', 'valid_to']
    when 'concessions' then array['student_id', 'concession_type', 'fee_head_id', 'value_kind',
      'amount_paisa', 'percent_bp', 'valid_from', 'valid_to', 'reason', 'is_active', 'approved_by',
      'sponsor_name']
  end;
  if v_allowed is null then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown field %', v_key using errcode = '22023';
    end if;
  end loop;
  -- A head's kind cannot change once it has its ledger account.
  if p_kind = 'income_expense_heads' and v_id is not null and p_values ? 'kind' then
    raise exception 'the kind of a head cannot be changed' using errcode = '23514';
  end if;
  if (p_values ->> 'fee_head_id' is not null and not exists (select 1 from public.fee_heads
        where id = (p_values ->> 'fee_head_id')::uuid and school_id = v_school))
     or (p_values ? 'class_id' and not exists (select 1 from public.classes
        where id = (p_values ->> 'class_id')::uuid and school_id = v_school))
     or (p_values ? 'academic_year_id' and not exists (select 1 from public.academic_years
        where id = (p_values ->> 'academic_year_id')::uuid and school_id = v_school))
     or (p_values ? 'student_id' and not exists (select 1 from public.students
        where id = (p_values ->> 'student_id')::uuid and school_id = v_school and deleted_at is null)) then
    raise exception 'a linked record was not found' using errcode = 'P0002';
  end if;

  if v_id is not null then
    execute format('select to_jsonb(t) from public.%I t where t.id = $1 and t.school_id = $2 %s',
                   p_kind, case when p_kind in ('fee_structure_lines', 'student_fee_plan_lines', 'concessions')
                                then 'and t.deleted_at is null' else '' end)
      into v_before using v_id, v_school;
    if v_before is null then
      raise exception 'record not found' using errcode = 'P0002';
    end if;
  end if;
  v_merged := coalesce(v_before, '{}'::jsonb) || p_values
    || jsonb_build_object('school_id', v_school, 'updated_by', p_actor);

  if v_id is null then
    -- Column defaults (jsonb_populate_record leaves missing keys null); keys a table
    -- does not have are ignored.
    v_merged := jsonb_build_object('is_active', true, 'display_order', 0, 'applies_to', 'all')
      || jsonb_strip_nulls(v_merged)
      || jsonb_build_object('id', gen_random_uuid(), 'created_by', p_actor,
                            'created_at', now(), 'updated_at', now());
    -- Each bank, head and fee head gets its own ledger account.
    if p_kind = 'bank_accounts' then
      v_merged := v_merged || jsonb_build_object('ledger_account_id',
        public.add_child_account(v_school, p_actor, 'bank', p_values ->> 'name'));
    elsif p_kind = 'income_expense_heads' then
      v_merged := v_merged || jsonb_build_object('account_id', public.add_child_account(v_school, p_actor,
        case when p_values ->> 'kind' = 'income' then 'other_income' else 'other_expense' end,
        p_values ->> 'name'));
    elsif p_kind = 'fee_heads' then
      v_merged := v_merged || jsonb_build_object('income_account_id',
        public.add_child_account(v_school, p_actor, 'fee_income', p_values ->> 'name'));
    end if;
    execute format(
      'insert into public.%1$I select * from jsonb_populate_record(null::public.%1$I, $1) returning id',
      p_kind) into v_id using v_merged;
  else
    execute format(
      'update public.%1$I t set (%2$s) = (select %2$s from jsonb_populate_record(null::public.%1$I, $1)) where t.id = $2',
      p_kind, array_to_string(v_allowed || array['updated_by'], ', '))
      using v_merged, v_id;
    -- A renamed bank, head or fee head renames its ledger account too.
    if p_values ? 'name' then
      update public.accounts a set name = btrim(p_values ->> 'name'), updated_by = p_actor
      where a.id = (v_before ->> case p_kind when 'bank_accounts' then 'ledger_account_id'
                                             when 'fee_heads' then 'income_account_id'
                                             when 'income_expense_heads' then 'account_id' end)::uuid;
    end if;
  end if;

  execute format('select to_jsonb(t) from public.%I t where t.id = $1', p_kind) into v_after using v_id;
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(v_allowed) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end,
            p_kind, v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- Removes a fee structure line, plan line or concession (soft delete; nothing posted).
-- Banks, heads and fee heads are switched off (is_active) instead.
create or replace function public.money_master_delete(p_actor uuid, p_kind text, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_row jsonb;
begin
  if p_kind not in ('fee_structure_lines', 'student_fee_plan_lines', 'concessions') then
    raise exception 'switch it off instead of deleting' using errcode = '23514';
  end if;
  execute format('update public.%I t set deleted_at = now(), updated_by = $3
                  where t.id = $1 and t.school_id = $2 and t.deleted_at is null returning to_jsonb(t)', p_kind)
    into v_row using p_id, v_school, p_actor;
  if v_row is null then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', p_kind, p_id::text,
          v_row - 'school_id' - 'created_by' - 'updated_by' - 'created_at' - 'updated_at' - 'deleted_at', p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- BS month lengths in the database (same table as src/lib/dates-bs-data.ts, D-060; a
-- test keeps them equal). Needed for month periods of dues and plans.
-- ---------------------------------------------------------------------------
alter table public.bs_years add column month_days smallint[]
  check (month_days is null or (array_length(month_days, 1) = 12));
update public.bs_years b set month_days = v.days::smallint[]
from (values
  (2000, '{30,32,31,32,31,30,30,30,29,30,29,31}'),
  (2001, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2002, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2003, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2004, '{30,32,31,32,31,30,30,30,29,30,29,31}'),
  (2005, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2006, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2007, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2008, '{31,31,31,32,31,31,29,30,30,29,29,31}'),
  (2009, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2010, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2011, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2012, '{31,31,31,32,31,31,29,30,30,29,30,30}'),
  (2013, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2014, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2015, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2016, '{31,31,31,32,31,31,29,30,30,29,30,30}'),
  (2017, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2018, '{31,32,31,32,31,30,30,29,30,29,30,30}'),
  (2019, '{31,32,31,32,31,30,30,30,29,30,29,31}'),
  (2020, '{31,31,31,32,31,31,30,29,30,29,30,30}'),
  (2021, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2022, '{31,32,31,32,31,30,30,30,29,29,30,30}'),
  (2023, '{31,32,31,32,31,30,30,30,29,30,29,31}'),
  (2024, '{31,31,31,32,31,31,30,29,30,29,30,30}'),
  (2025, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2026, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2027, '{30,32,31,32,31,30,30,30,29,30,29,31}'),
  (2028, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2029, '{31,31,32,31,32,30,30,29,30,29,30,30}'),
  (2030, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2031, '{30,32,31,32,31,30,30,30,29,30,29,31}'),
  (2032, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2033, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2034, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2035, '{30,32,31,32,31,31,29,30,30,29,29,31}'),
  (2036, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2037, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2038, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2039, '{31,31,31,32,31,31,29,30,30,29,30,30}'),
  (2040, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2041, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2042, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2043, '{31,31,31,32,31,31,29,30,30,29,30,30}'),
  (2044, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2045, '{31,32,31,32,31,30,30,29,30,29,30,30}'),
  (2046, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2047, '{31,31,31,32,31,31,30,29,30,29,30,30}'),
  (2048, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2049, '{31,32,31,32,31,30,30,30,29,29,30,30}'),
  (2050, '{31,32,31,32,31,30,30,30,29,30,29,31}'),
  (2051, '{31,31,31,32,31,31,30,29,30,29,30,30}'),
  (2052, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2053, '{31,32,31,32,31,30,30,30,29,29,30,30}'),
  (2054, '{31,32,31,32,31,30,30,30,29,30,29,31}'),
  (2055, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2056, '{31,31,32,31,32,30,30,29,30,29,30,30}'),
  (2057, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2058, '{30,32,31,32,31,30,30,30,29,30,29,31}'),
  (2059, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2060, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2061, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2062, '{30,32,31,32,31,31,29,30,29,30,29,31}'),
  (2063, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2064, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2065, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2066, '{31,31,31,32,31,31,29,30,30,29,29,31}'),
  (2067, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2068, '{31,31,32,32,31,30,30,29,30,29,30,30}'),
  (2069, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2070, '{31,31,31,32,31,31,29,30,30,29,30,30}'),
  (2071, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2072, '{31,32,31,32,31,30,30,29,30,29,30,30}'),
  (2073, '{31,32,31,32,31,30,30,30,29,29,30,31}'),
  (2074, '{31,31,31,32,31,31,30,29,30,29,30,30}'),
  (2075, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2076, '{31,32,31,32,31,30,30,30,29,29,30,30}'),
  (2077, '{31,32,31,32,31,30,30,30,29,30,29,31}'),
  (2078, '{31,31,31,32,31,31,30,29,30,29,30,30}'),
  (2079, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2080, '{31,32,31,32,31,30,30,30,29,29,30,30}'),
  (2081, '{31,32,31,32,31,30,30,30,29,30,29,31}'),
  (2082, '{31,31,32,31,31,31,30,29,30,29,30,30}'),
  (2083, '{31,31,32,31,31,31,30,29,30,29,30,30}')
) as v(bs_year, days)
where b.bs_year = v.bs_year;

-- Start and end (AD) of a BS month, or no row outside the calendar.
create or replace function public.bs_month_bounds(p_bs_year integer, p_month smallint)
returns table (start_date date, end_date date)
language sql
stable
security definer
set search_path = ''
as $$
  select b.start_date + coalesce((select sum(d) from unnest(b.month_days[1:p_month - 1]) d), 0)::integer,
         b.start_date + (select sum(d) from unnest(b.month_days[1:p_month]) d)::integer - 1
  from public.bs_years b
  where b.bs_year = p_bs_year and b.month_days is not null and p_month between 1 and 12;
$$;

-- ---------------------------------------------------------------------------
-- Effective fee plan of a student for one BS month (FR-10, FR-11)
-- ---------------------------------------------------------------------------
-- Per active fee head: the class default (a month line before the all-months line;
-- "new" / "old" lines by whether the student joined in this academic year), replaced
-- by the student's own plan line valid in the month. Concessions valid in the month:
-- percent ones per head (rounded half up); fixed ones on their head; fixed ones without
-- a head spread over the heads in display order up to what is left of each. A
-- concession never makes a head negative. Used by the plan screen and dues (T1.13).
create or replace function public.fee_plan_for(p_student uuid, p_academic_year uuid, p_month smallint)
returns table (
  fee_head_id uuid,
  fee_head_name text,
  display_order smallint,
  class_amount_paisa bigint,
  plan_amount_paisa bigint,
  amount_paisa bigint,
  concession_paisa bigint,
  net_paisa bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  with s as (select * from public.students where id = p_student),
  y as (
    select a.id, a.start_date, b.bs_year from public.academic_years a
    join public.bs_years b on b.start_date = a.start_date
    join s on s.school_id = a.school_id
    where a.id = p_academic_year),
  m as (select * from public.bs_month_bounds((select bs_year from y), p_month)),
  base as (
    select h.id as head_id, h.name as head_name, h.display_order as head_order,
           cls.amount as class_amount, pl.amount as plan_amount, coalesce(pl.amount, cls.amount) as amount
    from public.fee_heads h
    cross join s cross join y cross join m
    left join lateral (
      select l.amount_paisa as amount from public.fee_structure_lines l
      where l.academic_year_id = y.id and l.class_id = s.class_id and l.fee_head_id = h.id
        and l.deleted_at is null and (l.bs_month = p_month or l.bs_month is null)
        and (l.applies_to = 'all' or (l.applies_to = 'new') = (s.joined_on >= y.start_date))
      order by l.bs_month nulls last, (l.applies_to = 'all') limit 1) cls on true
    left join lateral (
      select p.amount_paisa as amount from public.student_fee_plan_lines p
      where p.student_id = s.id and p.fee_head_id = h.id and p.deleted_at is null
        and (p.bs_month = p_month or p.bs_month is null)
        and (p.valid_from is null or p.valid_from <= m.end_date)
        and (p.valid_to is null or p.valid_to >= m.start_date)
      order by p.bs_month nulls last limit 1) pl on true
    where h.school_id = s.school_id and h.is_active and coalesce(pl.amount, cls.amount) is not null),
  valid_c as (
    select c.* from public.concessions c cross join m
    where c.student_id = p_student and c.is_active and c.deleted_at is null
      and c.valid_from <= m.end_date and (c.valid_to is null or c.valid_to >= m.start_date)),
  pct as (
    select b.*, least(b.amount, coalesce((
      select sum((b.amount * c.percent_bp + 5000) / 10000) from valid_c c
      where c.value_kind = 'percent' and (c.fee_head_id is null or c.fee_head_id = b.head_id)), 0)) as pct_c
    from base b),
  head_fixed as (
    select p.*, least(p.amount - p.pct_c, coalesce((
      select sum(c.amount_paisa) from valid_c c
      where c.value_kind = 'fixed' and c.fee_head_id = p.head_id), 0)) as head_c
    from pct p),
  spread as (
    select h.*, h.amount - h.pct_c - h.head_c as room,
           coalesce(sum(h.amount - h.pct_c - h.head_c) over (
             order by h.head_order, h.head_name, h.head_id
             rows between unbounded preceding and 1 preceding), 0) as used_before,
           (select coalesce(sum(c.amount_paisa), 0) from valid_c c
            where c.value_kind = 'fixed' and c.fee_head_id is null) as pool
    from head_fixed h),
  final as (
    select sp.*, sp.pct_c + sp.head_c + greatest(0, least(sp.room, sp.pool - sp.used_before)) as total_c
    from spread sp)
  select f.head_id, f.head_name, f.head_order, f.class_amount, f.plan_amount, f.amount,
         f.total_c, f.amount - f.total_c
  from final f
  order by f.head_order, f.head_name;
$$;

-- The plan screen (O/M/A): the effective plan plus the student's own lines and concessions.
create or replace function public.student_fee_plan(p_student uuid, p_month smallint, p_on date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_year uuid;
begin
  if v_school is null or not public.is_office()
     or not exists (select 1 from public.students where id = p_student and school_id = v_school) then
    return null;
  end if;
  select a.id into v_year from public.academic_years a
  where a.school_id = v_school and coalesce(p_on, public.kathmandu_today()) between a.start_date and a.end_date;
  return jsonb_build_object(
    'academic_year_id', v_year,
    'month', p_month,
    'lines', coalesce((select jsonb_agg(to_jsonb(f)) from public.fee_plan_for(p_student, v_year, p_month) f), '[]'::jsonb),
    'plan_lines', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'fee_head_id', p.fee_head_id, 'fee_head_name', h.name,
        'bs_month', p.bs_month, 'amount_paisa', p.amount_paisa, 'reason', p.reason,
        'valid_from', p.valid_from, 'valid_to', p.valid_to) order by h.display_order, h.name, p.bs_month nulls first)
      from public.student_fee_plan_lines p join public.fee_heads h on h.id = p.fee_head_id
      where p.student_id = p_student and p.deleted_at is null), '[]'::jsonb),
    'concessions', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'concession_type', c.concession_type,
        'fee_head_id', c.fee_head_id, 'fee_head_name', h.name, 'value_kind', c.value_kind,
        'amount_paisa', c.amount_paisa, 'percent_bp', c.percent_bp, 'valid_from', c.valid_from,
        'valid_to', c.valid_to, 'reason', c.reason, 'is_active', c.is_active,
        'approved_by', c.approved_by, 'sponsor_name', c.sponsor_name) order by c.created_at)
      from public.concessions c left join public.fee_heads h on h.id = c.fee_head_id
      where c.student_id = p_student and c.deleted_at is null), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.ensure_system_accounts(uuid) from public, anon, authenticated;
revoke execute on function public.schools_add_accounts() from public, anon, authenticated, service_role;
revoke execute on function public.system_account(uuid, text) from public, anon, authenticated;
revoke execute on function public.add_child_account(uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.fee_plan_for(uuid, uuid, smallint) from public, anon, authenticated;
revoke execute on function public.bs_month_bounds(integer, smallint) from public, anon;
grant execute on function public.bs_month_bounds(integer, smallint) to authenticated, service_role;
grant execute on function public.ensure_system_accounts(uuid) to service_role;
grant execute on function public.system_account(uuid, text) to service_role;
grant execute on function public.fee_plan_for(uuid, uuid, smallint) to service_role;

revoke execute on function public.money_master_save(uuid, text, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.money_master_delete(uuid, text, uuid, text) from public, anon, authenticated;
grant execute on function public.money_master_save(uuid, text, uuid, jsonb, text) to service_role;
grant execute on function public.money_master_delete(uuid, text, uuid, text) to service_role;

revoke execute on function public.is_office() from public, anon;
revoke execute on function public.student_fee_plan(uuid, smallint, date) from public, anon;
grant execute on function public.is_office() to authenticated;
grant execute on function public.student_fee_plan(uuid, smallint, date) to authenticated;
