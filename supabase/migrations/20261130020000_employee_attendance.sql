-- T2.4 Employee attendance and holidays (FR-40, FR-41, FR-45, FR-80, D-095).
-- employee_attendance_sheet(date, q, limit, offset): O/M/A, paged (D-047), with the
-- suggested type for a holiday or weekly off. employee_attendance_save: bulk upsert of
-- changed rows. employee_attendance_fill: every unmarked active employee gets Present,
-- or Holiday on a staff holiday / weekly off (auto-fill). A Teacher is refused (42501)
-- for all three, own row included (FR-45). Holidays: calendar_event_save/archive (O/M),
-- list_calendar_events (everyone).
-- TODO(T2.2b): offline queue (D-022) for employee marking.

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

  return jsonb_build_object('date', p_date, 'day_off', v_off, 'can_edit', p_date <= public.kathmandu_today(),
    'total', v_total, 'unmarked', (
      select count(*) from public.employees e
      where e.school_id = v_school and e.deleted_at is null and e.status = 'active' and e.joined_on <= p_date
        and not exists (select 1 from public.employee_attendance a where a.employee_id = e.id and a.date = p_date)),
    'rows', v_rows);
end;
$$;

create or replace function public.employee_attendance_save(
  p_actor uuid, p_date date, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_count integer;
  v_distinct integer;
  v_changed integer;
begin
  if p_date > public.kathmandu_today() then
    raise exception 'attendance cannot be marked for a future day' using errcode = '23514';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0
     or jsonb_array_length(p_rows) > 100 then
    raise exception 'send between 1 and 100 rows' using errcode = '22023';
  end if;
  select count(*), count(distinct m.employee_id) into v_count, v_distinct
  from jsonb_to_recordset(p_rows) as m(employee_id uuid, type_id uuid, remark text);
  if v_count <> v_distinct then
    raise exception 'an employee is listed twice' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_rows) as m(employee_id uuid, type_id uuid, remark text)
    where m.employee_id is null or not exists (
      select 1 from public.employees e where e.id = m.employee_id and e.school_id = v_school
        and e.deleted_at is null and e.joined_on <= p_date
        and (e.status = 'active' or exists (select 1 from public.employee_attendance a
                                            where a.employee_id = e.id and a.date = p_date)))) then
    raise exception 'an employee is not active on this day' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_to_recordset(p_rows) as m(employee_id uuid, type_id uuid, remark text)
    where m.type_id is null or length(btrim(coalesce(m.remark, ''))) > 200 or not exists (
      select 1 from public.attendance_types t where t.id = m.type_id and t.school_id = v_school
        and t.is_active and t.applies_to in ('employee', 'both'))) then
    raise exception 'choose an active employee type for every row (remark up to 200 characters)'
      using errcode = '22023';
  end if;

  with up as (
    insert into public.employee_attendance as a
      (school_id, employee_id, date, type_id, remark, source, marked_by, marked_at)
    select v_school, m.employee_id, p_date, m.type_id, nullif(btrim(coalesce(m.remark, '')), ''),
           'manual', p_actor, now()
    from jsonb_to_recordset(p_rows) as m(employee_id uuid, type_id uuid, remark text)
    on conflict (employee_id, date) do update
      set type_id = excluded.type_id, remark = excluded.remark, source = 'manual',
          marked_by = excluded.marked_by, marked_at = excluded.marked_at
      where (a.type_id, a.remark) is distinct from (excluded.type_id, excluded.remark)
    returning 1
  )
  select count(*) into v_changed from up;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'employee_attendance', p_date::text,
          jsonb_build_object('date', p_date, 'rows', v_count, 'changed', v_changed), p_ip);
  return jsonb_build_object('saved', v_count, 'changed', v_changed);
end;
$$;

-- Marks every unmarked active employee: Present, or Holiday on a staff day off.
create or replace function public.employee_attendance_fill(p_actor uuid, p_date date, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_off text;
  v_type uuid;
  v_count integer;
begin
  if p_date > public.kathmandu_today() then
    raise exception 'attendance cannot be marked for a future day' using errcode = '23514';
  end if;
  v_off := public.day_off_reason(v_school, p_date, 'staff');
  v_type := public.attendance_type_id(v_school, case when v_off is null then 'P' else 'H' end);
  with ins as (
    insert into public.employee_attendance (school_id, employee_id, date, type_id, remark, source, marked_by)
    select v_school, e.id, p_date, v_type, v_off, case when v_off is null then 'manual' else 'holiday' end, p_actor
    from public.employees e
    where e.school_id = v_school and e.deleted_at is null and e.status = 'active' and e.joined_on <= p_date
    on conflict (employee_id, date) do nothing
    returning 1
  )
  select count(*) into v_count from ins;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark_all', 'employee_attendance', p_date::text,
          jsonb_build_object('date', p_date, 'filled', v_count, 'day_off', v_off), p_ip);
  return jsonb_build_object('filled', v_count, 'day_off', v_off);
end;
$$;

-- ---------------------------------------------------------------------------
-- Holidays and events (FIELDS §34): O/M manage (PRD §4 Events), everyone reads.
-- ---------------------------------------------------------------------------
create or replace function public.list_calendar_events(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with hit as (
    select e.* from public.calendar_events e
    where e.school_id = public.auth_school_id() and e.archived_at is null
      and e.start_date <= p_to and e.end_date >= p_from
      and (nullif(btrim(coalesce(p_q, '')), '') is null or e.title ilike '%' || btrim(p_q) || '%')
  )
  select jsonb_build_object(
    'total', (select count(*) from hit),
    'rows', coalesce((select jsonb_agg(to_jsonb(p) order by p.start_date, p.title) from (
      select id, title, start_date, end_date, is_holiday, event_type, applies_to from hit
      order by start_date, title, id
      limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) p),
      '[]'::jsonb));
$$;

create or replace function public.calendar_event_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_allowed constant text[] := array['title', 'start_date', 'end_date', 'is_holiday', 'event_type', 'applies_to'];
  v_v jsonb := coalesce(p_values, '{}'::jsonb);
  v_key text;
  v_old public.calendar_events;
  v_id uuid := p_id;
begin
  for v_key in select jsonb_object_keys(v_v) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown event field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is null then
    if not (v_v ? 'title' and v_v ? 'start_date') then
      raise exception 'title and start date are required' using errcode = '22023';
    end if;
    insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday, event_type,
      applies_to, created_by, updated_by)
    values (v_school, btrim(v_v ->> 'title'), (v_v ->> 'start_date')::date,
      coalesce(nullif(v_v ->> 'end_date', '')::date, (v_v ->> 'start_date')::date),
      coalesce((v_v ->> 'is_holiday')::boolean, true), nullif(v_v ->> 'event_type', ''),
      coalesce(nullif(v_v ->> 'applies_to', ''), 'both'), p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'calendar_events', v_id::text, v_v, p_ip);
    return v_id;
  end if;
  select * into v_old from public.calendar_events where id = v_id and school_id = v_school
    and archived_at is null for update;
  if v_old.id is null then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  update public.calendar_events set
    title = btrim(coalesce(v_v ->> 'title', title)),
    start_date = coalesce((v_v ->> 'start_date')::date, start_date),
    end_date = coalesce(nullif(v_v ->> 'end_date', '')::date, end_date),
    is_holiday = coalesce((v_v ->> 'is_holiday')::boolean, is_holiday),
    event_type = case when v_v ? 'event_type' then nullif(v_v ->> 'event_type', '') else event_type end,
    applies_to = coalesce(nullif(v_v ->> 'applies_to', ''), applies_to),
    updated_by = p_actor
  where id = v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'calendar_events', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_old) -> k) from jsonb_object_keys(v_v) k), v_v, p_ip);
  return v_id;
end;
$$;

-- Archive (events are never hard-deleted). Attendance already marked stays as it is.
create or replace function public.calendar_event_archive(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  update public.calendar_events set archived_at = now(), updated_by = p_actor
  where id = p_id and school_id = v_school and archived_at is null;
  if not found then
    raise exception 'event not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'archive', 'calendar_events', p_id::text, p_ip);
end;
$$;

revoke execute on function public.employee_attendance_sheet(date, text, integer, integer) from public, anon;
revoke execute on function public.employee_attendance_save(uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.employee_attendance_fill(uuid, date, text) from public, anon, authenticated;
revoke execute on function public.list_calendar_events(date, date, text, integer, integer) from public, anon;
revoke execute on function public.calendar_event_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.calendar_event_archive(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.employee_attendance_sheet(date, text, integer, integer) to authenticated;
grant execute on function public.list_calendar_events(date, date, text, integer, integer) to authenticated;
grant execute on function public.employee_attendance_save(uuid, date, jsonb, text) to service_role;
grant execute on function public.employee_attendance_fill(uuid, date, text) to service_role;
grant execute on function public.calendar_event_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.calendar_event_archive(uuid, uuid, text) to service_role;
