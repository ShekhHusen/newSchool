-- T6.1 Hostel rooms, beds, allocation, fee link (PRD FR-90, §4.1 Boarding; D-133).
-- - hostels (block, type boys / girls / mixed, monthly fee), hostel_rooms (number, floor,
--   capacity, optional fee override), hostel_beds (numbered per room). Used ones are
--   archived, never deleted; one never used is soft-deleted.
-- - hostel_wardens: an employee (through the login linked to that employee) or a user is
--   the warden of a hostel. No new app role: a warden of any role reads only their own
--   hostels' rooms, beds and students (RLS and every read function check it).
-- - student_hostel: one active bed per student and one active student per bed (partial
--   unique indexes, so two allocations racing for one bed cannot both win). Move and
--   vacate keep the history.
-- - Fee: the transport pattern (D-123, D-127). Allocating writes the student's fee plan
--   line on the school's Hostel fee head from the chosen BS start month; a move with a
--   different fee changes the line from the first month not yet billed; vacating ends it
--   after the vacate month (never before the last month billed); a student who leaves
--   (left / TC / passed out) is vacated after the last month billed. Posted dues are never
--   touched.
-- Writes: service role only, the actor's role is checked inside (Owner, Manager).
-- Reads: authenticated, school and role (or warden) checked inside.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.hostels (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  hostel_type text not null check (hostel_type in ('boys', 'girls', 'mixed')),
  monthly_fee_paisa bigint not null check (monthly_fee_paisa between 0 and 100000000000),
  note text check (note is null or length(note) <= 300),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index hostels_school_name_key on public.hostels (school_id, lower(btrim(name))) where deleted_at is null;
create index hostels_created_by_idx on public.hostels (created_by);
create index hostels_updated_by_idx on public.hostels (updated_by);
create trigger hostels_set_updated_at before update on public.hostels
  for each row execute function public.set_updated_at();

create table public.hostel_rooms (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  room_no text not null check (length(btrim(room_no)) between 1 and 20),
  floor smallint not null default 0 check (floor between -5 and 50),
  capacity smallint not null check (capacity between 1 and 100),
  room_type text check (room_type is null or length(room_type) <= 50),
  fee_paisa bigint check (fee_paisa is null or fee_paisa between 0 and 100000000000),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index hostel_rooms_no_key on public.hostel_rooms (hostel_id, lower(btrim(room_no))) where deleted_at is null;
create index hostel_rooms_school_idx on public.hostel_rooms (school_id);
create index hostel_rooms_hostel_floor_idx on public.hostel_rooms (hostel_id, floor, room_no);
create index hostel_rooms_created_by_idx on public.hostel_rooms (created_by);
create index hostel_rooms_updated_by_idx on public.hostel_rooms (updated_by);
create trigger hostel_rooms_set_updated_at before update on public.hostel_rooms
  for each row execute function public.set_updated_at();

create table public.hostel_beds (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  room_id uuid not null references public.hostel_rooms (id),
  bed_no text not null check (length(btrim(bed_no)) between 1 and 10),
  sort_no smallint not null default 0 check (sort_no between 0 and 999),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index hostel_beds_no_key on public.hostel_beds (room_id, lower(btrim(bed_no))) where deleted_at is null;
create index hostel_beds_school_idx on public.hostel_beds (school_id);
create index hostel_beds_hostel_idx on public.hostel_beds (hostel_id);
create index hostel_beds_room_idx on public.hostel_beds (room_id, sort_no);
create index hostel_beds_created_by_idx on public.hostel_beds (created_by);
create index hostel_beds_updated_by_idx on public.hostel_beds (updated_by);
create trigger hostel_beds_set_updated_at before update on public.hostel_beds
  for each row execute function public.set_updated_at();

create table public.hostel_wardens (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  employee_id uuid references public.employees (id),
  user_id uuid references auth.users (id),
  assigned_at timestamptz not null default now(),
  assigned_by uuid references auth.users (id),
  removed_at timestamptz,
  removed_by uuid references auth.users (id),
  constraint hostel_wardens_who check (employee_id is not null or user_id is not null)
);
create unique index hostel_wardens_employee_key on public.hostel_wardens (hostel_id, employee_id)
  where removed_at is null and employee_id is not null;
create unique index hostel_wardens_user_key on public.hostel_wardens (hostel_id, user_id)
  where removed_at is null and user_id is not null;
create index hostel_wardens_school_idx on public.hostel_wardens (school_id);
create index hostel_wardens_employee_idx on public.hostel_wardens (employee_id);
create index hostel_wardens_user_idx on public.hostel_wardens (user_id);
create index hostel_wardens_assigned_by_idx on public.hostel_wardens (assigned_by);
create index hostel_wardens_removed_by_idx on public.hostel_wardens (removed_by);

create table public.student_hostel (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  hostel_id uuid not null references public.hostels (id),
  room_id uuid not null references public.hostel_rooms (id),
  bed_id uuid not null references public.hostel_beds (id),
  start_date date not null,
  end_date date,
  fee_from_bs_year smallint not null check (fee_from_bs_year between 2000 and 2200),
  fee_from_bs_month smallint not null check (fee_from_bs_month between 1 and 12),
  fee_paisa bigint not null check (fee_paisa >= 0),
  plan_line_id uuid references public.student_fee_plan_lines (id),
  status text not null default 'active' check (status in ('active', 'ended')),
  end_reason text check (end_reason is null or end_reason in ('moved', 'vacated', 'left')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  ended_at timestamptz,
  ended_by uuid references auth.users (id),
  constraint student_hostel_end check ((status = 'ended') = (end_date is not null and end_reason is not null)),
  constraint student_hostel_dates check (end_date is null or end_date >= start_date - 1)
);
-- One active bed per student; one active student per bed (race-safe: the second insert fails).
create unique index student_hostel_active_student_key on public.student_hostel (student_id) where status = 'active';
create unique index student_hostel_active_bed_key on public.student_hostel (bed_id) where status = 'active';
create index student_hostel_school_idx on public.student_hostel (school_id);
create index student_hostel_hostel_idx on public.student_hostel (hostel_id) where status = 'active';
create index student_hostel_room_idx on public.student_hostel (room_id);
create index student_hostel_bed_idx on public.student_hostel (bed_id);
create index student_hostel_student_idx on public.student_hostel (student_id, start_date desc);
create index student_hostel_plan_idx on public.student_hostel (plan_line_id);
create index student_hostel_created_by_idx on public.student_hostel (created_by);
create index student_hostel_ended_by_idx on public.student_hostel (ended_by);

-- ---------------------------------------------------------------------------
-- Warden scope (used by RLS and the read functions)
-- ---------------------------------------------------------------------------
-- Hostels where this user is an active warden (directly, or through their employee).
create or replace function public.warden_hostels_of(p_user uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select w.hostel_id from public.hostel_wardens w
  join public.profiles p on p.user_id = p_user and p.status = 'active' and p.school_id = w.school_id
  join public.hostels h on h.id = w.hostel_id and h.deleted_at is null
  where w.removed_at is null
    and (w.user_id = p_user or (w.employee_id is not null and w.employee_id = p.employee_id));
$$;

create or replace function public.my_warden_hostels()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select public.warden_hostels_of(auth.uid());
$$;

-- May the signed-in user read this hostel? Office (Owner, Manager, Accountant) or its warden.
create or replace function public.hostel_readable(p_hostel uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_office() or p_hostel in (select public.my_warden_hostels());
$$;

alter table public.hostels enable row level security;
alter table public.hostel_rooms enable row level security;
alter table public.hostel_beds enable row level security;
alter table public.hostel_wardens enable row level security;
alter table public.student_hostel enable row level security;
revoke all on public.hostels, public.hostel_rooms, public.hostel_beds, public.hostel_wardens, public.student_hostel
  from public, anon, authenticated;
grant select on public.hostels, public.hostel_rooms, public.hostel_beds, public.hostel_wardens, public.student_hostel
  to authenticated;
grant select, insert, update on public.hostels, public.hostel_rooms, public.hostel_beds, public.hostel_wardens,
  public.student_hostel to service_role;
create policy hostels_select on public.hostels for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.hostel_readable(id));
create policy hostel_rooms_select on public.hostel_rooms for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.hostel_readable(hostel_id));
create policy hostel_beds_select on public.hostel_beds for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.hostel_readable(hostel_id));
create policy hostel_wardens_select on public.hostel_wardens for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy student_hostel_select on public.student_hostel for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.hostel_readable(hostel_id));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- The school's Hostel fee head: the first active head of category hostel, else a new
-- "Hostel Fee" head with its own income account (same as the Transport head, D-123).
create or replace function public.hostel_fee_head(p_school uuid, p_actor uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_name text;
begin
  select id into v_id from public.fee_heads
  where school_id = p_school and is_active and category = 'hostel'
  order by display_order, created_at limit 1;
  if v_id is not null then
    return v_id;
  end if;
  v_name := case when exists (select 1 from public.fee_heads where school_id = p_school and lower(name) = 'hostel fee')
                 then 'Hostel Fee (boarding)' else 'Hostel Fee' end;
  insert into public.fee_heads (school_id, name, income_account_id, category, default_frequency,
    display_order, created_by, updated_by)
  values (p_school, v_name, public.add_child_account(p_school, p_actor, 'fee_income', v_name),
    'hostel', 'monthly', 51, p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (p_school, p_actor, 'create', 'fee_heads', v_id::text,
          jsonb_build_object('name', v_name, 'category', 'hostel', 'by', 'hostel'));
  return v_id;
end;
$$;

-- Monthly fee of a room: its own fee, else the hostel's.
create or replace function public.hostel_room_fee(p_room uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(r.fee_paisa, h.monthly_fee_paisa) from public.hostel_rooms r
  join public.hostels h on h.id = r.hostel_id where r.id = p_room;
$$;

-- First day of the first month not yet billed on a fee line (from the line's start).
create or replace function public.fee_line_next_unbilled(p_school uuid, p_student uuid, p_line uuid)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  with l as (select fee_head_id, valid_from from public.student_fee_plan_lines where id = p_line),
  last as (
    select max(d.period_start) as p from public.dues d, l
    where d.school_id = p_school and d.student_id = p_student and d.kind = 'fee' and d.status <> 'void'
      and d.fee_head_id = l.fee_head_id and (l.valid_from is null or d.period_start >= l.valid_from))
  select coalesce((select m.end_date + 1 from public.bs_month_of((select p from last)) m),
                  (select valid_from from l));
$$;

-- Students in a room / hostel right now (active allocations of active students).
create or replace function public.hostel_room_occupied(p_room uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.student_hostel a
  where a.room_id = p_room and a.status = 'active';
$$;

-- ---------------------------------------------------------------------------
-- Masters (Owner, Manager): hostels, rooms, beds
-- ---------------------------------------------------------------------------
create or replace function public.hostel_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_allowed constant text[] := array['name', 'hostel_type', 'monthly_fee_paisa', 'note'];
  v_key text;
  v_before public.hostels;
  v_id uuid := p_id;
  v_fee bigint;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown hostel field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is not null then
    select * into v_before from public.hostels where id = v_id and school_id = v_school and deleted_at is null for update;
    if v_before.id is null then
      raise exception 'hostel not found' using errcode = 'P0002';
    end if;
  end if;
  if (v_id is null or p_values ? 'name') and length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
    raise exception 'the hostel name is required' using errcode = '22023';
  end if;
  if (v_id is null or p_values ? 'hostel_type')
     and coalesce(p_values ->> 'hostel_type', '') not in ('boys', 'girls', 'mixed') then
    raise exception 'choose the hostel type: boys, girls or mixed' using errcode = '22023';
  end if;
  if v_id is null or p_values ? 'monthly_fee_paisa' then
    v_fee := (p_values ->> 'monthly_fee_paisa')::bigint;
    if v_fee is null or v_fee < 0 or v_fee > 100000000000 then
      raise exception 'enter the monthly hostel fee (zero or more)' using errcode = '22023';
    end if;
  end if;
  if length(coalesce(p_values ->> 'note', '')) > 300 then
    raise exception 'the note is at most 300 characters' using errcode = '22023';
  end if;
  if p_values ? 'name' and exists (select 1 from public.hostels where school_id = v_school and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'a hostel with this name already exists' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.hostels (school_id, name, hostel_type, monthly_fee_paisa, note, created_by, updated_by)
    values (v_school, btrim(p_values ->> 'name'), p_values ->> 'hostel_type', v_fee,
      nullif(btrim(coalesce(p_values ->> 'note', '')), ''), p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'hostels', v_id::text, p_values, p_ip);
    return v_id;
  end if;
  update public.hostels set
    name = case when p_values ? 'name' then btrim(p_values ->> 'name') else name end,
    hostel_type = case when p_values ? 'hostel_type' then p_values ->> 'hostel_type' else hostel_type end,
    monthly_fee_paisa = coalesce(v_fee, monthly_fee_paisa),
    note = case when p_values ? 'note' then nullif(btrim(coalesce(p_values ->> 'note', '')), '') else note end,
    updated_by = p_actor
  where id = v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'hostels', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_before) -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

-- Adds beds numbered 1, 2, 3 … until the room has p_count active beds (never removes any).
create or replace function public.hostel_room_fill_beds(p_school uuid, p_actor uuid, p_room uuid, p_count integer)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room public.hostel_rooms;
  v_have integer;
  v_n integer := 0;
  v_no integer := 0;
begin
  select * into v_room from public.hostel_rooms where id = p_room;
  v_have := (select count(*) from public.hostel_beds where room_id = p_room and deleted_at is null and is_active);
  while v_have < p_count loop
    v_no := v_no + 1;
    if not exists (select 1 from public.hostel_beds where room_id = p_room and deleted_at is null
                   and lower(btrim(bed_no)) = v_no::text) then
      insert into public.hostel_beds (school_id, hostel_id, room_id, bed_no, sort_no, created_by, updated_by)
      values (p_school, v_room.hostel_id, p_room, v_no::text, least(v_no, 999), p_actor, p_actor);
      v_have := v_have + 1;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end;
$$;

-- A new room gets `capacity` beds; a raised capacity adds the missing beds.
create or replace function public.hostel_room_save(
  p_actor uuid, p_id uuid, p_hostel uuid, p_values jsonb, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_allowed constant text[] := array['room_no', 'floor', 'capacity', 'room_type', 'fee_paisa'];
  v_key text;
  v_before public.hostel_rooms;
  v_hostel uuid := p_hostel;
  v_id uuid := p_id;
  v_cap integer;
  v_floor integer;
  v_fee bigint;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown room field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is not null then
    select * into v_before from public.hostel_rooms where id = v_id and school_id = v_school and deleted_at is null for update;
    if v_before.id is null then
      raise exception 'room not found' using errcode = 'P0002';
    end if;
    v_hostel := v_before.hostel_id;
  elsif not exists (select 1 from public.hostels where id = v_hostel and school_id = v_school and deleted_at is null) then
    raise exception 'hostel not found' using errcode = 'P0002';
  end if;
  if (v_id is null or p_values ? 'room_no') and length(btrim(coalesce(p_values ->> 'room_no', ''))) not between 1 and 20 then
    raise exception 'the room number is required (at most 20 characters)' using errcode = '22023';
  end if;
  if v_id is null or p_values ? 'capacity' then
    v_cap := nullif(p_values ->> 'capacity', '')::integer;
    if v_cap is null or v_cap < 1 or v_cap > 100 then
      raise exception 'the capacity is from 1 to 100 students' using errcode = '22023';
    end if;
  end if;
  if p_values ? 'floor' then
    v_floor := coalesce(nullif(p_values ->> 'floor', '')::integer, 0);
    if v_floor < -5 or v_floor > 50 then
      raise exception 'the floor is from -5 to 50 (0 = ground)' using errcode = '22023';
    end if;
  end if;
  if p_values ? 'fee_paisa' and nullif(p_values ->> 'fee_paisa', '') is not null then
    v_fee := (p_values ->> 'fee_paisa')::bigint;
    if v_fee < 0 or v_fee > 100000000000 then
      raise exception 'the room fee is zero or more (leave it empty to use the hostel fee)' using errcode = '22023';
    end if;
  end if;
  if length(coalesce(p_values ->> 'room_type', '')) > 50 then
    raise exception 'the room type is at most 50 characters' using errcode = '22023';
  end if;
  if p_values ? 'room_no' and exists (select 1 from public.hostel_rooms where hostel_id = v_hostel and deleted_at is null
             and lower(btrim(room_no)) = lower(btrim(p_values ->> 'room_no')) and id is distinct from v_id) then
    raise exception 'this hostel already has a room with this number' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.hostel_rooms (school_id, hostel_id, room_no, floor, capacity, room_type, fee_paisa, created_by, updated_by)
    values (v_school, v_hostel, btrim(p_values ->> 'room_no'), coalesce(v_floor, 0), v_cap,
      nullif(btrim(coalesce(p_values ->> 'room_type', '')), ''), v_fee, p_actor, p_actor)
    returning id into v_id;
    perform public.hostel_room_fill_beds(v_school, p_actor, v_id, v_cap);
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'hostel_rooms', v_id::text, p_values || jsonb_build_object('hostel_id', v_hostel), p_ip);
    return v_id;
  end if;
  update public.hostel_rooms set
    room_no = case when p_values ? 'room_no' then btrim(p_values ->> 'room_no') else room_no end,
    floor = coalesce(v_floor, floor),
    capacity = coalesce(v_cap, capacity),
    room_type = case when p_values ? 'room_type' then nullif(btrim(coalesce(p_values ->> 'room_type', '')), '') else room_type end,
    fee_paisa = case when p_values ? 'fee_paisa' then v_fee else fee_paisa end,
    updated_by = p_actor
  where id = v_id;
  if v_cap is not null and v_cap > v_before.capacity then
    perform public.hostel_room_fill_beds(v_school, p_actor, v_id, v_cap);
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'hostel_rooms', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_before) -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

-- One more bed in a room (e.g. an extra bed over the capacity: allowed, the lists warn).
create or replace function public.hostel_bed_add(p_actor uuid, p_room uuid, p_bed_no text, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_room public.hostel_rooms;
  v_no text := btrim(coalesce(p_bed_no, ''));
  v_id uuid;
begin
  select * into v_room from public.hostel_rooms where id = p_room and school_id = v_school and deleted_at is null for update;
  if v_room.id is null then
    raise exception 'room not found' using errcode = 'P0002';
  end if;
  if v_no = '' then
    v_no := (select coalesce(max(nullif(regexp_replace(bed_no, '\D', '', 'g'), '')::integer), 0) + 1
             from public.hostel_beds where room_id = p_room and deleted_at is null)::text;
  end if;
  if length(v_no) > 10 then
    raise exception 'the bed number is at most 10 characters' using errcode = '22023';
  end if;
  if exists (select 1 from public.hostel_beds where room_id = p_room and deleted_at is null and lower(btrim(bed_no)) = lower(v_no)) then
    raise exception 'this room already has a bed with this number' using errcode = '23505';
  end if;
  insert into public.hostel_beds (school_id, hostel_id, room_id, bed_no, sort_no, created_by, updated_by)
  values (v_school, v_room.hostel_id, p_room, v_no,
          least((select coalesce(max(sort_no), 0) + 1 from public.hostel_beds where room_id = p_room), 999), p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'hostel_beds', v_id::text,
          jsonb_build_object('room_id', p_room, 'bed_no', v_no), p_ip);
  return v_id;
end;
$$;

-- Archive / restore a hostel, room or bed. Archived: no new allocations; students already
-- there stay until moved or vacated. A bed with a student cannot be archived.
create or replace function public.hostel_set_active(
  p_actor uuid, p_kind text, p_id uuid, p_active boolean, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_table text;
  v_n integer;
begin
  v_table := case p_kind when 'hostel' then 'hostels' when 'room' then 'hostel_rooms' when 'bed' then 'hostel_beds' end;
  if v_table is null then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  if p_kind = 'bed' and not p_active
     and exists (select 1 from public.student_hostel where bed_id = p_id and status = 'active') then
    raise exception 'IN_USE: a student is on this bed; move or vacate the student first' using errcode = 'P0001';
  end if;
  execute format('update public.%I set is_active = $1, updated_by = $2 where id = $3 and school_id = $4 and deleted_at is null', v_table)
    using p_active, p_actor, p_id, v_school;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    raise exception '% not found', p_kind using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, case when p_active then 'restore' else 'archive' end, v_table, p_id::text,
          jsonb_build_object('is_active', p_active), p_ip);
end;
$$;

-- Delete (soft) only what was never used by any allocation; else IN_USE (archive it).
create or replace function public.hostel_delete(p_actor uuid, p_kind text, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_used boolean;
  v_found boolean;
begin
  if p_kind = 'hostel' then
    perform 1 from public.hostels where id = p_id and school_id = v_school and deleted_at is null for update;
    v_found := found;
    v_used := exists (select 1 from public.student_hostel where hostel_id = p_id);
  elsif p_kind = 'room' then
    perform 1 from public.hostel_rooms where id = p_id and school_id = v_school and deleted_at is null for update;
    v_found := found;
    v_used := exists (select 1 from public.student_hostel where room_id = p_id);
  elsif p_kind = 'bed' then
    perform 1 from public.hostel_beds where id = p_id and school_id = v_school and deleted_at is null for update;
    v_found := found;
    v_used := exists (select 1 from public.student_hostel where bed_id = p_id);
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  if not v_found then
    raise exception '% not found', p_kind using errcode = 'P0002';
  end if;
  if v_used then
    raise exception 'IN_USE: a student has used this %; archive it instead', p_kind using errcode = 'P0001';
  end if;
  if p_kind = 'hostel' then
    update public.hostel_beds set deleted_at = now(), updated_by = p_actor where hostel_id = p_id and deleted_at is null;
    update public.hostel_rooms set deleted_at = now(), updated_by = p_actor where hostel_id = p_id and deleted_at is null;
    update public.hostel_wardens set removed_at = now(), removed_by = p_actor where hostel_id = p_id and removed_at is null;
    update public.hostels set deleted_at = now(), updated_by = p_actor where id = p_id;
  elsif p_kind = 'room' then
    update public.hostel_beds set deleted_at = now(), updated_by = p_actor where room_id = p_id and deleted_at is null;
    update public.hostel_rooms set deleted_at = now(), updated_by = p_actor where id = p_id;
  else
    update public.hostel_beds set deleted_at = now(), updated_by = p_actor where id = p_id;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'delete',
          case p_kind when 'hostel' then 'hostels' when 'room' then 'hostel_rooms' else 'hostel_beds' end, p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Wardens (Owner, Manager)
-- ---------------------------------------------------------------------------
create or replace function public.hostel_warden_add(
  p_actor uuid, p_hostel uuid, p_employee uuid, p_user uuid, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_id uuid;
  v_login uuid;
begin
  if not exists (select 1 from public.hostels where id = p_hostel and school_id = v_school and deleted_at is null) then
    raise exception 'hostel not found' using errcode = 'P0002';
  end if;
  if (p_employee is null) = (p_user is null) then
    raise exception 'choose one employee or one user' using errcode = '22023';
  end if;
  if p_employee is not null then
    if not exists (select 1 from public.employees where id = p_employee and school_id = v_school and deleted_at is null) then
      raise exception 'employee not found' using errcode = 'P0002';
    end if;
    if exists (select 1 from public.hostel_wardens where hostel_id = p_hostel and employee_id = p_employee and removed_at is null) then
      raise exception 'this employee is already a warden of this hostel' using errcode = '23505';
    end if;
    select user_id into v_login from public.profiles where employee_id = p_employee and school_id = v_school;
  else
    if not exists (select 1 from public.profiles where user_id = p_user and school_id = v_school) then
      raise exception 'user not found' using errcode = 'P0002';
    end if;
    if exists (select 1 from public.hostel_wardens where hostel_id = p_hostel and user_id = p_user and removed_at is null) then
      raise exception 'this user is already a warden of this hostel' using errcode = '23505';
    end if;
    v_login := p_user;
  end if;
  insert into public.hostel_wardens (school_id, hostel_id, employee_id, user_id, assigned_by)
  values (v_school, p_hostel, p_employee, p_user, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'hostel_wardens', v_id::text,
          jsonb_build_object('hostel_id', p_hostel, 'employee_id', p_employee, 'user_id', p_user), p_ip);
  return jsonb_build_object('id', v_id, 'has_login', v_login is not null);
end;
$$;

create or replace function public.hostel_warden_remove(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  update public.hostel_wardens set removed_at = now(), removed_by = p_actor
  where id = p_id and school_id = v_school and removed_at is null;
  if not found then
    raise exception 'warden not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'remove', 'hostel_wardens', p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Allocation, move, vacate (Owner, Manager) and the fee plan line
-- ---------------------------------------------------------------------------
-- Ends the active allocation and its fee line. p_last_month_end = the last day the fee
-- line may bill (never before the last month already billed); null = after the last month
-- billed (a student leaving). A line that never billed and ends before it starts is removed.
create or replace function public.hostel_end_core(
  p_school uuid, p_actor uuid, p_student uuid, p_end_date date, p_reason text, p_action text,
  p_fee_through date, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old public.student_hostel;
  v_line public.student_fee_plan_lines;
  v_next date;
  v_to date;
  v_end_y integer;
  v_end_m smallint;
  v_removed boolean := false;
begin
  select * into v_old from public.student_hostel
  where student_id = p_student and school_id = p_school and status = 'active' for update;
  if v_old.id is null then
    raise exception 'this student has no hostel bed' using errcode = 'P0002';
  end if;
  if p_end_date < v_old.start_date - 1 then
    raise exception 'the vacate date is before the student moved in (%)', v_old.start_date using errcode = '22023';
  end if;
  update public.student_hostel set status = 'ended', end_date = p_end_date, end_reason = p_reason,
    ended_at = now(), ended_by = p_actor
  where id = v_old.id;
  select * into v_line from public.student_fee_plan_lines where id = v_old.plan_line_id and deleted_at is null for update;
  if v_line.id is not null and p_reason <> 'moved' then
    v_next := public.fee_line_next_unbilled(p_school, p_student, v_line.id);
    v_to := greatest(coalesce(p_fee_through, v_next - 1), v_next - 1);
    if v_line.valid_from is not null and v_to < v_line.valid_from then
      update public.student_fee_plan_lines set deleted_at = now(), updated_by = p_actor where id = v_line.id;
      v_to := null;
      v_removed := true;
    else
      update public.student_fee_plan_lines set valid_to = v_to, updated_by = p_actor where id = v_line.id;
    end if;
  end if;
  if p_reason <> 'moved' then
    update public.students set residence_type = 'day_scholar', updated_by = p_actor
    where id = p_student and residence_type is distinct from 'day_scholar';
  end if;
  if v_to is not null then
    select m.bs_year, m.bs_month into v_end_y, v_end_m from public.bs_month_of(v_to) m;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (p_school, p_actor, p_action, 'student_hostel', p_student::text,
          jsonb_build_object('bed_id', v_old.bed_id, 'start_date', v_old.start_date),
          jsonb_build_object('end_date', p_end_date, 'reason', p_reason,
            'fee_last_month', case when v_to is null then null else v_end_y || '-' || v_end_m end), p_ip);
  return jsonb_build_object('id', v_old.id, 'end_date', p_end_date,
    'fee_last_bs_year', v_end_y, 'fee_last_bs_month', v_end_m, 'fee_line_removed', v_removed);
end;
$$;

-- Allocate a bed, or move to another bed. New stay: the fee line starts with the chosen BS
-- month. Move: the old stay ends the day before; when the fee differs the line takes the new
-- fee from the first month not yet billed (fee_moved in the answer), else it runs on.
-- A boys / girls hostel and a student of the other gender: GENDER_MISMATCH unless
-- p_confirm_gender. A bed holds one active student (BED_TAKEN, also under a race).
create or replace function public.hostel_allocate(
  p_actor uuid, p_student uuid, p_bed uuid, p_start_date date, p_fee_bs_year smallint, p_fee_bs_month smallint,
  p_confirm_gender boolean default false, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_student public.students;
  v_bed public.hostel_beds;
  v_room public.hostel_rooms;
  v_hostel public.hostels;
  v_old public.student_hostel;
  v_fee bigint;
  v_head uuid;
  v_line public.student_fee_plan_lines;
  v_line_id uuid;
  v_reason text;
  v_fee_start date;
  v_fee_y smallint := p_fee_bs_year;
  v_fee_m smallint := p_fee_bs_month;
  v_fee_moved boolean := false;
  v_id uuid;
  v_occ integer;
  v_gender_warn boolean;
begin
  if p_start_date is null then
    raise exception 'choose the date the student moves in' using errcode = '22023';
  end if;
  select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null for update;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_student.status <> 'active' then
    raise exception 'only an active student can be given a hostel bed' using errcode = '22023';
  end if;
  select * into v_bed from public.hostel_beds where id = p_bed and school_id = v_school and deleted_at is null for update;
  if v_bed.id is null then
    raise exception 'bed not found' using errcode = 'P0002';
  end if;
  select * into v_room from public.hostel_rooms where id = v_bed.room_id;
  select * into v_hostel from public.hostels where id = v_bed.hostel_id;
  if not v_bed.is_active or not v_room.is_active or v_room.deleted_at is not null
     or not v_hostel.is_active or v_hostel.deleted_at is not null then
    raise exception 'this hostel, room or bed is archived; choose an active bed' using errcode = '22023';
  end if;
  select * into v_old from public.student_hostel where student_id = p_student and status = 'active' for update;
  if v_old.id is not null and v_old.bed_id = p_bed then
    return jsonb_build_object('id', v_old.id, 'unchanged', true);
  end if;
  if exists (select 1 from public.student_hostel where bed_id = p_bed and status = 'active') then
    raise exception 'BED_TAKEN: another student is on this bed; choose a free bed' using errcode = 'P0001';
  end if;
  v_gender_warn := (v_hostel.hostel_type = 'boys' and v_student.gender in ('female', 'other'))
                or (v_hostel.hostel_type = 'girls' and v_student.gender in ('male', 'other'));
  if v_gender_warn and not coalesce(p_confirm_gender, false) then
    raise exception 'GENDER_MISMATCH: % is a % hostel and the student is recorded as %; confirm to allocate anyway',
      v_hostel.name, v_hostel.hostel_type, v_student.gender using errcode = 'P0001';
  end if;
  v_fee := public.hostel_room_fee(v_room.id);
  v_head := public.hostel_fee_head(v_school, p_actor);
  v_reason := 'Hostel: ' || v_hostel.name || ' · Room ' || v_room.room_no || ' · Bed ' || v_bed.bed_no;

  if v_old.id is not null then
    -- Move: the old stay ends the day before the new one.
    if p_start_date < v_old.start_date then
      raise exception 'the move date is before the current stay started (%)', v_old.start_date using errcode = '22023';
    end if;
    perform public.hostel_end_core(v_school, p_actor, p_student, p_start_date - 1, 'moved', 'move', null, p_ip);
    select * into v_line from public.student_fee_plan_lines where id = v_old.plan_line_id and deleted_at is null for update;
    if v_line.id is not null and v_line.fee_head_id = v_head then
      v_line_id := v_line.id;
      if v_line.amount_paisa = v_fee then
        update public.student_fee_plan_lines set reason = v_reason, updated_by = p_actor where id = v_line.id;
        v_fee_y := v_old.fee_from_bs_year;
        v_fee_m := v_old.fee_from_bs_month;
      else
        v_fee_start := public.fee_line_next_unbilled(v_school, p_student, v_line.id);
        update public.student_fee_plan_lines set amount_paisa = v_fee, reason = v_reason,
          valid_from = v_fee_start, valid_to = null, updated_by = p_actor
        where id = v_line.id;
        select m.bs_year::smallint, m.bs_month into v_fee_y, v_fee_m from public.bs_month_of(v_fee_start) m;
        v_fee_moved := true;
      end if;
    end if;
  end if;

  if v_line_id is null then
    select start_date into v_fee_start from public.bs_month_bounds(p_fee_bs_year, p_fee_bs_month);
    if v_fee_start is null then
      raise exception 'choose the hostel fee start month (BS)' using errcode = '22023';
    end if;
    select * into v_line from public.student_fee_plan_lines
    where student_id = p_student and fee_head_id = v_head and bs_month is null and deleted_at is null for update;
    if v_line.id is null then
      insert into public.student_fee_plan_lines (school_id, student_id, fee_head_id, bs_month, amount_paisa, reason,
        valid_from, valid_to, created_by, updated_by)
      values (v_school, p_student, v_head, null, v_fee, v_reason, v_fee_start, null, p_actor, p_actor)
      returning id into v_line_id;
    else
      -- An earlier stay's line: months it already billed stay billed (one due per month).
      update public.student_fee_plan_lines set amount_paisa = v_fee, reason = v_reason,
        valid_from = v_fee_start, valid_to = null, updated_by = p_actor
      where id = v_line.id;
      v_line_id := v_line.id;
    end if;
  end if;

  begin
    insert into public.student_hostel (school_id, student_id, hostel_id, room_id, bed_id, start_date,
      fee_from_bs_year, fee_from_bs_month, fee_paisa, plan_line_id, created_by)
    values (v_school, p_student, v_hostel.id, v_room.id, v_bed.id, p_start_date, v_fee_y, v_fee_m, v_fee, v_line_id, p_actor)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'BED_TAKEN: another student was just given this bed; choose a free bed' using errcode = 'P0001';
  end;
  update public.students set residence_type = 'hostel', updated_by = p_actor
  where id = p_student and residence_type is distinct from 'hostel';
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when v_old.id is null then 'allocate' else 'move' end, 'student_hostel', p_student::text,
          case when v_old.id is null then null else jsonb_build_object('bed_id', v_old.bed_id, 'fee_paisa', v_old.fee_paisa) end,
          jsonb_build_object('hostel', v_hostel.name, 'room', v_room.room_no, 'bed', v_bed.bed_no, 'bed_id', v_bed.id,
            'start_date', p_start_date, 'fee_from', v_fee_y || '-' || v_fee_m, 'fee_paisa', v_fee,
            'plan_line_id', v_line_id, 'gender_confirmed', v_gender_warn), p_ip);
  v_occ := public.hostel_room_occupied(v_room.id);
  return jsonb_build_object('id', v_id, 'unchanged', false, 'moved', v_old.id is not null,
    'fee_paisa', v_fee, 'fee_from_bs_year', v_fee_y, 'fee_from_bs_month', v_fee_m, 'fee_moved', v_fee_moved,
    'room_students', v_occ, 'capacity', v_room.capacity, 'over_capacity', v_occ > v_room.capacity,
    'gender_warning', v_gender_warn);
end;
$$;

-- Vacate on a date: the fee line bills through the vacate month (never less than what is
-- already billed); the student becomes a day scholar.
create or replace function public.hostel_vacate(p_actor uuid, p_student uuid, p_end_date date, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  if p_end_date is null then
    raise exception 'choose the vacate date (the last night in the hostel)' using errcode = '22023';
  end if;
  return public.hostel_end_core(v_school, p_actor, p_student, p_end_date, 'vacated', 'vacate',
    (select m.end_date from public.bs_month_of(p_end_date) m), p_ip);
end;
$$;

-- A student who leaves (left, TC, passed out) is vacated on the status date (today if
-- none); the fee line ends after the last month billed (never billed: removed). Like
-- transport (D-127). Re-admission does not give the bed back.
create or replace function public.students_vacate_hostel_on_leave()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_a public.student_hostel;
  v_date date;
begin
  select * into v_a from public.student_hostel where student_id = new.id and status = 'active';
  if v_a.id is null then
    return new;
  end if;
  v_date := greatest(coalesce(new.status_date, public.kathmandu_today()), v_a.start_date - 1);
  perform public.hostel_end_core(new.school_id, coalesce(new.updated_by, auth.uid()), new.id, v_date,
    'left', 'vacate_on_leave', null, null);
  return new;
end;
$$;

create trigger students_vacate_hostel_on_leave after update of status on public.students
  for each row when (old.status = 'active' and new.status <> 'active')
  execute function public.students_vacate_hostel_on_leave();

-- ---------------------------------------------------------------------------
-- Reads (authenticated; school and role / warden checked inside)
-- ---------------------------------------------------------------------------
create or replace function public.hostel_assert_reader()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not (public.is_office() or exists (select 1 from public.my_warden_hostels())) then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

create or replace function public.list_hostels(
  p_q text default null, p_include_archived boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_assert_reader();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  return (
    with f as (
      select h.* from public.hostels h
      where h.school_id = v_school and h.deleted_at is null and public.hostel_readable(h.id)
        and (p_include_archived or h.is_active)
        and (v_q is null or h.name ilike '%' || v_q || '%'))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.name, x.id) from (
        select f.id, f.name, f.hostel_type, f.note, f.is_active,
          case when public.is_office() then f.monthly_fee_paisa end as monthly_fee_paisa,
          (select count(*) from public.hostel_rooms r where r.hostel_id = f.id and r.deleted_at is null and r.is_active) as rooms_count,
          (select coalesce(sum(r.capacity), 0) from public.hostel_rooms r where r.hostel_id = f.id and r.deleted_at is null and r.is_active) as capacity,
          (select count(*) from public.hostel_beds b join public.hostel_rooms r on r.id = b.room_id
           where b.hostel_id = f.id and b.deleted_at is null and b.is_active and r.is_active and r.deleted_at is null) as beds_count,
          (select count(*) from public.student_hostel a where a.hostel_id = f.id and a.status = 'active') as students_count,
          (select coalesce(jsonb_agg(jsonb_build_object('id', w.id,
             'name', coalesce(e.full_name, p.full_name), 'has_login', coalesce(w.user_id, pe.user_id) is not null)
             order by coalesce(e.full_name, p.full_name)), '[]'::jsonb)
           from public.hostel_wardens w
           left join public.employees e on e.id = w.employee_id
           left join public.profiles pe on pe.employee_id = w.employee_id and pe.school_id = w.school_id
           left join public.profiles p on p.user_id = w.user_id
           where w.hostel_id = f.id and w.removed_at is null and public.is_office()) as wardens
        from f order by f.name, f.id limit v_limit offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)));
end;
$$;

create or replace function public.hostel_rooms_list(
  p_hostel uuid, p_include_archived boolean default true, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_assert_reader();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
begin
  if not exists (select 1 from public.hostels where id = p_hostel and school_id = v_school and deleted_at is null)
     or not public.hostel_readable(p_hostel) then
    return null;
  end if;
  return (
    with f as (
      select r.* from public.hostel_rooms r
      where r.hostel_id = p_hostel and r.deleted_at is null and (p_include_archived or r.is_active))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.floor, x.room_no, x.id) from (
        select f.id, f.room_no, f.floor, f.capacity, f.room_type, f.is_active,
          case when public.is_office() then f.fee_paisa end as fee_paisa,
          case when public.is_office() then public.hostel_room_fee(f.id) end as effective_fee_paisa,
          (select count(*) from public.hostel_beds b where b.room_id = f.id and b.deleted_at is null and b.is_active) as beds_count,
          public.hostel_room_occupied(f.id) as students_count
        from f order by f.floor, f.room_no, f.id limit v_limit offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)));
end;
$$;

create or replace function public.hostel_beds_list(p_room uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_assert_reader();
  v_room public.hostel_rooms;
begin
  select * into v_room from public.hostel_rooms where id = p_room and school_id = v_school and deleted_at is null;
  if v_room.id is null or not public.hostel_readable(v_room.hostel_id) then
    return null;
  end if;
  return jsonb_build_object('rows', coalesce((select jsonb_agg(jsonb_build_object(
      'id', b.id, 'bed_no', b.bed_no, 'is_active', b.is_active,
      'student_id', s.id, 'student_name', s.full_name, 'student_no', s.student_no, 'since', a.start_date,
      'ever_used', exists (select 1 from public.student_hostel u where u.bed_id = b.id))
      order by b.sort_no, b.bed_no)
    from public.hostel_beds b
    left join public.student_hostel a on a.bed_id = b.id and a.status = 'active'
    left join public.students s on s.id = a.student_id
    where b.room_id = p_room and b.deleted_at is null), '[]'::jsonb));
end;
$$;

-- Occupancy: one row per bed (hostel, floor, room, bed, student) with filters; or only
-- vacant beds (the allocation picker). Wardens get their own hostels and no fee.
create or replace function public.hostel_occupancy(
  p_hostel uuid default null, p_floor smallint default null, p_vacant_only boolean default false,
  p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_assert_reader();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_office boolean := public.is_office();
begin
  return (
    with f as (
      select h.id as hostel_id, h.name as hostel_name, h.hostel_type, r.id as room_id, r.room_no, r.floor, r.capacity,
        r.room_type, b.id as bed_id, b.bed_no, b.sort_no, a.id as allocation_id, a.start_date, a.fee_paisa,
        s.id as student_id, s.full_name as student_name, s.student_no, s.gender, c.name as class_name, x.name as section_name
      from public.hostel_beds b
      join public.hostel_rooms r on r.id = b.room_id and r.deleted_at is null and r.is_active
      join public.hostels h on h.id = b.hostel_id and h.deleted_at is null and h.is_active
      left join public.student_hostel a on a.bed_id = b.id and a.status = 'active'
      left join public.students s on s.id = a.student_id
      left join public.classes c on c.id = s.class_id
      left join public.sections x on x.id = s.section_id
      where b.school_id = v_school and b.deleted_at is null and b.is_active and public.hostel_readable(h.id)
        and (p_hostel is null or h.id = p_hostel)
        and (p_floor is null or r.floor = p_floor)
        and (not coalesce(p_vacant_only, false) or a.id is null)
        and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%'
             or r.room_no ilike v_q || '%'))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'occupied', (select count(*) from f where allocation_id is not null),
      'vacant', (select count(*) from f where allocation_id is null),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.hostel_name, y.floor, y.room_no, y.sort_no, y.bed_no) from (
        select f.hostel_id, f.hostel_name, f.hostel_type, f.room_id, f.room_no, f.floor, f.capacity, f.room_type,
          f.bed_id, f.bed_no, f.sort_no, f.student_id, f.student_name, f.student_no, f.gender, f.class_name,
          f.section_name, f.start_date,
          case when v_office then f.fee_paisa end as fee_paisa,
          public.hostel_room_occupied(f.room_id) as room_students
        from f order by f.hostel_name, f.floor, f.room_no, f.sort_no, f.bed_no, f.bed_id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- A student's current bed and history (office, or the warden of the hostel concerned).
create or replace function public.student_hostel_detail(p_student uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_assert_reader();
  v_s public.students;
begin
  select * into v_s from public.students where id = p_student and school_id = v_school and deleted_at is null;
  if v_s.id is null then
    return null;
  end if;
  if not public.is_office() and not exists (select 1 from public.student_hostel a
       where a.student_id = p_student and a.status = 'active' and a.hostel_id in (select public.my_warden_hostels())) then
    return null;
  end if;
  return jsonb_build_object(
    'student', jsonb_build_object('id', v_s.id, 'full_name', v_s.full_name, 'student_no', v_s.student_no,
      'gender', v_s.gender, 'residence_type', v_s.residence_type, 'status', v_s.status),
    'history', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'status', a.status, 'hostel_id', a.hostel_id, 'hostel_name', h.name, 'room_no', r.room_no,
        'floor', r.floor, 'bed_no', b.bed_no, 'start_date', a.start_date, 'end_date', a.end_date,
        'end_reason', a.end_reason, 'fee_from_bs_year', a.fee_from_bs_year, 'fee_from_bs_month', a.fee_from_bs_month,
        'fee_paisa', case when public.is_office() then a.fee_paisa end)
        order by a.start_date desc, a.created_at desc)
      from (select * from public.student_hostel z where z.student_id = p_student
            and (public.is_office() or z.hostel_id in (select public.my_warden_hostels()))
            order by z.start_date desc, z.created_at desc limit 50) a
      join public.hostels h on h.id = a.hostel_id
      join public.hostel_rooms r on r.id = a.room_id
      join public.hostel_beds b on b.id = a.bed_id), '[]'::jsonb));
end;
$$;

-- Hostels the signed-in user may open as a warden (empty for everyone else).
create or replace function public.my_hostels()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'name', h.name) order by h.name), '[]'::jsonb)
  from public.hostels h where h.id in (select public.my_warden_hostels()) and h.school_id = public.auth_school_id();
$$;

-- get_me(): also says whether the user is a warden (menu and page guard; the database still
-- checks every read). Same body as T1.5 plus 'isWarden'.
create or replace function public.get_me()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with today as (select public.kathmandu_today() as d)
  select jsonb_build_object(
    'userId', p.user_id,
    'username', p.username,
    'fullName', p.full_name,
    'email', p.email,
    'mustChangePassword', p.must_change_password,
    'roles', coalesce((
      select jsonb_agg(r.role order by r.role)
      from public.user_roles r
      where r.user_id = p.user_id and r.school_id = p.school_id), '[]'::jsonb),
    'school', jsonb_build_object('id', s.id, 'name', s.name),
    'currentFiscalYear', (
      select jsonb_build_object('id', f.id, 'label', f.label_bs, 'status', f.status,
                                'startDate', f.start_date, 'endDate', f.end_date)
      from public.fiscal_years f, today
      where f.school_id = p.school_id and today.d between f.start_date and f.end_date
      order by f.start_date desc limit 1),
    'currentAcademicYear', (
      select jsonb_build_object('id', a.id, 'label', a.label_bs, 'status', a.status,
                                'startDate', a.start_date, 'endDate', a.end_date)
      from public.academic_years a, today
      where a.school_id = p.school_id and today.d between a.start_date and a.end_date
      order by a.start_date desc limit 1),
    'settings', public.effective_settings(p.school_id, (select d from today)),
    'isWarden', exists (select 1 from public.warden_hostels_of(p.user_id))
  )
  from public.profiles p
  join public.schools s on s.id = p.school_id
  where p.user_id = auth.uid() and p.status = 'active';
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first, then only the roles that may call.
-- ---------------------------------------------------------------------------
revoke execute on function public.warden_hostels_of(uuid) from public, anon, authenticated;
revoke execute on function public.my_warden_hostels() from public, anon;
revoke execute on function public.hostel_readable(uuid) from public, anon;
revoke execute on function public.hostel_fee_head(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.hostel_room_fee(uuid) from public, anon, authenticated;
revoke execute on function public.fee_line_next_unbilled(uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.hostel_room_occupied(uuid) from public, anon, authenticated;
revoke execute on function public.hostel_room_fill_beds(uuid, uuid, uuid, integer) from public, anon, authenticated;
revoke execute on function public.hostel_end_core(uuid, uuid, uuid, date, text, text, date, text) from public, anon, authenticated;
revoke execute on function public.students_vacate_hostel_on_leave() from public, anon, authenticated;
revoke execute on function public.hostel_assert_reader() from public, anon, authenticated;
revoke execute on function public.hostel_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.hostel_room_save(uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.hostel_bed_add(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.hostel_set_active(uuid, text, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.hostel_delete(uuid, text, uuid, text) from public, anon, authenticated;
revoke execute on function public.hostel_warden_add(uuid, uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.hostel_warden_remove(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.hostel_allocate(uuid, uuid, uuid, date, smallint, smallint, boolean, text) from public, anon, authenticated;
revoke execute on function public.hostel_vacate(uuid, uuid, date, text) from public, anon, authenticated;
revoke execute on function public.list_hostels(text, boolean, integer, integer) from public, anon;
revoke execute on function public.hostel_rooms_list(uuid, boolean, integer, integer) from public, anon;
revoke execute on function public.hostel_beds_list(uuid) from public, anon;
revoke execute on function public.hostel_occupancy(uuid, smallint, boolean, text, integer, integer) from public, anon;
revoke execute on function public.student_hostel_detail(uuid) from public, anon;
revoke execute on function public.my_hostels() from public, anon;
revoke execute on function public.get_me() from public, anon;

-- RLS helpers (the policies call them as the signed-in user).
grant execute on function public.my_warden_hostels() to authenticated;
grant execute on function public.hostel_readable(uuid) to authenticated;
grant execute on function public.hostel_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.hostel_room_save(uuid, uuid, uuid, jsonb, text) to service_role;
grant execute on function public.hostel_bed_add(uuid, uuid, text, text) to service_role;
grant execute on function public.hostel_set_active(uuid, text, uuid, boolean, text) to service_role;
grant execute on function public.hostel_delete(uuid, text, uuid, text) to service_role;
grant execute on function public.hostel_warden_add(uuid, uuid, uuid, uuid, text) to service_role;
grant execute on function public.hostel_warden_remove(uuid, uuid, text) to service_role;
grant execute on function public.hostel_allocate(uuid, uuid, uuid, date, smallint, smallint, boolean, text) to service_role;
grant execute on function public.hostel_vacate(uuid, uuid, date, text) to service_role;
grant execute on function public.list_hostels(text, boolean, integer, integer) to authenticated;
grant execute on function public.hostel_rooms_list(uuid, boolean, integer, integer) to authenticated;
grant execute on function public.hostel_beds_list(uuid) to authenticated;
grant execute on function public.hostel_occupancy(uuid, smallint, boolean, text, integer, integer) to authenticated;
grant execute on function public.student_hostel_detail(uuid) to authenticated;
grant execute on function public.my_hostels() to authenticated;
grant execute on function public.get_me() to authenticated;
