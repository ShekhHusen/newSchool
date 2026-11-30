-- T6.2 Night attendance (PRD FR-90; D-134).
-- - hostel_night_attendance: one mark per student per night (Present / Absent / On leave /
--   Sick, remark), for the students allocated to the hostel on that date (T6.1 stays).
-- - Who marks: Owner and Manager any hostel; a warden only their own hostel (any role,
--   checked from the actor, never from a parameter), the last 7 days at most; nobody marks
--   a future night. A school holiday does not block night attendance.
-- - Save is idempotent (same marks = skipped) with the offline conflict rule of T2.2b (a
--   queued mark older than a later mark by someone else is not applied). The offline
--   queue sends batches through night_attendance_sync (batch id dedupe, same table as
--   T2.2b). The warden's offline pack carries today's roster of their hostels.
-- - Reads: Owner, Manager (all hostels) and wardens (own hostels). Not the Accountant, not a
--   plain Teacher. Missing roll call list, absent tonight, dashboard summary, and the
--   monthly report in the report framework (report_night_attendance).

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------
create table public.hostel_night_attendance (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  student_id uuid not null references public.students (id),
  date date not null,
  status text not null check (status in ('present', 'absent', 'on_leave', 'sick')),
  remark text check (remark is null or length(remark) <= 200),
  marked_by uuid references auth.users (id),
  marked_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create unique index hostel_night_attendance_key on public.hostel_night_attendance (student_id, date);
create index hostel_night_attendance_hostel_date_idx on public.hostel_night_attendance (hostel_id, date);
create index hostel_night_attendance_school_date_idx on public.hostel_night_attendance (school_id, date);
create index hostel_night_attendance_marked_by_idx on public.hostel_night_attendance (marked_by);

-- The offline batches of T2.2b also hold night batches (kind 'night', the hostel).
alter table public.attendance_sync_batches add column hostel_id uuid references public.hostels (id);
create index attendance_sync_batches_hostel_idx on public.attendance_sync_batches (hostel_id);
alter table public.attendance_sync_batches drop constraint attendance_sync_batches_kind_check;
alter table public.attendance_sync_batches add constraint attendance_sync_batches_kind_check
  check (kind in ('students', 'employees', 'night'));

-- May the signed-in user read this hostel's nights? Owner, Manager, or its warden.
create or replace function public.night_readable(p_hostel uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.has_role('owner') or public.has_role('manager') or p_hostel in (select public.my_warden_hostels());
$$;

alter table public.hostel_night_attendance enable row level security;
revoke all on public.hostel_night_attendance from public, anon, authenticated;
grant select on public.hostel_night_attendance to authenticated;
grant select, insert, update on public.hostel_night_attendance to service_role;
create policy hostel_night_attendance_select on public.hostel_night_attendance for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.night_readable(hostel_id));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Students allocated to a hostel on a night (the stay covers the date).
create or replace function public.night_roster(p_hostel uuid, p_date date)
returns table (student_id uuid, room_id uuid, bed_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select a.student_id, a.room_id, a.bed_id from public.student_hostel a
  join public.students s on s.id = a.student_id and s.deleted_at is null
  where a.hostel_id = p_hostel and a.start_date <= p_date
    and (a.end_date is null or a.end_date >= p_date);
$$;

-- The actor may mark this hostel on this date: Owner / Manager any hostel of the school;
-- a warden their own hostel, today and the 7 days before. Returns the school.
create or replace function public.night_actor_check(p_actor uuid, p_hostel uuid, p_date date)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]);
  v_office boolean;
  v_today date := public.kathmandu_today();
begin
  if not exists (select 1 from public.hostels where id = p_hostel and school_id = v_school and deleted_at is null) then
    raise exception 'hostel not found' using errcode = 'P0002';
  end if;
  v_office := exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = v_school
                      and r.role in ('owner', 'manager'));
  if not v_office and p_hostel not in (select public.warden_hostels_of(p_actor)) then
    raise exception 'only the Owner, the Manager or this hostel''s warden can mark it' using errcode = '42501';
  end if;
  if p_date is null or p_date > v_today then
    raise exception 'a night roll call cannot be marked for a future date' using errcode = '22023';
  end if;
  if not v_office and p_date < v_today - 7 then
    raise exception 'a warden can mark the last 7 nights; ask the Owner or Manager to correct an older night'
      using errcode = '22023';
  end if;
  return v_school;
end;
$$;

-- ---------------------------------------------------------------------------
-- Save (service role, actor checked inside)
-- ---------------------------------------------------------------------------
-- rows: [{ student_id, status, remark?, client_marked_at? }]. Same marks again = skipped
-- (idempotent). A row with client_marked_at older than a later mark by someone else is
-- not applied and comes back in conflicts[] (offline rule, T2.2b).
create or replace function public.night_attendance_save(
  p_actor uuid, p_hostel uuid, p_date date, p_rows jsonb, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_actor_check(p_actor, p_hostel, p_date);
  v_count integer;
  v_distinct integer;
  v_bad text;
  v_applied integer;
  v_skipped integer;
  v_conflicts jsonb;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0
     or jsonb_array_length(p_rows) > 500 then
    raise exception 'send between 1 and 500 rows' using errcode = '22023';
  end if;
  select count(*), count(distinct m.student_id) into v_count, v_distinct
  from jsonb_to_recordset(p_rows) as m(student_id uuid);
  if v_count <> v_distinct then
    raise exception 'a student is listed twice' using errcode = '22023';
  end if;
  select coalesce(m.student_id::text, '?') into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid)
  where m.student_id is null
     or m.student_id not in (select r.student_id from public.night_roster(p_hostel, p_date) r)
  limit 1;
  if v_bad is not null then
    raise exception 'a student is not in this hostel on this night' using errcode = '22023';
  end if;
  select coalesce(m.student_id::text, '?') into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid, status text, remark text)
  where m.status is null or m.status not in ('present', 'absent', 'on_leave', 'sick')
     or length(btrim(coalesce(m.remark, ''))) > 200
  limit 1;
  if v_bad is not null then
    raise exception 'choose Present, Absent, On leave or Sick for every student (remark up to 200 characters)'
      using errcode = '22023';
  end if;

  perform 1 from public.hostel_night_attendance a
  where a.date = p_date and a.student_id in (select m.student_id from jsonb_to_recordset(p_rows) as m(student_id uuid))
  for update;

  with i as (
    select m.student_id as id, m.status, nullif(btrim(coalesce(m.remark, '')), '') as remark,
           case when m.client_marked_at is null then null
                else least(m.client_marked_at, clock_timestamp()) end as at
    from jsonb_to_recordset(p_rows) as m(student_id uuid, status text, remark text, client_marked_at timestamptz)
  ), j as (
    select i.id, i.status, i.remark, a.status as cur_status, a.remark as cur_remark, a.marked_at as cur_at,
           p.full_name as cur_by_name,
           case when a.id is null then 'apply'
                when (a.status, a.remark, a.hostel_id) is not distinct from (i.status, i.remark, p_hostel) then 'skip'
                when i.at is not null and a.marked_at >= i.at and a.marked_by is distinct from p_actor then 'conflict'
                else 'apply' end as verdict
    from i
    left join public.hostel_night_attendance a on a.student_id = i.id and a.date = p_date
    left join public.profiles p on p.user_id = a.marked_by
  ), up as (
    insert into public.hostel_night_attendance as a (school_id, hostel_id, student_id, date, status, remark, marked_by, marked_at)
    select v_school, p_hostel, j.id, p_date, j.status, j.remark, p_actor, now()
    from j where j.verdict = 'apply'
    on conflict (student_id, date) do update
      set hostel_id = excluded.hostel_id, status = excluded.status, remark = excluded.remark,
          marked_by = excluded.marked_by, marked_at = excluded.marked_at
    returning 1
  )
  select (select count(*) from up)::integer,
         (count(*) filter (where j.verdict = 'skip'))::integer,
         coalesce(jsonb_agg(jsonb_build_object('id', j.id, 'status', j.cur_status, 'remark', j.cur_remark,
           'marked_at', j.cur_at, 'marked_by_name', j.cur_by_name) order by j.id)
           filter (where j.verdict = 'conflict'), '[]'::jsonb)
  into v_applied, v_skipped, v_conflicts
  from j;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'hostel_night_attendance', p_hostel::text || ':' || p_date::text,
          jsonb_build_object('date', p_date, 'hostel_id', p_hostel, 'rows', v_count, 'changed', v_applied,
                             'conflicts', jsonb_array_length(v_conflicts)), p_ip);
  return jsonb_build_object('applied', v_applied, 'skipped', v_skipped, 'conflicts', v_conflicts,
                            'saved', v_count, 'changed', v_applied);
end;
$$;

-- One night batch (offline queue / PUT with batchId): the first answer is returned again.
create or replace function public.night_attendance_sync(
  p_actor uuid, p_batch uuid, p_hostel uuid, p_date date, p_rows jsonb, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_actor_check(p_actor, p_hostel, p_date);
  v_row public.attendance_sync_batches;
  v_result jsonb;
begin
  if p_batch is null then
    raise exception 'batchId is required' using errcode = '22023';
  end if;
  insert into public.attendance_sync_batches (batch_id, school_id, user_id, kind, hostel_id, date)
  values (p_batch, v_school, p_actor, 'night', p_hostel, p_date)
  on conflict (batch_id) do nothing;
  if not found then
    select * into v_row from public.attendance_sync_batches where batch_id = p_batch;
    if v_row.user_id <> p_actor or v_row.kind <> 'night' or v_row.school_id <> v_school
       or v_row.hostel_id is distinct from p_hostel or v_row.date <> p_date then
      raise exception 'this batch id is already used for other attendance' using errcode = '23505';
    end if;
    return coalesce(v_row.result, '{}'::jsonb) || jsonb_build_object('duplicate', true);
  end if;
  v_result := public.night_attendance_save(p_actor, p_hostel, p_date, p_rows, p_ip);
  update public.attendance_sync_batches set result = v_result where batch_id = p_batch;
  return v_result || jsonb_build_object('duplicate', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (authenticated; Owner, Manager or the hostel's warden)
-- ---------------------------------------------------------------------------
create or replace function public.night_assert_reader()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not (public.has_role('owner') or public.has_role('manager')
                              or exists (select 1 from public.my_warden_hostels())) then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

-- The roll call sheet of one hostel and night: every allocated student with room, bed,
-- class and the mark. can_edit follows night_actor_check; a holiday is shown, not a block.
create or replace function public.night_roll_sheet(p_hostel uuid, p_date date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
  v_h public.hostels;
  v_office boolean := public.has_role('owner') or public.has_role('manager');
  v_today date := public.kathmandu_today();
begin
  select * into v_h from public.hostels where id = p_hostel and school_id = v_school and deleted_at is null;
  if v_h.id is null or not public.night_readable(p_hostel) then
    return null;
  end if;
  return jsonb_build_object(
    'hostel_id', v_h.id, 'hostel_name', v_h.name, 'hostel_type', v_h.hostel_type, 'date', p_date,
    'can_edit', p_date <= v_today and (v_office or p_date >= v_today - 7),
    'holiday', public.holiday_title(v_school, p_date, 'students'),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'student_no', s.student_no, 'full_name', s.full_name,
        'class_name', c.name, 'section_name', x.name, 'room_no', rm.room_no, 'floor', rm.floor, 'bed_no', b.bed_no,
        'status', n.status, 'remark', n.remark, 'marked_at', n.marked_at, 'marked_by_name', p.full_name)
        order by rm.floor, rm.room_no, b.sort_no, b.bed_no, s.full_name)
      from public.night_roster(p_hostel, p_date) r
      join public.students s on s.id = r.student_id
      join public.hostel_rooms rm on rm.id = r.room_id
      join public.hostel_beds b on b.id = r.bed_id
      left join public.classes c on c.id = s.class_id
      left join public.sections x on x.id = s.section_id
      left join public.hostel_night_attendance n on n.student_id = s.id and n.date = p_date and n.hostel_id = p_hostel
      left join public.profiles p on p.user_id = n.marked_by), '[]'::jsonb));
end;
$$;

-- Roll calls of one night per readable hostel: students, marked, missing and the counts.
-- Hostels with students and missing marks are the "missing roll call" list.
create or replace function public.night_roll_calls(p_date date, p_missing_only boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
begin
  return (
    with h as (
      select h.id, h.name, h.hostel_type,
        (select count(*) from public.night_roster(h.id, p_date)) as students,
        (select count(*) from public.hostel_night_attendance n where n.hostel_id = h.id and n.date = p_date
           and n.student_id in (select r.student_id from public.night_roster(h.id, p_date) r)) as marked,
        (select count(*) from public.hostel_night_attendance n where n.hostel_id = h.id and n.date = p_date and n.status = 'present') as present,
        (select count(*) from public.hostel_night_attendance n where n.hostel_id = h.id and n.date = p_date and n.status = 'absent') as absent,
        (select count(*) from public.hostel_night_attendance n where n.hostel_id = h.id and n.date = p_date and n.status = 'on_leave') as on_leave,
        (select count(*) from public.hostel_night_attendance n where n.hostel_id = h.id and n.date = p_date and n.status = 'sick') as sick,
        (select max(n.marked_at) from public.hostel_night_attendance n where n.hostel_id = h.id and n.date = p_date) as last_marked_at
      from public.hostels h
      where h.school_id = v_school and h.deleted_at is null and public.night_readable(h.id)
      order by h.name limit 100),
    f as (select * from h where students > 0 and (not coalesce(p_missing_only, false) or marked < students))
    select jsonb_build_object('date', p_date,
      'hostels', (select count(*) from f),
      'missing', (select count(*) from f where marked < students),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('hostel_id', f.id, 'hostel_name', f.name,
          'hostel_type', f.hostel_type, 'students', f.students, 'marked', f.marked, 'missing', f.students - f.marked,
          'present', f.present, 'absent', f.absent, 'on_leave', f.on_leave, 'sick', f.sick,
          'last_marked_at', f.last_marked_at) order by (f.marked < f.students) desc, f.name) from f), '[]'::jsonb)));
end;
$$;

-- Students marked Absent or Sick on a night (Owner, Manager all; a warden own), paged.
create or replace function public.night_absent_list(
  p_date date, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
begin
  return (
    with f as (
      select n.*, s.full_name, s.student_no, h.name as hostel_name, c.name as class_name, x.name as section_name,
        p.full_name as marked_by_name
      from public.hostel_night_attendance n
      join public.students s on s.id = n.student_id
      join public.hostels h on h.id = n.hostel_id
      left join public.classes c on c.id = s.class_id
      left join public.sections x on x.id = s.section_id
      left join public.profiles p on p.user_id = n.marked_by
      where n.school_id = v_school and n.date = p_date and n.status in ('absent', 'sick')
        and public.night_readable(n.hostel_id))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'absent', (select count(*) from f where status = 'absent'),
      'sick', (select count(*) from f where status = 'sick'),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.status, y.hostel_name, y.full_name) from (
        select f.student_id, f.student_no, f.full_name, f.class_name, f.section_name, f.hostel_id, f.hostel_name,
          f.status, f.remark, f.marked_at, f.marked_by_name
        from f order by f.status, f.hostel_name, f.full_name, f.student_id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- Dashboard (Owner, Manager): tonight's roll calls, missing ones, absent and sick. Null for others.
create or replace function public.night_summary(p_date date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_date date := coalesce(p_date, public.kathmandu_today());
  v_calls jsonb;
  v_absent jsonb;
begin
  if not (public.has_role('owner') or public.has_role('manager')) then
    return null;
  end if;
  v_calls := public.night_roll_calls(v_date, false);
  if (v_calls ->> 'hostels')::integer = 0 then
    return null;
  end if;
  v_absent := public.night_absent_list(v_date, 1, 0);
  return jsonb_build_object('date', v_date, 'hostels', v_calls -> 'hostels', 'missing', v_calls -> 'missing',
    'absent', v_absent -> 'absent', 'sick', v_absent -> 'sick');
end;
$$;

-- ---------------------------------------------------------------------------
-- Monthly report (report framework, D-125): per student and hostel over the range
-- ---------------------------------------------------------------------------
-- Nights = days of the range (up to today) inside the student's stay in that hostel;
-- present / absent / on leave / sick from the marks; unmarked = nights − marked.
-- Filter: hostelId, q (name or number). Owner, Manager; a warden gets their own hostels.
create or replace function public.report_night_attendance(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_to date := least(p_to, public.kathmandu_today());
  v_hostel uuid := nullif(p_filter ->> 'hostelId', '')::uuid;
  v_q text := nullif(btrim(coalesce(p_filter ->> 'q', '')), '');
begin
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range' using errcode = '22023';
  end if;
  if p_to - p_from > 366 then
    raise exception 'choose at most one year' using errcode = '22023';
  end if;
  return (
    with stays as (
      select a.student_id, a.hostel_id, greatest(a.start_date, p_from) as d1, least(coalesce(a.end_date, v_to), v_to) as d2
      from public.student_hostel a
      join public.hostels h on h.id = a.hostel_id and h.school_id = v_school
      where a.school_id = v_school and a.start_date <= v_to and (a.end_date is null or a.end_date >= p_from)
        and (v_hostel is null or a.hostel_id = v_hostel) and public.night_readable(a.hostel_id)),
    nights as (
      select s.student_id, s.hostel_id, sum(greatest(s.d2 - s.d1 + 1, 0))::integer as nights
      from stays s group by s.student_id, s.hostel_id),
    marks as (
      select n.student_id, n.hostel_id,
        count(*) filter (where n.status = 'present')::integer as present,
        count(*) filter (where n.status = 'absent')::integer as absent,
        count(*) filter (where n.status = 'on_leave')::integer as on_leave,
        count(*) filter (where n.status = 'sick')::integer as sick
      from public.hostel_night_attendance n
      join stays s on s.student_id = n.student_id and s.hostel_id = n.hostel_id and n.date between s.d1 and s.d2
      where n.school_id = v_school group by n.student_id, n.hostel_id),
    f as (
      select g.student_id, g.hostel_id, h.name as hostel_name, st.student_no, st.full_name, c.name as class_name,
        x.name as section_name, g.nights, coalesce(m.present, 0) as present, coalesce(m.absent, 0) as absent,
        coalesce(m.on_leave, 0) as on_leave, coalesce(m.sick, 0) as sick,
        greatest(g.nights - coalesce(m.present + m.absent + m.on_leave + m.sick, 0), 0) as unmarked
      from nights g
      join public.students st on st.id = g.student_id and st.deleted_at is null
      join public.hostels h on h.id = g.hostel_id
      left join marks m on m.student_id = g.student_id and m.hostel_id = g.hostel_id
      left join public.classes c on c.id = st.class_id
      left join public.sections x on x.id = st.section_id
      where g.nights > 0 and (v_q is null or st.full_name ilike '%' || v_q || '%' or st.student_no ilike v_q || '%'))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'totals', (select jsonb_build_object('students', count(distinct student_id), 'nights', coalesce(sum(nights), 0),
          'present', coalesce(sum(present), 0), 'absent', coalesce(sum(absent), 0), 'on_leave', coalesce(sum(on_leave), 0),
          'sick', coalesce(sum(sick), 0), 'unmarked', coalesce(sum(unmarked), 0)) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.hostel_name, y.full_name, y.student_id) from (
        select * from f order by f.hostel_name, f.full_name, f.student_id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- Export roles: the T4.5 list plus night-attendance (Owner, Manager).
create or replace function public.report_roles(p_report text)
returns public.app_role[]
language sql
immutable
set search_path = ''
as $$
  select case when p_report in ('attendance', 'class-attendance')
              then array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]
              when p_report = 'employee-ledger'
              then array['owner', 'accountant']::public.app_role[]
              when p_report = 'night-attendance'
              then array['owner', 'manager']::public.app_role[]
              when p_report in ('student-ledger', 'day-book', 'outstanding', 'monthly-report',
                                'receipt-register', 'payment-register', 'sales-register', 'purchase-register',
                                'trial-balance', 'income-expense', 'stock-ledger')
              then array['owner', 'manager', 'accountant']::public.app_role[]
         end;
$$;

-- ---------------------------------------------------------------------------
-- Offline pack: a warden also gets today's roster of their hostels (ids, names, room,
-- bed only). The T5.4 body is kept under another name and wrapped.
-- ---------------------------------------------------------------------------
alter function public.my_offline_pack() rename to my_offline_pack_t5;

create function public.my_offline_pack()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_pack jsonb := public.my_offline_pack_t5();
  v_today date := public.kathmandu_today();
begin
  return v_pack || jsonb_build_object('hostels', coalesce((
    select jsonb_agg(jsonb_build_object('hostel_id', h.id, 'hostel_name', h.name,
      'students', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'full_name', s.full_name,
           'room_no', rm.room_no, 'bed_no', b.bed_no) order by rm.floor, rm.room_no, b.sort_no, s.full_name)
         from public.night_roster(h.id, v_today) r
         join public.students s on s.id = r.student_id
         join public.hostel_rooms rm on rm.id = r.room_id
         join public.hostel_beds b on b.id = r.bed_id), '[]'::jsonb)) order by h.name)
    from public.hostels h
    where h.id in (select public.my_warden_hostels()) and h.school_id = public.auth_school_id()), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first.
-- ---------------------------------------------------------------------------
revoke execute on function public.night_readable(uuid) from public, anon;
revoke execute on function public.night_roster(uuid, date) from public, anon, authenticated;
revoke execute on function public.night_actor_check(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function public.night_attendance_save(uuid, uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.night_assert_reader() from public, anon, authenticated;
revoke execute on function public.night_roll_sheet(uuid, date) from public, anon;
revoke execute on function public.night_roll_calls(date, boolean) from public, anon;
revoke execute on function public.night_absent_list(date, integer, integer) from public, anon;
revoke execute on function public.night_summary(date) from public, anon;
revoke execute on function public.report_night_attendance(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.report_roles(text) from public, anon, authenticated;
revoke execute on function public.my_offline_pack_t5() from public, anon, authenticated;
revoke execute on function public.my_offline_pack() from public, anon;

grant execute on function public.night_readable(uuid) to authenticated;
grant execute on function public.night_attendance_save(uuid, uuid, date, jsonb, text) to service_role;
grant execute on function public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text) to service_role;
grant execute on function public.night_roll_sheet(uuid, date) to authenticated;
grant execute on function public.night_roll_calls(date, boolean) to authenticated;
grant execute on function public.night_absent_list(date, integer, integer) to authenticated;
grant execute on function public.night_summary(date) to authenticated;
grant execute on function public.report_night_attendance(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.my_offline_pack() to authenticated;
