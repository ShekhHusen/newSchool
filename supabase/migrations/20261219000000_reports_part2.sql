-- T4.4b Reports part 2 (PRD §8 "additional", D-126): trial balance, income and expense,
-- stock ledger, with the same shape as part 1 (D-125):
--   report_<name>(p_from, p_to, p_filter jsonb, p_limit, p_offset) → { total, totals, rows, meta }
-- server-paged, totals over the whole filter, every figure computed here. Owner, Manager,
-- Accountant only (Teacher 42501). CSV export and audit reuse report_export_log().

create or replace function public.report_roles(p_report text)
returns public.app_role[]
language sql
immutable
set search_path = ''
as $$
  select case when p_report in ('attendance', 'class-attendance')
              then array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]
              when p_report in ('student-ledger', 'employee-ledger', 'day-book', 'outstanding', 'monthly-report',
                                'receipt-register', 'payment-register', 'sales-register', 'purchase-register',
                                'trial-balance', 'income-expense', 'stock-ledger')
              then array['owner', 'manager', 'accountant']::public.app_role[]
         end;
$$;

-- ---------------------------------------------------------------------------
-- Trial balance: every account with opening (before from), debit and credit of the
-- range and closing (at to). Closing debits = closing credits whenever the ledger is whole.
-- ---------------------------------------------------------------------------
create or replace function public.report_trial_balance(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_q text := lower(public.report_text(p_filter, 'q'));
  v_type text := public.report_text(p_filter, 'accountType');
  v_out jsonb;
begin
  if v_type is not null and v_type not in ('asset', 'liability', 'equity', 'income', 'expense') then
    raise exception 'filter accountType is not valid' using errcode = '22023';
  end if;
  with t as (
    select a.id, a.code, a.name, a.type::text as type,
           coalesce(sum(l.debit_paisa - l.credit_paisa) filter (where l.entry_date < p_from), 0)::bigint as opening_paisa,
           coalesce(sum(l.debit_paisa) filter (where l.entry_date >= p_from), 0)::bigint as debit_paisa,
           coalesce(sum(l.credit_paisa) filter (where l.entry_date >= p_from), 0)::bigint as credit_paisa,
           coalesce(sum(l.debit_paisa - l.credit_paisa), 0)::bigint as closing_paisa
    from public.accounts a
    left join public.journal_lines l on l.account_id = a.id and l.entry_date <= p_to
    where a.school_id = v_school
    group by a.id),
  f as (
    select t.*, greatest(closing_paisa, 0) as closing_debit_paisa, greatest(-closing_paisa, 0) as closing_credit_paisa
    from t
    where (opening_paisa <> 0 or debit_paisa <> 0 or credit_paisa <> 0 or closing_paisa <> 0)
      and (v_type is null or t.type = v_type)
      and (v_q is null or lower(t.name) like '%' || v_q || '%' or lower(t.code) like v_q || '%'))
  select jsonb_build_object(
    'total', (select count(*) from f),
    'totals', (select jsonb_build_object(
        'debit_paisa', coalesce(sum(debit_paisa), 0), 'credit_paisa', coalesce(sum(credit_paisa), 0),
        'closing_debit_paisa', coalesce(sum(closing_debit_paisa), 0),
        'closing_credit_paisa', coalesce(sum(closing_credit_paisa), 0),
        'difference_paisa', coalesce(sum(closing_debit_paisa), 0) - coalesce(sum(closing_credit_paisa), 0)) from f),
    'meta', jsonb_build_object('as_of', p_to, 'filtered', v_type is not null or v_q is not null),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.code)
      from (select * from f order by code
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) y), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Income and expense of the range: income = credit − debit, expense = debit − credit,
-- per account; surplus = income − expense.
-- ---------------------------------------------------------------------------
create or replace function public.report_income_expense(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_type text := public.report_text(p_filter, 'accountType');
  v_out jsonb;
begin
  if v_type is not null and v_type not in ('income', 'expense') then
    raise exception 'filter accountType is not valid' using errcode = '22023';
  end if;
  with t as (
    select a.id, a.code, a.name, a.type::text as type,
           case when a.type = 'income' then coalesce(sum(l.credit_paisa - l.debit_paisa), 0)
                else coalesce(sum(l.debit_paisa - l.credit_paisa), 0) end::bigint as amount_paisa
    from public.accounts a
    left join public.journal_lines l on l.account_id = a.id and l.entry_date between p_from and p_to
    where a.school_id = v_school and a.type in ('income', 'expense')
    group by a.id),
  all_rows as (select * from t where amount_paisa <> 0),
  f as (select * from all_rows where v_type is null or type = v_type)
  select jsonb_build_object(
    'total', (select count(*) from f),
    'totals', jsonb_build_object(
      'income_paisa', (select coalesce(sum(amount_paisa), 0) from all_rows where type = 'income'),
      'expense_paisa', (select coalesce(sum(amount_paisa), 0) from all_rows where type = 'expense'),
      'surplus_paisa', (select coalesce(sum(case when type = 'income' then amount_paisa else -amount_paisa end), 0)
                        from all_rows)),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.type desc, y.code)
      from (select * from f order by type desc, code
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) y), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Stock ledger: every stock movement of the range (all sizes, or one size, or a search),
-- with the size's quantity after it; opening, in, out and closing value of the filter.
-- ---------------------------------------------------------------------------
create or replace function public.report_stock_ledger(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.report_reader(p_from, p_to);
  v_variant uuid := public.report_uuid(p_filter, 'variantId');
  v_q text := lower(public.report_text(p_filter, 'q'));
  v_out jsonb;
begin
  with sizes as (
    select v.id, public.variant_name(v.id) as item_name
    from public.item_variants v join public.items i on i.id = v.item_id
    where v.school_id = v_school and (v_variant is null or v.id = v_variant)
      and (v_q is null or lower(i.name || ' ' || v.label || ' ' || coalesce(i.category, '')) like '%' || v_q || '%')),
  base as (
    select m.*, s.item_name from public.stock_movements m join sizes s on s.id = m.variant_id
    where m.school_id = v_school and m.movement_date <= p_to),
  ranged as (select * from base where movement_date >= p_from)
  select jsonb_build_object(
    'total', (select count(*) from ranged),
    'totals', jsonb_build_object(
      'opening_qty', (select coalesce(sum(quantity), 0) from base where movement_date < p_from),
      'opening_value_paisa', (select coalesce(sum(value_paisa), 0) from base where movement_date < p_from),
      'in_qty', (select coalesce(sum(quantity), 0) from ranged where quantity > 0),
      'in_value_paisa', (select coalesce(sum(value_paisa), 0) from ranged where quantity > 0),
      'out_qty', (select coalesce(-sum(quantity), 0) from ranged where quantity < 0),
      'out_value_paisa', (select coalesce(-sum(value_paisa), 0) from ranged where quantity < 0),
      'closing_qty', (select coalesce(sum(quantity), 0) from base),
      'closing_value_paisa', (select coalesce(sum(value_paisa), 0) from base),
      'inventory_account_paisa', public.account_balance_on(public.system_account(v_school, 'inventory'), p_to)),
    'meta', jsonb_build_object('variant', case when v_variant is not null then public.variant_name(v_variant) end),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'movement_date', x.movement_date,
        'item_name', x.item_name, 'kind', x.kind, 'reason', x.reason,
        'in_qty', case when x.quantity > 0 then x.quantity end,
        'out_qty', case when x.quantity < 0 then -x.quantity end,
        'value_paisa', x.value_paisa,
        'balance_qty', (select coalesce(sum(b.quantity), 0) from public.stock_movements b
                        where b.variant_id = x.variant_id and (b.movement_date, b.id) <= (x.movement_date, x.id)),
        'document_no', (select e.document_no from public.journal_entries e where e.id = x.journal_entry_id))
        order by x.movement_date, x.id)
      from (select * from ranged order by movement_date, id
            offset greatest(coalesce(p_offset, 0), 0) limit public.report_limit(p_limit)) x), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- Grants (D-072): revoke first; reads to authenticated (school and role checked inside).
revoke execute on function public.report_roles(text) from public, anon, authenticated;
do $$
declare
  v_name text;
begin
  foreach v_name in array array['report_trial_balance', 'report_income_expense', 'report_stock_ledger'] loop
    execute format('revoke execute on function public.%I(date, date, jsonb, integer, integer) from public, anon, authenticated', v_name);
    execute format('grant execute on function public.%I(date, date, jsonb, integer, integer) to authenticated', v_name);
  end loop;
end;
$$;
