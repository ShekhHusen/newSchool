-- T1.15 journal receipts and payment/expense vouchers; T1.19 Day Book and day closing
-- (PRD FR-15, FR-16, FR-18, §8; ARCHITECTURE §4.4-4.5, §5).
-- - Journal receipt (non-student): Dr Cash or Bank / Cr the income head's account.
-- - Voucher (expense or payment): Dr the expense head's account / Cr Cash or Bank.
--   Separate number series (JR, PV), idempotency keys, audit, reversal hooks.
-- - Day Book: the day's student receipts, journal receipts, vouchers, sales and
--   purchases (sales and purchases arrive with T1.17/T1.18), opening and closing cash
--   and the closing balance of each bank.
-- - Day closing (O/A): counted cash and bank against the system; the difference is
--   recorded with a note; the day is then locked for cash and bank (posting refuses
--   DAY_CLOSED) until the Owner reopens it.

create table public.journal_receipts (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  receipt_no text not null,
  received_on date not null,
  received_from text not null check (length(btrim(received_from)) between 1 and 200),
  phone text check (phone is null or length(phone) <= 20),
  address text check (address is null or length(address) <= 200),
  income_head_id uuid not null references public.income_expense_heads (id),
  amount_paisa bigint not null check (amount_paisa > 0),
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
create unique index journal_receipts_idem_key on public.journal_receipts (school_id, idempotency_key);
create unique index journal_receipts_no_key on public.journal_receipts (school_id, receipt_no);
create index journal_receipts_school_date_idx on public.journal_receipts (school_id, received_on, receipt_no);
create index journal_receipts_head_idx on public.journal_receipts (income_head_id);
create index journal_receipts_bank_idx on public.journal_receipts (bank_account_id);
create index journal_receipts_entry_idx on public.journal_receipts (journal_entry_id);
create index journal_receipts_created_by_idx on public.journal_receipts (created_by);

create table public.vouchers (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  voucher_no text not null,
  voucher_date date not null,
  kind text not null check (kind in ('expense', 'payment')),
  paid_to text not null check (length(btrim(paid_to)) between 1 and 200),
  head_id uuid not null references public.income_expense_heads (id),
  amount_paisa bigint not null check (amount_paisa > 0),
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet')),
  bank_account_id uuid references public.bank_accounts (id),
  reference text check (reference is null or length(reference) <= 100),
  narration text check (narration is null or length(narration) <= 300),
  bill_no text check (bill_no is null or length(bill_no) <= 50),
  approved_by text check (approved_by is null or length(approved_by) <= 100),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create unique index vouchers_idem_key on public.vouchers (school_id, idempotency_key);
create unique index vouchers_no_key on public.vouchers (school_id, voucher_no);
create index vouchers_school_date_idx on public.vouchers (school_id, voucher_date, voucher_no);
create index vouchers_head_idx on public.vouchers (head_id);
create index vouchers_bank_idx on public.vouchers (bank_account_id);
create index vouchers_entry_idx on public.vouchers (journal_entry_id);
create index vouchers_created_by_idx on public.vouchers (created_by);

alter table public.journal_receipts enable row level security;
alter table public.vouchers enable row level security;
revoke all on public.journal_receipts, public.vouchers from public, anon, authenticated;
grant select on public.journal_receipts, public.vouchers to authenticated;
grant select, insert, update on public.journal_receipts, public.vouchers to service_role;
create policy journal_receipts_select on public.journal_receipts for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy vouchers_select on public.vouchers for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- T1.15 postings
-- ---------------------------------------------------------------------------
create or replace function public.post_journal_receipt(
  p_actor uuid, p_date date, p_received_from text, p_phone text, p_address text, p_head uuid,
  p_amount bigint, p_method text, p_bank uuid, p_reference text, p_narration text,
  p_idempotency_key text, p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.journal_receipts;
  v_head public.income_expense_heads;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.journal_receipts where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'receipt_no', v_existing.receipt_no, 'repeated', true);
  end if;
  select * into v_head from public.income_expense_heads
  where id = p_head and school_id = v_school and kind = 'income' and is_active;
  if v_head.id is null then
    raise exception 'choose an active income head' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  v_no := public.next_document_no(v_school, 'journal_receipt', p_date);
  v_entry := public.post_journal(v_school, p_actor, p_date,
    'Journal receipt ' || v_no || ' · ' || btrim(p_received_from) || ' · ' || v_head.name, 'journal_receipt', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', public.money_account(v_school, p_method, p_bank), 'debit_paisa', p_amount),
      jsonb_build_object('account_id', v_head.account_id, 'credit_paisa', p_amount)),
    'jr:' || p_idempotency_key, p_reason, v_no);
  insert into public.journal_receipts (id, school_id, receipt_no, received_on, received_from, phone, address,
    income_head_id, amount_paisa, method, bank_account_id, reference, narration, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_date, btrim(p_received_from), nullif(btrim(coalesce(p_phone, '')), ''),
    nullif(btrim(coalesce(p_address, '')), ''), p_head, p_amount, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    nullif(btrim(coalesce(p_narration, '')), ''), v_entry, p_idempotency_key, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'journal_receipts', v_id::text,
          jsonb_build_object('receipt_no', v_no, 'received_from', p_received_from, 'head', v_head.name,
                             'amount_paisa', p_amount, 'method', p_method, 'date', p_date), p_ip);
  return jsonb_build_object('id', v_id, 'receipt_no', v_no, 'repeated', false);
end;
$$;

create or replace function public.post_voucher(
  p_actor uuid, p_date date, p_kind text, p_paid_to text, p_head uuid, p_amount bigint,
  p_method text, p_bank uuid, p_reference text, p_narration text, p_bill_no text, p_approved_by text,
  p_idempotency_key text, p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_existing public.vouchers;
  v_head public.income_expense_heads;
  v_id uuid := gen_random_uuid();
  v_no text;
  v_entry uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.vouchers where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'voucher_no', v_existing.voucher_no, 'repeated', true);
  end if;
  if p_kind not in ('expense', 'payment') then
    raise exception 'choose expense or payment' using errcode = '22023';
  end if;
  select * into v_head from public.income_expense_heads
  where id = p_head and school_id = v_school and kind = 'expense' and is_active;
  if v_head.id is null then
    raise exception 'choose an active expense head' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  v_no := public.next_document_no(v_school, 'voucher', p_date);
  v_entry := public.post_journal(v_school, p_actor, p_date,
    initcap(p_kind) || ' voucher ' || v_no || ' · ' || btrim(p_paid_to) || ' · ' || v_head.name, 'voucher', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', v_head.account_id, 'debit_paisa', p_amount),
      jsonb_build_object('account_id', public.money_account(v_school, p_method, p_bank), 'credit_paisa', p_amount)),
    'pv:' || p_idempotency_key, p_reason, v_no);
  insert into public.vouchers (id, school_id, voucher_no, voucher_date, kind, paid_to, head_id, amount_paisa, method,
    bank_account_id, reference, narration, bill_no, approved_by, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_date, p_kind, btrim(p_paid_to), p_head, p_amount, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    nullif(btrim(coalesce(p_narration, '')), ''), nullif(btrim(coalesce(p_bill_no, '')), ''),
    nullif(btrim(coalesce(p_approved_by, '')), ''), v_entry, p_idempotency_key, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'vouchers', v_id::text,
          jsonb_build_object('voucher_no', v_no, 'kind', p_kind, 'paid_to', p_paid_to, 'head', v_head.name,
                             'amount_paisa', p_amount, 'method', p_method, 'date', p_date), p_ip);
  return jsonb_build_object('id', v_id, 'voucher_no', v_no, 'repeated', false);
end;
$$;

-- Reversal hooks: receipts and dues (T1.13/T1.14) plus journal receipts and vouchers.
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
  end if;
end;
$$;

-- Lists for the registers (O/M/A), paged, totals over the whole range.
create or replace function public.list_journal_receipts(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select r.*, h.name as head_name, b.name as bank_name from public.journal_receipts r
    join public.income_expense_heads h on h.id = r.income_head_id
    left join public.bank_accounts b on b.id = r.bank_account_id
    where r.school_id = public.auth_school_id() and r.received_on between p_from and p_to
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(r.receipt_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(r.received_from) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' order by x.received_on desc, x.receipt_no desc)
      from (select * from f order by received_on desc, receipt_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_vouchers(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select v.*, h.name as head_name, b.name as bank_name from public.vouchers v
    join public.income_expense_heads h on h.id = v.head_id
    left join public.bank_accounts b on b.id = v.bank_account_id
    where v.school_id = public.auth_school_id() and v.voucher_date between p_from and p_to
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(v.voucher_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(v.paid_to) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' order by x.voucher_date desc, x.voucher_no desc)
      from (select * from f order by voucher_date desc, voucher_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- T1.19 Day Book and day closing
-- ---------------------------------------------------------------------------
-- Balance (debit - credit) of an account at the end of a date.
create or replace function public.account_balance_on(p_account uuid, p_date date)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(debit_paisa - credit_paisa), 0) from public.journal_lines
  where account_id = p_account and entry_date <= p_date;
$$;

-- Cash and each bank at the end of a date (the system side of a day close).
create or replace function public.cash_bank_position(p_school uuid, p_date date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'cash_opening_paisa', public.account_balance_on(public.system_account(p_school, 'cash'), p_date - 1),
    'cash_closing_paisa', public.account_balance_on(public.system_account(p_school, 'cash'), p_date),
    'banks', coalesce((select jsonb_agg(jsonb_build_object('bank_account_id', b.id, 'name', b.name,
        'opening_paisa', public.account_balance_on(b.ledger_account_id, p_date - 1),
        'closing_paisa', public.account_balance_on(b.ledger_account_id, p_date)) order by b.name)
      from public.bank_accounts b where b.school_id = p_school
        and (b.is_active or exists (select 1 from public.journal_lines l where l.account_id = b.ledger_account_id))), '[]'::jsonb));
$$;

-- The Day Book of one date (O/M/A), PRD §8 layout. Reversed documents are listed with
-- their status and left out of the totals; reversal entries of the day are listed too.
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
    'sales', jsonb_build_object('total_paisa', 0, 'rows', '[]'::jsonb),
    'purchases', jsonb_build_object('total_paisa', 0, 'rows', '[]'::jsonb),
    'reversals', coalesce((select jsonb_agg(to_jsonb(rev) order by entry_no) from rev), '[]'::jsonb),
    'position', public.cash_bank_position((select id from sch), p_date),
    'close', (select to_jsonb(c) - 'school_id' - 'idempotency_key' from closes c limit 1)) end;
$$;

-- Close a day (O/A): counted cash and each bank; differences recorded with a note.
-- p_banks: [{ bank_account_id, counted_paisa }].
create or replace function public.close_day(
  p_actor uuid, p_date date, p_cash_counted bigint, p_banks jsonb, p_note text,
  p_idempotency_key text, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_pos jsonb;
  v_banks jsonb;
  v_id uuid;
  v_cash_diff bigint;
  v_bank_diff boolean;
begin
  select id into v_id from public.day_closes where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_id is not null then
    return v_id;
  end if;
  if p_date is null or p_date > public.kathmandu_today() then
    raise exception 'a day can be closed only up to today' using errcode = '22023';
  end if;
  if public.is_day_closed(v_school, p_date) then
    raise exception 'this day is already closed' using errcode = '23514';
  end if;
  if p_cash_counted is null or p_cash_counted < 0 then
    raise exception 'enter the cash counted' using errcode = '22023';
  end if;
  v_pos := public.cash_bank_position(v_school, p_date);
  select coalesce(jsonb_agg(b || jsonb_build_object(
           'counted_paisa', coalesce((select (x ->> 'counted_paisa')::bigint from jsonb_array_elements(coalesce(p_banks, '[]'::jsonb)) x
                                      where x ->> 'bank_account_id' = b ->> 'bank_account_id'), (b ->> 'closing_paisa')::bigint),
           'difference_paisa', coalesce((select (x ->> 'counted_paisa')::bigint from jsonb_array_elements(coalesce(p_banks, '[]'::jsonb)) x
                                      where x ->> 'bank_account_id' = b ->> 'bank_account_id'), (b ->> 'closing_paisa')::bigint)
                               - (b ->> 'closing_paisa')::bigint)), '[]'::jsonb)
  into v_banks from jsonb_array_elements(v_pos -> 'banks') b;
  v_cash_diff := p_cash_counted - (v_pos ->> 'cash_closing_paisa')::bigint;
  select bool_or((b ->> 'difference_paisa')::bigint <> 0) into v_bank_diff from jsonb_array_elements(v_banks) b;
  if (v_cash_diff <> 0 or coalesce(v_bank_diff, false)) and length(btrim(coalesce(p_note, ''))) < 3 then
    raise exception 'the counted amounts differ from the system; write a note' using errcode = '22023';
  end if;
  insert into public.day_closes (school_id, close_date, cash_system_paisa, cash_counted_paisa, difference_paisa,
    bank_snapshot, note, closed_by, idempotency_key)
  values (v_school, p_date, (v_pos ->> 'cash_closing_paisa')::bigint, p_cash_counted, v_cash_diff, v_banks,
    nullif(btrim(coalesce(p_note, '')), ''), p_actor, p_idempotency_key)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'close_day', 'day_closes', v_id::text,
          jsonb_build_object('date', p_date, 'cash_system_paisa', (v_pos ->> 'cash_closing_paisa')::bigint,
                             'cash_counted_paisa', p_cash_counted, 'difference_paisa', v_cash_diff, 'banks', v_banks), p_ip);
  return v_id;
end;
$$;

-- Reopen a closed day (Owner only), reason required; audited.
create or replace function public.reopen_day(p_actor uuid, p_date date, p_reason text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_id uuid;
begin
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  update public.day_closes set reopened_at = now(), reopened_by = p_actor, reopen_reason = btrim(p_reason)
  where school_id = v_school and close_date = p_date and reopened_at is null
  returning id into v_id;
  if v_id is null then
    raise exception 'this day is not closed' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'reopen_day', 'day_closes', v_id::text,
          jsonb_build_object('date', p_date, 'reason', btrim(p_reason)), p_ip);
end;
$$;

-- Grants (D-072)
revoke execute on function public.post_journal_receipt(uuid, date, text, text, text, uuid, bigint, text, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.post_voucher(uuid, date, text, text, uuid, bigint, text, uuid, text, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.close_day(uuid, date, bigint, jsonb, text, text, text) from public, anon, authenticated;
revoke execute on function public.reopen_day(uuid, date, text, text) from public, anon, authenticated;
revoke execute on function public.account_balance_on(uuid, date) from public, anon, authenticated;
revoke execute on function public.cash_bank_position(uuid, date) from public, anon, authenticated;
grant execute on function public.post_journal_receipt(uuid, date, text, text, text, uuid, bigint, text, uuid, text, text, text, text, text)
  to service_role;
grant execute on function public.post_voucher(uuid, date, text, text, uuid, bigint, text, uuid, text, text, text, text, text, text, text)
  to service_role;
grant execute on function public.close_day(uuid, date, bigint, jsonb, text, text, text) to service_role;
grant execute on function public.reopen_day(uuid, date, text, text) to service_role;

revoke execute on function public.list_journal_receipts(date, date, text, integer, integer) from public, anon;
revoke execute on function public.list_vouchers(date, date, text, integer, integer) from public, anon;
revoke execute on function public.day_book(date) from public, anon;
grant execute on function public.list_journal_receipts(date, date, text, integer, integer) to authenticated;
grant execute on function public.list_vouchers(date, date, text, integer, integer) to authenticated;
grant execute on function public.day_book(date) to authenticated;
