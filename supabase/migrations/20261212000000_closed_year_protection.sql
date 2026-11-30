-- T3.9c Closed-year protection (D-034, D-039, D-040, D-041; D-119).
-- 1. Ledger: nothing may be posted into, or changed in, a CLOSED fiscal year, whatever the
--    path (triggers on journal_entries and journal_lines). A closed-year entry is never
--    reversed in place: correct_closed_entry() posts the opposite lines as an ADJUSTMENT
--    dated in the OPEN year, linked to the original, with a reason; Owner only; audited.
--    Any adjustment (student or ledger) of a closed-year entry is Owner only (trigger).
-- 2. Back-dating: a date in a closed year is refused for everyone (check_entry_date and the
--    triggers); a date in the previous year while it is open follows the back-date settings.
-- 3. Year-end reminder data for Owner, Manager and Accountant (year_end_reminder()).
-- 4. Number series: "restart each fiscal year" per series; a change applies at the first
--    use in a new fiscal year (pending until then); existing series move to "off" from
--    their next fiscal year; the continuous counter starts after the highest number used.

-- ---------------------------------------------------------------------------
-- 1 + 2. Ledger guards
-- ---------------------------------------------------------------------------
create or replace function public.fiscal_year_is_closed(p_fy uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select status = 'closed' from public.fiscal_years where id = p_fy), false);
$$;

create or replace function public.journal_closed_year_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fy uuid;
begin
  if tg_table_name = 'journal_entries' then
    if tg_op = 'UPDATE' and public.fiscal_year_is_closed(old.fiscal_year_id) then
      raise exception 'CLOSED_PERIOD: entries of a closed fiscal year cannot be changed or reversed; post a correction in the open year'
        using errcode = 'P0001';
    end if;
    if tg_op = 'INSERT' then
      if public.fiscal_year_is_closed(new.fiscal_year_id) then
        raise exception 'CLOSED_PERIOD: % is in a closed fiscal year', new.entry_date using errcode = 'P0001';
      end if;
      if not exists (select 1 from public.fiscal_years f where f.id = new.fiscal_year_id
                     and f.school_id = new.school_id and new.entry_date between f.start_date and f.end_date) then
        raise exception 'the entry date is outside its fiscal year' using errcode = '23514';
      end if;
    end if;
    return new;
  end if;
  select e.fiscal_year_id into v_fy from public.journal_entries e where e.id = new.entry_id;
  if public.fiscal_year_is_closed(v_fy) then
    raise exception 'CLOSED_PERIOD: lines cannot be added to a closed fiscal year' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger journal_entries_closed_year before insert or update on public.journal_entries
  for each row execute function public.journal_closed_year_guard();
create trigger journal_lines_closed_year before insert on public.journal_lines
  for each row execute function public.journal_closed_year_guard();

-- Adjustments of a closed-year entry: Owner only, and the adjustment is in an open year.
alter table public.entry_adjustments drop constraint if exists entry_adjustments_kind_check;
alter table public.entry_adjustments add constraint entry_adjustments_kind_check
  check (kind in ('student', 'ledger', 'closed_year_reversal'));
alter table public.entry_adjustments drop constraint entry_adjustments_shape;
alter table public.entry_adjustments add constraint entry_adjustments_shape check (
  (kind = 'student' and student_id is not null and direction is not null)
  or (kind = 'ledger' and debit_account_id is not null and credit_account_id is not null
      and debit_account_id <> credit_account_id)
  or kind = 'closed_year_reversal');

create or replace function public.entry_adjustments_closed_year_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.fiscal_year_is_closed((select fiscal_year_id from public.journal_entries where id = new.original_entry_id)) then
    if not exists (select 1 from public.user_roles r where r.user_id = new.created_by
                   and r.school_id = new.school_id and r.role = 'owner') then
      raise exception 'only the Owner can correct an entry of a closed fiscal year' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;
create trigger entry_adjustments_closed_year before insert on public.entry_adjustments
  for each row execute function public.entry_adjustments_closed_year_guard();

-- The correction of a closed-year entry: its opposite lines as an adjustment dated in the
-- open year (default today). Ordinary accounts only (student dues, suppliers, stock and
-- salary balances use their own adjustment screens). Idempotent by key.
create or replace function public.correct_closed_entry(
  p_actor uuid, p_entry uuid, p_reason text, p_date date, p_idempotency_key text, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_old public.journal_entries;
  v_existing public.entry_adjustments;
  v_id uuid := gen_random_uuid();
  v_entry uuid;
  v_amount bigint;
  v_date date := coalesce(p_date, public.kathmandu_today());
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.entry_adjustments where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'journal_entry_id', v_existing.adjustment_entry_id, 'repeated', true);
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  select * into v_old from public.journal_entries where id = p_entry and school_id = v_school;
  if v_old.id is null then
    raise exception 'entry not found' using errcode = 'P0002';
  end if;
  if not public.fiscal_year_is_closed(v_old.fiscal_year_id) then
    raise exception 'this entry is in an open year; reverse it instead' using errcode = '23514';
  end if;
  if v_old.status = 'reversed' or v_old.reversal_of is not null then
    raise exception 'correct a posted entry, not a reversed one or a reversal' using errcode = '23514';
  end if;
  if exists (select 1 from public.entry_adjustments where original_entry_id = v_old.id and kind = 'closed_year_reversal') then
    raise exception 'this entry is already corrected in an open year' using errcode = '23514';
  end if;
  if exists (select 1 from public.journal_lines l where l.entry_id = v_old.id
             and not public.is_plain_account(v_school, l.account_id)) then
    raise exception 'this entry touches student, supplier, stock or salary balances; use their adjustment screen'
      using errcode = '23514';
  end if;
  select sum(debit_paisa) into v_amount from public.journal_lines where entry_id = v_old.id;
  v_entry := public.post_journal(v_school, p_actor, v_date,
    'Correction of #' || v_old.entry_no || ' (closed year): ' || btrim(p_reason), 'adjustment', v_id,
    (select jsonb_agg(jsonb_build_object('account_id', l.account_id, 'debit_paisa', l.credit_paisa,
       'credit_paisa', l.debit_paisa, 'party_type', l.party_type, 'party_id', l.party_id, 'memo', l.memo) order by l.id)
     from public.journal_lines l where l.entry_id = v_old.id),
    'adjc:' || p_idempotency_key, p_reason, v_old.document_no, null, v_old.id);
  insert into public.entry_adjustments (id, school_id, original_entry_id, adjustment_entry_id, kind, amount_paisa,
    adjusted_on, reason, idempotency_key, created_by)
  values (v_id, v_school, v_old.id, v_entry, 'closed_year_reversal', v_amount, v_date, btrim(p_reason),
    p_idempotency_key, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'correct_closed', 'journal_entries', v_old.id::text,
          jsonb_build_object('adjustment', v_entry, 'amount_paisa', v_amount, 'date', v_date,
                             'reason', btrim(p_reason)), p_ip);
  return jsonb_build_object('id', v_id, 'journal_entry_id', v_entry, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Year-end reminder (D-041): O/M/A; from N days before the year end (setting
--    year_end_reminder_days) and, after the end, while the old year is still open.
-- ---------------------------------------------------------------------------
create or replace function public.year_end_reminder()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select public.auth_school_id() as school,
           (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')) as staff
  ),
  d as (
    select coalesce((public.effective_settings(me.school, public.kathmandu_today()) ->> 'year_end_reminder_days')::integer, 15) as days
    from me
  ),
  y as (
    select f.id, f.label_bs, f.end_date, f.status, (f.end_date - public.kathmandu_today()) as days_left
    from me, d, public.fiscal_years f
    where f.school_id = me.school and f.status <> 'closed'
      and public.kathmandu_today() >= f.end_date - d.days
    order by f.end_date limit 1
  )
  select case when (select school from me) is null or not (select staff from me) or not exists (select 1 from y)
         then null
         else (select jsonb_build_object('fiscal_year_id', y.id, 'label', y.label_bs, 'end_date', y.end_date,
                 'days_left', y.days_left, 'after_end', y.days_left < 0) from y) end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Number series restart per fiscal year
-- ---------------------------------------------------------------------------
alter table public.number_series add column restart_each_year_next boolean;

-- A change of restart_each_year on a series already used this fiscal year waits for the
-- first use in the next fiscal year (no number reused or skipped inside a year).
create or replace function public.number_series_restart_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fy public.fiscal_years;
begin
  if new.restart_each_year is not distinct from old.restart_each_year then
    return new;
  end if;
  select * into v_fy from public.fiscal_years
  where school_id = new.school_id and public.kathmandu_today() between start_date and end_date;
  if v_fy.id is not null and exists (
       select 1 from public.number_series_counters c where c.series_id = new.id and c.last_no > 0
         and (c.fiscal_year_id = v_fy.id or (c.fiscal_year_id is null and c.updated_at::date >= v_fy.start_date))) then
    new.restart_each_year_next := new.restart_each_year;
    new.restart_each_year := old.restart_each_year;
  else
    new.restart_each_year_next := null;
  end if;
  return new;
end;
$$;
create trigger number_series_restart before update of restart_each_year on public.number_series
  for each row execute function public.number_series_restart_guard();

-- Existing series: "restart each fiscal year" goes off from their next fiscal year.
update public.number_series set restart_each_year_next = false where restart_each_year;

create or replace function public.next_document_no(p_school uuid, p_type text, p_date date)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_series public.number_series;
  v_fy uuid;
  v_label text;
  v_counter uuid;
  v_last bigint;
  v_next bigint;
  v_text text;
begin
  v_series := public.series_for(p_school, p_type, p_date);
  if v_series.id is null then
    if exists (select 1 from public.number_series where school_id = p_school and document_type = p_type) then
      raise exception 'SERIES_CLOSED: no number series is valid for this date; ask the Owner or Accountant to set one in Number series'
        using errcode = 'P0001';
    end if;
    if p_type = 'student_no' then
      raise exception 'no student number series is set' using errcode = 'P0002';
    end if;
    insert into public.number_series (school_id, document_type, kind, prefix, body_length, start_no)
    values (p_school, p_type, 'auto', public.default_series_prefix(p_type), 6, 1)
    returning * into v_series;
  end if;
  -- One writer per series at a time (gap-free).
  perform 1 from public.number_series where id = v_series.id for update;
  v_fy := public.fiscal_year_for(p_school, p_date);
  select label_bs into v_label from public.fiscal_years where id = v_fy;
  -- A pending change of "restart each fiscal year" applies at the first use in a new
  -- fiscal year (D-119): only when this series has no counter for this year yet.
  if v_series.restart_each_year_next is not null
     and not exists (select 1 from public.number_series_counters c
                     where c.series_id = v_series.id and c.fiscal_year_id = v_fy)
     and not exists (select 1 from public.number_series_counters c
                     where c.series_id = v_series.id and c.fiscal_year_id is null and c.updated_at::date
                       >= (select start_date from public.fiscal_years where id = v_fy)) then
    update public.number_series set restart_each_year = restart_each_year_next, restart_each_year_next = null
    where id = v_series.id returning * into v_series;
  end if;
  -- The continuous counter starts after the highest number ever used in this series, so
  -- a series switched from yearly restart to continuous never reuses a number.
  insert into public.number_series_counters (school_id, series_id, fiscal_year_id, last_no)
  values (p_school, v_series.id, case when v_series.restart_each_year then v_fy end,
          case when v_series.restart_each_year then 0
               else coalesce((select max(c.last_no) from public.number_series_counters c
                              where c.series_id = v_series.id), 0) end)
  on conflict do nothing;
  select id, last_no into v_counter, v_last from public.number_series_counters
  where series_id = v_series.id
    and fiscal_year_id is not distinct from (case when v_series.restart_each_year then v_fy end)
  for update;
  v_next := greatest(v_last + 1, v_series.start_no);
  if v_series.end_no is not null and v_next > v_series.end_no then
    raise exception 'SERIES_CLOSED: the number series has reached its end number %; ask the Owner or Accountant to add a new series', v_series.end_no
      using errcode = 'P0001';
  end if;
  v_text := public.format_series_no(v_series, v_next, v_label);
  if v_series.total_length is not null and length(v_text) > v_series.total_length then
    raise exception 'SERIES_CLOSED: the next number % is longer than the series allows', v_text
      using errcode = 'P0001';
  end if;
  update public.number_series_counters set last_no = v_next, updated_at = now() where id = v_counter;
  return v_text;
end;
$$;
revoke execute on function public.fiscal_year_is_closed(uuid) from public, anon, authenticated;
revoke execute on function public.journal_closed_year_guard() from public, anon, authenticated;
revoke execute on function public.entry_adjustments_closed_year_guard() from public, anon, authenticated;
revoke execute on function public.correct_closed_entry(uuid, uuid, text, date, text, text) from public, anon, authenticated;
revoke execute on function public.year_end_reminder() from public, anon, authenticated;
revoke execute on function public.number_series_restart_guard() from public, anon, authenticated;
revoke execute on function public.next_document_no(uuid, text, date) from public, anon, authenticated;
grant execute on function public.correct_closed_entry(uuid, uuid, text, date, text, text) to service_role;
grant execute on function public.year_end_reminder() to authenticated;
