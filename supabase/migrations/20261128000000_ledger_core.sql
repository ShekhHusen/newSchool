-- T1.10 Ledger core (D-005, ARCHITECTURE §4.4 and §5, SECURITY §4).
-- journal_entries + journal_lines: double entry, integer paisa, balanced per entry
-- (checked in post_journal and again by a deferred constraint trigger), immutable once
-- posted (triggers block edits and deletes; the only change allowed is marking an entry
-- reversed). Corrections are reversals (exact opposite entry) or adjustments (a linked
-- entry with a reason). Day closes (T1.19) lock cash and bank movements of a date.
-- post_journal() is internal: every money function calls it inside its own transaction
-- with the actor checked first. Idempotency: one entry per (school, idempotency key).

create type public.entry_status as enum ('posted', 'reversed');

create table public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  entry_no bigint generated always as identity,
  entry_date date not null,
  fiscal_year_id uuid not null references public.fiscal_years (id),
  narration text not null check (length(btrim(narration)) between 1 and 500),
  source_type text not null check (source_type ~ '^[a-z_]{1,40}$'),
  source_id uuid,
  document_no text,
  status public.entry_status not null default 'posted',
  reversal_of uuid references public.journal_entries (id),
  reversed_by uuid references public.journal_entries (id),
  adjustment_of uuid references public.journal_entries (id),
  reason text check (reason is null or length(reason) <= 500),
  touches_cash_bank boolean not null default false,
  prior_year_ref text,
  idempotency_key text check (idempotency_key is null or length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create unique index journal_entries_idem_key on public.journal_entries (school_id, idempotency_key)
  where idempotency_key is not null;
create index journal_entries_school_date_idx on public.journal_entries (school_id, entry_date, entry_no);
create index journal_entries_source_idx on public.journal_entries (source_type, source_id);
create index journal_entries_year_idx on public.journal_entries (fiscal_year_id);
create index journal_entries_reversal_idx on public.journal_entries (reversal_of);
create index journal_entries_reversed_by_idx on public.journal_entries (reversed_by);
create index journal_entries_adjustment_idx on public.journal_entries (adjustment_of);
create index journal_entries_created_by_idx on public.journal_entries (created_by);

create table public.journal_lines (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  entry_id uuid not null references public.journal_entries (id),
  entry_date date not null,
  account_id uuid not null references public.accounts (id),
  debit_paisa bigint not null default 0 check (debit_paisa >= 0),
  credit_paisa bigint not null default 0 check (credit_paisa >= 0),
  party_type text check (party_type is null or party_type in ('student', 'employee', 'supplier', 'founder')),
  party_id uuid,
  memo text check (memo is null or length(memo) <= 200),
  constraint journal_lines_one_side check ((debit_paisa > 0) <> (credit_paisa > 0)),
  constraint journal_lines_party check ((party_type is null) = (party_id is null))
);
create index journal_lines_entry_idx on public.journal_lines (entry_id);
create index journal_lines_account_date_idx on public.journal_lines (account_id, entry_date, id);
create index journal_lines_party_idx on public.journal_lines (party_type, party_id, entry_date, id)
  where party_id is not null;
create index journal_lines_school_date_idx on public.journal_lines (school_id, entry_date, id);

-- Day closing (T1.19 uses it; posting checks it from the start).
create table public.day_closes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  close_date date not null,
  cash_system_paisa bigint not null,
  cash_counted_paisa bigint not null,
  difference_paisa bigint not null,
  bank_snapshot jsonb not null default '[]'::jsonb,
  note text check (note is null or length(note) <= 500),
  closed_by uuid references auth.users (id),
  closed_at timestamptz not null default now(),
  reopened_by uuid references auth.users (id),
  reopened_at timestamptz,
  reopen_reason text check (reopen_reason is null or length(reopen_reason) <= 300),
  idempotency_key text
);
-- One active close per date; a reopened close stays as history.
create unique index day_closes_active_key on public.day_closes (school_id, close_date) where reopened_at is null;
create unique index day_closes_idem_key on public.day_closes (school_id, idempotency_key) where idempotency_key is not null;
create index day_closes_closed_by_idx on public.day_closes (closed_by);
create index day_closes_reopened_by_idx on public.day_closes (reopened_by);

-- ---------------------------------------------------------------------------
-- Integrity triggers
-- ---------------------------------------------------------------------------
-- Every entry balances (deferred: checked at commit, after all its lines are in).
create or replace function public.journal_entry_balanced()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_debit bigint;
  v_credit bigint;
  v_count integer;
begin
  select coalesce(sum(debit_paisa), 0), coalesce(sum(credit_paisa), 0), count(*)
  into v_debit, v_credit, v_count
  from public.journal_lines where entry_id = new.entry_id;
  if v_debit <> v_credit or v_count < 2 then
    raise exception 'journal entry is not balanced (debit %, credit %)', v_debit, v_credit
      using errcode = '23514';
  end if;
  return null;
end;
$$;
create constraint trigger journal_lines_balanced after insert on public.journal_lines
  deferrable initially deferred for each row execute function public.journal_entry_balanced();

-- Posted rows never change: lines never; entries only posted -> reversed (+ reversed_by).
create or replace function public.journal_block_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_table_name = 'journal_lines' or tg_op <> 'UPDATE' then
    raise exception 'posted ledger rows cannot be changed or deleted; reverse or adjust instead'
      using errcode = '42501';
  end if;
  if old.status = 'posted' and new.status = 'reversed' and new.reversed_by is not null
     and (to_jsonb(new) - 'status' - 'reversed_by') = (to_jsonb(old) - 'status' - 'reversed_by') then
    return new;
  end if;
  raise exception 'posted ledger rows cannot be changed; reverse or adjust instead' using errcode = '42501';
end;
$$;
create trigger journal_lines_block_change before update or delete on public.journal_lines
  for each row execute function public.journal_block_change();
create trigger journal_entries_block_change before update or delete on public.journal_entries
  for each row execute function public.journal_block_change();
create trigger journal_lines_block_truncate before truncate on public.journal_lines
  for each statement execute function public.journal_block_change();
create trigger journal_entries_block_truncate before truncate on public.journal_entries
  for each statement execute function public.journal_block_change();

-- ---------------------------------------------------------------------------
-- RLS: Owner, Manager, Accountant read; nobody writes directly.
-- ---------------------------------------------------------------------------
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.day_closes enable row level security;
revoke all on public.journal_entries, public.journal_lines, public.day_closes from public, anon, authenticated;
grant select on public.journal_entries, public.journal_lines, public.day_closes to authenticated;
grant select, insert on public.journal_entries, public.journal_lines to service_role;
grant select, insert, update on public.day_closes to service_role;
create policy journal_entries_select on public.journal_entries for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy journal_lines_select on public.journal_lines for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy day_closes_select on public.day_closes for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Cash in Hand or a bank's ledger account (the accounts a day close locks).
create or replace function public.is_cash_bank_account(p_account uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.accounts a where a.id = p_account and a.system_key = 'cash')
      or exists (select 1 from public.bank_accounts b where b.ledger_account_id = p_account);
$$;

create or replace function public.is_day_closed(p_school uuid, p_date date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.day_closes
                 where school_id = p_school and close_date = p_date and reopened_at is null);
$$;

-- The ledger account of a payment method: cash, or the chosen active bank account.
create or replace function public.money_account(p_school uuid, p_method text, p_bank uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if p_method = 'cash' then
    return public.system_account(p_school, 'cash');
  end if;
  if p_method not in ('bank', 'cheque', 'ewallet') then
    raise exception 'unknown payment method %', p_method using errcode = '22023';
  end if;
  select ledger_account_id into v_id from public.bank_accounts
  where id = p_bank and school_id = p_school and is_active;
  if v_id is null then
    raise exception 'choose an active bank account for % payments', p_method using errcode = '22023';
  end if;
  return v_id;
end;
$$;

-- Back-dating and closed-period rules (ARCHITECTURE §18, D-040, D-056) for an entry date.
create or replace function public.check_entry_date(
  p_school uuid, p_date date, p_cash_bank boolean, p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_today date := public.kathmandu_today();
  v_settings jsonb := public.effective_settings(p_school, v_today);
  v_fy uuid;
  v_status public.year_status;
  v_max integer := nullif(v_settings ->> 'backdating_max_days', '')::integer;
begin
  if p_date is null then
    raise exception 'give the entry date' using errcode = '22023';
  end if;
  if p_date > v_today then
    raise exception 'an entry cannot be dated after today' using errcode = '22023';
  end if;
  v_fy := public.fiscal_year_for(p_school, p_date);
  select status into v_status from public.fiscal_years where id = v_fy;
  if v_status = 'closed' then
    raise exception 'CLOSED_PERIOD: % is in a closed fiscal year; post an adjustment dated in the open year', p_date
      using errcode = 'P0001';
  end if;
  if p_date < v_today then
    if p_cash_bank and coalesce((v_settings ->> 'block_backdated_cash_bank')::boolean, false) then
      raise exception 'BACKDATED: back-dated cash and bank entries are switched off; date it today'
        using errcode = 'P0001';
    end if;
    if coalesce((v_settings ->> 'backdating_requires_reason')::boolean, true)
       and length(btrim(coalesce(p_reason, ''))) < 3 then
      raise exception 'BACKDATED: an entry dated before today needs a reason' using errcode = 'P0001';
    end if;
    if v_max is not null and p_date < v_today - v_max then
      raise exception 'BACKDATED: entries can be dated at most % days back', v_max using errcode = 'P0001';
    end if;
  end if;
  if p_cash_bank and public.is_day_closed(p_school, p_date) then
    raise exception 'DAY_CLOSED: % is closed for cash and bank; date it today or ask the Owner to reopen the day', p_date
      using errcode = 'P0001';
  end if;
  return v_fy;
end;
$$;

-- ---------------------------------------------------------------------------
-- post_journal: the one way lines get into the ledger. p_lines: [{ account_id,
-- debit_paisa | credit_paisa, party_type?, party_id?, memo? }]. Returns the entry id;
-- the same idempotency key returns the first entry again.
-- ---------------------------------------------------------------------------
create or replace function public.post_journal(
  p_school uuid,
  p_actor uuid,
  p_date date,
  p_narration text,
  p_source_type text,
  p_source_id uuid,
  p_lines jsonb,
  p_idempotency_key text default null,
  p_reason text default null,
  p_document_no text default null,
  p_reversal_of uuid default null,
  p_adjustment_of uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_fy uuid;
  v_line jsonb;
  v_debit bigint := 0;
  v_credit bigint := 0;
  v_cash_bank boolean := false;
begin
  if p_idempotency_key is not null then
    select id into v_id from public.journal_entries
    where school_id = p_school and idempotency_key = p_idempotency_key;
    if v_id is not null then
      return v_id;
    end if;
  end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 then
    raise exception 'an entry needs at least two lines' using errcode = '22023';
  end if;
  for v_line in select * from jsonb_array_elements(p_lines) loop
    if coalesce((v_line ->> 'debit_paisa')::bigint, 0) < 0 or coalesce((v_line ->> 'credit_paisa')::bigint, 0) < 0
       or (coalesce((v_line ->> 'debit_paisa')::bigint, 0) > 0) = (coalesce((v_line ->> 'credit_paisa')::bigint, 0) > 0) then
      raise exception 'each line has either a debit or a credit above zero' using errcode = '22023';
    end if;
    if not exists (select 1 from public.accounts
                   where id = (v_line ->> 'account_id')::uuid and school_id = p_school) then
      raise exception 'account not found' using errcode = 'P0002';
    end if;
    v_debit := v_debit + coalesce((v_line ->> 'debit_paisa')::bigint, 0);
    v_credit := v_credit + coalesce((v_line ->> 'credit_paisa')::bigint, 0);
    v_cash_bank := v_cash_bank or public.is_cash_bank_account((v_line ->> 'account_id')::uuid);
  end loop;
  if v_debit <> v_credit then
    raise exception 'journal entry is not balanced (debit %, credit %)', v_debit, v_credit using errcode = '23514';
  end if;
  v_fy := public.check_entry_date(p_school, p_date, v_cash_bank, p_reason);

  insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type,
    source_id, document_no, reason, touches_cash_bank, idempotency_key, created_by, reversal_of, adjustment_of)
  values (p_school, p_date, v_fy, btrim(p_narration), p_source_type, p_source_id, p_document_no,
    nullif(btrim(coalesce(p_reason, '')), ''), v_cash_bank, p_idempotency_key, p_actor,
    p_reversal_of, p_adjustment_of)
  returning id into v_id;
  insert into public.journal_lines (school_id, entry_id, entry_date, account_id, debit_paisa,
    credit_paisa, party_type, party_id, memo)
  select p_school, v_id, p_date, (l ->> 'account_id')::uuid, coalesce((l ->> 'debit_paisa')::bigint, 0),
         coalesce((l ->> 'credit_paisa')::bigint, 0), l ->> 'party_type', (l ->> 'party_id')::uuid,
         nullif(l ->> 'memo', '')
  from jsonb_array_elements(p_lines) l;
  return v_id;
end;
$$;

-- Manual journal entry (O/A), e.g. a correction between two accounts; audited.
create or replace function public.post_manual_journal(
  p_actor uuid, p_date date, p_narration text, p_lines jsonb, p_idempotency_key text,
  p_reason text default null, p_ip text default null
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
  v_id := public.post_journal(v_school, p_actor, p_date, p_narration, 'manual', null, p_lines,
                              p_idempotency_key, p_reason);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'post', 'journal_entries', v_id::text,
          jsonb_build_object('entry_date', p_date, 'narration', p_narration, 'lines', p_lines), p_ip);
  return v_id;
end;
$$;

-- Source documents hook into reversal here (receipts, vouchers, dues… add their branch).
create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  return;
end;
$$;

-- Reverse (O/A, FR-19): exact opposite lines dated p_date (default today), linked both
-- ways; the original keeps its number and shows REVERSED. Reason required; audited.
create or replace function public.reverse_entry(
  p_actor uuid, p_entry uuid, p_reason text, p_date date default null, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_old public.journal_entries;
  v_new uuid;
  v_date date := coalesce(p_date, public.kathmandu_today());
  v_closed boolean;
begin
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  select * into v_old from public.journal_entries where id = p_entry and school_id = v_school for update;
  if v_old.id is null then
    raise exception 'entry not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'reversed' then
    raise exception 'this entry is already reversed' using errcode = '23514';
  end if;
  if v_old.reversal_of is not null then
    raise exception 'a reversal cannot be reversed; post a new entry instead' using errcode = '23514';
  end if;
  select status = 'closed' into v_closed from public.fiscal_years where id = v_old.fiscal_year_id;
  if v_closed then
    raise exception 'CLOSED_PERIOD: this entry is in a closed fiscal year; post an adjustment in the open year'
      using errcode = 'P0001';
  end if;
  v_new := public.post_journal(v_school, p_actor, v_date, 'Reversal of #' || v_old.entry_no || ': ' || btrim(p_reason),
    'reversal', v_old.source_id,
    (select jsonb_agg(jsonb_build_object('account_id', l.account_id, 'debit_paisa', l.credit_paisa,
       'credit_paisa', l.debit_paisa, 'party_type', l.party_type, 'party_id', l.party_id, 'memo', l.memo) order by l.id)
     from public.journal_lines l where l.entry_id = v_old.id),
    null, p_reason, v_old.document_no, v_old.id);
  update public.journal_entries set status = 'reversed', reversed_by = v_new where id = v_old.id;
  perform public.on_entry_reversed(v_old, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'reverse', 'journal_entries', v_old.id::text,
          jsonb_build_object('status', 'posted', 'entry_no', v_old.entry_no),
          jsonb_build_object('status', 'reversed', 'reversed_by', v_new, 'reason', btrim(p_reason)), p_ip);
  return v_new;
end;
$$;

-- Adjust (O/A, FR-19): a separate entry linked to the original, with a reason. For an
-- original in a closed fiscal year it is dated in the open year and carries a prior-year
-- reference (D-034). p_lines as in post_journal.
create or replace function public.post_adjustment(
  p_actor uuid, p_entry uuid, p_lines jsonb, p_reason text, p_date date default null,
  p_idempotency_key text default null, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_old public.journal_entries;
  v_new uuid;
begin
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  select * into v_old from public.journal_entries where id = p_entry and school_id = v_school;
  if v_old.id is null then
    raise exception 'entry not found' using errcode = 'P0002';
  end if;
  v_new := public.post_journal(v_school, p_actor, coalesce(p_date, public.kathmandu_today()),
    'Adjustment of #' || v_old.entry_no || ': ' || btrim(p_reason), 'adjustment', v_old.source_id,
    p_lines, p_idempotency_key, p_reason, v_old.document_no, null, v_old.id);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'adjust', 'journal_entries', v_old.id::text,
          jsonb_build_object('adjustment', v_new, 'reason', btrim(p_reason), 'lines', p_lines), p_ip);
  return v_new;
end;
$$;

-- Trial balance as of a date (O/M/A): per account debit, credit and balance; the totals
-- are equal whenever the ledger is whole.
create or replace function public.trial_balance(p_as_of date default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with t as (
    select a.id, a.code, a.name, a.type, coalesce(sum(l.debit_paisa), 0) as debit,
           coalesce(sum(l.credit_paisa), 0) as credit
    from public.accounts a
    left join public.journal_lines l on l.account_id = a.id
      and l.entry_date <= coalesce(p_as_of, public.kathmandu_today())
    where a.school_id = public.auth_school_id()
    group by a.id)
  select case when public.is_office() then jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'code', code, 'name', name,
      'type', type, 'debit_paisa', debit, 'credit_paisa', credit, 'balance_paisa', debit - credit)
      order by code) from t where debit <> 0 or credit <> 0), '[]'::jsonb),
    'total_debit_paisa', (select coalesce(sum(debit), 0) from t),
    'total_credit_paisa', (select coalesce(sum(credit), 0) from t)) end;
$$;

-- Ledger of one account or one party (O/M/A), paged by (date, line id), with the opening
-- balance before p_from and the running balance (debit minus credit).
create or replace function public.ledger_lines(
  p_account uuid default null, p_party_type text default null, p_party_id uuid default null,
  p_from date default null, p_to date default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (
    select l.*, e.entry_no, e.narration, e.document_no, e.status, e.source_type, a.name as account_name
    from public.journal_lines l
    join public.journal_entries e on e.id = l.entry_id
    join public.accounts a on a.id = l.account_id
    where l.school_id = public.auth_school_id()
      and (p_account is null or l.account_id = p_account)
      and (p_party_id is null or (l.party_type = p_party_type and l.party_id = p_party_id
           and (p_account is not null or a.system_key in ('student_receivable', 'supplier_payable',
                'employee_advances', 'salary_payable', 'founder_capital', 'founder_drawings'))))
      and (p_account is not null or p_party_id is not null)),
  opening as (select coalesce(sum(debit_paisa - credit_paisa), 0) as v from base
              where p_from is not null and entry_date < p_from),
  ranged as (select * from base where (p_from is null or entry_date >= p_from)
                                  and (p_to is null or entry_date <= p_to)),
  running as (select r.*, (select v from opening) + sum(r.debit_paisa - r.credit_paisa)
                over (order by r.entry_date, r.id) as balance from ranged r)
  select case when public.is_office() then jsonb_build_object(
    'opening_paisa', (select v from opening),
    'total_debit_paisa', (select coalesce(sum(debit_paisa), 0) from ranged),
    'total_credit_paisa', (select coalesce(sum(credit_paisa), 0) from ranged),
    'closing_paisa', (select v from opening) + (select coalesce(sum(debit_paisa - credit_paisa), 0) from ranged),
    'total', (select count(*) from ranged),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'entry_id', x.entry_id,
      'entry_no', x.entry_no, 'entry_date', x.entry_date, 'narration', x.narration, 'document_no', x.document_no,
      'account_name', x.account_name, 'debit_paisa', x.debit_paisa, 'credit_paisa', x.credit_paisa,
      'balance_paisa', x.balance, 'status', x.status, 'source_type', x.source_type) order by x.entry_date, x.id)
      from (select * from running order by entry_date, id
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Grants (D-072)
revoke execute on function public.journal_entry_balanced() from public, anon, authenticated, service_role;
revoke execute on function public.journal_block_change() from public, anon, authenticated, service_role;
revoke execute on function public.is_cash_bank_account(uuid) from public, anon, authenticated;
revoke execute on function public.is_day_closed(uuid, date) from public, anon, authenticated;
revoke execute on function public.money_account(uuid, text, uuid) from public, anon, authenticated;
revoke execute on function public.check_entry_date(uuid, date, boolean, text) from public, anon, authenticated;
revoke execute on function public.post_journal(uuid, uuid, date, text, text, uuid, jsonb, text, text, text, uuid, uuid)
  from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.post_manual_journal(uuid, date, text, jsonb, text, text, text) from public, anon, authenticated;
revoke execute on function public.reverse_entry(uuid, uuid, text, date, text) from public, anon, authenticated;
grant execute on function public.post_journal(uuid, uuid, date, text, text, uuid, jsonb, text, text, text, uuid, uuid) to service_role;
grant execute on function public.post_manual_journal(uuid, date, text, jsonb, text, text, text) to service_role;
grant execute on function public.reverse_entry(uuid, uuid, text, date, text) to service_role;
revoke execute on function public.post_adjustment(uuid, uuid, jsonb, text, date, text, text) from public, anon, authenticated;
grant execute on function public.post_adjustment(uuid, uuid, jsonb, text, date, text, text) to service_role;

revoke execute on function public.trial_balance(date) from public, anon;
revoke execute on function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) from public, anon;
grant execute on function public.trial_balance(date) to authenticated;
grant execute on function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) to authenticated;
