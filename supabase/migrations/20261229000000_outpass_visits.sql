-- T6.4 Outpass and guardian visits (PRD FR-90; D-136, owner's choices 2026-11-27).
-- - outpasses: a hostel student leaving the campus. The warden (or Owner / Manager) requests
--   it, the Owner or Manager approves or rejects it, the warden (or O / M) marks Out and
--   Returned. A return after the expected date is flagged late. One open outpass per
--   student (requested, approved or out). No SMS (owner: not now).
-- - The night roll call (T6.2) pre-fills "On leave" for nights covered by an outpass that is
--   Out (until Returned); nothing is written until the warden saves.
-- - guardian_visits: visitor, relation, phone, purpose, time in / out. A visitor who is not a
--   guardian saved on the student is a warning that must be confirmed (not a block).
-- Owner and Manager every hostel; a warden their own; the Accountant and a plain Teacher
-- nothing (no money here). Writes: service role with the actor checked inside; reads:
-- authenticated with the role / warden checked inside.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.outpasses (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  student_id uuid not null references public.students (id),
  out_date date not null,
  return_date date not null,
  reason text not null check (length(btrim(reason)) between 3 and 200),
  pickup_by text check (pickup_by is null or length(pickup_by) <= 100),
  pickup_phone text check (pickup_phone is null or length(pickup_phone) <= 20),
  status text not null default 'requested'
    check (status in ('requested', 'approved', 'rejected', 'cancelled', 'out', 'returned')),
  requested_by uuid references auth.users (id),
  requested_at timestamptz not null default now(),
  decided_by uuid references auth.users (id),
  decided_at timestamptz,
  decision_note text check (decision_note is null or length(decision_note) <= 200),
  out_at timestamptz,
  out_by uuid references auth.users (id),
  returned_at timestamptz,
  returned_by uuid references auth.users (id),
  returned_on date,
  late boolean not null default false,
  updated_at timestamptz not null default now(),
  constraint outpasses_dates check (return_date >= out_date and return_date <= out_date + 60),
  constraint outpasses_out check ((status in ('out', 'returned')) = (out_at is not null)),
  constraint outpasses_returned check ((status = 'returned') = (returned_at is not null and returned_on is not null))
);
create unique index outpasses_open_key on public.outpasses (student_id) where status in ('requested', 'approved', 'out');
create index outpasses_school_date_idx on public.outpasses (school_id, out_date);
create index outpasses_hostel_status_idx on public.outpasses (hostel_id, status);
create index outpasses_student_idx on public.outpasses (student_id, out_date);
create index outpasses_requested_by_idx on public.outpasses (requested_by);
create index outpasses_decided_by_idx on public.outpasses (decided_by);
create index outpasses_out_by_idx on public.outpasses (out_by);
create index outpasses_returned_by_idx on public.outpasses (returned_by);
create trigger outpasses_set_updated_at before update on public.outpasses
  for each row execute function public.set_updated_at();

create table public.guardian_visits (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  student_id uuid not null references public.students (id),
  visitor_name text not null check (length(btrim(visitor_name)) between 1 and 100),
  relation text check (relation is null or length(relation) <= 50),
  phone text check (phone is null or length(phone) <= 20),
  purpose text check (purpose is null or length(purpose) <= 200),
  guardian_id uuid references public.student_guardians (id),
  unregistered_confirmed boolean not null default false,
  time_in timestamptz not null,
  time_out timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  closed_by uuid references auth.users (id),
  constraint guardian_visits_times check (time_out is null or time_out >= time_in),
  constraint guardian_visits_known check (guardian_id is not null or unregistered_confirmed)
);
create index guardian_visits_school_in_idx on public.guardian_visits (school_id, time_in);
create index guardian_visits_hostel_idx on public.guardian_visits (hostel_id);
create index guardian_visits_student_idx on public.guardian_visits (student_id);
create index guardian_visits_guardian_idx on public.guardian_visits (guardian_id);
create index guardian_visits_created_by_idx on public.guardian_visits (created_by);
create index guardian_visits_closed_by_idx on public.guardian_visits (closed_by);

alter table public.outpasses enable row level security;
alter table public.guardian_visits enable row level security;
revoke all on public.outpasses, public.guardian_visits from public, anon, authenticated;
grant select on public.outpasses, public.guardian_visits to authenticated;
grant select, insert, update on public.outpasses, public.guardian_visits to service_role;
create policy outpasses_select on public.outpasses for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.night_readable(hostel_id));
create policy guardian_visits_select on public.guardian_visits for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.night_readable(hostel_id));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Owner / Manager any hostel of the school, or that hostel's warden. Returns the school.
create or replace function public.hostel_actor_check(p_actor uuid, p_hostel uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]);
begin
  if not exists (select 1 from public.hostels where id = p_hostel and school_id = v_school and deleted_at is null) then
    raise exception 'hostel not found' using errcode = 'P0002';
  end if;
  if not public.actor_is_owner_or_manager(p_actor, v_school)
     and p_hostel not in (select public.warden_hostels_of(p_actor)) then
    raise exception 'only the Owner, the Manager or this hostel''s warden can do this' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

create or replace function public.actor_is_owner_or_manager(p_actor uuid, p_school uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = p_school
                 and r.role in ('owner', 'manager'));
$$;

-- Last 10 digits of a phone (match 98XXXXXXXX with +977 / 00977 / spaces).
create or replace function public.phone_key(p_phone text)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 10), '');
$$;

-- The outpass covering a student's night (Out, or Returned after that night), or null.
create or replace function public.outpass_on_night(p_student uuid, p_date date)
returns public.outpasses
language sql
stable
security definer
set search_path = ''
as $$
  select o.* from public.outpasses o
  where o.student_id = p_student and o.status in ('out', 'returned')
    and (o.out_at at time zone 'Asia/Kathmandu')::date <= p_date
    and (o.returned_on is null or p_date < o.returned_on)
  order by o.out_at desc limit 1;
$$;

-- ---------------------------------------------------------------------------
-- Outpass writes
-- ---------------------------------------------------------------------------
create or replace function public.outpass_request(
  p_actor uuid, p_hostel uuid, p_student uuid, p_out_date date, p_return_date date, p_reason text,
  p_pickup_by text default null, p_pickup_phone text default null, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_actor_check(p_actor, p_hostel);
  v_today date := public.kathmandu_today();
  v_id uuid;
begin
  if p_out_date is null or p_out_date < v_today or p_out_date > v_today + 60 then
    raise exception 'the leaving date is from today to 60 days ahead' using errcode = '22023';
  end if;
  if p_return_date is null or p_return_date < p_out_date or p_return_date > p_out_date + 60 then
    raise exception 'the return date is on or after the leaving date (at most 60 days)' using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) not between 3 and 200 then
    raise exception 'give the reason (3 to 200 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_pickup_by, '')) > 100 or length(coalesce(p_pickup_phone, '')) > 20 then
    raise exception 'the pick-up name is at most 100 and the phone 20 characters' using errcode = '22023';
  end if;
  if p_student not in (select r.student_id from public.night_roster(p_hostel, greatest(p_out_date, v_today)) r)
     and p_student not in (select r.student_id from public.night_roster(p_hostel, v_today) r) then
    raise exception 'this student is not in this hostel' using errcode = '22023';
  end if;
  if exists (select 1 from public.outpasses where student_id = p_student and status in ('requested', 'approved', 'out')) then
    raise exception 'OPEN_OUTPASS: this student already has an open outpass' using errcode = 'P0001';
  end if;
  begin
    insert into public.outpasses (school_id, hostel_id, student_id, out_date, return_date, reason, pickup_by, pickup_phone, requested_by)
    values (v_school, p_hostel, p_student, p_out_date, p_return_date, btrim(p_reason),
      nullif(btrim(coalesce(p_pickup_by, '')), ''), nullif(btrim(coalesce(p_pickup_phone, '')), ''), p_actor)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'OPEN_OUTPASS: this student already has an open outpass' using errcode = 'P0001';
  end;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'request', 'outpasses', v_id::text,
          jsonb_build_object('student_id', p_student, 'out_date', p_out_date, 'return_date', p_return_date), p_ip);
  return v_id;
end;
$$;

-- One step of an outpass: approve / reject (Owner, Manager), out / returned (O, M, warden),
-- cancel (O, M, warden; only before Out). The state machine is enforced here.
create or replace function public.outpass_step(
  p_actor uuid, p_id uuid, p_step text, p_note text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_o public.outpasses;
  v_school uuid;
  v_today date := public.kathmandu_today();
  v_from text;
begin
  select * into v_o from public.outpasses where id = p_id for update;
  if v_o.id is null then
    raise exception 'outpass not found' using errcode = 'P0002';
  end if;
  v_school := public.hostel_actor_check(p_actor, v_o.hostel_id);
  if v_o.school_id <> v_school then
    raise exception 'outpass not found' using errcode = 'P0002';
  end if;
  if length(coalesce(p_note, '')) > 200 then
    raise exception 'the note is at most 200 characters' using errcode = '22023';
  end if;
  v_from := v_o.status;
  if p_step in ('approve', 'reject') then
    if not public.actor_is_owner_or_manager(p_actor, v_school) then
      raise exception 'only the Owner or the Manager approves an outpass' using errcode = '42501';
    end if;
    if v_o.status <> 'requested' then
      raise exception 'STEP_NOT_ALLOWED: this outpass is %; only a requested one can be decided', v_o.status using errcode = 'P0001';
    end if;
    if p_step = 'reject' and length(btrim(coalesce(p_note, ''))) < 3 then
      raise exception 'give the reason for rejecting (at least 3 characters)' using errcode = '22023';
    end if;
    update public.outpasses set status = case when p_step = 'approve' then 'approved' else 'rejected' end,
      decided_by = p_actor, decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), '')
    where id = p_id;
  elsif p_step = 'out' then
    if v_o.status <> 'approved' then
      raise exception 'STEP_NOT_ALLOWED: only an approved outpass can be marked Out (this one is %)', v_o.status using errcode = 'P0001';
    end if;
    if v_today < v_o.out_date then
      raise exception 'STEP_NOT_ALLOWED: this outpass starts on %', v_o.out_date using errcode = 'P0001';
    end if;
    update public.outpasses set status = 'out', out_at = now(), out_by = p_actor where id = p_id;
  elsif p_step = 'returned' then
    if v_o.status <> 'out' then
      raise exception 'STEP_NOT_ALLOWED: only a student who is Out can be marked Returned (this one is %)', v_o.status using errcode = 'P0001';
    end if;
    update public.outpasses set status = 'returned', returned_at = now(), returned_on = v_today, returned_by = p_actor,
      late = v_today > v_o.return_date
    where id = p_id;
  elsif p_step = 'cancel' then
    if v_o.status not in ('requested', 'approved') then
      raise exception 'STEP_NOT_ALLOWED: only a requested or approved outpass can be cancelled (this one is %)', v_o.status using errcode = 'P0001';
    end if;
    if length(btrim(coalesce(p_note, ''))) < 3 then
      raise exception 'give the reason for cancelling (at least 3 characters)' using errcode = '22023';
    end if;
    update public.outpasses set status = 'cancelled', decision_note = btrim(p_note), decided_by = p_actor, decided_at = now()
    where id = p_id;
  else
    raise exception 'unknown step %', p_step using errcode = '22023';
  end if;
  select * into v_o from public.outpasses where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, p_step, 'outpasses', p_id::text, jsonb_build_object('status', v_from),
          jsonb_build_object('status', v_o.status, 'note', p_note, 'late', v_o.late), p_ip);
  return jsonb_build_object('id', v_o.id, 'status', v_o.status, 'late', v_o.late);
end;
$$;

-- ---------------------------------------------------------------------------
-- Guardian visits
-- ---------------------------------------------------------------------------
-- A visitor is matched to a guardian saved on the student by phone (last 10 digits) or by
-- name; no match = UNREGISTERED_VISITOR until confirmed.
create or replace function public.guardian_visit_add(
  p_actor uuid, p_hostel uuid, p_student uuid, p_visitor_name text, p_relation text, p_phone text,
  p_purpose text, p_time_in timestamptz, p_confirm_unregistered boolean default false, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_actor_check(p_actor, p_hostel);
  v_in timestamptz := coalesce(p_time_in, now());
  v_guardian uuid;
  v_id uuid;
begin
  if length(btrim(coalesce(p_visitor_name, ''))) not between 1 and 100 then
    raise exception 'write the visitor''s name (at most 100 characters)' using errcode = '22023';
  end if;
  if length(coalesce(p_relation, '')) > 50 or length(coalesce(p_phone, '')) > 20 or length(coalesce(p_purpose, '')) > 200 then
    raise exception 'relation at most 50, phone 20, purpose 200 characters' using errcode = '22023';
  end if;
  if v_in > now() + interval '5 minutes' or v_in < now() - interval '7 days' then
    raise exception 'the time in is within the last 7 days and not in the future' using errcode = '22023';
  end if;
  if p_student not in (select r.student_id from public.night_roster(p_hostel, (v_in at time zone 'Asia/Kathmandu')::date) r) then
    raise exception 'this student is not in this hostel on that day' using errcode = '22023';
  end if;
  select g.id into v_guardian from public.student_guardians g
  where g.student_id = p_student and g.deleted_at is null
    and ((public.phone_key(p_phone) is not null
          and public.phone_key(p_phone) in (public.phone_key(g.phone), public.phone_key(g.alt_phone)))
         or lower(btrim(g.full_name)) = lower(btrim(p_visitor_name)))
  order by g.is_primary desc, g.created_at limit 1;
  if v_guardian is null and not coalesce(p_confirm_unregistered, false) then
    raise exception 'UNREGISTERED_VISITOR: % is not a guardian saved on this student; confirm to let the visit go ahead',
      btrim(p_visitor_name) using errcode = 'P0001';
  end if;
  insert into public.guardian_visits (school_id, hostel_id, student_id, visitor_name, relation, phone, purpose,
    guardian_id, unregistered_confirmed, time_in, created_by)
  values (v_school, p_hostel, p_student, btrim(p_visitor_name), nullif(btrim(coalesce(p_relation, '')), ''),
    nullif(btrim(coalesce(p_phone, '')), ''), nullif(btrim(coalesce(p_purpose, '')), ''), v_guardian,
    v_guardian is null, v_in, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'guardian_visits', v_id::text,
          jsonb_build_object('student_id', p_student, 'registered', v_guardian is not null), p_ip);
  return jsonb_build_object('id', v_id, 'registered', v_guardian is not null);
end;
$$;

create or replace function public.guardian_visit_close(p_actor uuid, p_id uuid, p_time_out timestamptz default null, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_v public.guardian_visits;
  v_school uuid;
  v_out timestamptz := coalesce(p_time_out, now());
begin
  select * into v_v from public.guardian_visits where id = p_id for update;
  if v_v.id is null then
    raise exception 'visit not found' using errcode = 'P0002';
  end if;
  v_school := public.hostel_actor_check(p_actor, v_v.hostel_id);
  if v_v.school_id <> v_school then
    raise exception 'visit not found' using errcode = 'P0002';
  end if;
  if v_v.time_out is not null then
    raise exception 'STEP_NOT_ALLOWED: this visit has already ended' using errcode = 'P0001';
  end if;
  if v_out < v_v.time_in or v_out > now() + interval '5 minutes' then
    raise exception 'the time out is after the time in and not in the future' using errcode = '22023';
  end if;
  update public.guardian_visits set time_out = v_out, closed_by = p_actor where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'close', 'guardian_visits', p_id::text, jsonb_build_object('time_out', v_out), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (Owner, Manager all hostels; a warden own)
-- ---------------------------------------------------------------------------
-- Outpasses whose leaving date is in the range, or that are still open (requested,
-- approved, out) whatever the date. Filters hostelId, status, q. Counts of the filter.
create or replace function public.outpass_list(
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
  v_hostel uuid := nullif(p_filter ->> 'hostelId', '')::uuid;
  v_status text := nullif(p_filter ->> 'status', '');
  v_q text := nullif(btrim(coalesce(p_filter ->> 'q', '')), '');
  v_today date := public.kathmandu_today();
  v_office boolean := public.has_role('owner') or public.has_role('manager');
begin
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range' using errcode = '22023';
  end if;
  return (
    with f as (
      select o.*, s.student_no, s.full_name, h.name as hostel_name, rq.full_name as requested_by_name,
        dc.full_name as decided_by_name,
        (o.status = 'out' and v_today > o.return_date) as overdue
      from public.outpasses o
      join public.students s on s.id = o.student_id
      join public.hostels h on h.id = o.hostel_id
      left join public.profiles rq on rq.user_id = o.requested_by
      left join public.profiles dc on dc.user_id = o.decided_by
      where o.school_id = v_school and public.night_readable(o.hostel_id)
        and (o.out_date between p_from and p_to or o.status in ('requested', 'approved', 'out'))
        and (v_hostel is null or o.hostel_id = v_hostel)
        and (v_status is null or o.status = v_status or (v_status = 'overdue' and o.status = 'out' and v_today > o.return_date))
        and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'can_decide', v_office,
      'totals', (select jsonb_build_object(
          'requested', count(*) filter (where status = 'requested'),
          'approved', count(*) filter (where status = 'approved'),
          'out', count(*) filter (where status = 'out'),
          'overdue', count(*) filter (where overdue),
          'returned', count(*) filter (where status = 'returned'),
          'late', count(*) filter (where status = 'returned' and late)) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.sort_key, y.out_date desc, y.full_name, y.id) from (
        select f.id, f.hostel_id, f.hostel_name, f.student_id, f.student_no, f.full_name, f.out_date, f.return_date,
          f.reason, f.pickup_by, f.pickup_phone, f.status, f.decision_note, f.requested_by_name, f.decided_by_name,
          f.out_at, f.returned_at, f.returned_on, f.late, f.overdue,
          case f.status when 'requested' then 0 when 'out' then 1 when 'approved' then 2 else 3 end as sort_key
        from f order by case f.status when 'requested' then 0 when 'out' then 1 when 'approved' then 2 else 3 end,
          f.out_date desc, f.full_name, f.id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- One outpass for the gate slip (A4 print).
create or replace function public.outpass_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
begin
  return (select jsonb_build_object('id', o.id, 'status', o.status, 'out_date', o.out_date, 'return_date', o.return_date,
      'reason', o.reason, 'pickup_by', o.pickup_by, 'pickup_phone', o.pickup_phone, 'decision_note', o.decision_note,
      'out_at', o.out_at, 'returned_at', o.returned_at, 'late', o.late,
      'student_no', s.student_no, 'full_name', s.full_name, 'class_name', c.name, 'section_name', x.name,
      'hostel_name', h.name, 'school_name', sc.name, 'requested_by_name', rq.full_name, 'decided_by_name', dc.full_name)
    from public.outpasses o
    join public.students s on s.id = o.student_id
    join public.hostels h on h.id = o.hostel_id
    join public.schools sc on sc.id = o.school_id
    left join public.classes c on c.id = s.class_id
    left join public.sections x on x.id = s.section_id
    left join public.profiles rq on rq.user_id = o.requested_by
    left join public.profiles dc on dc.user_id = o.decided_by
    where o.id = p_id and o.school_id = v_school and public.night_readable(o.hostel_id));
end;
$$;

-- Visits whose time in falls in the range (Nepal days); filters hostelId, q; paged.
create or replace function public.guardian_visit_list(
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
  v_hostel uuid := nullif(p_filter ->> 'hostelId', '')::uuid;
  v_q text := nullif(btrim(coalesce(p_filter ->> 'q', '')), '');
begin
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range' using errcode = '22023';
  end if;
  return (
    with f as (
      select v.*, s.student_no, s.full_name, h.name as hostel_name, g.full_name as guardian_name, cb.full_name as created_by_name
      from public.guardian_visits v
      join public.students s on s.id = v.student_id
      join public.hostels h on h.id = v.hostel_id
      left join public.student_guardians g on g.id = v.guardian_id
      left join public.profiles cb on cb.user_id = v.created_by
      where v.school_id = v_school and public.night_readable(v.hostel_id)
        and (v.time_in at time zone 'Asia/Kathmandu')::date between p_from and p_to
        and (v_hostel is null or v.hostel_id = v_hostel)
        and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%'
             or v.visitor_name ilike '%' || v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'totals', (select jsonb_build_object('inside', count(*) filter (where time_out is null),
          'unregistered', count(*) filter (where guardian_id is null)) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.time_in desc, y.id) from (
        select f.id, f.hostel_id, f.hostel_name, f.student_id, f.student_no, f.full_name, f.visitor_name, f.relation,
          f.phone, f.purpose, f.guardian_id, f.guardian_name, f.unregistered_confirmed, f.time_in, f.time_out,
          f.created_by_name
        from f order by f.time_in desc, f.id limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- The night roll call sheet (T6.2) plus the outpass covering each student's night, so the
-- screen pre-fills "On leave" (nothing is saved until the warden saves). Same checks.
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
        'status', n.status, 'remark', n.remark, 'marked_at', n.marked_at, 'marked_by_name', p.full_name,
        'outpass', case when op.id is null then null
                        else jsonb_build_object('id', op.id, 'reason', op.reason, 'return_date', op.return_date) end)
        order by rm.floor, rm.room_no, b.sort_no, b.bed_no, s.full_name)
      from public.night_roster(p_hostel, p_date) r
      join public.students s on s.id = r.student_id
      join public.hostel_rooms rm on rm.id = r.room_id
      join public.hostel_beds b on b.id = r.bed_id
      left join public.classes c on c.id = s.class_id
      left join public.sections x on x.id = s.section_id
      left join public.hostel_night_attendance n on n.student_id = s.id and n.date = p_date and n.hostel_id = p_hostel
      left join public.profiles p on p.user_id = n.marked_by
      left join lateral (select * from public.outpass_on_night(s.id, p_date)) op on op.id is not null), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first.
-- ---------------------------------------------------------------------------
revoke execute on function public.hostel_actor_check(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.actor_is_owner_or_manager(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.phone_key(text) from public, anon, authenticated;
revoke execute on function public.outpass_on_night(uuid, date) from public, anon, authenticated;
revoke execute on function public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.outpass_step(uuid, uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text) from public, anon, authenticated;
revoke execute on function public.guardian_visit_close(uuid, uuid, timestamptz, text) from public, anon, authenticated;
revoke execute on function public.outpass_list(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.outpass_get(uuid) from public, anon;
revoke execute on function public.guardian_visit_list(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.night_roll_sheet(uuid, date) from public, anon;

grant execute on function public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text) to service_role;
grant execute on function public.outpass_step(uuid, uuid, text, text, text) to service_role;
grant execute on function public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text) to service_role;
grant execute on function public.guardian_visit_close(uuid, uuid, timestamptz, text) to service_role;
grant execute on function public.outpass_list(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.outpass_get(uuid) to authenticated;
grant execute on function public.guardian_visit_list(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.night_roll_sheet(uuid, date) to authenticated;
