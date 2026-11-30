-- T1.11b Custom number series (D-035, D-048, PRD FR-22, ARCHITECTURE §4.1).
-- A series is designed by the Owner or Accountant: type, prefix, suffix, body length
-- (zero padded), total length, start and end number, valid dates, restart each fiscal
-- year. next_document_no() gives the next number gap-free under a row lock, inside the
-- posting transaction (a failed posting rolls the counter back). Rules:
-- - Raise only: once a series is used, its start number can only be set above the
--   highest number used; it is never lowered.
-- - A series past its end number or outside its dates refuses new documents.
-- - Several series may exist for one document type; the active one valid for the entry
--   date with the latest start date is used.
-- - "{FY}" in the prefix or suffix is replaced by the fiscal year label (e.g. 2083/84).
-- - Without any series for a type, a default is created on first use:
--   {prefix}-{FY}-{6 digits}, restarting every fiscal year (PRD §6.4; prefixes SR, JR,
--   PV, PU, SP, SL, BL, D-084).

create table public.number_series (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  document_type text not null check (document_type in ('student_no', 'student_receipt',
    'journal_receipt', 'voucher', 'purchase', 'supplier_payment', 'sale', 'bill',
    'character_certificate', 'transfer_certificate', 'marksheet')),
  kind text not null default 'auto' check (kind in ('auto', 'numeric', 'alphanumeric')),
  prefix text not null default '' check (length(prefix) <= 20 and prefix ~ '^[A-Za-z0-9/._{} -]*$'),
  suffix text not null default '' check (length(suffix) <= 20 and suffix ~ '^[A-Za-z0-9/._{} -]*$'),
  body_length smallint not null default 6 check (body_length between 1 and 12),
  total_length smallint check (total_length is null or total_length between 1 and 40),
  start_no bigint not null default 1 check (start_no between 0 and 999999999999),
  end_no bigint check (end_no is null or end_no between 1 and 999999999999),
  valid_from date,
  valid_to date,
  restart_each_year boolean not null default true,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint number_series_range check (end_no is null or end_no >= start_no),
  constraint number_series_dates check (valid_to is null or valid_from is null or valid_to >= valid_from),
  constraint number_series_numeric check (kind <> 'numeric' or (prefix = '' and suffix = '')),
  constraint number_series_fy_token check (kind = 'auto' or (prefix not like '%{FY}%' and suffix not like '%{FY}%'))
);
create index number_series_school_type_idx on public.number_series (school_id, document_type);
create index number_series_created_by_idx on public.number_series (created_by);
create index number_series_updated_by_idx on public.number_series (updated_by);
create trigger number_series_set_updated_at before update on public.number_series
  for each row execute function public.set_updated_at();

-- Last number used per series and fiscal year (fiscal_year_id null when the series
-- does not restart).
create table public.number_series_counters (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  series_id uuid not null references public.number_series (id),
  fiscal_year_id uuid references public.fiscal_years (id),
  last_no bigint not null check (last_no >= 0),
  updated_at timestamptz not null default now()
);
create unique index number_series_counters_key on public.number_series_counters
  (series_id, coalesce(fiscal_year_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index number_series_counters_school_idx on public.number_series_counters (school_id);
create index number_series_counters_year_idx on public.number_series_counters (fiscal_year_id);

alter table public.number_series enable row level security;
alter table public.number_series_counters enable row level security;
revoke all on public.number_series, public.number_series_counters from public, anon, authenticated;
grant select on public.number_series, public.number_series_counters to authenticated;
grant select, insert, update on public.number_series, public.number_series_counters to service_role;
create policy number_series_select on public.number_series for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy number_series_counters_select on public.number_series_counters for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- Number text for a series: prefix + zero-padded body + suffix, "{FY}" replaced.
create or replace function public.format_series_no(p_series public.number_series, p_no bigint, p_fy_label text)
returns text
language sql
immutable
set search_path = ''
as $$
  select replace(p_series.prefix, '{FY}', coalesce(p_fy_label, ''))
      || lpad(p_no::text, greatest(p_series.body_length, length(p_no::text)), '0')
      || replace(p_series.suffix, '{FY}', coalesce(p_fy_label, ''));
$$;

-- Default series for a document type (D-084).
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
  end;
$$;

-- The series used for a document type on a date (null when none is valid).
create or replace function public.series_for(p_school uuid, p_type text, p_date date)
returns public.number_series
language sql
stable
security definer
set search_path = ''
as $$
  select s.* from public.number_series s
  where s.school_id = p_school and s.document_type = p_type and s.is_active
    and (s.valid_from is null or s.valid_from <= p_date)
    and (s.valid_to is null or s.valid_to >= p_date)
  order by s.valid_from desc nulls last, s.created_at desc
  limit 1;
$$;

-- Next number for a document, consumed now (call inside the posting transaction).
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
  insert into public.number_series_counters (school_id, series_id, fiscal_year_id, last_no)
  values (p_school, v_series.id, case when v_series.restart_each_year then v_fy end, 0)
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

-- The next number without using it (forms and the settings screen). Null when none.
create or replace function public.preview_document_no(p_type text, p_date date default null)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_on date := coalesce(p_date, public.kathmandu_today());
  v_series public.number_series;
  v_fy public.fiscal_years;
  v_last bigint;
begin
  if v_school is null or not public.is_office() then
    return null;
  end if;
  v_series := public.series_for(v_school, p_type, v_on);
  if v_series.id is null then
    return null;
  end if;
  select * into v_fy from public.fiscal_years where school_id = v_school and v_on between start_date and end_date;
  select last_no into v_last from public.number_series_counters
  where series_id = v_series.id
    and fiscal_year_id is not distinct from (case when v_series.restart_each_year then v_fy.id end);
  return public.format_series_no(v_series, greatest(coalesce(v_last, 0) + 1, v_series.start_no), v_fy.label_bs);
end;
$$;

-- The highest number used in a series (any year).
create or replace function public.series_last_used(p_series uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(max(last_no), 0) from public.number_series_counters where series_id = p_series;
$$;

-- Create or edit a series (Owner, Accountant), audited. Raise only once used.
create or replace function public.number_series_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_allowed text[] := array['document_type', 'kind', 'prefix', 'suffix', 'body_length', 'total_length',
    'start_no', 'end_no', 'valid_from', 'valid_to', 'restart_each_year', 'is_active'];
  v_key text;
  v_before jsonb;
  v_after jsonb;
  v_row public.number_series;
  v_used bigint;
  v_id uuid := p_id;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is null then
    v_row := jsonb_populate_record(null::public.number_series,
      jsonb_build_object('kind', 'auto', 'prefix', '', 'suffix', '', 'body_length', 6, 'start_no', 1,
                         'restart_each_year', true, 'is_active', true) || jsonb_strip_nulls(p_values));
    insert into public.number_series (school_id, document_type, kind, prefix, suffix, body_length,
      total_length, start_no, end_no, valid_from, valid_to, restart_each_year, is_active, created_by, updated_by)
    values (v_school, v_row.document_type, v_row.kind, v_row.prefix, v_row.suffix, v_row.body_length,
      v_row.total_length, v_row.start_no, v_row.end_no, v_row.valid_from, v_row.valid_to,
      v_row.restart_each_year, v_row.is_active, p_actor, p_actor)
    returning id into v_id;
  else
    select to_jsonb(s) into v_before from public.number_series s where s.id = v_id and s.school_id = v_school
    for update;
    if v_before is null then
      raise exception 'number series not found' using errcode = 'P0002';
    end if;
    if p_values ? 'document_type' and p_values ->> 'document_type' <> v_before ->> 'document_type' then
      raise exception 'the document type of a series cannot be changed' using errcode = '23514';
    end if;
    v_used := public.series_last_used(v_id);
    if p_values ? 'start_no' and (p_values ->> 'start_no')::bigint <> (v_before ->> 'start_no')::bigint
       and v_used > 0 and (p_values ->> 'start_no')::bigint <= v_used then
      raise exception 'numbers up to % are already used; the start number must be higher', v_used
        using errcode = '23514';
    end if;
    if p_values ? 'end_no' and p_values ->> 'end_no' is not null and (p_values ->> 'end_no')::bigint < v_used then
      raise exception 'numbers up to % are already used; the end number must not be lower', v_used
        using errcode = '23514';
    end if;
    select * into v_row from jsonb_populate_record(
      (select s from public.number_series s where s.id = v_id), p_values);
    update public.number_series s set kind = v_row.kind, prefix = coalesce(v_row.prefix, ''),
      suffix = coalesce(v_row.suffix, ''), body_length = v_row.body_length, total_length = v_row.total_length,
      start_no = v_row.start_no, end_no = v_row.end_no, valid_from = v_row.valid_from, valid_to = v_row.valid_to,
      restart_each_year = v_row.restart_each_year, is_active = v_row.is_active, updated_by = p_actor
    where s.id = v_id;
  end if;
  select to_jsonb(s) into v_after from public.number_series s where s.id = v_id;
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k) into v_before, v_after
  from unnest(v_allowed) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end, 'number_series',
            v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- Next number of one series today (ignores which series is current).
create or replace function public.preview_series_no(p_series uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select public.format_series_no(s, greatest(coalesce((
      select c.last_no from public.number_series_counters c
      where c.series_id = s.id and c.fiscal_year_id is not distinct from (case when s.restart_each_year then f.id end)), 0) + 1,
      s.start_no), f.label_bs)
  from public.number_series s
  left join public.fiscal_years f on f.school_id = s.school_id
    and public.kathmandu_today() between f.start_date and f.end_date
  where s.id = p_series and s.school_id = public.auth_school_id();
$$;

-- Series list for the settings screen (O, M, A read), with the next number and last used.
create or replace function public.list_number_series()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then coalesce((
    select jsonb_agg(to_jsonb(s) - 'school_id' - 'created_by' - 'updated_by'
      || jsonb_build_object('last_used', public.series_last_used(s.id),
                            'next_no', public.preview_series_no(s.id))
      order by s.document_type, s.valid_from nulls first, s.created_at)
    from public.number_series s where s.school_id = public.auth_school_id()), '[]'::jsonb) end;
$$;

-- ---------------------------------------------------------------------------
-- Student numbers follow a "student_no" series when one is set: the suggestion is the
-- series' next number, and saving that number uses it up (T1.8 + T1.11b).
-- ---------------------------------------------------------------------------
create or replace function public.student_next_no()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.preview_document_no('student_no'),
    'STU-' || lpad((coalesce((select max((substring(student_no from '^STU-(\d{1,9})$'))::bigint)
                              from public.students where school_id = public.auth_school_id()), 0) + 1)::text, 4, '0'));
$$;

create or replace function public.students_use_series_no()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_series public.number_series;
  v_fy public.fiscal_years;
  v_last bigint;
begin
  v_series := public.series_for(new.school_id, 'student_no', new.joined_on);
  if v_series.id is null then
    return new;
  end if;
  select * into v_fy from public.fiscal_years
  where school_id = new.school_id and new.joined_on between start_date and end_date;
  select last_no into v_last from public.number_series_counters
  where series_id = v_series.id
    and fiscal_year_id is not distinct from (case when v_series.restart_each_year then v_fy.id end);
  if lower(new.student_no) = lower(public.format_series_no(v_series,
       greatest(coalesce(v_last, 0) + 1, v_series.start_no), v_fy.label_bs)) then
    perform public.next_document_no(new.school_id, 'student_no', new.joined_on);
  end if;
  return new;
end;
$$;
create trigger students_use_series_no after insert on public.students
  for each row execute function public.students_use_series_no();

-- Grants (D-072)
revoke execute on function public.format_series_no(public.number_series, bigint, text) from public, anon, authenticated;
revoke execute on function public.default_series_prefix(text) from public, anon, authenticated;
revoke execute on function public.series_for(uuid, text, date) from public, anon, authenticated;
revoke execute on function public.next_document_no(uuid, text, date) from public, anon, authenticated;
revoke execute on function public.series_last_used(uuid) from public, anon, authenticated;
revoke execute on function public.students_use_series_no() from public, anon, authenticated, service_role;
revoke execute on function public.number_series_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.next_document_no(uuid, text, date) to service_role;
grant execute on function public.number_series_save(uuid, uuid, jsonb, text) to service_role;

revoke execute on function public.preview_document_no(text, date) from public, anon;
revoke execute on function public.preview_series_no(uuid) from public, anon;
revoke execute on function public.list_number_series() from public, anon;
grant execute on function public.preview_document_no(text, date) to authenticated;
grant execute on function public.preview_series_no(uuid) to authenticated;
grant execute on function public.list_number_series() to authenticated;
