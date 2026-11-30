-- T1.18 Inventory and sales (PRD FR-30 to FR-34, §6.2; ARCHITECTURE §4.9, §5; FIELDS
-- Masters §30, §31, Entries §7, §8, §14).
-- - items (books, t-shirt, tie, belt, jacket…) with a category and optional size
--   variants; an item without sizes has one variant "Standard". Prices and reorder level
--   are per variant. Archived when used; deleted (soft) only when never used.
-- - Stock per variant: quantity and value (moving average cost). It never goes below
--   zero (check + NEGATIVE_STOCK refusal). Every change is a stock_movements row linked
--   to its journal entry, so the Inventory account always equals the stock value.
-- - Purchases may now carry stock lines (Dr Inventory, stock in at the net line cost).
-- - Sale: Dr Student Receivable (on account: added to the student's dues) or Cash/Bank
--   / Cr Sales Income; cost Dr Cost of Goods Sold / Cr Inventory at average cost.
-- - Stock adjustment (in or out, reason required): Dr/Cr Inventory against Stock
--   Adjustments (5600, new system account). Opening stock: Dr Inventory / Cr Opening
--   Balance Equity, listed with the other openings (party type stock).
-- - Reversal of any entry with stock movements moves the same quantity and value back.
--   A reversed sale on account voids its due; money already allocated to it becomes an
--   advance again.

-- ---------------------------------------------------------------------------
-- New system account: Stock Adjustments (expense; a credit balance is a stock gain)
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
create table public.items (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 150),
  category text not null check (length(btrim(category)) between 1 and 60),
  has_variants boolean not null default false,
  item_code text check (item_code is null or length(item_code) <= 30),
  unit text check (unit is null or length(unit) <= 20),
  description text check (description is null or length(description) <= 300),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index items_school_name_key on public.items (school_id, lower(btrim(name))) where deleted_at is null;
create index items_school_category_idx on public.items (school_id, category);
create index items_created_by_idx on public.items (created_by);
create index items_updated_by_idx on public.items (updated_by);
create trigger items_set_updated_at before update on public.items
  for each row execute function public.set_updated_at();

create table public.item_variants (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  item_id uuid not null references public.items (id),
  label text not null check (length(btrim(label)) between 1 and 40),
  purchase_price_paisa bigint not null default 0 check (purchase_price_paisa >= 0),
  sale_price_paisa bigint not null default 0 check (sale_price_paisa >= 0),
  reorder_level integer not null default 0 check (reorder_level between 0 and 1000000),
  stock_qty integer not null default 0 check (stock_qty >= 0),
  stock_value_paisa bigint not null default 0 check (stock_value_paisa >= 0),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint item_variants_value_zero check (stock_qty > 0 or stock_value_paisa = 0)
);
create unique index item_variants_label_key on public.item_variants (item_id, lower(btrim(label))) where deleted_at is null;
create index item_variants_school_idx on public.item_variants (school_id);
create index item_variants_created_by_idx on public.item_variants (created_by);
create index item_variants_updated_by_idx on public.item_variants (updated_by);
create trigger item_variants_set_updated_at before update on public.item_variants
  for each row execute function public.set_updated_at();

alter table public.purchase_lines add constraint purchase_lines_variant_fkey
  foreign key (variant_id) references public.item_variants (id);

create table public.stock_movements (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  variant_id uuid not null references public.item_variants (id),
  movement_date date not null,
  kind text not null check (kind in ('opening', 'purchase', 'sale', 'adjust_in', 'adjust_out', 'reversal')),
  quantity integer not null check (quantity <> 0),
  value_paisa bigint not null,
  qty_after integer not null check (qty_after >= 0),
  ref_type text not null check (ref_type ~ '^[a-z_]{1,40}$'),
  ref_id uuid,
  reason text check (reason is null or length(reason) <= 300),
  journal_entry_id uuid not null references public.journal_entries (id),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint stock_movements_sign check ((quantity > 0 and value_paisa >= 0) or (quantity < 0 and value_paisa <= 0))
);
create index stock_movements_variant_idx on public.stock_movements (variant_id, movement_date, id);
create index stock_movements_entry_idx on public.stock_movements (journal_entry_id);
create index stock_movements_school_date_idx on public.stock_movements (school_id, movement_date, id);
create index stock_movements_ref_idx on public.stock_movements (ref_type, ref_id);
create index stock_movements_created_by_idx on public.stock_movements (created_by);

create table public.sales (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  sale_no text not null,
  sale_date date not null,
  buyer_kind text not null check (buyer_kind in ('student', 'other')),
  student_id uuid references public.students (id),
  buyer_name text not null check (length(btrim(buyer_name)) between 1 and 200),
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet', 'on_account')),
  bank_account_id uuid references public.bank_accounts (id),
  subtotal_paisa bigint not null check (subtotal_paisa > 0),
  discount_paisa bigint not null default 0 check (discount_paisa >= 0),
  total_paisa bigint not null check (total_paisa > 0),
  cost_paisa bigint not null default 0 check (cost_paisa >= 0),
  remarks text check (remarks is null or length(remarks) <= 300),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  due_id uuid references public.dues (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint sales_total check (total_paisa = subtotal_paisa - discount_paisa),
  constraint sales_student check ((buyer_kind = 'student') = (student_id is not null)),
  constraint sales_on_account check (method <> 'on_account' or buyer_kind = 'student')
);
create unique index sales_idem_key on public.sales (school_id, idempotency_key);
create unique index sales_no_key on public.sales (school_id, sale_no);
create index sales_school_date_idx on public.sales (school_id, sale_date, sale_no);
create index sales_student_idx on public.sales (student_id);
create index sales_bank_idx on public.sales (bank_account_id);
create index sales_entry_idx on public.sales (journal_entry_id);
create index sales_due_idx on public.sales (due_id);
create index sales_created_by_idx on public.sales (created_by);

create table public.sale_lines (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  sale_id uuid not null references public.sales (id),
  line_no smallint not null check (line_no between 1 and 100),
  variant_id uuid not null references public.item_variants (id),
  description text not null,
  quantity integer not null check (quantity between 1 and 1000000),
  rate_paisa bigint not null check (rate_paisa >= 0),
  amount_paisa bigint not null check (amount_paisa >= 0),
  cost_paisa bigint not null default 0 check (cost_paisa >= 0),
  constraint sale_lines_amount check (amount_paisa = quantity * rate_paisa)
);
create unique index sale_lines_no_key on public.sale_lines (sale_id, line_no);
create index sale_lines_variant_idx on public.sale_lines (variant_id);
create index sale_lines_school_idx on public.sale_lines (school_id);

alter table public.items enable row level security;
alter table public.item_variants enable row level security;
alter table public.stock_movements enable row level security;
alter table public.sales enable row level security;
alter table public.sale_lines enable row level security;
revoke all on public.items, public.item_variants, public.stock_movements, public.sales, public.sale_lines
  from public, anon, authenticated;
grant select on public.items, public.item_variants, public.stock_movements, public.sales, public.sale_lines
  to authenticated;
grant select, insert, update on public.items, public.item_variants, public.stock_movements, public.sales,
  public.sale_lines to service_role;
create policy items_select on public.items for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy item_variants_select on public.item_variants for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy stock_movements_select on public.stock_movements for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy sales_select on public.sales for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy sale_lines_select on public.sale_lines for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Stock engine
-- ---------------------------------------------------------------------------
-- Moves stock of one variant: p_qty > 0 in (at p_value), p_qty < 0 out (at p_value when
-- given, else at the moving average cost). Returns the value moved (signed). Refuses
-- NEGATIVE_STOCK when there is not enough.
create or replace function public.apply_stock(
  p_variant uuid, p_qty integer, p_value bigint, p_kind text, p_date date, p_ref_type text,
  p_ref_id uuid, p_entry uuid, p_actor uuid, p_reason text default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.item_variants;
  v_name text;
  v_value bigint;
begin
  select * into v from public.item_variants where id = p_variant for update;
  if v.id is null then
    raise exception 'item not found' using errcode = 'P0002';
  end if;
  if p_qty = 0 then
    return 0;
  end if;
  if p_qty < 0 then
    if v.stock_qty + p_qty < 0 then
      select i.name || case when i.has_variants then ' (' || v.label || ')' else '' end into v_name
      from public.items i where i.id = v.item_id;
      raise exception 'NEGATIVE_STOCK: only % of % in stock', v.stock_qty, v_name using errcode = 'P0001';
    end if;
    v_value := case when p_value is not null then -abs(p_value)
                    when v.stock_qty + p_qty = 0 then -v.stock_value_paisa
                    else -((v.stock_value_paisa * (-p_qty) * 2 + v.stock_qty) / (v.stock_qty * 2)) end;
    if v.stock_value_paisa + v_value < 0 or (v.stock_qty + p_qty = 0 and v.stock_value_paisa + v_value <> 0) then
      raise exception 'NEGATIVE_STOCK: the stock of this item changed since; post a stock adjustment instead'
        using errcode = 'P0001';
    end if;
  else
    v_value := abs(coalesce(p_value, 0));
  end if;
  update public.item_variants set stock_qty = stock_qty + p_qty, stock_value_paisa = stock_value_paisa + v_value
  where id = p_variant;
  insert into public.stock_movements (school_id, variant_id, movement_date, kind, quantity, value_paisa, qty_after,
    ref_type, ref_id, reason, journal_entry_id, created_by)
  values (v.school_id, p_variant, p_date, p_kind, p_qty, v_value, v.stock_qty + p_qty, p_ref_type, p_ref_id,
    nullif(btrim(coalesce(p_reason, '')), ''), p_entry, p_actor);
  return v_value;
end;
$$;

-- An active variant of an active item in the school, or an error.
create or replace function public.active_variant(p_school uuid, p_variant uuid)
returns public.item_variants
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.item_variants;
begin
  select v2.* into v from public.item_variants v2 join public.items i on i.id = v2.item_id
  where v2.id = p_variant and v2.school_id = p_school and v2.is_active and v2.deleted_at is null
    and i.is_active and i.deleted_at is null;
  if v.id is null then
    raise exception 'choose an active item for each line' using errcode = '22023';
  end if;
  return v;
end;
$$;

create or replace function public.variant_name(p_variant uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select i.name || case when i.has_variants then ' (' || v.label || ')' else '' end
  from public.item_variants v join public.items i on i.id = v.item_id where v.id = p_variant;
$$;

-- Purchase lines: an expense head (T1.17) or a stock item variant (Inventory).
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
    perform public.active_variant(p_school, (p_line ->> 'variant_id')::uuid);
    return public.system_account(p_school, 'inventory');
  end if;
  select account_id into v_id from public.income_expense_heads
  where id = nullif(p_line ->> 'head_id', '')::uuid and school_id = p_school and kind = 'expense' and is_active;
  if v_id is null then
    raise exception 'choose an active expense head or an item for each line' using errcode = '22023';
  end if;
  return v_id;
end;
$$;

-- Stock in for each stock line of a purchase, at its net cost (after the discount share).
create or replace function public.purchase_lines_stock_in()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_purchase public.purchases;
begin
  select * into v_purchase from public.purchases where id = new.purchase_id;
  perform public.apply_stock(new.variant_id, new.quantity, new.net_paisa, 'purchase', v_purchase.bill_date,
    'purchase', v_purchase.id, v_purchase.journal_entry_id, v_purchase.created_by);
  return null;
end;
$$;
create trigger purchase_lines_stock_in after insert on public.purchase_lines
  for each row when (new.variant_id is not null) execute function public.purchase_lines_stock_in();

-- ---------------------------------------------------------------------------
-- Items and variants (O/A write)
-- ---------------------------------------------------------------------------
create or replace function public.item_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_allowed constant text[] := array['name', 'category', 'has_variants', 'item_code', 'unit', 'description',
    'purchase_price_paisa', 'sale_price_paisa', 'reorder_level'];
  v_key text;
  v_before public.items;
  v_id uuid := p_id;
  t text;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown item field %', v_key using errcode = '22023';
    end if;
  end loop;
  if (v_id is null or p_values ? 'name') and length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
    raise exception 'the item name is required' using errcode = '22023';
  end if;
  if (v_id is null or p_values ? 'category') and length(btrim(coalesce(p_values ->> 'category', ''))) = 0 then
    raise exception 'the category is required' using errcode = '22023';
  end if;
  if p_values ? 'name' and exists (select 1 from public.items where school_id = v_school and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'an item with this name already exists' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.items (school_id, name, category, has_variants, item_code, unit, description, created_by, updated_by)
    values (v_school, btrim(p_values ->> 'name'), btrim(p_values ->> 'category'),
      coalesce((p_values ->> 'has_variants')::boolean, false),
      nullif(btrim(coalesce(p_values ->> 'item_code', '')), ''), nullif(btrim(coalesce(p_values ->> 'unit', '')), ''),
      nullif(btrim(coalesce(p_values ->> 'description', '')), ''), p_actor, p_actor)
    returning id into v_id;
    -- Without sizes the item has one variant "Standard" that holds its prices and stock.
    if not coalesce((p_values ->> 'has_variants')::boolean, false) then
      insert into public.item_variants (school_id, item_id, label, purchase_price_paisa, sale_price_paisa,
        reorder_level, created_by, updated_by)
      values (v_school, v_id, 'Standard', coalesce((p_values ->> 'purchase_price_paisa')::bigint, 0),
        coalesce((p_values ->> 'sale_price_paisa')::bigint, 0), coalesce((p_values ->> 'reorder_level')::integer, 0),
        p_actor, p_actor);
    end if;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'items', v_id::text, p_values, p_ip);
    return v_id;
  end if;
  select * into v_before from public.items where id = v_id and school_id = v_school and deleted_at is null for update;
  if v_before.id is null then
    raise exception 'item not found' using errcode = 'P0002';
  end if;
  if p_values ? 'has_variants' and not (p_values ->> 'has_variants')::boolean and v_before.has_variants
     and (select count(*) from public.item_variants where item_id = v_id and deleted_at is null) > 1 then
    raise exception 'this item has several sizes; archive the extra sizes first' using errcode = '23514';
  end if;
  foreach t in array array['name', 'category', 'item_code', 'unit', 'description'] loop
    continue when not (p_values ? t);
    execute format('update public.items set %I = $1, updated_by = $2 where id = $3', t)
      using case when t in ('name', 'category') then btrim(p_values ->> t) else nullif(btrim(coalesce(p_values ->> t, '')), '') end,
            p_actor, v_id;
  end loop;
  if p_values ? 'has_variants' then
    update public.items set has_variants = (p_values ->> 'has_variants')::boolean, updated_by = p_actor where id = v_id;
    if not (p_values ->> 'has_variants')::boolean
       and not exists (select 1 from public.item_variants where item_id = v_id and deleted_at is null) then
      insert into public.item_variants (school_id, item_id, label, created_by, updated_by)
      values (v_school, v_id, 'Standard', p_actor, p_actor);
    end if;
  end if;
  -- Prices of an item without sizes live on its one variant.
  if not coalesce((p_values ->> 'has_variants')::boolean, v_before.has_variants)
     and (p_values ?| array['purchase_price_paisa', 'sale_price_paisa', 'reorder_level']) then
    update public.item_variants set
      purchase_price_paisa = coalesce((p_values ->> 'purchase_price_paisa')::bigint, purchase_price_paisa),
      sale_price_paisa = coalesce((p_values ->> 'sale_price_paisa')::bigint, sale_price_paisa),
      reorder_level = coalesce((p_values ->> 'reorder_level')::integer, reorder_level),
      updated_by = p_actor
    where item_id = v_id and deleted_at is null;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'items', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_before) -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

create or replace function public.variant_save(
  p_actor uuid, p_id uuid, p_item uuid, p_values jsonb, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_item public.items;
  v_before public.item_variants;
  v_id uuid := p_id;
  v_key text;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (array['label', 'purchase_price_paisa', 'sale_price_paisa', 'reorder_level'])) then
      raise exception 'unknown size field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is not null then
    select * into v_before from public.item_variants where id = v_id and school_id = v_school and deleted_at is null for update;
    if v_before.id is null then
      raise exception 'size not found' using errcode = 'P0002';
    end if;
  end if;
  select * into v_item from public.items where id = coalesce(v_before.item_id, p_item) and school_id = v_school
    and deleted_at is null;
  if v_item.id is null then
    raise exception 'item not found' using errcode = 'P0002';
  end if;
  if v_id is null and not v_item.has_variants then
    raise exception 'this item has no sizes; switch on "Has size variants" first' using errcode = '23514';
  end if;
  if (v_id is null or p_values ? 'label') and length(btrim(coalesce(p_values ->> 'label', ''))) = 0 then
    raise exception 'give the size label' using errcode = '22023';
  end if;
  if p_values ? 'label' and exists (select 1 from public.item_variants where item_id = v_item.id and deleted_at is null
             and lower(btrim(label)) = lower(btrim(p_values ->> 'label')) and id is distinct from v_id) then
    raise exception 'this size already exists for the item' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.item_variants (school_id, item_id, label, purchase_price_paisa, sale_price_paisa, reorder_level,
      created_by, updated_by)
    values (v_school, v_item.id, btrim(p_values ->> 'label'), coalesce((p_values ->> 'purchase_price_paisa')::bigint, 0),
      coalesce((p_values ->> 'sale_price_paisa')::bigint, 0), coalesce((p_values ->> 'reorder_level')::integer, 0),
      p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'item_variants', v_id::text, p_values || jsonb_build_object('item', v_item.name), p_ip);
    return v_id;
  end if;
  update public.item_variants set
    label = coalesce(btrim(p_values ->> 'label'), label),
    purchase_price_paisa = coalesce((p_values ->> 'purchase_price_paisa')::bigint, purchase_price_paisa),
    sale_price_paisa = coalesce((p_values ->> 'sale_price_paisa')::bigint, sale_price_paisa),
    reorder_level = coalesce((p_values ->> 'reorder_level')::integer, reorder_level),
    updated_by = p_actor
  where id = v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'item_variants', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_before) -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

-- Used = any stock movement, purchase line or sale line.
create or replace function public.variant_used(p_variant uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.stock_movements where variant_id = p_variant)
      or exists (select 1 from public.purchase_lines where variant_id = p_variant)
      or exists (select 1 from public.sale_lines where variant_id = p_variant);
$$;

-- Archive / restore an item or one size; delete (soft) only when never used (FR-34).
create or replace function public.item_set_active(
  p_actor uuid, p_kind text, p_id uuid, p_active boolean, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
begin
  if p_kind = 'item' then
    update public.items set is_active = p_active, updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
  elsif p_kind = 'variant' then
    update public.item_variants set is_active = p_active, updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  if not found then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_active then 'restore' else 'archive' end,
          case when p_kind = 'item' then 'items' else 'item_variants' end, p_id::text,
          jsonb_build_object('is_active', not p_active), jsonb_build_object('is_active', p_active), p_ip);
end;
$$;

create or replace function public.item_delete(p_actor uuid, p_kind text, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
begin
  if p_kind = 'item' then
    if exists (select 1 from public.item_variants v where v.item_id = p_id and public.variant_used(v.id)) then
      raise exception 'IN_USE: this item was used in purchases, sales or stock; archive it instead' using errcode = 'P0001';
    end if;
    update public.items set deleted_at = now(), updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
    if not found then
      raise exception 'record not found' using errcode = 'P0002';
    end if;
    update public.item_variants set deleted_at = now(), updated_by = p_actor where item_id = p_id and deleted_at is null;
  elsif p_kind = 'variant' then
    if public.variant_used(p_id) then
      raise exception 'IN_USE: this size was used in purchases, sales or stock; archive it instead' using errcode = 'P0001';
    end if;
    update public.item_variants set deleted_at = now(), updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
    if not found then
      raise exception 'record not found' using errcode = 'P0002';
    end if;
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'delete', case when p_kind = 'item' then 'items' else 'item_variants' end, p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Opening stock and adjustments (O/A); no cash or bank, so closed days accept them.
-- ---------------------------------------------------------------------------
create or replace function public.post_stock_opening(
  p_actor uuid, p_variant uuid, p_as_of date, p_qty integer, p_rate bigint,
  p_idempotency_key text default null, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v public.item_variants;
  v_id uuid := gen_random_uuid();
  v_value bigint;
  v_entry uuid;
begin
  if p_idempotency_key is not null then
    select o.id into v_id from public.opening_balances o join public.journal_entries e on e.id = o.journal_entry_id
    where e.school_id = v_school and e.idempotency_key = 'stockopen:' || p_idempotency_key;
    if v_id is not null then
      return v_id;
    end if;
    v_id := gen_random_uuid();
  end if;
  v := public.active_variant(v_school, p_variant);
  if coalesce(p_qty, 0) < 1 or coalesce(p_rate, -1) < 0 then
    raise exception 'enter a quantity of at least 1 and a rate' using errcode = '22023';
  end if;
  if exists (select 1 from public.opening_balances where school_id = v_school and party_type = 'stock'
             and party_id = p_variant and status = 'posted') then
    raise exception 'opening stock is already posted for this item; reverse it first to change it' using errcode = '23514';
  end if;
  v_value := p_qty::bigint * p_rate;
  if v_value <= 0 then
    raise exception 'the opening stock value must be above zero' using errcode = '22023';
  end if;
  v_entry := public.post_journal(v_school, p_actor, p_as_of, 'Opening stock · ' || public.variant_name(p_variant) || ' × ' || p_qty,
    'opening', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', public.system_account(v_school, 'inventory'), 'debit_paisa', v_value),
      jsonb_build_object('account_id', public.system_account(v_school, 'opening_balance_equity'), 'credit_paisa', v_value)),
    case when p_idempotency_key is not null then 'stockopen:' || p_idempotency_key end, 'Opening balance');
  insert into public.opening_balances (id, school_id, party_type, party_id, as_of, amount_paisa, journal_entry_id, created_by)
  values (v_id, v_school, 'stock', p_variant, p_as_of, v_value, v_entry, p_actor);
  perform public.apply_stock(p_variant, p_qty, v_value, 'opening', p_as_of, 'opening', v_id, v_entry, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'opening_balances', v_id::text,
          jsonb_build_object('party_type', 'stock', 'item', public.variant_name(p_variant), 'quantity', p_qty,
                             'rate_paisa', p_rate, 'as_of', p_as_of), p_ip);
  return v_id;
end;
$$;

-- p_qty > 0 adds stock (at p_rate, default the purchase price), p_qty < 0 removes it at
-- the average cost. Reason required. Dr/Cr Inventory against Stock Adjustments.
create or replace function public.post_stock_adjustment(
  p_actor uuid, p_variant uuid, p_date date, p_qty integer, p_rate bigint, p_reason text,
  p_idempotency_key text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v public.item_variants;
  v_ref uuid := gen_random_uuid();
  v_entry uuid;
  v_value bigint;
  v_lines jsonb;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select journal_entry_id into v_entry from public.stock_movements m join public.journal_entries e on e.id = m.journal_entry_id
  where e.school_id = v_school and e.idempotency_key = 'stockadj:' || p_idempotency_key limit 1;
  if v_entry is not null then
    return jsonb_build_object('journal_entry_id', v_entry, 'repeated', true);
  end if;
  v := public.active_variant(v_school, p_variant);
  if coalesce(p_qty, 0) = 0 then
    raise exception 'enter the quantity in or out' using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  if p_qty > 0 then
    v_value := p_qty::bigint * coalesce(p_rate, v.purchase_price_paisa);
  else
    if v.stock_qty + p_qty < 0 then
      raise exception 'NEGATIVE_STOCK: only % of % in stock', v.stock_qty, public.variant_name(p_variant) using errcode = 'P0001';
    end if;
    v_value := case when v.stock_qty + p_qty = 0 then v.stock_value_paisa
                    else (v.stock_value_paisa * (-p_qty) * 2 + v.stock_qty) / (v.stock_qty * 2) end;
  end if;
  -- The ledger needs a value: an item with no cost yet needs a rate when stock is added.
  if v_value > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('account_id', public.system_account(v_school, 'inventory'),
                         case when p_qty > 0 then 'debit_paisa' else 'credit_paisa' end, v_value),
      jsonb_build_object('account_id', public.system_account(v_school, 'stock_adjustment'),
                         case when p_qty > 0 then 'credit_paisa' else 'debit_paisa' end, v_value));
  else
    raise exception 'this item has no cost yet; give a rate for the quantity added' using errcode = '22023';
  end if;
  v_entry := public.post_journal(v_school, p_actor, p_date,
    'Stock adjustment · ' || public.variant_name(p_variant) || ' ' || case when p_qty > 0 then '+' else '' end || p_qty
      || ' · ' || btrim(p_reason),
    'stock_adjustment', v_ref, v_lines, 'stockadj:' || p_idempotency_key, p_reason);
  perform public.apply_stock(p_variant, p_qty, v_value, case when p_qty > 0 then 'adjust_in' else 'adjust_out' end,
    p_date, 'stock_adjustment', v_ref, v_entry, p_actor, p_reason);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'adjust', 'stock_movements', v_ref::text,
          jsonb_build_object('item', public.variant_name(p_variant), 'quantity', p_qty, 'value_paisa', v_value,
                             'reason', btrim(p_reason), 'date', p_date), p_ip);
  return jsonb_build_object('journal_entry_id', v_entry, 'value_paisa', v_value, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Sale (FR-32): p_lines [{ variant_id, quantity, rate_paisa }]; p_method on_account =
-- added to the student's dues (a due of kind sale).
-- ---------------------------------------------------------------------------
create or replace function public.post_sale(
  p_actor uuid, p_date date, p_buyer_kind text, p_student uuid, p_buyer_name text, p_method text,
  p_bank uuid, p_lines jsonb, p_discount bigint, p_remarks text, p_idempotency_key text,
  p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.sales;
  v_student public.students;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
  v_line jsonb;
  v_i integer := 0;
  v_subtotal bigint := 0;
  v_discount bigint := coalesce(p_discount, 0);
  v_total bigint;
  v_cost bigint := 0;
  v_line_cost bigint;
  v_variant public.item_variants;
  v_buyer text;
  v_debit_account uuid;
  v_lines jsonb;
  v_due uuid;
  v_items text;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.sales where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'sale_no', v_existing.sale_no, 'repeated', true);
  end if;
  if p_buyer_kind not in ('student', 'other') then
    raise exception 'choose a student or another buyer' using errcode = '22023';
  end if;
  if p_buyer_kind = 'student' then
    select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null;
    if v_student.id is null then
      raise exception 'choose a student' using errcode = '22023';
    end if;
    v_buyer := v_student.student_no || ' ' || v_student.full_name;
  else
    v_buyer := btrim(coalesce(p_buyer_name, ''));
    if v_buyer = '' then
      raise exception 'give the buyer''s name' using errcode = '22023';
    end if;
    if p_method = 'on_account' then
      raise exception 'only a student can buy on account' using errcode = '22023';
    end if;
  end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) not between 1 and 100 then
    raise exception 'a sale needs 1 to 100 lines' using errcode = '22023';
  end if;
  for v_line in select * from jsonb_array_elements(p_lines) loop
    if coalesce((v_line ->> 'quantity')::integer, 0) < 1 or coalesce((v_line ->> 'rate_paisa')::bigint, -1) < 0 then
      raise exception 'each line needs a quantity of at least 1 and a rate' using errcode = '22023';
    end if;
    v_subtotal := v_subtotal + (v_line ->> 'quantity')::integer * (v_line ->> 'rate_paisa')::bigint;
  end loop;
  if v_subtotal <= 0 then
    raise exception 'the sale total must be above zero' using errcode = '22023';
  end if;
  if v_discount < 0 or v_discount >= v_subtotal then
    raise exception 'the discount must be below the lines total' using errcode = '22023';
  end if;
  v_total := v_subtotal - v_discount;
  v_debit_account := case when p_method = 'on_account' then public.system_account(v_school, 'student_receivable')
                          else public.money_account(v_school, p_method, p_bank) end;
  v_no := public.next_document_no(v_school, 'sale', p_date);
  -- Post the money side first (cost lines are added once the stock has moved).
  v_entry := public.post_journal(v_school, p_actor, p_date, 'Sale ' || v_no || ' · ' || v_buyer, 'sale', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', v_debit_account, 'debit_paisa', v_total,
        'party_type', case when p_method = 'on_account' then 'student' end,
        'party_id', case when p_method = 'on_account' then p_student end),
      jsonb_build_object('account_id', public.system_account(v_school, 'sales_income'), 'credit_paisa', v_total)),
    'sl:' || p_idempotency_key, p_reason, v_no);
  insert into public.sales (id, school_id, sale_no, sale_date, buyer_kind, student_id, buyer_name, method, bank_account_id,
    subtotal_paisa, discount_paisa, total_paisa, remarks, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_date, p_buyer_kind, case when p_buyer_kind = 'student' then p_student end, v_buyer,
    p_method, case when p_method in ('cash', 'on_account') then null else p_bank end, v_subtotal, v_discount, v_total,
    nullif(btrim(coalesce(p_remarks, '')), ''), v_entry, p_idempotency_key, p_actor);
  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_i := v_i + 1;
    v_variant := public.active_variant(v_school, (v_line ->> 'variant_id')::uuid);
    v_line_cost := -public.apply_stock(v_variant.id, -(v_line ->> 'quantity')::integer, null, 'sale', p_date, 'sale', v_id,
      v_entry, p_actor);
    insert into public.sale_lines (school_id, sale_id, line_no, variant_id, description, quantity, rate_paisa,
      amount_paisa, cost_paisa)
    values (v_school, v_id, v_i, v_variant.id, public.variant_name(v_variant.id), (v_line ->> 'quantity')::integer,
      (v_line ->> 'rate_paisa')::bigint, (v_line ->> 'quantity')::integer * (v_line ->> 'rate_paisa')::bigint, v_line_cost);
    v_cost := v_cost + v_line_cost;
  end loop;
  if v_cost > 0 then
    insert into public.journal_lines (school_id, entry_id, entry_date, account_id, debit_paisa, credit_paisa, memo)
    values (v_school, v_entry, p_date, public.system_account(v_school, 'cost_of_sales'), v_cost, 0, 'Cost of ' || v_no),
           (v_school, v_entry, p_date, public.system_account(v_school, 'inventory'), 0, v_cost, 'Cost of ' || v_no);
    update public.sales set cost_paisa = v_cost where id = v_id;
  end if;
  if p_method = 'on_account' then
    select string_agg(description || ' × ' || quantity, ', ' order by line_no) into v_items
    from public.sale_lines where sale_id = v_id;
    insert into public.dues (school_id, student_id, kind, label, period_start, due_date, amount_paisa, journal_entry_id,
      remarks, created_by)
    values (v_school, p_student, 'sale', left('Sale ' || v_no || ' · ' || v_items, 200), p_date, p_date, v_total, v_entry,
      nullif(btrim(coalesce(p_remarks, '')), ''), p_actor)
    returning id into v_due;
    update public.sales set due_id = v_due where id = v_id;
    perform public.apply_student_credit(p_student);
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'sales', v_id::text,
          jsonb_build_object('sale_no', v_no, 'buyer', v_buyer, 'method', p_method, 'total_paisa', v_total,
                             'discount_paisa', v_discount, 'date', p_date, 'lines', p_lines), p_ip);
  return jsonb_build_object('id', v_id, 'sale_no', v_no, 'total_paisa', v_total, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reversal hooks: earlier documents plus stock (any entry) and sales.
-- ---------------------------------------------------------------------------
create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alloc record;
  v_move record;
  v_due uuid;
  v_student uuid;
  v_rev record;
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
  elsif p_entry.source_type = 'sale' then
    update public.sales set status = 'reversed' where id = p_entry.source_id returning due_id, student_id
      into v_due, v_student;
    if v_due is not null then
      -- Money allocated to the sale's due becomes an advance again.
      for v_alloc in select * from public.payment_allocations where due_id = v_due and reversed_at is null loop
        update public.payment_allocations set reversed_at = now() where id = v_alloc.id;
        update public.dues set paid_paisa = paid_paisa - v_alloc.amount_paisa where id = v_due;
      end loop;
      update public.dues set status = 'void' where id = v_due;
      perform public.apply_student_credit(v_student);
    end if;
  end if;
  -- Any stock moved by the original entry moves back (same quantity and value), dated
  -- and linked like the reversal entry (p_entry is the row as it was before marking).
  select id, entry_date into v_rev from public.journal_entries where reversal_of = p_entry.id;
  for v_move in select * from public.stock_movements where journal_entry_id = p_entry.id order by id loop
    perform public.apply_stock(v_move.variant_id, -v_move.quantity, abs(v_move.value_paisa), 'reversal',
      v_rev.entry_date, v_move.ref_type, v_move.ref_id, v_rev.id, p_actor, 'Reversal');
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M/A), paged, totals over the whole filter.
-- ---------------------------------------------------------------------------
create or replace function public.list_items(
  p_q text default null, p_category text default null, p_include_archived boolean default false,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select i.* from public.items i
    where i.school_id = public.auth_school_id() and i.deleted_at is null and (p_include_archived or i.is_active)
      and (nullif(btrim(coalesce(p_category, '')), '') is null or i.category = btrim(p_category))
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(i.name) like '%' || lower(btrim(p_q)) || '%'
           or lower(coalesce(i.item_code, '')) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'categories', coalesce((select jsonb_agg(distinct i.category) from public.items i
                            where i.school_id = public.auth_school_id() and i.deleted_at is null), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'standard' || coalesce(x.standard, '{}'::jsonb)
        order by lower(x.name))
      from (select f.*,
              (select count(*) from public.item_variants v where v.item_id = f.id and v.deleted_at is null) as sizes,
              (select coalesce(sum(v.stock_qty), 0) from public.item_variants v where v.item_id = f.id and v.deleted_at is null) as stock_qty,
              (select coalesce(sum(v.stock_value_paisa), 0) from public.item_variants v where v.item_id = f.id and v.deleted_at is null) as stock_value_paisa,
              exists (select 1 from public.item_variants v where v.item_id = f.id and public.variant_used(v.id)) as used,
              (select jsonb_build_object('purchase_price', v.purchase_price_paisa / 100.0, 'sale_price', v.sale_price_paisa / 100.0,
                 'reorder_level', v.reorder_level)
               from public.item_variants v where v.item_id = f.id and v.deleted_at is null and not f.has_variants limit 1) as standard
            from f order by lower(f.name) offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_variants(p_item uuid, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select v.* from public.item_variants v
    where v.item_id = p_item and v.school_id = public.auth_school_id() and v.deleted_at is null)
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'label', x.label,
        'purchase_price', x.purchase_price_paisa / 100.0, 'sale_price', x.sale_price_paisa / 100.0,
        'purchase_price_paisa', x.purchase_price_paisa, 'sale_price_paisa', x.sale_price_paisa,
        'reorder_level', x.reorder_level, 'stock_qty', x.stock_qty, 'stock_value_paisa', x.stock_value_paisa,
        'is_active', x.is_active, 'used', public.variant_used(x.id)) order by lower(x.label))
      from (select * from f order by lower(label) offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x),
      '[]'::jsonb)) end;
$$;

-- Async search for purchase and sale lines (max 20): "Tie (M) · stock 12".
create or replace function public.variant_lookup(p_q text, p_include_inactive boolean default false)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then coalesce((select jsonb_agg(x order by x ->> 'label') from (
    select jsonb_build_object('value', v.id,
      'label', public.variant_name(v.id) || ' · stock ' || v.stock_qty,
      'sale_price_paisa', v.sale_price_paisa, 'purchase_price_paisa', v.purchase_price_paisa, 'stock_qty', v.stock_qty) as x
    from public.item_variants v join public.items i on i.id = v.item_id
    where v.school_id = public.auth_school_id() and v.deleted_at is null and i.deleted_at is null
      and (p_include_inactive or (v.is_active and i.is_active))
      and (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(i.name || ' ' || v.label || ' ' || coalesce(i.item_code, '') || ' ' || i.category) like '%' || lower(btrim(p_q)) || '%')
    order by lower(i.name), lower(v.label) limit 20) y), '[]'::jsonb) end;
$$;

-- Stock report "as of today" (D-046 exception): per size, quantity, value, reorder flag.
create or replace function public.list_stock(
  p_q text default null, p_low_only boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select v.id, v.label, v.stock_qty, v.stock_value_paisa, v.reorder_level, v.sale_price_paisa, v.is_active,
           i.name as item_name, i.category, i.has_variants, i.item_code, public.variant_name(v.id) as name
    from public.item_variants v join public.items i on i.id = v.item_id
    where v.school_id = public.auth_school_id() and v.deleted_at is null and i.deleted_at is null
      and (not p_low_only or v.stock_qty <= v.reorder_level)
      and (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(i.name || ' ' || v.label || ' ' || i.category) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_qty', (select coalesce(sum(stock_qty), 0) from f),
    'total_value_paisa', (select coalesce(sum(stock_value_paisa), 0) from f),
    'inventory_account_paisa', public.account_balance_on(public.system_account(public.auth_school_id(), 'inventory'),
                                                         public.kathmandu_today()),
    'low_count', (select count(*) from f where stock_qty <= reorder_level),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) order by lower(x.item_name), lower(x.label))
      from (select * from f order by lower(item_name), lower(label)
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Stock ledger of one size: movements in a date range with quantity before and after.
create or replace function public.stock_ledger(
  p_variant uuid, p_from date, p_to date, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (
    select m.* from public.stock_movements m
    where m.variant_id = p_variant and m.school_id = public.auth_school_id()),
  ranged as (select * from base where movement_date between p_from and p_to)
  select case when public.is_office() then jsonb_build_object(
    'name', public.variant_name(p_variant),
    'opening_qty', (select coalesce(sum(quantity), 0) from base where movement_date < p_from),
    'opening_value_paisa', (select coalesce(sum(value_paisa), 0) from base where movement_date < p_from),
    'in_qty', (select coalesce(sum(quantity), 0) from ranged where quantity > 0),
    'out_qty', (select coalesce(-sum(quantity), 0) from ranged where quantity < 0),
    'closing_qty', (select coalesce(sum(quantity), 0) from base where movement_date <= p_to),
    'closing_value_paisa', (select coalesce(sum(value_paisa), 0) from base where movement_date <= p_to),
    'total', (select count(*) from ranged),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'movement_date', x.movement_date, 'kind', x.kind,
        'quantity', x.quantity, 'value_paisa', x.value_paisa, 'reason', x.reason, 'ref_type', x.ref_type,
        'document_no', (select e.document_no from public.journal_entries e where e.id = x.journal_entry_id),
        'balance_qty', (select coalesce(sum(b.quantity), 0) from base b
                        where (b.movement_date, b.id) <= (x.movement_date, x.id))) order by x.movement_date, x.id)
      from (select * from ranged order by movement_date, id
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_sales(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select s.*, b.name as bank_name,
           (select string_agg(l.description || ' × ' || l.quantity, ', ' order by l.line_no) from public.sale_lines l
            where l.sale_id = s.id) as items
    from public.sales s left join public.bank_accounts b on b.id = s.bank_account_id
    where s.school_id = public.auth_school_id() and s.sale_date between p_from and p_to
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(s.sale_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(s.buyer_name) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(total_paisa), 0) from f where status = 'posted'),
    'on_account_paisa', (select coalesce(sum(total_paisa), 0) from f where status = 'posted' and method = 'on_account'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' - 'cost_paisa'
        || jsonb_build_object('amount_paisa', x.total_paisa) order by x.sale_date desc, x.sale_no desc)
      from (select * from f order by sale_date desc, sale_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Day Book (PRD §8 section 5): sales added (purchases and supplier payments from T1.17).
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
  sl as (
    select s.sale_no, s.status, s.buyer_name as buyer, s.method, b.name as bank_name, s.total_paisa as amount_paisa
    from public.sales s join sch on sch.id = s.school_id
    left join public.bank_accounts b on b.id = s.bank_account_id
    where s.sale_date = p_date),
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
    'sales', jsonb_build_object(
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from sl where status = 'posted'),
      'on_account_paisa', (select coalesce(sum(amount_paisa), 0) from sl where status = 'posted' and method = 'on_account'),
      'rows', coalesce((select jsonb_agg(to_jsonb(sl) order by sale_no) from sl), '[]'::jsonb)),
    'purchases', jsonb_build_object(
      'total_paisa', (select coalesce(sum(amount_paisa), 0) from pu where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(pu) order by purchase_no) from pu), '[]'::jsonb)),
    'reversals', coalesce((select jsonb_agg(to_jsonb(rev) order by entry_no) from rev), '[]'::jsonb),
    'position', public.cash_bank_position((select id from sch), p_date),
    'close', (select to_jsonb(c) - 'school_id' - 'idempotency_key' from closes c limit 1)) end;
$$;

-- Openings list: stock openings show the item name.
create or replace function public.list_openings(p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select o.*, coalesce(s.student_no || ' ' || s.full_name, e.code || ' ' || e.full_name, b.name, sp.name,
                         case when o.party_type = 'stock' then 'Stock · ' || public.variant_name(o.party_id) end,
                         'Cash in hand') as party_name,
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
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.ensure_system_accounts(uuid) from public, anon, authenticated;
revoke execute on function public.apply_stock(uuid, integer, bigint, text, date, text, uuid, uuid, uuid, text)
  from public, anon, authenticated;
revoke execute on function public.active_variant(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.variant_name(uuid) from public, anon, authenticated;
revoke execute on function public.variant_used(uuid) from public, anon, authenticated;
revoke execute on function public.purchase_line_account(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.purchase_lines_stock_in() from public, anon, authenticated, service_role;
revoke execute on function public.item_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.variant_save(uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.item_set_active(uuid, text, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.item_delete(uuid, text, uuid, text) from public, anon, authenticated;
revoke execute on function public.post_stock_opening(uuid, uuid, date, integer, bigint, text, text) from public, anon, authenticated;
revoke execute on function public.post_stock_adjustment(uuid, uuid, date, integer, bigint, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.post_sale(uuid, date, text, uuid, text, text, uuid, jsonb, bigint, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
grant execute on function public.item_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.variant_save(uuid, uuid, uuid, jsonb, text) to service_role;
grant execute on function public.item_set_active(uuid, text, uuid, boolean, text) to service_role;
grant execute on function public.item_delete(uuid, text, uuid, text) to service_role;
grant execute on function public.post_stock_opening(uuid, uuid, date, integer, bigint, text, text) to service_role;
grant execute on function public.post_stock_adjustment(uuid, uuid, date, integer, bigint, text, text, text) to service_role;
grant execute on function public.post_sale(uuid, date, text, uuid, text, text, uuid, jsonb, bigint, text, text, text, text)
  to service_role;

revoke execute on function public.list_items(text, text, boolean, integer, integer) from public, anon;
revoke execute on function public.list_variants(uuid, integer, integer) from public, anon;
revoke execute on function public.variant_lookup(text, boolean) from public, anon;
revoke execute on function public.list_stock(text, boolean, integer, integer) from public, anon;
revoke execute on function public.stock_ledger(uuid, date, date, integer, integer) from public, anon;
revoke execute on function public.list_sales(date, date, text, integer, integer) from public, anon;
revoke execute on function public.day_book(date) from public, anon;
revoke execute on function public.list_openings(integer, integer) from public, anon;
grant execute on function public.list_items(text, text, boolean, integer, integer) to authenticated;
grant execute on function public.list_variants(uuid, integer, integer) to authenticated;
grant execute on function public.variant_lookup(text, boolean) to authenticated;
grant execute on function public.list_stock(text, boolean, integer, integer) to authenticated;
grant execute on function public.stock_ledger(uuid, date, date, integer, integer) to authenticated;
grant execute on function public.list_sales(date, date, text, integer, integer) to authenticated;
grant execute on function public.day_book(date) to authenticated;
grant execute on function public.list_openings(integer, integer) to authenticated;
