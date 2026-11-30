-- T1.17 Suppliers, purchases and supplier payments (PRD FR-31, D-040, D-051, D-053;
-- ARCHITECTURE §4.9, §5, §18; FIELDS Masters §29, Entries §5, §6, §14).
-- - suppliers: master (O/A write, M view), archived when used, deleted only when unused.
-- - purchases: bill date = posting date (a credit purchase posts on the bill date and
--   touches no cash or bank, so it is accepted on a closed day). Dr each line's account
--   (an expense head now; stock items arrive with T1.18) + Dr VAT Receivable (optional) /
--   Cr Supplier Payable (party = supplier). Discount spreads over the lines.
-- - supplier payments: against one or more purchases or on account (advance, allocated
--   later). Dr Supplier Payable (amount + TDS) / Cr Cash or Bank (amount) + Cr TDS Payable
--   (optional). A cash or bank payment on a closed day is refused (DAY_CLOSED).
-- - supplier openings: Opening Balances accepts party type supplier (positive = the school
--   owes the supplier) and later stock (T1.18).
-- - attachments (D-051): private bucket `attachments`, 2 MB, 3 files per record, PNG,
--   JPG or PDF; purchases and vouchers.
-- VAT and TDS are off until switched on in Settings (vat_enabled, tds_enabled).

-- ---------------------------------------------------------------------------
-- New system accounts: VAT Receivable and TDS Payable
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
do $$ begin perform public.ensure_system_accounts(id) from public.schools; end $$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.suppliers (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 150),
  phone text check (phone is null or length(phone) <= 20),
  address text check (address is null or length(address) <= 200),
  pan_vat_no text check (pan_vat_no is null or length(pan_vat_no) <= 30),
  contact_person text check (contact_person is null or length(contact_person) <= 100),
  email text check (email is null or length(email) <= 150),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index suppliers_school_name_key on public.suppliers (school_id, lower(btrim(name))) where deleted_at is null;
create index suppliers_created_by_idx on public.suppliers (created_by);
create index suppliers_updated_by_idx on public.suppliers (updated_by);
create trigger suppliers_set_updated_at before update on public.suppliers
  for each row execute function public.set_updated_at();

create table public.purchases (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  purchase_no text not null,
  supplier_id uuid not null references public.suppliers (id),
  bill_date date not null,
  supplier_bill_no text check (supplier_bill_no is null or length(supplier_bill_no) <= 50),
  subtotal_paisa bigint not null check (subtotal_paisa > 0),
  discount_paisa bigint not null default 0 check (discount_paisa >= 0),
  vat_paisa bigint not null default 0 check (vat_paisa >= 0),
  total_paisa bigint not null check (total_paisa > 0),
  narration text check (narration is null or length(narration) <= 300),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint purchases_total check (total_paisa = subtotal_paisa - discount_paisa + vat_paisa),
  constraint purchases_discount check (discount_paisa < subtotal_paisa)
);
create unique index purchases_idem_key on public.purchases (school_id, idempotency_key);
create unique index purchases_no_key on public.purchases (school_id, purchase_no);
create index purchases_school_date_idx on public.purchases (school_id, bill_date, purchase_no);
create index purchases_supplier_idx on public.purchases (supplier_id, bill_date);
create index purchases_entry_idx on public.purchases (journal_entry_id);
create index purchases_created_by_idx on public.purchases (created_by);

-- variant_id is filled by stock lines (T1.18 adds its foreign key); head lines carry
-- expense_head_id. net_paisa = amount less the line's share of the discount.
create table public.purchase_lines (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  purchase_id uuid not null references public.purchases (id),
  line_no smallint not null check (line_no between 1 and 100),
  description text not null check (length(btrim(description)) between 1 and 200),
  expense_head_id uuid references public.income_expense_heads (id),
  variant_id uuid,
  quantity integer not null check (quantity between 1 and 1000000),
  rate_paisa bigint not null check (rate_paisa >= 0),
  amount_paisa bigint not null check (amount_paisa >= 0),
  net_paisa bigint not null check (net_paisa >= 0),
  account_id uuid not null references public.accounts (id),
  constraint purchase_lines_amount check (amount_paisa = quantity * rate_paisa),
  constraint purchase_lines_target check ((expense_head_id is null) <> (variant_id is null))
);
create unique index purchase_lines_no_key on public.purchase_lines (purchase_id, line_no);
create index purchase_lines_head_idx on public.purchase_lines (expense_head_id);
create index purchase_lines_variant_idx on public.purchase_lines (variant_id);
create index purchase_lines_account_idx on public.purchase_lines (account_id);
create index purchase_lines_school_idx on public.purchase_lines (school_id);

create table public.supplier_payments (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  payment_no text not null,
  supplier_id uuid not null references public.suppliers (id),
  paid_on date not null,
  amount_paisa bigint not null check (amount_paisa > 0),
  tds_paisa bigint not null default 0 check (tds_paisa >= 0),
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet')),
  bank_account_id uuid references public.bank_accounts (id),
  reference text check (reference is null or length(reference) <= 100),
  narration text check (narration is null or length(narration) <= 300),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create unique index supplier_payments_idem_key on public.supplier_payments (school_id, idempotency_key);
create unique index supplier_payments_no_key on public.supplier_payments (school_id, payment_no);
create index supplier_payments_school_date_idx on public.supplier_payments (school_id, paid_on, payment_no);
create index supplier_payments_supplier_idx on public.supplier_payments (supplier_id, paid_on);
create index supplier_payments_bank_idx on public.supplier_payments (bank_account_id);
create index supplier_payments_entry_idx on public.supplier_payments (journal_entry_id);
create index supplier_payments_created_by_idx on public.supplier_payments (created_by);

create table public.supplier_payment_allocations (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  payment_id uuid not null references public.supplier_payments (id),
  purchase_id uuid not null references public.purchases (id),
  amount_paisa bigint not null check (amount_paisa > 0),
  reversed_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create index supplier_payment_allocations_payment_idx on public.supplier_payment_allocations (payment_id);
create index supplier_payment_allocations_purchase_idx on public.supplier_payment_allocations (purchase_id);
create index supplier_payment_allocations_school_idx on public.supplier_payment_allocations (school_id);
create index supplier_payment_allocations_created_by_idx on public.supplier_payment_allocations (created_by);

create table public.attachments (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  owner_type text not null check (owner_type in ('purchase', 'voucher')),
  owner_id uuid not null,
  path text not null check (length(path) between 10 and 300),
  file_name text not null check (length(btrim(file_name)) between 1 and 200),
  content_type text not null check (content_type in ('image/png', 'image/jpeg', 'application/pdf')),
  size_bytes integer not null check (size_bytes between 1 and 2097152),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  deleted_at timestamptz,
  deleted_by uuid references auth.users (id)
);
create unique index attachments_path_key on public.attachments (path);
create index attachments_owner_idx on public.attachments (owner_type, owner_id) where deleted_at is null;
create index attachments_school_idx on public.attachments (school_id);
create index attachments_created_by_idx on public.attachments (created_by);
create index attachments_deleted_by_idx on public.attachments (deleted_by);

-- Supplier and (T1.18) stock openings join the Opening Balances list.
alter table public.opening_balances drop constraint opening_balances_party_type_check;
alter table public.opening_balances add constraint opening_balances_party_type_check
  check (party_type in ('student', 'cash', 'bank', 'employee', 'supplier', 'stock'));

-- Private bucket (D-051). Skipped on a plain Postgres without Supabase Storage.
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('attachments', 'attachments', false, 2097152, array['image/png', 'image/jpeg', 'application/pdf'])
    on conflict (id) do nothing;
  end if;
end;
$$;

-- RLS: Owner, Manager, Accountant read (PRD §4 "Suppliers, purchases…: O ✅, M view,
-- A ✅"); writes only through the functions below.
alter table public.suppliers enable row level security;
alter table public.purchases enable row level security;
alter table public.purchase_lines enable row level security;
alter table public.supplier_payments enable row level security;
alter table public.supplier_payment_allocations enable row level security;
alter table public.attachments enable row level security;
revoke all on public.suppliers, public.purchases, public.purchase_lines, public.supplier_payments,
  public.supplier_payment_allocations, public.attachments from public, anon, authenticated;
grant select on public.suppliers, public.purchases, public.purchase_lines, public.supplier_payments,
  public.supplier_payment_allocations, public.attachments to authenticated;
grant select, insert, update on public.suppliers, public.purchases, public.purchase_lines, public.supplier_payments,
  public.supplier_payment_allocations, public.attachments to service_role;
create policy suppliers_select on public.suppliers for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy purchases_select on public.purchases for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy purchase_lines_select on public.purchase_lines for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy supplier_payments_select on public.supplier_payments for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy supplier_payment_allocations_select on public.supplier_payment_allocations for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy attachments_select on public.attachments for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()) and deleted_at is null);

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- A boolean setting in force today (defaults to false when never saved).
create or replace function public.setting_on(p_school uuid, p_key text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((public.effective_settings(p_school, public.kathmandu_today()) ->> p_key)::boolean, false);
$$;

-- Supplier balance from the ledger: credit - debit on Supplier Payable (what the school owes).
create or replace function public.supplier_ledger_balance(p_supplier uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(l.credit_paisa - l.debit_paisa), 0)
  from public.journal_lines l
  join public.accounts a on a.id = l.account_id and a.system_key = 'supplier_payable'
  where l.party_type = 'supplier' and l.party_id = p_supplier;
$$;

-- What is still unpaid on one purchase.
create or replace function public.purchase_remaining(p_purchase uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select p.total_paisa - coalesce((select sum(a.amount_paisa) from public.supplier_payment_allocations a
                                   where a.purchase_id = p.id and a.reversed_at is null), 0)
  from public.purchases p where p.id = p_purchase;
$$;

-- Unallocated (on account) part of one supplier payment (amount + TDS settle the payable).
create or replace function public.supplier_payment_free(p_payment uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select p.amount_paisa + p.tds_paisa - coalesce((select sum(a.amount_paisa) from public.supplier_payment_allocations a
                                                  where a.payment_id = p.id and a.reversed_at is null), 0)
  from public.supplier_payments p where p.id = p_payment;
$$;

-- The ledger account a purchase line debits. T1.17: an active expense head. T1.18
-- replaces this to accept stock item variants (Inventory).
create or replace function public.purchase_line_account(p_school uuid, p_line jsonb)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if nullif(p_line ->> 'variant_id', '') is not null then
    raise exception 'stock items come with Inventory (T1.18)' using errcode = '22023';
  end if;
  select account_id into v_id from public.income_expense_heads
  where id = nullif(p_line ->> 'head_id', '')::uuid and school_id = p_school and kind = 'expense' and is_active;
  if v_id is null then
    raise exception 'choose an active expense head for each line' using errcode = '22023';
  end if;
  return v_id;
end;
$$;

-- Applies allocations [{ purchase_id, amount_paisa }] of one payment. Each purchase must
-- belong to the payment's supplier, be posted and have that much left unpaid.
create or replace function public.supplier_allocate(p_payment uuid, p_allocations jsonb, p_actor uuid)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay public.supplier_payments;
  v_alloc record;
  v_free bigint;
  v_purchase public.purchases;
  v_total bigint := 0;
begin
  select * into v_pay from public.supplier_payments where id = p_payment for update;
  v_free := public.supplier_payment_free(p_payment);
  if p_allocations is null or jsonb_typeof(p_allocations) <> 'array' then
    return 0;
  end if;
  for v_alloc in select (x ->> 'purchase_id')::uuid as purchase_id, (x ->> 'amount_paisa')::bigint as amount
                 from jsonb_array_elements(p_allocations) x loop
    continue when coalesce(v_alloc.amount, 0) = 0;
    if v_alloc.amount < 0 then
      raise exception 'an allocation must be above zero' using errcode = '22023';
    end if;
    select * into v_purchase from public.purchases
    where id = v_alloc.purchase_id and school_id = v_pay.school_id for update;
    if v_purchase.id is null or v_purchase.supplier_id <> v_pay.supplier_id then
      raise exception 'that purchase is not from this supplier' using errcode = '22023';
    end if;
    if v_purchase.status <> 'posted' then
      raise exception 'purchase % is reversed', v_purchase.purchase_no using errcode = '23514';
    end if;
    if v_alloc.amount > public.purchase_remaining(v_purchase.id) then
      raise exception 'purchase % has only % paisa left to pay', v_purchase.purchase_no,
        public.purchase_remaining(v_purchase.id) using errcode = '23514';
    end if;
    if v_alloc.amount > v_free - v_total then
      raise exception 'the allocations are more than the payment' using errcode = '23514';
    end if;
    insert into public.supplier_payment_allocations (school_id, payment_id, purchase_id, amount_paisa, created_by)
    values (v_pay.school_id, p_payment, v_purchase.id, v_alloc.amount, p_actor);
    v_total := v_total + v_alloc.amount;
  end loop;
  return v_total;
end;
$$;

-- ---------------------------------------------------------------------------
-- Supplier master (O/A)
-- ---------------------------------------------------------------------------
create or replace function public.supplier_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_allowed constant text[] := array['name', 'phone', 'address', 'pan_vat_no', 'contact_person', 'email'];
  v_key text;
  v_before jsonb;
  v_id uuid := p_id;
  t text;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown supplier field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is null or (p_values ? 'name') then
    if length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
      raise exception 'the supplier name is required' using errcode = '22023';
    end if;
  end if;
  if exists (select 1 from public.suppliers where school_id = v_school and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'a supplier with this name already exists' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.suppliers (school_id, name, phone, address, pan_vat_no, contact_person, email, created_by, updated_by)
    values (v_school, btrim(p_values ->> 'name'), nullif(btrim(coalesce(p_values ->> 'phone', '')), ''),
      nullif(btrim(coalesce(p_values ->> 'address', '')), ''), nullif(btrim(coalesce(p_values ->> 'pan_vat_no', '')), ''),
      nullif(btrim(coalesce(p_values ->> 'contact_person', '')), ''), nullif(btrim(coalesce(p_values ->> 'email', '')), ''),
      p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'suppliers', v_id::text, p_values, p_ip);
    return v_id;
  end if;
  select to_jsonb(s) into v_before from public.suppliers s where id = v_id and school_id = v_school and deleted_at is null for update;
  if v_before is null then
    raise exception 'supplier not found' using errcode = 'P0002';
  end if;
  foreach t in array v_allowed loop
    continue when not (p_values ? t);
    execute format('update public.suppliers set %I = $1, updated_by = $2 where id = $3', t)
      using case when t = 'name' then btrim(p_values ->> t) else nullif(btrim(coalesce(p_values ->> t, '')), '') end,
            p_actor, v_id;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'suppliers', v_id::text,
          (select jsonb_object_agg(k, v_before -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

-- Archive / restore (a used supplier is archived, never deleted).
create or replace function public.supplier_set_active(p_actor uuid, p_id uuid, p_active boolean, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
begin
  update public.suppliers set is_active = p_active, updated_by = p_actor
  where id = p_id and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'supplier not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_active then 'restore' else 'archive' end, 'suppliers', p_id::text,
          jsonb_build_object('is_active', not p_active), jsonb_build_object('is_active', p_active), p_ip);
end;
$$;

-- Delete (soft) only while the supplier was never used; otherwise archive.
create or replace function public.supplier_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
begin
  if exists (select 1 from public.purchases where supplier_id = p_id)
     or exists (select 1 from public.supplier_payments where supplier_id = p_id)
     or exists (select 1 from public.opening_balances where party_type = 'supplier' and party_id = p_id) then
    raise exception 'IN_USE: this supplier has entries; archive it instead' using errcode = 'P0001';
  end if;
  update public.suppliers set deleted_at = now(), updated_by = p_actor
  where id = p_id and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'supplier not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'delete', 'suppliers', p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Purchase (bill) — p_lines: [{ description, quantity, rate_paisa, head_id | variant_id }]
-- ---------------------------------------------------------------------------
create or replace function public.post_purchase(
  p_actor uuid, p_supplier uuid, p_bill_date date, p_supplier_bill_no text, p_lines jsonb,
  p_discount bigint, p_vat bigint, p_narration text, p_idempotency_key text,
  p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.purchases;
  v_supplier public.suppliers;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
  v_line jsonb;
  v_i integer := 0;
  v_subtotal bigint := 0;
  v_discount bigint := coalesce(p_discount, 0);
  v_vat bigint := coalesce(p_vat, 0);
  v_left bigint;
  v_jl jsonb;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.purchases where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'purchase_no', v_existing.purchase_no, 'repeated', true);
  end if;
  select * into v_supplier from public.suppliers
  where id = p_supplier and school_id = v_school and deleted_at is null and is_active;
  if v_supplier.id is null then
    raise exception 'choose an active supplier' using errcode = '22023';
  end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 100 then
    raise exception 'a purchase needs 1 to 100 lines' using errcode = '22023';
  end if;
  if v_discount < 0 or v_vat < 0 then
    raise exception 'discount and VAT cannot be below zero' using errcode = '22023';
  end if;
  if v_vat > 0 and not public.setting_on(v_school, 'vat_enabled') then
    raise exception 'VAT is switched off in Settings' using errcode = '22023';
  end if;

  -- Lines into a temp work table: account, amount, share of the discount.
  if to_regclass('pg_temp.t_pl') is null then
    create temp table t_pl (
      line_no smallint, description text, head_id uuid, variant_id uuid, quantity integer,
      rate_paisa bigint, amount_paisa bigint, net_paisa bigint, account_id uuid) on commit drop;
  end if;
  delete from pg_temp.t_pl;
  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_i := v_i + 1;
    if coalesce((v_line ->> 'quantity')::integer, 0) < 1 or coalesce((v_line ->> 'rate_paisa')::bigint, -1) < 0 then
      raise exception 'line %: quantity at least 1 and a rate', v_i using errcode = '22023';
    end if;
    insert into pg_temp.t_pl values (v_i, coalesce(nullif(btrim(v_line ->> 'description'), ''), 'Line ' || v_i),
      nullif(v_line ->> 'head_id', '')::uuid, nullif(v_line ->> 'variant_id', '')::uuid,
      (v_line ->> 'quantity')::integer, (v_line ->> 'rate_paisa')::bigint,
      (v_line ->> 'quantity')::integer * (v_line ->> 'rate_paisa')::bigint, 0,
      public.purchase_line_account(v_school, v_line));
  end loop;
  select sum(amount_paisa) into v_subtotal from pg_temp.t_pl;
  if v_subtotal <= 0 then
    raise exception 'the purchase total must be above zero' using errcode = '22023';
  end if;
  if v_discount >= v_subtotal then
    raise exception 'the discount must be less than the lines total' using errcode = '22023';
  end if;
  -- Discount spread by amount (rounded down), the leftover paisa one by one, largest first.
  update pg_temp.t_pl set net_paisa = amount_paisa - (v_discount * amount_paisa / v_subtotal);
  v_left := v_discount - (v_subtotal - (select sum(net_paisa) from pg_temp.t_pl));
  while v_left > 0 loop
    update pg_temp.t_pl set net_paisa = net_paisa - 1
    where line_no = (select line_no from pg_temp.t_pl where net_paisa > 0 order by amount_paisa desc, line_no limit 1);
    v_left := v_left - 1;
  end loop;

  select jsonb_agg(jsonb_build_object('account_id', account_id, 'debit_paisa', s) order by account_id) into v_jl
  from (select account_id, sum(net_paisa) as s from pg_temp.t_pl group by account_id having sum(net_paisa) > 0) x;
  if v_vat > 0 then
    v_jl := v_jl || jsonb_build_array(jsonb_build_object('account_id', public.system_account(v_school, 'vat_receivable'),
      'debit_paisa', v_vat));
  end if;
  v_jl := v_jl || jsonb_build_array(jsonb_build_object('account_id', public.system_account(v_school, 'supplier_payable'),
    'credit_paisa', v_subtotal - v_discount + v_vat, 'party_type', 'supplier', 'party_id', p_supplier));

  v_no := public.next_document_no(v_school, 'purchase', p_bill_date);
  v_entry := public.post_journal(v_school, p_actor, p_bill_date,
    'Purchase ' || v_no || ' · ' || v_supplier.name || coalesce(' · bill ' || nullif(btrim(coalesce(p_supplier_bill_no, '')), ''), ''),
    'purchase', v_id, v_jl, 'pu:' || p_idempotency_key, p_reason, v_no);
  insert into public.purchases (id, school_id, purchase_no, supplier_id, bill_date, supplier_bill_no, subtotal_paisa,
    discount_paisa, vat_paisa, total_paisa, narration, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_supplier, p_bill_date, nullif(btrim(coalesce(p_supplier_bill_no, '')), ''), v_subtotal,
    v_discount, v_vat, v_subtotal - v_discount + v_vat, nullif(btrim(coalesce(p_narration, '')), ''), v_entry,
    p_idempotency_key, p_actor);
  insert into public.purchase_lines (school_id, purchase_id, line_no, description, expense_head_id, variant_id, quantity,
    rate_paisa, amount_paisa, net_paisa, account_id)
  select v_school, v_id, line_no, description, case when variant_id is null then head_id end, variant_id, quantity,
         rate_paisa, amount_paisa, net_paisa, account_id
  from pg_temp.t_pl order by line_no;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'purchases', v_id::text,
          jsonb_build_object('purchase_no', v_no, 'supplier', v_supplier.name, 'bill_date', p_bill_date,
                             'supplier_bill_no', p_supplier_bill_no, 'subtotal_paisa', v_subtotal,
                             'discount_paisa', v_discount, 'vat_paisa', v_vat, 'lines', p_lines), p_ip);
  return jsonb_build_object('id', v_id, 'purchase_no', v_no, 'total_paisa', v_subtotal - v_discount + v_vat, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Supplier payment — against purchases (p_allocations) or on account (D-053)
-- ---------------------------------------------------------------------------
create or replace function public.post_supplier_payment(
  p_actor uuid, p_supplier uuid, p_date date, p_amount bigint, p_tds bigint, p_method text, p_bank uuid,
  p_reference text, p_narration text, p_allocations jsonb, p_idempotency_key text,
  p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.supplier_payments;
  v_supplier public.suppliers;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
  v_tds bigint := coalesce(p_tds, 0);
  v_lines jsonb;
  v_allocated bigint;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.supplier_payments where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'payment_no', v_existing.payment_no, 'repeated', true);
  end if;
  select * into v_supplier from public.suppliers where id = p_supplier and school_id = v_school and deleted_at is null;
  if v_supplier.id is null then
    raise exception 'choose a supplier' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount paid' using errcode = '22023';
  end if;
  if v_tds < 0 then
    raise exception 'TDS cannot be below zero' using errcode = '22023';
  end if;
  if v_tds > 0 and not public.setting_on(v_school, 'tds_enabled') then
    raise exception 'TDS is switched off in Settings' using errcode = '22023';
  end if;
  v_lines := jsonb_build_array(
    jsonb_build_object('account_id', public.system_account(v_school, 'supplier_payable'), 'debit_paisa', p_amount + v_tds,
                       'party_type', 'supplier', 'party_id', p_supplier),
    jsonb_build_object('account_id', public.money_account(v_school, p_method, p_bank), 'credit_paisa', p_amount));
  if v_tds > 0 then
    v_lines := v_lines || jsonb_build_array(jsonb_build_object('account_id', public.system_account(v_school, 'tds_payable'),
      'credit_paisa', v_tds, 'memo', 'TDS · ' || v_supplier.name));
  end if;
  v_no := public.next_document_no(v_school, 'supplier_payment', p_date);
  v_entry := public.post_journal(v_school, p_actor, p_date, 'Supplier payment ' || v_no || ' · ' || v_supplier.name,
    'supplier_payment', v_id, v_lines, 'sp:' || p_idempotency_key, p_reason, v_no);
  insert into public.supplier_payments (id, school_id, payment_no, supplier_id, paid_on, amount_paisa, tds_paisa, method,
    bank_account_id, reference, narration, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_supplier, p_date, p_amount, v_tds, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    nullif(btrim(coalesce(p_narration, '')), ''), v_entry, p_idempotency_key, p_actor);
  v_allocated := public.supplier_allocate(v_id, p_allocations, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'supplier_payments', v_id::text,
          jsonb_build_object('payment_no', v_no, 'supplier', v_supplier.name, 'amount_paisa', p_amount, 'tds_paisa', v_tds,
                             'method', p_method, 'date', p_date, 'allocations', p_allocations), p_ip);
  return jsonb_build_object('id', v_id, 'payment_no', v_no, 'allocated_paisa', v_allocated,
                            'on_account_paisa', p_amount + v_tds - v_allocated, 'repeated', false);
end;
$$;

-- Allocates the on-account part of an earlier payment to purchases (no ledger effect).
create or replace function public.allocate_supplier_payment(
  p_actor uuid, p_payment uuid, p_allocations jsonb, p_ip text default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_pay public.supplier_payments;
  v_done bigint;
begin
  select * into v_pay from public.supplier_payments where id = p_payment and school_id = v_school;
  if v_pay.id is null then
    raise exception 'payment not found' using errcode = 'P0002';
  end if;
  if v_pay.status <> 'posted' then
    raise exception 'this payment is reversed' using errcode = '23514';
  end if;
  v_done := public.supplier_allocate(p_payment, p_allocations, p_actor);
  if v_done = 0 then
    raise exception 'give at least one allocation' using errcode = '22023';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'allocate', 'supplier_payments', p_payment::text,
          jsonb_build_object('allocations', p_allocations, 'allocated_paisa', v_done), p_ip);
  return v_done;
end;
$$;

-- ---------------------------------------------------------------------------
-- Opening balances: supplier added (positive = the school owes the supplier).
-- ---------------------------------------------------------------------------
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
  v_debit boolean;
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
    when 'supplier' then
      select public.system_account(v_school, 'supplier_payable'), 'Opening · ' || s.name
      into v_account, v_label from public.suppliers s where s.id = p_party_id and s.school_id = v_school and s.deleted_at is null;
      v_party_type := 'supplier';
    when 'cash' then
      v_account := public.system_account(v_school, 'cash');
      v_label := 'Opening cash in hand';
    when 'bank' then
      select b.ledger_account_id, 'Opening · ' || b.name into v_account, v_label
      from public.bank_accounts b where b.id = p_party_id and b.school_id = v_school;
    else
      raise exception 'stock openings are entered per item and size (Inventory)' using errcode = '22023';
  end case;
  if v_account is null then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  -- Assets: positive is a debit. Supplier Payable (liability): positive is a credit.
  v_debit := (p_amount > 0) <> (p_party_type = 'supplier');
  v_entry := public.post_journal(v_school, p_actor, p_as_of, v_label, 'opening', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', v_account, case when v_debit then 'debit_paisa' else 'credit_paisa' end, v_abs,
                         'party_type', v_party_type, 'party_id', case when v_party_type is not null then p_party_id end),
      jsonb_build_object('account_id', public.system_account(v_school, 'opening_balance_equity'),
                         case when v_debit then 'credit_paisa' else 'debit_paisa' end, v_abs)),
    case when p_idempotency_key is not null then 'open:' || p_idempotency_key end, 'Opening balance');
  insert into public.opening_balances (id, school_id, party_type, party_id, as_of, amount_paisa, old_ledger_name,
    old_ledger_no, journal_entry_id, created_by)
  values (v_id, v_school, p_party_type, case when p_party_type = 'cash' then null else p_party_id end, p_as_of, p_amount,
    nullif(btrim(coalesce(p_old_ledger_name, '')), ''), nullif(btrim(coalesce(p_old_ledger_no, '')), ''), v_entry, p_actor);
  if p_party_type = 'student' and p_amount > 0 then
    insert into public.dues (school_id, student_id, kind, label, period_start, due_date, amount_paisa,
      journal_entry_id, created_by)
    values (v_school, p_party_id, 'opening', 'Opening balance' || coalesce(' (' || nullif(btrim(coalesce(p_old_ledger_name, '')), '') || ')', ''),
      p_as_of, p_as_of, p_amount, v_entry, p_actor);
  elsif p_party_type = 'student' then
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

create or replace function public.list_openings(p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select o.*, coalesce(s.student_no || ' ' || s.full_name, e.code || ' ' || e.full_name, b.name, sp.name,
                         case when o.party_type = 'cash' then 'Cash in hand' else 'Stock' end) as party_name,
           je.entry_no
    from public.opening_balances o
    left join public.students s on o.party_type = 'student' and s.id = o.party_id
    left join public.employees e on o.party_type = 'employee' and e.id = o.party_id
    left join public.bank_accounts b on o.party_type = 'bank' and b.id = o.party_id
    left join public.suppliers sp on o.party_type = 'supplier' and sp.id = o.party_id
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

-- ---------------------------------------------------------------------------
-- Attachments (D-051): O/A add and remove; O/M/A read through RLS.
-- ---------------------------------------------------------------------------
create or replace function public.attachment_add(
  p_actor uuid, p_owner_type text, p_owner_id uuid, p_path text, p_file_name text,
  p_content_type text, p_size integer, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_id uuid;
begin
  if p_owner_type = 'purchase' then
    perform 1 from public.purchases where id = p_owner_id and school_id = v_school;
  elsif p_owner_type = 'voucher' then
    perform 1 from public.vouchers where id = p_owner_id and school_id = v_school;
  else
    raise exception 'attachments are for purchases and vouchers' using errcode = '22023';
  end if;
  if not found then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  if p_path is null or p_path not like v_school::text || '/' || p_owner_type || '/%' then
    raise exception 'the file is not in this school''s folder' using errcode = '22023';
  end if;
  if (select count(*) from public.attachments where owner_type = p_owner_type and owner_id = p_owner_id
      and deleted_at is null) >= 3 then
    raise exception 'at most 3 files per record' using errcode = '23514';
  end if;
  insert into public.attachments (school_id, owner_type, owner_id, path, file_name, content_type, size_bytes, created_by)
  values (v_school, p_owner_type, p_owner_id, p_path, btrim(p_file_name), p_content_type, p_size, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'attachments', v_id::text,
          jsonb_build_object('owner_type', p_owner_type, 'owner_id', p_owner_id, 'file_name', p_file_name,
                             'size_bytes', p_size), p_ip);
  return v_id;
end;
$$;

create or replace function public.attachment_remove(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_name text;
begin
  update public.attachments set deleted_at = now(), deleted_by = p_actor
  where id = p_id and school_id = v_school and deleted_at is null
  returning file_name into v_name;
  if v_name is null then
    raise exception 'file not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', 'attachments', p_id::text, jsonb_build_object('file_name', v_name), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reversal hooks: earlier documents plus purchases and supplier payments. Reversing a
-- purchase or a payment releases its allocations (the payment is on account again).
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
  elsif p_entry.source_type = 'journal_receipt' then
    update public.journal_receipts set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'voucher' then
    update public.vouchers set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'purchase' then
    update public.purchases set status = 'reversed' where id = p_entry.source_id;
    update public.supplier_payment_allocations set reversed_at = now()
    where purchase_id = p_entry.source_id and reversed_at is null;
  elsif p_entry.source_type = 'supplier_payment' then
    update public.supplier_payments set status = 'reversed' where id = p_entry.source_id;
    update public.supplier_payment_allocations set reversed_at = now()
    where payment_id = p_entry.source_id and reversed_at is null;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M/A), paged; totals over the whole filter (D-047).
-- ---------------------------------------------------------------------------
create or replace function public.list_suppliers(
  p_q text default null, p_include_archived boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select s.* from public.suppliers s
    where s.school_id = public.auth_school_id() and s.deleted_at is null and (p_include_archived or s.is_active)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(s.name) like '%' || lower(btrim(p_q)) || '%'
           or coalesce(s.phone, '') like '%' || btrim(p_q) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_payable_paisa', (select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from public.journal_lines l
       join public.accounts a on a.id = l.account_id and a.system_key = 'supplier_payable'
       where l.school_id = public.auth_school_id()),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' order by lower(x.name))
      from (select f.*, public.supplier_ledger_balance(f.id) as balance_paisa,
                   (exists (select 1 from public.purchases p where p.supplier_id = f.id)
                    or exists (select 1 from public.supplier_payments p where p.supplier_id = f.id)
                    or exists (select 1 from public.opening_balances o where o.party_type = 'supplier' and o.party_id = f.id)) as used
            from f order by lower(f.name) offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_purchases(
  p_from date, p_to date, p_q text default null, p_supplier uuid default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select p.*, s.name as supplier_name, public.purchase_remaining(p.id) as remaining_paisa,
           (select count(*) from public.attachments a where a.owner_type = 'purchase' and a.owner_id = p.id
            and a.deleted_at is null) as attachments
    from public.purchases p join public.suppliers s on s.id = p.supplier_id
    where p.school_id = public.auth_school_id() and p.bill_date between p_from and p_to
      and (p_supplier is null or p.supplier_id = p_supplier)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(p.purchase_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(s.name) like '%' || lower(btrim(p_q)) || '%'
           or lower(coalesce(p.supplier_bill_no, '')) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(total_paisa), 0) from f where status = 'posted'),
    'vat_paisa', (select coalesce(sum(vat_paisa), 0) from f where status = 'posted'),
    'discount_paisa', (select coalesce(sum(discount_paisa), 0) from f where status = 'posted'),
    'unpaid_paisa', (select coalesce(sum(remaining_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' - 'amount_paisa'
        || jsonb_build_object('amount_paisa', x.total_paisa) order by x.bill_date desc, x.purchase_no desc)
      from (select * from f order by bill_date desc, purchase_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.get_purchase(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then (
    select to_jsonb(p) - 'school_id' - 'idempotency_key'
      || jsonb_build_object('supplier_name', s.name, 'remaining_paisa', public.purchase_remaining(p.id),
        'lines', coalesce((select jsonb_agg(jsonb_build_object('line_no', l.line_no, 'description', l.description,
            'quantity', l.quantity, 'rate_paisa', l.rate_paisa, 'amount_paisa', l.amount_paisa, 'net_paisa', l.net_paisa,
            'head_name', h.name, 'variant_id', l.variant_id) order by l.line_no)
          from public.purchase_lines l left join public.income_expense_heads h on h.id = l.expense_head_id
          where l.purchase_id = p.id), '[]'::jsonb),
        'payments', coalesce((select jsonb_agg(jsonb_build_object('payment_no', sp.payment_no, 'paid_on', sp.paid_on,
            'amount_paisa', a.amount_paisa) order by sp.paid_on, sp.payment_no)
          from public.supplier_payment_allocations a join public.supplier_payments sp on sp.id = a.payment_id
          where a.purchase_id = p.id and a.reversed_at is null), '[]'::jsonb))
    from public.purchases p join public.suppliers s on s.id = p.supplier_id
    where p.id = p_id and p.school_id = public.auth_school_id()) end;
$$;

create or replace function public.list_supplier_payments(
  p_from date, p_to date, p_q text default null, p_supplier uuid default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select p.*, s.name as supplier_name, b.name as bank_name,
           case when p.status = 'posted' then public.supplier_payment_free(p.id) else 0 end as on_account_paisa
    from public.supplier_payments p join public.suppliers s on s.id = p.supplier_id
    left join public.bank_accounts b on b.id = p.bank_account_id
    where p.school_id = public.auth_school_id() and p.paid_on between p_from and p_to
      and (p_supplier is null or p.supplier_id = p_supplier)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(p.payment_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(s.name) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
    'tds_paisa', (select coalesce(sum(tds_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' order by x.paid_on desc, x.payment_no desc)
      from (select * from f order by paid_on desc, payment_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- A supplier's unpaid purchases (oldest first) and on-account payments, for allocation.
create or replace function public.supplier_open_items(p_supplier uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() and exists (
      select 1 from public.suppliers where id = p_supplier and school_id = public.auth_school_id()) then jsonb_build_object(
    'balance_paisa', public.supplier_ledger_balance(p_supplier),
    'purchases', coalesce((select jsonb_agg(x order by x ->> 'bill_date', x ->> 'purchase_no') from (
        select jsonb_build_object('id', p.id, 'purchase_no', p.purchase_no, 'bill_date', p.bill_date,
          'supplier_bill_no', p.supplier_bill_no, 'total_paisa', p.total_paisa,
          'remaining_paisa', public.purchase_remaining(p.id)) as x
        from public.purchases p where p.supplier_id = p_supplier and p.status = 'posted'
          and public.purchase_remaining(p.id) > 0
        order by p.bill_date, p.purchase_no limit 100) y), '[]'::jsonb),
    'payments', coalesce((select jsonb_agg(x order by x ->> 'paid_on', x ->> 'payment_no') from (
        select jsonb_build_object('id', p.id, 'payment_no', p.payment_no, 'paid_on', p.paid_on,
          'free_paisa', public.supplier_payment_free(p.id)) as x
        from public.supplier_payments p where p.supplier_id = p_supplier and p.status = 'posted'
          and public.supplier_payment_free(p.id) > 0
        order by p.paid_on, p.payment_no limit 100) y), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Day Book (PRD §8 section 5): purchases and supplier payments filled in; sales stay
-- empty until T1.18.
-- ---------------------------------------------------------------------------
create or replace function public.day_book(p_date date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sch as (select public.auth_school_id() as id),
  sr as (
    select p.receipt_no, p.status, p.method, b.name as bank_name, p.amount_paisa, p.discount_paisa,
           s.id as student_id, s.student_no, s.full_name, c.name as class_name, x.name as section_name
    from public.payments p join sch on sch.id = p.school_id
    join public.students s on s.id = p.student_id join public.classes c on c.id = s.class_id
    left join public.sections x on x.id = s.section_id
    left join public.bank_accounts b on b.id = p.bank_account_id
    where p.paid_on = p_date and p.receipt_no not like 'OPENING-%'),
  jr as (
    select r.receipt_no, r.status, r.method, b.name as bank_name, r.amount_paisa, r.received_from, h.name as head_name, r.narration
    from public.journal_receipts r join sch on sch.id = r.school_id
    join public.income_expense_heads h on h.id = r.income_head_id
    left join public.bank_accounts b on b.id = r.bank_account_id
    where r.received_on = p_date),
  pv as (
    select v.voucher_no, v.status, v.kind, v.method, b.name as bank_name, v.amount_paisa, v.paid_to, h.name as head_name, v.narration
    from public.vouchers v join sch on sch.id = v.school_id
    join public.income_expense_heads h on h.id = v.head_id
    left join public.bank_accounts b on b.id = v.bank_account_id
    where v.voucher_date = p_date),
  spay as (
    select p.payment_no, p.status, p.method, b.name as bank_name, p.amount_paisa, p.tds_paisa, s.name as supplier_name
    from public.supplier_payments p join sch on sch.id = p.school_id
    join public.suppliers s on s.id = p.supplier_id
    left join public.bank_accounts b on b.id = p.bank_account_id
    where p.paid_on = p_date),
  pu as (
    select p.purchase_no, p.status, p.supplier_bill_no, s.name as supplier_name, p.total_paisa as amount_paisa, p.vat_paisa
    from public.purchases p join sch on sch.id = p.school_id
    join public.suppliers s on s.id = p.supplier_id
    where p.bill_date = p_date),
  rev as (
    select e.entry_no, e.document_no, e.narration, e.touches_cash_bank,
           (select sum(l.debit_paisa) from public.journal_lines l where l.entry_id = e.id) as amount_paisa
    from public.journal_entries e join sch on sch.id = e.school_id
    where e.entry_date = p_date and e.source_type = 'reversal'),
  closes as (
    select d.*, pr.full_name as closed_by_name from public.day_closes d join sch on sch.id = d.school_id
    left join public.profiles pr on pr.user_id = d.closed_by
    where d.close_date = p_date and d.reopened_at is null)
  select case when public.is_office() then jsonb_build_object(
    'date', p_date,
    'school', (select jsonb_build_object('name', s.name, 'address', s.address) from public.schools s join sch on sch.id = s.id),
    'student_receipts', jsonb_build_object(
      'students', (select count(distinct student_id) from sr where status = 'posted'),
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from sr where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(sr) - 'student_id' order by receipt_no) from sr), '[]'::jsonb)),
    'journal_receipts', jsonb_build_object(
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from jr where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(jr) order by receipt_no) from jr), '[]'::jsonb)),
    'vouchers', jsonb_build_object(
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from pv where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(pv) order by voucher_no) from pv), '[]'::jsonb)),
    'supplier_payments', jsonb_build_object(
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from spay where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(spay) order by payment_no) from spay), '[]'::jsonb)),
    'sales', jsonb_build_object('total_paisa', 0, 'rows', '[]'::jsonb),
    'purchases', jsonb_build_object(
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from pu where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(pu) order by purchase_no) from pu), '[]'::jsonb)),
    'reversals', coalesce((select jsonb_agg(to_jsonb(rev) order by entry_no) from rev), '[]'::jsonb),
    'position', public.cash_bank_position((select id from sch), p_date),
    'close', (select to_jsonb(c) - 'school_id' - 'idempotency_key' from closes c limit 1)) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.setting_on(uuid, text) from public, anon, authenticated;
revoke execute on function public.supplier_ledger_balance(uuid) from public, anon, authenticated;
revoke execute on function public.purchase_remaining(uuid) from public, anon, authenticated;
revoke execute on function public.supplier_payment_free(uuid) from public, anon, authenticated;
revoke execute on function public.purchase_line_account(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.supplier_allocate(uuid, jsonb, uuid) from public, anon, authenticated;
revoke execute on function public.supplier_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.supplier_set_active(uuid, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.supplier_delete(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.post_purchase(uuid, uuid, date, text, jsonb, bigint, bigint, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.post_supplier_payment(uuid, uuid, date, bigint, bigint, text, uuid, text, text, jsonb, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.allocate_supplier_payment(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.post_opening_balance(uuid, text, uuid, date, bigint, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.attachment_add(uuid, text, uuid, text, text, text, integer, text) from public, anon, authenticated;
revoke execute on function public.attachment_remove(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.ensure_system_accounts(uuid) from public, anon, authenticated;
grant execute on function public.supplier_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.supplier_set_active(uuid, uuid, boolean, text) to service_role;
grant execute on function public.supplier_delete(uuid, uuid, text) to service_role;
grant execute on function public.post_purchase(uuid, uuid, date, text, jsonb, bigint, bigint, text, text, text, text) to service_role;
grant execute on function public.post_supplier_payment(uuid, uuid, date, bigint, bigint, text, uuid, text, text, jsonb, text, text, text)
  to service_role;
grant execute on function public.allocate_supplier_payment(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.post_opening_balance(uuid, text, uuid, date, bigint, text, text, text, text) to service_role;
grant execute on function public.attachment_add(uuid, text, uuid, text, text, text, integer, text) to service_role;
grant execute on function public.attachment_remove(uuid, uuid, text) to service_role;

revoke execute on function public.list_suppliers(text, boolean, integer, integer) from public, anon;
revoke execute on function public.list_purchases(date, date, text, uuid, integer, integer) from public, anon;
revoke execute on function public.get_purchase(uuid) from public, anon;
revoke execute on function public.list_supplier_payments(date, date, text, uuid, integer, integer) from public, anon;
revoke execute on function public.supplier_open_items(uuid) from public, anon;
revoke execute on function public.list_openings(integer, integer) from public, anon;
revoke execute on function public.day_book(date) from public, anon;
grant execute on function public.list_suppliers(text, boolean, integer, integer) to authenticated;
grant execute on function public.list_purchases(date, date, text, uuid, integer, integer) to authenticated;
grant execute on function public.get_purchase(uuid) to authenticated;
grant execute on function public.list_supplier_payments(date, date, text, uuid, integer, integer) to authenticated;
grant execute on function public.supplier_open_items(uuid) to authenticated;
grant execute on function public.list_openings(integer, integer) to authenticated;
grant execute on function public.day_book(date) to authenticated;
