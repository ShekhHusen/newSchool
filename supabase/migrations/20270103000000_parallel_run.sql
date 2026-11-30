-- T7.6 parallel run (D-144, owner's choice 2026-11-28: money figures). For one month the
-- old software and SchoolFlow run side by side. Every working day the Accountant enters the
-- old software's figures; SchoolFlow shows its own figures for the same day and the
-- difference:
--   student receipts (count and total), journal receipts (count and total), cash in hand at
--   the end of the day, each active bank at the end of the day, and student dues (Student
--   Receivable; at least at each month end).
-- SchoolFlow's figures come from the ledger and the receipt tables (posted receipts only;
-- opening receipts excluded). Owner and Accountant enter, Owner / Manager / Accountant read.
-- Every change is audited. Nothing here posts to the ledger.

create table public.parallel_run_figures (
  school_id uuid not null references public.schools (id),
  day date not null,
  key text not null check (key ~ '^(student_receipts_count|student_receipts_total|journal_receipts_count|journal_receipts_total|cash|student_receivable|bank:[0-9a-f-]{36})$'),
  amount bigint not null,
  note text check (note is null or length(note) <= 200),
  updated_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  primary key (school_id, day, key)
);
create index parallel_run_figures_updated_by_idx on public.parallel_run_figures (updated_by);

alter table public.parallel_run_figures enable row level security;
revoke all on public.parallel_run_figures from public, anon, authenticated;
grant select, insert, update, delete on public.parallel_run_figures to service_role;
-- No direct reads: parallel_run_day() / parallel_run_days() check the role inside.

-- ---------------------------------------------------------------------------
-- SchoolFlow's own figures for a day (internal, no grant).
-- ---------------------------------------------------------------------------
create or replace function public.parallel_run_actuals(p_school uuid, p_day date)
returns table (key text, label text, kind text, sort integer, amount bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select 'student_receipts_count', 'Student receipts (count)', 'count', 1,
         count(*)::bigint
  from public.payments p
  where p.school_id = p_school and p.paid_on = p_day and p.status = 'posted' and p.receipt_no not like 'OPENING-%'
  union all
  select 'student_receipts_total', 'Student receipts (total)', 'money', 2, coalesce(sum(p.amount_paisa), 0)::bigint
  from public.payments p
  where p.school_id = p_school and p.paid_on = p_day and p.status = 'posted' and p.receipt_no not like 'OPENING-%'
  union all
  select 'journal_receipts_count', 'Journal receipts (count)', 'count', 3, count(*)::bigint
  from public.journal_receipts r
  where r.school_id = p_school and r.received_on = p_day and r.status = 'posted'
  union all
  select 'journal_receipts_total', 'Journal receipts (total)', 'money', 4, coalesce(sum(r.amount_paisa), 0)::bigint
  from public.journal_receipts r
  where r.school_id = p_school and r.received_on = p_day and r.status = 'posted'
  union all
  select 'cash', 'Cash in hand at the end of the day', 'money', 5,
         coalesce(public.account_balance_on(public.system_account(p_school, 'cash'), p_day), 0)
  union all
  select * from (
    select 'bank:' || b.id, 'Bank: ' || b.name, 'money', 6,
           coalesce(public.account_balance_on(b.ledger_account_id, p_day), 0)
    from public.bank_accounts b
    where b.school_id = p_school and b.is_active
    order by b.name) banks
  union all
  select 'student_receivable', 'Student dues (Student Receivable)', 'money', 7,
         coalesce(public.account_balance_on(public.system_account(p_school, 'student_receivable'), p_day), 0);
$$;

revoke execute on function public.parallel_run_actuals(uuid, date) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Write (service role; the role is checked inside). p_amount null removes the figure.
-- ---------------------------------------------------------------------------
create or replace function public.parallel_run_set(
  p_actor uuid, p_day date, p_key text, p_amount bigint, p_note text default null, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_before public.parallel_run_figures;
begin
  if p_day is null or p_day > public.kathmandu_today() then
    raise exception 'the day cannot be in the future' using errcode = '22023';
  end if;
  if p_key is null or p_key !~ '^(student_receipts_count|student_receipts_total|journal_receipts_count|journal_receipts_total|cash|student_receivable|bank:[0-9a-f-]{36})$' then
    raise exception 'unknown figure %', p_key using errcode = '22023';
  end if;
  if p_key like 'bank:%' and not exists (select 1 from public.bank_accounts
       where school_id = v_school and id = substring(p_key from 6)::uuid) then
    raise exception 'bank account not found' using errcode = 'P0002';
  end if;
  if p_key like '%_count' and p_amount is not null and p_amount < 0 then
    raise exception 'a count is zero or more' using errcode = '22023';
  end if;
  if length(coalesce(p_note, '')) > 200 then
    raise exception 'the note is at most 200 characters' using errcode = '22023';
  end if;

  select * into v_before from public.parallel_run_figures
  where school_id = v_school and day = p_day and key = p_key;
  if p_amount is null then
    delete from public.parallel_run_figures where school_id = v_school and day = p_day and key = p_key;
  else
    insert into public.parallel_run_figures as f (school_id, day, key, amount, note, updated_by, updated_at)
    values (v_school, p_day, p_key, p_amount, nullif(btrim(coalesce(p_note, '')), ''), p_actor, now())
    on conflict (school_id, day, key) do update set amount = excluded.amount, note = excluded.note,
      updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_amount is null then 'delete' else 'update' end,
          'parallel_run_figures', p_day::text || ' ' || p_key,
          case when v_before.school_id is null then null
               else jsonb_build_object('amount', v_before.amount, 'note', v_before.note) end,
          case when p_amount is null then null
               else jsonb_build_object('amount', p_amount, 'note', nullif(btrim(coalesce(p_note, '')), '')) end,
          p_ip);
end;
$$;

revoke execute on function public.parallel_run_set(uuid, date, text, bigint, text, text) from public, anon, authenticated;
grant execute on function public.parallel_run_set(uuid, date, text, bigint, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- Reads (signed-in; Owner, Manager, Accountant of the school).
-- ---------------------------------------------------------------------------
-- One day: every figure with the old value, SchoolFlow's value and the difference.
-- status: 'match' | 'differs' | 'missing' (old figure not entered). Student dues are
-- optional on ordinary days (entered at least at month end): missing there is 'optional'.
create or replace function public.parallel_run_day(p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_rows jsonb;
begin
  if v_school is null or not public.is_office() then
    raise exception 'only the Owner, Manager or Accountant sees the parallel run' using errcode = '42501';
  end if;
  if p_day is null then
    raise exception 'choose a day' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'key', a.key, 'label', a.label, 'kind', a.kind,
      'old', f.amount, 'new', a.amount,
      'difference', case when f.amount is null then null else a.amount - f.amount end,
      'note', f.note,
      'status', case when f.amount is null and a.key = 'student_receivable' then 'optional'
                     when f.amount is null then 'missing'
                     when f.amount = a.amount then 'match' else 'differs' end)
    order by a.sort, a.label), '[]'::jsonb)
  into v_rows
  from public.parallel_run_actuals(v_school, p_day) a
  left join public.parallel_run_figures f on f.school_id = v_school and f.day = p_day and f.key = a.key;

  return jsonb_build_object(
    'day', p_day,
    'rows', v_rows,
    'differs', (select count(*) from jsonb_array_elements(v_rows) r where r ->> 'status' = 'differs'),
    'missing', (select count(*) from jsonb_array_elements(v_rows) r where r ->> 'status' = 'missing'),
    'status', case
      when exists (select 1 from jsonb_array_elements(v_rows) r where r ->> 'status' = 'differs') then 'differs'
      when not exists (select 1 from public.parallel_run_figures f where f.school_id = v_school and f.day = p_day) then 'not_entered'
      when exists (select 1 from jsonb_array_elements(v_rows) r where r ->> 'status' = 'missing') then 'incomplete'
      else 'match' end);
end;
$$;

-- The days of a range, newest first, paged (D-047): each day's status and number of
-- differences, plus the counts over the whole range.
create or replace function public.parallel_run_days(
  p_from date, p_to date, p_limit integer default 31, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_days jsonb := '[]'::jsonb;
  v_day date;
  v_one jsonb;
  v_total integer;
  v_counts jsonb := jsonb_build_object('match', 0, 'differs', 0, 'incomplete', 0, 'not_entered', 0);
begin
  if v_school is null or not public.is_office() then
    raise exception 'only the Owner, Manager or Accountant sees the parallel run' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    raise exception 'choose a range of at most 93 days' using errcode = '22023';
  end if;
  v_total := p_to - p_from + 1;
  -- Every day of the range counts (at most 93 days, so this stays small).
  for v_day in select d::date from generate_series(p_to, p_from, interval '-1 day') d loop
    v_one := public.parallel_run_day(v_day);
    v_counts := jsonb_set(v_counts, array[v_one ->> 'status'], to_jsonb((v_counts ->> (v_one ->> 'status'))::int + 1));
    if (p_to - v_day) >= greatest(p_offset, 0) and (p_to - v_day) < greatest(p_offset, 0) + least(greatest(p_limit, 1), 100) then
      v_days := v_days || jsonb_build_object('day', v_day, 'status', v_one ->> 'status',
        'differs', v_one -> 'differs', 'missing', v_one -> 'missing');
    end if;
  end loop;
  return jsonb_build_object('total', v_total, 'counts', v_counts, 'rows', v_days);
end;
$$;

revoke execute on function public.parallel_run_day(date) from public, anon;
revoke execute on function public.parallel_run_days(date, date, integer, integer) from public, anon;
grant execute on function public.parallel_run_day(date) to authenticated;
grant execute on function public.parallel_run_days(date, date, integer, integer) to authenticated;
