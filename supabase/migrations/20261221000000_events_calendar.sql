-- T5.1 Events calendar (BS) (FR-80, D-128). Reuses calendar_events (T2.1, T2.4, T3.9b).
-- * Types holiday (school closed) / exam / event / meeting / other. `is_holiday` stays the
--   one switch attendance and salary read; it is true exactly when the type is holiday.
--   Old values are read as before (public_holiday = holiday, function = event); no
--   stored value is rewritten.
-- * New fields: all day (with start / end time when not), note, audience (applies_to:
--   both = All, staff, students), is_draft (new-year copies), deleted_at / deleted_by.
--   Holiday drafts copied by the new-year setup stay drafts until confirmed; only a
--   confirmed, not archived, not deleted holiday counts (holiday_title()).
-- * Reads: O/M see everything (drafts and archived on their own views); every other
--   signed-in user sees active events for All or Staff, never drafts (RLS and the list).
-- * Writes (O/M, service role): save, archive, delete (soft; refused IN_USE when the
--   holiday is used by attendance, a salary run or a next-year copy: archive instead).
--   A holiday change touching a closed fiscal or academic year, or a staff month whose
--   salary run is awaiting approval, verified or paid, is refused CLOSED_PERIOD.
-- * Attendance: a trigger refuses any mark other than Holiday on a confirmed holiday of
--   that audience (students / staff), whatever path writes it, so no absence is ever
--   created on a holiday. Weekly offs are unchanged. The sheets answer `holiday`.
-- * Result card (automatic attendance box): working and present days leave out every
--   date inside a confirmed student holiday (student_result_days()).
-- Existing attendance rows are never changed.

-- ---------------------------------------------------------------------------
-- Columns and checks (no stored value is changed; drafts are recognised below).
-- ---------------------------------------------------------------------------
alter table public.calendar_events drop constraint calendar_events_event_type_check;
alter table public.calendar_events
  add constraint calendar_events_event_type_check check (event_type is null or event_type in
    ('holiday', 'exam', 'event', 'meeting', 'other', 'public_holiday', 'function')),
  add column all_day boolean not null default true,
  add column start_time time,
  add column end_time time,
  add column note text check (note is null or length(note) <= 500),
  add column is_draft boolean not null default false,
  add column deleted_at timestamptz,
  add column deleted_by uuid references auth.users (id);
alter table public.calendar_events
  add constraint calendar_events_times check (
    (all_day and start_time is null and end_time is null)
    or (not all_day and start_time is not null
        and (end_time is null or end_date > start_date or end_time >= start_time))),
  add constraint calendar_events_holiday_all_day check (not is_holiday or all_day);
create index calendar_events_deleted_by_idx on public.calendar_events (deleted_by);

-- Copies made by the new-year setup that were never confirmed are drafts.
update public.calendar_events e set is_draft = true
where e.copied_from is not null and e.archived_at is not null
  and not exists (select 1 from public.audit_logs l
                  where l.table_name = 'calendar_events' and l.action = 'confirm' and l.record_id = e.id::text);

-- A row copied as archived (the new-year setup) arrives as a draft.
create or replace function public.calendar_events_copy_draft()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.copied_from is not null and new.archived_at is not null then
    new.is_draft := true;
  end if;
  return new;
end;
$$;
create trigger calendar_events_copy_draft before insert on public.calendar_events
  for each row execute function public.calendar_events_copy_draft();

-- O/M read every row; everyone else only active events for All or Staff.
drop policy calendar_events_select on public.calendar_events;
create policy calendar_events_select on public.calendar_events for select to authenticated
  using (
    school_id = (select public.auth_school_id())
    and ((select public.has_role('owner') or public.has_role('manager'))
         or (applies_to in ('both', 'staff') and not is_draft and archived_at is null and deleted_at is null))
  );

-- ---------------------------------------------------------------------------
-- Internal helpers (no app-role grant).
-- ---------------------------------------------------------------------------

-- The shown type: holiday, exam, event, meeting or other (old values mapped).
create or replace function public.calendar_event_kind(p_is_holiday boolean, p_type text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_is_holiday then 'holiday'
              when p_type in ('exam', 'event', 'meeting', 'other') then p_type
              when p_type = 'function' then 'event'
              else 'other' end;
$$;

-- Title of the confirmed holiday on p_date for 'students' or 'staff', else null.
create or replace function public.holiday_title(p_school uuid, p_date date, p_audience text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select e.title from public.calendar_events e
  where e.school_id = p_school and e.is_holiday and not e.is_draft
    and e.archived_at is null and e.deleted_at is null
    and p_date between e.start_date and e.end_date
    and e.applies_to in ('both', p_audience)
  order by e.start_date, e.title
  limit 1;
$$;

-- Same answer as before for weekly offs; holidays now through holiday_title().
create or replace function public.day_off_reason(p_school uuid, p_date date, p_audience text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.holiday_title(p_school, p_date, p_audience),
    case when public.is_weekly_off(p_school, p_date) then 'Weekly off' end);
$$;

-- True when the BS calendar table covers the date (it ends at 2083 Chaitra today).
create or replace function public.bs_date_supported(p_date date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.bs_years b
                 where b.month_days is not null and p_date between b.start_date and b.end_date);
$$;

-- Why holidays of this range and audience may not change (null = they may).
create or replace function public.holiday_period_lock(p_school uuid, p_from date, p_to date, p_audience text)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_month text;
begin
  if exists (select 1 from public.fiscal_years f where f.school_id = p_school and f.status = 'closed'
             and f.start_date <= p_to and f.end_date >= p_from) then
    return 'the dates are in a closed fiscal year';
  end if;
  if p_audience in ('both', 'students') and exists (
       select 1 from public.academic_years a where a.school_id = p_school and a.status = 'closed'
         and a.start_date <= p_to and a.end_date >= p_from) then
    return 'the dates are in a closed academic year';
  end if;
  if p_audience in ('both', 'staff') then
    select public.bs_month_name(r.bs_month) || ' ' || r.bs_year into v_month
    from public.salary_runs r
    where r.school_id = p_school and r.status in ('awaiting_approval', 'verified', 'paid')
      and r.period_start <= p_to and r.period_end >= p_from
    order by r.period_start
    limit 1;
    if v_month is not null then
      return format('the salary of %s is already verified', v_month);
    end if;
  end if;
  return null;
end;
$$;

-- A holiday is used when attendance of its audience exists on its days, a salary run
-- (not reversed) covers a staff holiday, or the new-year setup copied it.
create or replace function public.calendar_event_used(p_event public.calendar_events)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.calendar_events c where c.copied_from = p_event.id)
      or (p_event.is_holiday and not p_event.is_draft and (
           (p_event.applies_to in ('both', 'students') and exists (
              select 1 from public.student_attendance a where a.school_id = p_event.school_id
                and a.date between p_event.start_date and p_event.end_date))
        or (p_event.applies_to in ('both', 'staff') and exists (
              select 1 from public.employee_attendance a where a.school_id = p_event.school_id
                and a.date between p_event.start_date and p_event.end_date))
        or (p_event.applies_to in ('both', 'staff') and exists (
              select 1 from public.salary_runs r where r.school_id = p_event.school_id
                and r.status <> 'reversed'
                and r.period_start <= p_event.end_date and r.period_end >= p_event.start_date))));
$$;

-- Raises CLOSED_PERIOD when the holiday range may not change.
create or replace function public.holiday_lock_check(p_school uuid, p_from date, p_to date, p_audience text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_why text := public.holiday_period_lock(p_school, p_from, p_to, p_audience);
begin
  if v_why is not null then
    raise exception 'CLOSED_PERIOD: %, so this holiday cannot be added, changed or removed', v_why
      using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Attendance guard: no mark other than Holiday on a confirmed holiday (every path).
-- ---------------------------------------------------------------------------
create or replace function public.attendance_holiday_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_title text;
begin
  if tg_op = 'UPDATE' and new.type_id is not distinct from old.type_id and new.date = old.date then
    return new;
  end if;
  v_title := public.holiday_title(new.school_id, new.date,
    case when tg_table_name = 'student_attendance' then 'students' else 'staff' end);
  if v_title is not null and not exists (
       select 1 from public.attendance_types t where t.id = new.type_id and t.code = 'H') then
    raise exception 'HOLIDAY: this day is a school holiday (%); attendance is not taken', v_title
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger student_attendance_holiday_guard before insert or update on public.student_attendance
  for each row execute function public.attendance_holiday_guard();
create trigger employee_attendance_holiday_guard before insert or update on public.employee_attendance
  for each row execute function public.attendance_holiday_guard();

-- Result card, automatic box: marked days except Holiday, leaving out school holidays.
create or replace function public.student_result_days(p_school uuid, p_student uuid, p_from date, p_to date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('working_days', count(*) filter (where t.code <> 'H'),
                            'present_days', count(*) filter (where t.code = 'P'))
  from public.student_attendance a
  join public.attendance_types t on t.id = a.type_id
  where a.student_id = p_student and a.date between p_from and p_to
    and public.holiday_title(p_school, a.date, 'students') is null;
$$;

-- ---------------------------------------------------------------------------
-- Writes (O/M through the service role). Every change audited.
-- ---------------------------------------------------------------------------
create or replace function public.calendar_event_values(p_v jsonb, p_row public.calendar_events)
returns public.calendar_events
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.calendar_events := p_row;
  v_type text;
  v_key text;
begin
  for v_key in select jsonb_object_keys(p_v) loop
    if not (v_key = any (array['title', 'event_type', 'start_date', 'end_date', 'all_day', 'start_time',
                               'end_time', 'note', 'applies_to', 'is_holiday'])) then
      raise exception 'unknown event field %', v_key using errcode = '22023';
    end if;
  end loop;
  if p_v ? 'title' then v.title := btrim(coalesce(p_v ->> 'title', '')); end if;
  if length(coalesce(v.title, '')) not between 1 and 100 then
    raise exception 'give a title of up to 100 characters' using errcode = '22023';
  end if;
  v_type := case when nullif(p_v ->> 'event_type', '') is not null then p_v ->> 'event_type'
                 when p_v ? 'is_holiday' then
                   case when coalesce((p_v ->> 'is_holiday')::boolean, true) then 'holiday' else 'other' end
                 else public.calendar_event_kind(coalesce(v.is_holiday, true), v.event_type) end;
  if v_type not in ('holiday', 'exam', 'event', 'meeting', 'other') then
    raise exception 'choose the type: holiday, exam, event, meeting or other' using errcode = '22023';
  end if;
  v.event_type := v_type;
  v.is_holiday := v_type = 'holiday';
  if p_v ? 'start_date' then v.start_date := nullif(p_v ->> 'start_date', '')::date; end if;
  if v.start_date is null then
    raise exception 'give the start date' using errcode = '22023';
  end if;
  if p_v ? 'end_date' or v.end_date is null then
    v.end_date := coalesce(nullif(p_v ->> 'end_date', '')::date, v.start_date);
  end if;
  if v.end_date < v.start_date then
    raise exception 'the end date is before the start date' using errcode = '22023';
  end if;
  if v.end_date - v.start_date > 60 then
    raise exception 'an event lasts at most 61 days' using errcode = '22023';
  end if;
  if not (public.bs_date_supported(v.start_date) and public.bs_date_supported(v.end_date)) then
    raise exception 'the date is outside the supported BS calendar (it ends at 2083 Chaitra)'
      using errcode = '22023';
  end if;
  if p_v ? 'all_day' then v.all_day := coalesce((p_v ->> 'all_day')::boolean, true); end if;
  if p_v ? 'start_time' or p_v ? 'end_time' then
    if coalesce(p_v ->> 'start_time', '') !~ '^(([01][0-9]|2[0-3]):[0-5][0-9])?$'
       or coalesce(p_v ->> 'end_time', '') !~ '^(([01][0-9]|2[0-3]):[0-5][0-9])?$' then
      raise exception 'write the time as HH:MM (24 hours), for example 13:30' using errcode = '22023';
    end if;
    if p_v ? 'start_time' then v.start_time := nullif(p_v ->> 'start_time', '')::time; end if;
    if p_v ? 'end_time' then v.end_time := nullif(p_v ->> 'end_time', '')::time; end if;
  end if;
  v.all_day := coalesce(v.all_day, true) or v.is_holiday;
  if v.all_day then
    v.start_time := null;
    v.end_time := null;
  elsif v.start_time is null then
    raise exception 'give the start time, or tick All day' using errcode = '22023';
  elsif v.end_time is not null and v.end_date = v.start_date and v.end_time < v.start_time then
    raise exception 'the end time is before the start time' using errcode = '22023';
  end if;
  if p_v ? 'note' then v.note := nullif(btrim(coalesce(p_v ->> 'note', '')), ''); end if;
  if length(coalesce(v.note, '')) > 500 then
    raise exception 'the note is longer than 500 characters' using errcode = '22023';
  end if;
  if nullif(p_v ->> 'applies_to', '') is not null then
    v.applies_to := case p_v ->> 'applies_to' when 'all' then 'both' else p_v ->> 'applies_to' end;
  end if;
  v.applies_to := coalesce(v.applies_to, 'both');
  if v.applies_to not in ('both', 'students', 'staff') then
    raise exception 'choose the audience: all, staff or students' using errcode = '22023';
  end if;
  return v;
end;
$$;

create or replace function public.calendar_event_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_v jsonb := coalesce(p_values, '{}'::jsonb);
  v_old public.calendar_events;
  v_new public.calendar_events;
  v_moved boolean;
begin
  if p_id is not null then
    select * into v_old from public.calendar_events
    where id = p_id and school_id = v_school and archived_at is null and deleted_at is null
    for update;
    if v_old.id is null then
      raise exception 'event not found (a draft is confirmed first; an archived event cannot be edited)'
        using errcode = 'P0002';
    end if;
  elsif not (v_v ? 'title' and v_v ? 'start_date') then
    raise exception 'title and start date are required' using errcode = '22023';
  end if;
  v_new := public.calendar_event_values(v_v, v_old);

  -- Holidays feed attendance and salary: their days may not move inside a closed period.
  v_moved := v_old.id is null
    or (v_old.is_holiday, v_old.start_date, v_old.end_date, v_old.applies_to)
       is distinct from (v_new.is_holiday, v_new.start_date, v_new.end_date, v_new.applies_to);
  if v_moved and v_old.is_holiday then
    perform public.holiday_lock_check(v_school, v_old.start_date, v_old.end_date, v_old.applies_to);
  end if;
  if v_moved and v_new.is_holiday then
    perform public.holiday_lock_check(v_school, v_new.start_date, v_new.end_date, v_new.applies_to);
  end if;

  if v_old.id is null then
    insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday, event_type,
      applies_to, all_day, start_time, end_time, note, created_by, updated_by)
    values (v_school, v_new.title, v_new.start_date, v_new.end_date, v_new.is_holiday, v_new.event_type,
      v_new.applies_to, v_new.all_day, v_new.start_time, v_new.end_time, v_new.note, p_actor, p_actor)
    returning id into v_new.id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'calendar_events', v_new.id::text, v_v, p_ip);
    return v_new.id;
  end if;

  update public.calendar_events set
    title = v_new.title, start_date = v_new.start_date, end_date = v_new.end_date,
    is_holiday = v_new.is_holiday, event_type = v_new.event_type, applies_to = v_new.applies_to,
    all_day = v_new.all_day, start_time = v_new.start_time, end_time = v_new.end_time,
    note = v_new.note, updated_by = p_actor
  where id = v_old.id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'calendar_events', v_old.id::text,
          (select jsonb_object_agg(k, to_jsonb(v_old) -> k) from jsonb_object_keys(v_v) k
           where to_jsonb(v_old) ? k), v_v, p_ip);
  return v_old.id;
end;
$$;

-- Archive: hidden from the calendar, kept for history. Attendance already marked stays.
create or replace function public.calendar_event_archive(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row public.calendar_events;
begin
  select * into v_row from public.calendar_events
  where id = p_id and school_id = v_school and archived_at is null and deleted_at is null
  for update;
  if v_row.id is null then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  if v_row.is_holiday then
    perform public.holiday_lock_check(v_school, v_row.start_date, v_row.end_date, v_row.applies_to);
  end if;
  update public.calendar_events set archived_at = now(), updated_by = p_actor where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'archive', 'calendar_events', p_id::text, p_ip);
end;
$$;

-- Delete (soft): an unused event or draft. A used holiday is refused IN_USE (archive it).
create or replace function public.calendar_event_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row public.calendar_events;
begin
  select * into v_row from public.calendar_events
  where id = p_id and school_id = v_school and deleted_at is null
    and (archived_at is null or is_draft)
  for update;
  if v_row.id is null then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  if v_row.is_holiday and not v_row.is_draft then
    perform public.holiday_lock_check(v_school, v_row.start_date, v_row.end_date, v_row.applies_to);
  end if;
  if public.calendar_event_used(v_row) then
    raise exception 'IN_USE: this holiday is already used by attendance, a salary run or next year''s copy; archive it instead'
      using errcode = 'P0001';
  end if;
  update public.calendar_events
  set deleted_at = now(), deleted_by = p_actor, archived_at = coalesce(archived_at, now()), updated_by = p_actor
  where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', 'calendar_events', p_id::text,
          jsonb_build_object('title', v_row.title, 'start_date', v_row.start_date, 'end_date', v_row.end_date,
                             'type', public.calendar_event_kind(v_row.is_holiday, v_row.event_type),
                             'draft', v_row.is_draft), p_ip);
end;
$$;

-- New-year holiday drafts (T3.9b): only real drafts; confirming checks the period lock.
create or replace function public.new_year_holiday_drafts(p_to uuid, p_offset integer default 0, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sc as (select public.academic_reader_school() as id),
  f as (
    select e.id, e.title, e.start_date, e.end_date from sc
    join public.academic_years a on a.id = p_to and a.school_id = sc.id
    join public.calendar_events e on e.school_id = sc.id and e.is_draft and e.deleted_at is null
      and e.start_date between a.start_date and a.end_date
  )
  select case when (select id from sc) is null then null else jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'o' order by x.o)
             from (select f.*, row_number() over (order by f.start_date, f.id) o from f order by o
                   offset greatest(coalesce(p_offset, 0), 0)
                   limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.new_year_holiday_confirm(p_actor uuid, p_event uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row public.calendar_events;
begin
  select * into v_row from public.calendar_events
  where id = p_event and school_id = v_school and is_draft and deleted_at is null
  for update;
  if v_row.id is null then
    raise exception 'holiday draft not found' using errcode = 'P0002';
  end if;
  if v_row.is_holiday then
    perform public.holiday_lock_check(v_school, v_row.start_date, v_row.end_date, v_row.applies_to);
  end if;
  update public.calendar_events set archived_at = null, is_draft = false, updated_by = p_actor
  where id = p_event;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'confirm', 'calendar_events', p_event::text, jsonb_build_object('draft', false), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Read: one server page of events overlapping [from, to] (D-047). p_view: active
-- (default), drafts, archived (the last two for O/M only). Others see All / Staff only.
-- ---------------------------------------------------------------------------
drop function public.list_calendar_events(date, date, text, integer, integer);
create function public.list_calendar_events(
  p_from date, p_to date, p_q text default null, p_type text default null, p_view text default 'active',
  p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_office boolean := public.has_role('owner') or public.has_role('manager');
  v_view text := coalesce(nullif(p_view, ''), 'active');
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_total integer;
  v_rows jsonb;
begin
  if v_school is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range' using errcode = '22023';
  end if;
  if v_view not in ('active', 'drafts', 'archived') then
    raise exception 'choose active, drafts or archived' using errcode = '22023';
  end if;
  if v_view <> 'active' and not v_office then
    raise exception 'only the Owner or Manager see drafts and archived events' using errcode = '42501';
  end if;
  if p_type is not null and p_type not in ('holiday', 'exam', 'event', 'meeting', 'other') then
    raise exception 'choose the type: holiday, exam, event, meeting or other' using errcode = '22023';
  end if;

  with hit as (
    select e.* from public.calendar_events e
    where e.school_id = v_school and e.deleted_at is null
      and case v_view when 'active' then e.archived_at is null
                      when 'drafts' then e.is_draft
                      else e.archived_at is not null and not e.is_draft end
      and (v_office or e.applies_to in ('both', 'staff'))
      and e.start_date <= p_to and e.end_date >= p_from
      and (v_q is null or e.title ilike '%' || v_q || '%')
      and (p_type is null or public.calendar_event_kind(e.is_holiday, e.event_type) = p_type)
  ), page as (
    select * from hit order by start_date, title, id
    limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
  )
  select (select count(*) from hit),
         coalesce((select jsonb_agg(jsonb_build_object(
           'id', p.id, 'title', p.title, 'event_type', public.calendar_event_kind(p.is_holiday, p.event_type),
           'is_holiday', p.is_holiday, 'start_date', p.start_date, 'end_date', p.end_date,
           'all_day', p.all_day, 'start_time', to_char(p.start_time, 'HH24:MI'),
           'end_time', to_char(p.end_time, 'HH24:MI'), 'note', p.note, 'applies_to', p.applies_to,
           'is_draft', p.is_draft, 'archived', p.archived_at is not null,
           'used', case when v_office then public.calendar_event_used(p) end)
           order by p.start_date, p.title, p.id) from page p), '[]'::jsonb)
  into v_total, v_rows;
  return jsonb_build_object('total', v_total, 'rows', v_rows);
end;
$$;

-- ---------------------------------------------------------------------------
-- Attendance sheets answer the holiday (title or null) next to day_off (T2.2, T2.4).
-- ---------------------------------------------------------------------------
create or replace function public.student_attendance_sheet(p_section uuid, p_date date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_class uuid;
  v_can_edit boolean;
  v_rows jsonb;
begin
  select s.class_id into v_class from public.sections s where s.id = p_section and s.school_id = v_school;
  if v_class is null then
    raise exception 'section not found' using errcode = 'P0002';
  end if;
  if not (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
          or (public.has_role('teacher') and public.teacher_sees_class(v_class, p_section))) then
    raise exception 'you can open only the classes you teach' using errcode = '42501';
  end if;
  begin
    perform public.student_attendance_check(auth.uid(), p_section, p_date);
    v_can_edit := true;
  exception when others then
    v_can_edit := false;
  end;

  -- Students in the section now (active, joined by then) plus anyone marked here that day.
  select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', x.id, 'student_no', x.student_no, 'roll_no', x.roll_no, 'full_name', x.full_name,
      'type_id', x.type_id, 'remark', x.remark, 'source', x.source)
      order by x.roll_no nulls last, lower(x.full_name), x.id), '[]'::jsonb)
  into v_rows
  from (
    select st.id, st.student_no, st.roll_no, st.full_name, a.type_id, a.remark, a.source
    from public.students st
    left join public.student_attendance a on a.student_id = st.id and a.date = p_date
    where st.school_id = v_school and st.deleted_at is null
      and ((st.section_id = p_section and st.status = 'active' and st.joined_on <= p_date)
           or a.section_id = p_section)
    limit 300
  ) x;

  return jsonb_build_object(
    'section_id', p_section, 'class_id', v_class, 'date', p_date, 'can_edit', v_can_edit,
    'day_off', public.day_off_reason(v_school, p_date, 'students'),
    'holiday', public.holiday_title(v_school, p_date, 'students'), 'rows', v_rows);
end;
$$;

create or replace function public.employee_attendance_sheet(
  p_date date, p_q text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_off text;
  v_holiday uuid;
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_total integer;
  v_rows jsonb;
begin
  if not (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')) then
    raise exception 'only the Owner, Manager or Accountant mark employee attendance' using errcode = '42501';
  end if;
  v_off := public.day_off_reason(v_school, p_date, 'staff');
  v_holiday := case when v_off is not null then public.attendance_type_id(v_school, 'H') end;

  with staff as (
    select e.id, e.code, e.full_name, e.designation, a.type_id, a.remark, a.source
    from public.employees e
    left join public.employee_attendance a on a.employee_id = e.id and a.date = p_date
    where e.school_id = v_school and e.deleted_at is null
      and ((e.status = 'active' and e.joined_on <= p_date) or a.id is not null)
      and (v_q is null or e.code ilike '%' || v_q || '%' or e.full_name ilike '%' || v_q || '%')
  ), page as (
    select * from staff order by lower(full_name), id
    limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)
  )
  select (select count(*) from staff),
         coalesce((select jsonb_agg(jsonb_build_object(
           'employee_id', p.id, 'code', p.code, 'full_name', p.full_name, 'designation', p.designation,
           'type_id', p.type_id, 'remark', p.remark, 'source', p.source,
           'suggested_type_id', case when p.type_id is null then v_holiday end)
           order by lower(p.full_name), p.id) from page p), '[]'::jsonb)
  into v_total, v_rows;

  return jsonb_build_object('date', p_date, 'day_off', v_off,
    'holiday', public.holiday_title(v_school, p_date, 'staff'), 'can_edit', p_date <= public.kathmandu_today(),
    'total', v_total, 'unmarked', (
      select count(*) from public.employees e
      where e.school_id = v_school and e.deleted_at is null and e.status = 'active' and e.joined_on <= p_date
        and not exists (select 1 from public.employee_attendance a where a.employee_id = e.id and a.date = p_date)),
    'rows', v_rows);
end;
$$;

-- ---------------------------------------------------------------------------
-- Marksheet data (T3.7): the automatic attendance box leaves out school holidays.
-- Unchanged otherwise.
-- ---------------------------------------------------------------------------
create or replace function public.marksheet_print(
  p_publication uuid,
  p_section uuid default null,
  p_student uuid default null,
  p_offset integer default 0,
  p_limit integer default 25
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_pub public.result_publications;
  v_exam public.exams;
  v_year public.academic_years;
  v_cfg jsonb;
  v_from date;
  v_to date;
  v_total integer;
  v_students jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 50);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  if v_school is null then
    return null;
  end if;
  select * into v_pub from public.result_publications where id = p_publication and school_id = v_school;
  if v_pub.id is null or v_pub.status <> 'published' then
    return null;
  end if;
  select * into v_year from public.academic_years where id = v_pub.academic_year_id;
  select * into v_exam from public.exams where id = v_pub.exam_id;
  v_cfg := public.grading_config_for(v_school) -> 'settings';
  -- Attendance period (GRADING §7): year start to the exam end (yearly: the last exam end).
  v_from := v_year.start_date;
  v_to := coalesce(v_exam.end_date, (select max(e.end_date) from public.exams e
            where e.id in (select (x ->> 'exam_id')::uuid from jsonb_array_elements(v_pub.summary -> 'exams') x)));

  select count(*) into v_total from public.student_results r
  where r.publication_id = v_pub.id and (p_section is null or r.section_id = p_section)
    and (p_student is null or r.student_id = p_student);

  with page as (
    select r.*, row_number() over (order by lower(coalesce(r.data ->> 'section_name', '')),
                  r.roll_no nulls last, lower(r.data ->> 'full_name'), r.student_id) as o
    from public.student_results r
    where r.publication_id = v_pub.id and (p_section is null or r.section_id = p_section)
      and (p_student is null or r.student_id = p_student)
    order by o offset v_offset limit v_limit
  ),
  bands as (
    select * from jsonb_to_recordset(v_pub.summary -> 'bands')
      as b(min_percent numeric, max_percent numeric, grade text, remark text)
  ),
  att as (
    select p.student_id,
           case v_cfg ->> 'attendance_box'
             -- T5.1: school holidays are not working days (student_result_days()).
             when 'automatic' then public.student_result_days(v_school, p.student_id, v_from, v_to)
             when 'entered' then (
               select jsonb_build_object('working_days', e.working_days, 'present_days', e.present_days)
               from public.result_attendance_entries e
               where e.student_id = p.student_id and e.academic_year_id = v_pub.academic_year_id
                 and e.exam_id is not distinct from v_pub.exam_id)
           end as days
    from page p
  )
  select coalesce(jsonb_agg(
      (p.data - 'subjects')
      || jsonb_build_object(
           'symbol_no', case when v_pub.exam_id is not null and (v_cfg ->> 'marksheet_show_symbol')::boolean
                             then (select y.symbol_no from public.exam_symbols y
                                   where y.exam_id = v_pub.exam_id and y.student_id = p.student_id) end,
           'rank', case when (v_cfg ->> 'marksheet_show_rank')::boolean then p.rank end,
           'date_of_birth', s.date_of_birth,
           'attendance', case when a.days is null or (a.days ->> 'working_days') is null then null
                              else a.days || jsonb_build_object(
                                'absent_days', (a.days ->> 'working_days')::integer - (a.days ->> 'present_days')::integer,
                                'percentage', round((a.days ->> 'present_days')::numeric
                                  / nullif((a.days ->> 'working_days')::numeric, 0) * 100, 2)) end,
           'subjects', (
             select jsonb_agg(sj || jsonb_build_object('remark', (
                      select b.remark from bands b where b.grade = sj ->> 'grade'
                        and (sj ->> 'percentage')::numeric between b.min_percent and b.max_percent limit 1))
                      order by n)
             from jsonb_array_elements(p.data -> 'subjects') with ordinality as q(sj, n)))
      order by p.o), '[]'::jsonb)
  into v_students
  from page p
  join public.students s on s.id = p.student_id
  left join att a on a.student_id = p.student_id;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), 'print', 'student_results', v_pub.id::text,
          jsonb_build_object('kind', v_pub.kind, 'exam_id', v_pub.exam_id, 'section_id', p_section,
                             'student_id', p_student, 'offset', v_offset,
                             'students', (select jsonb_agg(x ->> 'student_id') from jsonb_array_elements(v_students) x)));

  return jsonb_build_object(
    'school', (select jsonb_build_object('name', sc.name, 'address', sc.address, 'phone', sc.phone,
                 'registration_no', sc.registration_no, 'school_code', sc.school_code,
                 'principal_name', sc.principal_name, 'principal_designation', sc.principal_designation)
               from public.schools sc where sc.id = v_school),
    'publication', jsonb_build_object('id', v_pub.id, 'kind', v_pub.kind, 'mode', v_pub.mode,
                     'published_at', v_pub.published_at, 'exams', v_pub.summary -> 'exams'),
    'exam', case when v_exam.id is not null then jsonb_build_object('name', v_exam.name, 'kind', v_exam.kind,
              'terminal_no', v_exam.terminal_no, 'start_date', v_exam.start_date, 'end_date', v_exam.end_date) end,
    'year_label', v_year.label_bs,
    'class_name', (select name from public.classes where id = v_pub.class_id),
    'settings', jsonb_build_object('result_display', v_pub.summary #>> '{settings,result_display}',
                  'attendance_box', v_cfg ->> 'attendance_box',
                  'show_rank', (v_cfg ->> 'marksheet_show_rank')::boolean,
                  'show_symbol', (v_cfg ->> 'marksheet_show_symbol')::boolean),
    'bands', v_pub.summary -> 'bands',
    'issued_on', public.kathmandu_today(),
    'total', v_total,
    'offset', v_offset,
    'limit', v_limit,
    'students', v_students);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): helpers and triggers closed; writes service role; reads authenticated.
-- ---------------------------------------------------------------------------
revoke execute on function public.calendar_events_copy_draft() from public, anon, authenticated;
revoke execute on function public.calendar_event_kind(boolean, text) from public, anon, authenticated;
revoke execute on function public.holiday_title(uuid, date, text) from public, anon, authenticated;
revoke execute on function public.day_off_reason(uuid, date, text) from public, anon, authenticated;
revoke execute on function public.bs_date_supported(date) from public, anon, authenticated;
revoke execute on function public.holiday_period_lock(uuid, date, date, text) from public, anon, authenticated;
revoke execute on function public.calendar_event_used(public.calendar_events) from public, anon, authenticated;
revoke execute on function public.holiday_lock_check(uuid, date, date, text) from public, anon, authenticated;
revoke execute on function public.attendance_holiday_guard() from public, anon, authenticated;
revoke execute on function public.student_result_days(uuid, uuid, date, date) from public, anon, authenticated;
revoke execute on function public.calendar_event_values(jsonb, public.calendar_events) from public, anon, authenticated;
revoke execute on function public.calendar_event_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.calendar_event_archive(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.calendar_event_delete(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.new_year_holiday_drafts(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.new_year_holiday_confirm(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.list_calendar_events(date, date, text, text, text, integer, integer) from public, anon;
revoke execute on function public.student_attendance_sheet(uuid, date) from public, anon;
revoke execute on function public.employee_attendance_sheet(date, text, integer, integer) from public, anon;
revoke execute on function public.marksheet_print(uuid, uuid, uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.calendar_event_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.calendar_event_archive(uuid, uuid, text) to service_role;
grant execute on function public.calendar_event_delete(uuid, uuid, text) to service_role;
grant execute on function public.new_year_holiday_confirm(uuid, uuid, text) to service_role;
grant execute on function public.new_year_holiday_drafts(uuid, integer, integer) to authenticated;
grant execute on function public.list_calendar_events(date, date, text, text, text, integer, integer) to authenticated;
grant execute on function public.student_attendance_sheet(uuid, date) to authenticated;
grant execute on function public.employee_attendance_sheet(date, text, integer, integer) to authenticated;
grant execute on function public.marksheet_print(uuid, uuid, uuid, integer, integer) to authenticated;
