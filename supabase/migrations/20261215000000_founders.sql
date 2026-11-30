-- T4.1 Founders and payments (PRD FR-6, FR-89; FIELDS Masters §19, Entries §12;
-- ARCHITECTURE §4.4 `post_founder_entry`; D-122).
-- - founders: master (Owner writes; Owner, Manager, Accountant read). A founder with any
--   entry is archived, never deleted; an unused one is soft-deleted.
-- - founder_entries: capital in (Dr Cash or Bank / Cr Founder Capital) and withdrawal
--   (Dr Founder Drawings / Cr Cash or Bank), party = founder on the equity line, posted
--   only through post_journal() (dates, closed year, back-dating, Day Book close).
--   FE-{FY}-000001 numbers from the new `founder_entry` series, gap-free.
-- - Overdraw (D-122): a withdrawal may not take more than the founder's balance
--   (capital in − withdrawals) nor more than the cash or bank account holds at the end
--   of the entry date → OVERDRAWN (409). Reversing a capital-in that would leave the
--   founder overdrawn is refused the same way.
-- - Corrections are the existing Reverse (Owner-approval setting D-090 applies).
-- - Day Book: capital in joins section 2 (receipts), withdrawals section 3 (payments).
-- - Reconciliation: Founder Capital + Drawings = capital in − withdrawals (and per founder).
-- - Founder Capital and Drawings become party-controlled (ledger Adjust and closed-year
--   correction refuse them).

-- ---------------------------------------------------------------------------
-- Number series: one new document type
-- ---------------------------------------------------------------------------
alter table public.number_series drop constraint number_series_document_type_check;
alter table public.number_series add constraint number_series_document_type_check check (document_type in (
  'student_no', 'student_receipt', 'journal_receipt', 'voucher', 'purchase', 'supplier_payment', 'sale', 'bill',
  'character_certificate', 'transfer_certificate', 'marksheet', 'advance', 'salary_payment', 'founder_entry'));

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
    when 'founder_entry' then 'FE-{FY}-'
  end;
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.founders (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 150),
  phone text check (phone is null or length(phone) <= 20),
  address text check (address is null or length(address) <= 200),
  email text check (email is null or length(email) <= 150),
  share_percent numeric(5, 2) check (share_percent is null or share_percent between 0 and 100),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index founders_school_name_key on public.founders (school_id, lower(btrim(name))) where deleted_at is null;
create index founders_created_by_idx on public.founders (created_by);
create index founders_updated_by_idx on public.founders (updated_by);
create trigger founders_set_updated_at before update on public.founders
  for each row execute function public.set_updated_at();

create table public.founder_entries (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  entry_no text not null,
  founder_id uuid not null references public.founders (id),
  entry_date date not null,
  kind text not null check (kind in ('capital_in', 'withdrawal')),
  amount_paisa bigint not null check (amount_paisa > 0),
  method text not null check (method in ('cash', 'bank', 'cheque', 'ewallet')),
  bank_account_id uuid references public.bank_accounts (id),
  reference text check (reference is null or length(reference) <= 100),
  narration text check (narration is null or length(narration) <= 300),
  status public.entry_status not null default 'posted',
  journal_entry_id uuid not null references public.journal_entries (id),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint founder_entries_bank check ((method = 'cash') = (bank_account_id is null))
);
create unique index founder_entries_idem_key on public.founder_entries (school_id, idempotency_key);
create unique index founder_entries_no_key on public.founder_entries (school_id, entry_no);
create index founder_entries_school_date_idx on public.founder_entries (school_id, entry_date, entry_no);
create index founder_entries_founder_idx on public.founder_entries (founder_id, entry_date);
create index founder_entries_bank_idx on public.founder_entries (bank_account_id);
create index founder_entries_entry_idx on public.founder_entries (journal_entry_id);
create index founder_entries_created_by_idx on public.founder_entries (created_by);

alter table public.founders enable row level security;
alter table public.founder_entries enable row level security;
revoke all on public.founders, public.founder_entries from public, anon, authenticated;
grant select on public.founders, public.founder_entries to authenticated;
grant select, insert, update on public.founders, public.founder_entries to service_role;
create policy founders_select on public.founders for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy founder_entries_select on public.founder_entries for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Balances
-- ---------------------------------------------------------------------------
-- What the school holds for a founder: Founder Capital credits − Founder Drawings debits
-- (party = founder), all dates. Positive = capital still in the school.
create or replace function public.founder_balance(p_founder uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from public.journal_lines l
  join public.accounts a on a.id = l.account_id and a.system_key in ('founder_capital', 'founder_drawings')
  where l.party_type = 'founder' and l.party_id = p_founder;
$$;

-- ---------------------------------------------------------------------------
-- Founder master (Owner writes)
-- ---------------------------------------------------------------------------
create or replace function public.founder_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_allowed constant text[] := array['name', 'phone', 'address', 'email', 'share_percent'];
  v_key text;
  v_before jsonb;
  v_id uuid := p_id;
  v_share numeric;
  t text;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown founder field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is null or (p_values ? 'name') then
    if length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
      raise exception 'the founder name is required' using errcode = '22023';
    end if;
  end if;
  if p_values ? 'share_percent' and nullif(btrim(coalesce(p_values ->> 'share_percent', '')), '') is not null then
    v_share := (p_values ->> 'share_percent')::numeric;
    if v_share < 0 or v_share > 100 then
      raise exception 'the share is a percentage from 0 to 100' using errcode = '22023';
    end if;
  end if;
  if exists (select 1 from public.founders where school_id = v_school and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'a founder with this name already exists' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.founders (school_id, name, phone, address, email, share_percent, created_by, updated_by)
    values (v_school, btrim(p_values ->> 'name'), nullif(btrim(coalesce(p_values ->> 'phone', '')), ''),
      nullif(btrim(coalesce(p_values ->> 'address', '')), ''), nullif(btrim(coalesce(p_values ->> 'email', '')), ''),
      round(v_share, 2), p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'founders', v_id::text, p_values, p_ip);
    return v_id;
  end if;
  select to_jsonb(f) into v_before from public.founders f
  where id = v_id and school_id = v_school and deleted_at is null for update;
  if v_before is null then
    raise exception 'founder not found' using errcode = 'P0002';
  end if;
  foreach t in array v_allowed loop
    continue when not (p_values ? t);
    if t = 'share_percent' then
      update public.founders set share_percent = round(v_share, 2), updated_by = p_actor where id = v_id;
    else
      execute format('update public.founders set %I = $1, updated_by = $2 where id = $3', t)
        using case when t = 'name' then btrim(p_values ->> t) else nullif(btrim(coalesce(p_values ->> t, '')), '') end,
              p_actor, v_id;
    end if;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'founders', v_id::text,
          (select jsonb_object_agg(k, v_before -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

create or replace function public.founder_set_active(p_actor uuid, p_id uuid, p_active boolean, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
begin
  update public.founders set is_active = p_active, updated_by = p_actor
  where id = p_id and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'founder not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_active then 'restore' else 'archive' end, 'founders', p_id::text,
          jsonb_build_object('is_active', not p_active), jsonb_build_object('is_active', p_active), p_ip);
end;
$$;

-- Delete (soft) only while the founder has no entry and no ledger line; otherwise archive.
create or replace function public.founder_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
begin
  if exists (select 1 from public.founder_entries where founder_id = p_id)
     or exists (select 1 from public.journal_lines where party_type = 'founder' and party_id = p_id) then
    raise exception 'IN_USE: this founder has entries; archive it instead' using errcode = 'P0001';
  end if;
  update public.founders set deleted_at = now(), updated_by = p_actor
  where id = p_id and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'founder not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'delete', 'founders', p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Capital in / withdrawal (Owner). Returns { id, entry_no, repeated }.
-- ---------------------------------------------------------------------------
create or replace function public.post_founder_entry(
  p_actor uuid, p_founder uuid, p_date date, p_kind text, p_amount bigint, p_method text, p_bank uuid,
  p_reference text, p_narration text, p_idempotency_key text, p_reason text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_existing public.founder_entries;
  v_founder public.founders;
  v_id uuid := gen_random_uuid();
  v_money uuid;
  v_equity uuid;
  v_no text;
  v_entry uuid;
  v_held bigint;
  v_lines jsonb;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.founder_entries where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'entry_no', v_existing.entry_no, 'repeated', true);
  end if;
  if p_kind not in ('capital_in', 'withdrawal') then
    raise exception 'choose capital in or withdrawal' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  -- Lock the founder so two withdrawals at once cannot both pass the balance check.
  select * into v_founder from public.founders
  where id = p_founder and school_id = v_school and deleted_at is null for update;
  if v_founder.id is null then
    raise exception 'founder not found' using errcode = 'P0002';
  end if;
  if not v_founder.is_active then
    raise exception 'this founder is archived; restore the founder first' using errcode = '22023';
  end if;
  v_money := public.money_account(v_school, p_method, p_bank);
  if p_kind = 'withdrawal' then
    v_held := public.founder_balance(p_founder);
    if p_amount > v_held then
      raise exception 'OVERDRAWN: % can withdraw at most Rs. % (capital in less withdrawals)',
        v_founder.name, to_char(greatest(v_held, 0) / 100.0, 'FM999999999990.00') using errcode = 'P0001';
    end if;
    -- Serialize cash/bank withdrawals of the school on this account.
    perform 1 from public.accounts where id = v_money for update;
    v_held := public.account_balance_on(v_money, p_date);
    if p_amount > v_held then
      raise exception 'OVERDRAWN: % holds Rs. % at the end of %; the withdrawal is more than that',
        case when p_method = 'cash' then 'Cash in hand' else 'This bank account' end,
        to_char(greatest(v_held, 0) / 100.0, 'FM999999999990.00'), p_date using errcode = 'P0001';
    end if;
  end if;
  v_equity := public.system_account(v_school, case when p_kind = 'capital_in' then 'founder_capital' else 'founder_drawings' end);
  v_lines := case when p_kind = 'capital_in' then jsonb_build_array(
      jsonb_build_object('account_id', v_money, 'debit_paisa', p_amount),
      jsonb_build_object('account_id', v_equity, 'credit_paisa', p_amount, 'party_type', 'founder', 'party_id', p_founder))
    else jsonb_build_array(
      jsonb_build_object('account_id', v_equity, 'debit_paisa', p_amount, 'party_type', 'founder', 'party_id', p_founder),
      jsonb_build_object('account_id', v_money, 'credit_paisa', p_amount)) end;
  v_no := public.next_document_no(v_school, 'founder_entry', p_date);
  v_entry := public.post_journal(v_school, p_actor, p_date,
    case when p_kind = 'capital_in' then 'Founder capital in ' else 'Founder withdrawal ' end || v_no || ' · ' || v_founder.name
      || coalesce(' · ' || nullif(btrim(coalesce(p_narration, '')), ''), ''),
    'founder_entry', v_id, v_lines, 'fe:' || p_idempotency_key, p_reason, v_no);
  insert into public.founder_entries (id, school_id, entry_no, founder_id, entry_date, kind, amount_paisa, method,
    bank_account_id, reference, narration, journal_entry_id, idempotency_key, created_by)
  values (v_id, v_school, v_no, p_founder, p_date, p_kind, p_amount, p_method,
    case when p_method = 'cash' then null else p_bank end, nullif(btrim(coalesce(p_reference, '')), ''),
    nullif(btrim(coalesce(p_narration, '')), ''), v_entry, p_idempotency_key, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'founder_entries', v_id::text,
          jsonb_build_object('entry_no', v_no, 'kind', p_kind, 'founder', v_founder.name, 'amount_paisa', p_amount,
                             'method', p_method, 'date', p_date), p_ip);
  return jsonb_build_object('id', v_id, 'entry_no', v_no, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reversal hook: a reversed founder entry shows REVERSED. A capital in whose reversal
-- would leave the founder overdrawn is refused (reverse the withdrawals first).
-- ---------------------------------------------------------------------------
alter function public.on_entry_reversed(public.journal_entries, uuid) rename to on_entry_reversed_t2;

create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fe public.founder_entries;
begin
  perform public.on_entry_reversed_t2(p_entry, p_actor);
  if p_entry.source_type = 'founder_entry' then
    update public.founder_entries set status = 'reversed' where id = p_entry.source_id returning * into v_fe;
    -- The reversal lines are already in, so the balance below is the balance after it.
    if v_fe.kind = 'capital_in' and public.founder_balance(v_fe.founder_id) < 0 then
      raise exception 'OVERDRAWN: the founder has withdrawn more than the capital left after this reversal; reverse the withdrawals first'
        using errcode = 'P0001';
    end if;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Day Book: capital in joins section 2 (journal receipts), withdrawals section 3.
-- ---------------------------------------------------------------------------
alter function public.day_book(date) rename to day_book_t2;

create or replace function public.day_book(p_date date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (select public.day_book_t2(p_date) as b),
  fe as (
    select f.entry_no, f.status, f.kind, f.method, bk.name as bank_name, f.amount_paisa, o.name as founder_name,
           f.narration
    from public.founder_entries f join public.founders o on o.id = f.founder_id
    left join public.bank_accounts bk on bk.id = f.bank_account_id
    where f.school_id = public.auth_school_id() and f.entry_date = p_date),
  cin as (select entry_no as receipt_no, status, method, bank_name, amount_paisa, founder_name as received_from,
                 'Founder capital' as head_name, narration from fe where kind = 'capital_in'),
  cout as (select entry_no as voucher_no, status, 'withdrawal' as kind, method, bank_name, amount_paisa,
                  founder_name as paid_to, 'Founder withdrawal' as head_name, narration from fe where kind = 'withdrawal')
  select case when (select b from base) is null then null else
    jsonb_set(jsonb_set((select b from base), '{journal_receipts}', jsonb_build_object(
      'total_paisa', ((select b from base) -> 'journal_receipts' ->> 'total_paisa')::bigint
                     + (select coalesce(sum(amount_paisa), 0) from cin where status = 'posted'),
      'rows', ((select b from base) -> 'journal_receipts' -> 'rows')
              || coalesce((select jsonb_agg(to_jsonb(x) order by x.receipt_no) from cin x), '[]'::jsonb))),
    '{vouchers}', jsonb_build_object(
      'total_paisa', ((select b from base) -> 'vouchers' ->> 'total_paisa')::bigint
                     + (select coalesce(sum(amount_paisa), 0) from cout where status = 'posted'),
      'rows', ((select b from base) -> 'vouchers' -> 'rows')
              || coalesce((select jsonb_agg(to_jsonb(x) order by x.voucher_no) from cout x), '[]'::jsonb))) end;
$$;

-- ---------------------------------------------------------------------------
-- Reconciliation: Founder Capital + Founder Drawings = capital in − withdrawals.
-- ---------------------------------------------------------------------------
alter function public.reconciliation(date) rename to reconciliation_t2;

create or replace function public.reconciliation(p_as_of date default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (select public.reconciliation_t2(p_as_of) as b),
  sch as (select public.auth_school_id() as id, coalesce(p_as_of, public.kathmandu_today()) as d),
  fo as (
    select f.id, public.founder_balance(f.id) as ledger,
      (select coalesce(sum(case when e.kind = 'capital_in' then e.amount_paisa else -e.amount_paisa end), 0)
       from public.founder_entries e where e.founder_id = f.id and e.status = 'posted') as docs
    from public.founders f, sch where f.school_id = sch.id),
  chk as (
    select 'founders' as key, 'Founder Capital − Drawings = capital in − withdrawals' as label,
      -(public.account_balance_on(public.system_account((select id from sch), 'founder_capital'), (select d from sch))
        + public.account_balance_on(public.system_account((select id from sch), 'founder_drawings'), (select d from sch))) as ledger,
      (select coalesce(sum(docs), 0) from fo) as docs,
      (select count(*) from fo where ledger <> docs) as parties)
  select case when (select b from base) is null then null else
    (select b from base) || jsonb_build_object(
      'ok', ((select b from base) ->> 'ok')::boolean and (select ledger = docs and parties = 0 from chk),
      'checks', ((select b from base) -> 'checks') || (select jsonb_build_array(jsonb_build_object(
        'key', key, 'label', label, 'ledger_paisa', ledger, 'documents_paisa', docs,
        'difference_paisa', ledger - docs, 'parties_off', parties, 'ok', ledger = docs and parties = 0)) from chk)) end;
$$;

-- ---------------------------------------------------------------------------
-- Founder Capital and Drawings are party-controlled now: the ledger Adjust screen and
-- the closed-year correction refuse them (the founder screens keep the sub-ledger; a
-- closed-year founder entry is corrected by an opposite founder entry in the open year).
-- ---------------------------------------------------------------------------
create or replace function public.is_plain_account(p_school uuid, p_account uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.accounts a where a.id = p_account and a.school_id = p_school and a.is_active
                 and coalesce(a.system_key, '') not in ('student_receivable', 'supplier_payable', 'employee_advances',
                   'salary_payable', 'inventory', 'bank', 'fee_income', 'opening_balance_equity', 'accumulated_surplus',
                   'founder_capital', 'founder_drawings'));
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M/A)
-- ---------------------------------------------------------------------------
create or replace function public.list_founders(
  p_q text default null, p_include_archived boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select o.* from public.founders o
    where o.school_id = public.auth_school_id() and o.deleted_at is null and (p_include_archived or o.is_active)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(o.name) like '%' || lower(btrim(p_q)) || '%'
           or coalesce(o.phone, '') like '%' || btrim(p_q) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_balance_paisa', (select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from public.journal_lines l
       join public.accounts a on a.id = l.account_id and a.system_key in ('founder_capital', 'founder_drawings')
       where l.school_id = public.auth_school_id() and l.party_type = 'founder'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' order by lower(x.name))
      from (select f.*,
              (select coalesce(sum(e.amount_paisa), 0) from public.founder_entries e
               where e.founder_id = f.id and e.kind = 'capital_in' and e.status = 'posted') as capital_in_paisa,
              (select coalesce(sum(e.amount_paisa), 0) from public.founder_entries e
               where e.founder_id = f.id and e.kind = 'withdrawal' and e.status = 'posted') as withdrawn_paisa,
              public.founder_balance(f.id) as balance_paisa,
              exists (select 1 from public.founder_entries e where e.founder_id = f.id) as used
            from f order by lower(f.name) offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_founder_entries(
  p_from date, p_to date, p_q text default null, p_founder uuid default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select e.*, o.name as founder_name, b.name as bank_name from public.founder_entries e
    join public.founders o on o.id = e.founder_id
    left join public.bank_accounts b on b.id = e.bank_account_id
    where e.school_id = public.auth_school_id() and e.entry_date between p_from and p_to
      and (p_founder is null or e.founder_id = p_founder)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(e.entry_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(o.name) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    -- Net money from founders in the range: capital in − withdrawals (posted only).
    'total_paisa', (select coalesce(sum(case when kind = 'capital_in' then amount_paisa else -amount_paisa end), 0)
                    from f where status = 'posted'),
    'capital_in_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted' and kind = 'capital_in'),
    'withdrawn_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted' and kind = 'withdrawal'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' order by x.entry_date desc, x.entry_no desc)
      from (select * from f order by entry_date desc, entry_no desc
            offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Founder statement (O/M/A): the founder, then the founder's capital and drawings lines
-- (ledger_lines, paged, opening/closing; balance is debit − credit, so capital held shows
-- as a negative number and the screen flips the sign).
create or replace function public.founder_statement(
  p_founder uuid, p_from date default null, p_to date default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() and exists (
      select 1 from public.founders where id = p_founder and school_id = public.auth_school_id()) then
    public.ledger_lines(null, 'founder', p_founder, p_from, p_to, p_limit, p_offset)
    || jsonb_build_object(
      'founder', (select jsonb_build_object('id', o.id, 'name', o.name, 'phone', o.phone, 'address', o.address,
                    'share_percent', o.share_percent, 'is_active', o.is_active)
                  from public.founders o where o.id = p_founder),
      'school', (select jsonb_build_object('name', s.name, 'address', s.address)
                 from public.schools s where s.id = public.auth_school_id()),
      'balance_paisa', public.founder_balance(p_founder)) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): writes through the service role with the actor; reads for app users.
-- ---------------------------------------------------------------------------
revoke execute on function public.founder_balance(uuid) from public, anon, authenticated;
revoke execute on function public.is_plain_account(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.founder_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.founder_set_active(uuid, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.founder_delete(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.post_founder_entry(uuid, uuid, date, text, bigint, text, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.on_entry_reversed_t2(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.day_book_t2(date) from public, anon, authenticated;
revoke execute on function public.reconciliation_t2(date) from public, anon, authenticated;
grant execute on function public.founder_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.founder_set_active(uuid, uuid, boolean, text) to service_role;
grant execute on function public.founder_delete(uuid, uuid, text) to service_role;
grant execute on function public.post_founder_entry(uuid, uuid, date, text, bigint, text, uuid, text, text, text, text, text)
  to service_role;

revoke execute on function public.day_book(date) from public, anon;
revoke execute on function public.reconciliation(date) from public, anon;
revoke execute on function public.list_founders(text, boolean, integer, integer) from public, anon;
revoke execute on function public.list_founder_entries(date, date, text, uuid, integer, integer) from public, anon;
revoke execute on function public.founder_statement(uuid, date, date, integer, integer) from public, anon;
grant execute on function public.day_book(date) to authenticated;
grant execute on function public.reconciliation(date) to authenticated;
grant execute on function public.list_founders(text, boolean, integer, integer) to authenticated;
grant execute on function public.list_founder_entries(date, date, text, uuid, integer, integer) to authenticated;
grant execute on function public.founder_statement(uuid, date, date, integer, integer) to authenticated;
