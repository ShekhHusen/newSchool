-- T4.2 Transport (PRD FR-13, FR-86; D-050; FIELDS Masters §32-33, Admission; ARCHITECTURE
-- "transport_routes(vehicle_no, driver_name, driver_phone); route_stops(route_id, name,
-- ward, municipality, fee_paisa, sort_no)"; D-123).
-- - transport_routes: name, vehicle number, driver name and phone, seats (capacity).
-- - route_stops: ordered pickup points of a route, each with its monthly fee.
--   Owner and Manager write routes and stops; Owner, Manager, Accountant read.
-- - student_transport: one active assignment per student (route, stop, fee start BS
--   month), history kept when it changes or ends.
-- - Fee: assigning a stop writes the student's fee plan line on the school's Transport
--   fee head (every month, amount = stop fee, valid from the start month), so the
--   next dues run bills it through fee_plan_for(). The amount can still be changed on
--   Student Fee Plans. Ending transport closes the line after the last month.
-- - Capacity: never blocks; the assignment answers how many students the route has
--   and whether it is over its seats, and the route list flags it.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.transport_routes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  vehicle_no text check (vehicle_no is null or length(vehicle_no) <= 30),
  driver_name text check (driver_name is null or length(driver_name) <= 100),
  driver_phone text check (driver_phone is null or length(driver_phone) <= 20),
  capacity smallint check (capacity is null or capacity between 1 and 500),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index transport_routes_school_name_key on public.transport_routes (school_id, lower(btrim(name)))
  where deleted_at is null;
create index transport_routes_created_by_idx on public.transport_routes (created_by);
create index transport_routes_updated_by_idx on public.transport_routes (updated_by);
create trigger transport_routes_set_updated_at before update on public.transport_routes
  for each row execute function public.set_updated_at();

create table public.route_stops (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  route_id uuid not null references public.transport_routes (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  ward text check (ward is null or length(ward) <= 30),
  municipality text check (municipality is null or length(municipality) <= 100),
  fee_paisa bigint not null check (fee_paisa between 0 and 100000000000),
  sort_no smallint not null default 0 check (sort_no between 0 and 999),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index route_stops_route_name_key on public.route_stops (route_id, lower(btrim(name)))
  where deleted_at is null;
create index route_stops_route_idx on public.route_stops (route_id, sort_no);
create index route_stops_school_idx on public.route_stops (school_id);
create index route_stops_created_by_idx on public.route_stops (created_by);
create index route_stops_updated_by_idx on public.route_stops (updated_by);
create trigger route_stops_set_updated_at before update on public.route_stops
  for each row execute function public.set_updated_at();

create table public.student_transport (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  route_id uuid not null references public.transport_routes (id),
  stop_id uuid not null references public.route_stops (id),
  start_bs_year smallint not null check (start_bs_year between 2000 and 2200),
  start_bs_month smallint not null check (start_bs_month between 1 and 12),
  end_bs_year smallint check (end_bs_year is null or end_bs_year between 2000 and 2200),
  end_bs_month smallint check (end_bs_month is null or end_bs_month between 1 and 12),
  fee_paisa bigint not null check (fee_paisa >= 0),
  plan_line_id uuid references public.student_fee_plan_lines (id),
  status text not null default 'active' check (status in ('active', 'ended')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  ended_at timestamptz,
  ended_by uuid references auth.users (id),
  constraint student_transport_end check ((status = 'ended') = (end_bs_year is not null and end_bs_month is not null))
);
create unique index student_transport_active_key on public.student_transport (student_id) where status = 'active';
create index student_transport_route_idx on public.student_transport (route_id, stop_id) where status = 'active';
create index student_transport_school_idx on public.student_transport (school_id);
create index student_transport_stop_idx on public.student_transport (stop_id);
create index student_transport_plan_idx on public.student_transport (plan_line_id);
create index student_transport_created_by_idx on public.student_transport (created_by);
create index student_transport_ended_by_idx on public.student_transport (ended_by);

alter table public.transport_routes enable row level security;
alter table public.route_stops enable row level security;
alter table public.student_transport enable row level security;
revoke all on public.transport_routes, public.route_stops, public.student_transport from public, anon, authenticated;
grant select on public.transport_routes, public.route_stops, public.student_transport to authenticated;
grant select, insert, update on public.transport_routes, public.route_stops, public.student_transport to service_role;
create policy transport_routes_select on public.transport_routes for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy route_stops_select on public.route_stops for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy student_transport_select on public.student_transport for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Active students on a route (optionally one stop).
create or replace function public.route_student_count(p_route uuid, p_stop uuid default null)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.student_transport t
  join public.students s on s.id = t.student_id and s.status = 'active' and s.deleted_at is null
  where t.route_id = p_route and t.status = 'active' and (p_stop is null or t.stop_id = p_stop);
$$;

-- The school's Transport fee head: the first active head of category transport, else a
-- new "Transport Fee" head (with its income account, like Money Setup does).
create or replace function public.transport_fee_head(p_school uuid, p_actor uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  select id into v_id from public.fee_heads
  where school_id = p_school and is_active and category = 'transport'
  order by display_order, created_at limit 1;
  if v_id is not null then
    return v_id;
  end if;
  insert into public.fee_heads (school_id, name, income_account_id, category, default_frequency,
    display_order, created_by, updated_by)
  values (p_school,
    case when exists (select 1 from public.fee_heads where school_id = p_school and lower(name) = 'transport fee')
         then 'Transport Fee (route)' else 'Transport Fee' end,
    public.add_child_account(p_school, p_actor, 'fee_income',
      case when exists (select 1 from public.fee_heads where school_id = p_school and lower(name) = 'transport fee')
           then 'Transport Fee (route)' else 'Transport Fee' end),
    'transport', 'monthly', 50, p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (p_school, p_actor, 'create', 'fee_heads', v_id::text,
          jsonb_build_object('name', 'Transport Fee', 'category', 'transport', 'by', 'transport'));
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Route and stop masters (Owner, Manager)
-- ---------------------------------------------------------------------------
create or replace function public.transport_route_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_allowed constant text[] := array['name', 'vehicle_no', 'driver_name', 'driver_phone', 'capacity'];
  v_key text;
  v_before jsonb;
  v_id uuid := p_id;
  v_cap integer;
  t text;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown route field %', v_key using errcode = '22023';
    end if;
  end loop;
  if (v_id is null or p_values ? 'name') and length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
    raise exception 'the route name is required' using errcode = '22023';
  end if;
  if nullif(btrim(coalesce(p_values ->> 'capacity', '')), '') is not null then
    v_cap := (p_values ->> 'capacity')::numeric::integer;
    if v_cap < 1 or v_cap > 500 then
      raise exception 'seats are from 1 to 500' using errcode = '22023';
    end if;
  end if;
  if p_values ? 'name' and exists (select 1 from public.transport_routes where school_id = v_school and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'a route with this name already exists' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.transport_routes (school_id, name, vehicle_no, driver_name, driver_phone, capacity, created_by, updated_by)
    values (v_school, btrim(p_values ->> 'name'), nullif(btrim(coalesce(p_values ->> 'vehicle_no', '')), ''),
      nullif(btrim(coalesce(p_values ->> 'driver_name', '')), ''), nullif(btrim(coalesce(p_values ->> 'driver_phone', '')), ''),
      v_cap, p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'transport_routes', v_id::text, p_values, p_ip);
    return v_id;
  end if;
  select to_jsonb(r) into v_before from public.transport_routes r
  where id = v_id and school_id = v_school and deleted_at is null for update;
  if v_before is null then
    raise exception 'route not found' using errcode = 'P0002';
  end if;
  foreach t in array v_allowed loop
    continue when not (p_values ? t);
    if t = 'capacity' then
      update public.transport_routes set capacity = v_cap, updated_by = p_actor where id = v_id;
    else
      execute format('update public.transport_routes set %I = $1, updated_by = $2 where id = $3', t)
        using case when t = 'name' then btrim(p_values ->> t) else nullif(btrim(coalesce(p_values ->> t, '')), '') end,
              p_actor, v_id;
    end if;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'transport_routes', v_id::text,
          (select jsonb_object_agg(k, v_before -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

-- Archive / restore a route or a stop. An archived one takes no new students; students
-- already on it stay until their transport is changed or ended.
create or replace function public.transport_set_active(
  p_actor uuid, p_kind text, p_id uuid, p_active boolean, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  if p_kind = 'route' then
    update public.transport_routes set is_active = p_active, updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
  elsif p_kind = 'stop' then
    update public.route_stops set is_active = p_active, updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
  else
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  if not found then
    raise exception '% not found', p_kind using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_active then 'restore' else 'archive' end,
          case when p_kind = 'route' then 'transport_routes' else 'route_stops' end, p_id::text,
          jsonb_build_object('is_active', not p_active), jsonb_build_object('is_active', p_active), p_ip);
end;
$$;

-- Delete (soft) a route or stop that no student ever used; otherwise IN_USE (archive).
create or replace function public.transport_delete(p_actor uuid, p_kind text, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  if p_kind not in ('route', 'stop') then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  if exists (select 1 from public.student_transport
             where (p_kind = 'route' and route_id = p_id) or (p_kind = 'stop' and stop_id = p_id)) then
    raise exception 'IN_USE: students have used this %; archive it instead', p_kind using errcode = 'P0001';
  end if;
  if p_kind = 'route' then
    update public.transport_routes set deleted_at = now(), updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
    if not found then
      raise exception 'route not found' using errcode = 'P0002';
    end if;
    update public.route_stops set deleted_at = now(), updated_by = p_actor
    where route_id = p_id and deleted_at is null;
  else
    update public.route_stops set deleted_at = now(), updated_by = p_actor
    where id = p_id and school_id = v_school and deleted_at is null;
    if not found then
      raise exception 'stop not found' using errcode = 'P0002';
    end if;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'delete', case when p_kind = 'route' then 'transport_routes' else 'route_stops' end,
          p_id::text, p_ip);
end;
$$;

-- Stop on a route: { name, ward?, municipality?, fee_paisa, sort_no? }. A new fee applies
-- to students assigned from now; students already on the stop keep their plan amount.
create or replace function public.route_stop_save(
  p_actor uuid, p_id uuid, p_route uuid, p_values jsonb, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_allowed constant text[] := array['name', 'ward', 'municipality', 'fee_paisa', 'sort_no'];
  v_key text;
  v_before public.route_stops;
  v_route uuid := p_route;
  v_id uuid := p_id;
  v_fee bigint;
  v_sort integer;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown stop field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is not null then
    select * into v_before from public.route_stops where id = v_id and school_id = v_school and deleted_at is null for update;
    if v_before.id is null then
      raise exception 'stop not found' using errcode = 'P0002';
    end if;
    v_route := v_before.route_id;
  elsif not exists (select 1 from public.transport_routes where id = v_route and school_id = v_school and deleted_at is null) then
    raise exception 'route not found' using errcode = 'P0002';
  end if;
  if (v_id is null or p_values ? 'name') and length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
    raise exception 'the stop name is required' using errcode = '22023';
  end if;
  if v_id is null or p_values ? 'fee_paisa' then
    v_fee := (p_values ->> 'fee_paisa')::bigint;
    if v_fee is null or v_fee < 0 or v_fee > 100000000000 then
      raise exception 'enter the monthly fee of the stop (zero or more)' using errcode = '22023';
    end if;
  end if;
  if p_values ? 'sort_no' then
    v_sort := coalesce(nullif(p_values ->> 'sort_no', '')::integer, 0);
    if v_sort < 0 or v_sort > 999 then
      raise exception 'the order is from 0 to 999' using errcode = '22023';
    end if;
  end if;
  if p_values ? 'name' and exists (select 1 from public.route_stops where route_id = v_route and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'this route already has a stop with this name' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.route_stops (school_id, route_id, name, ward, municipality, fee_paisa, sort_no, created_by, updated_by)
    values (v_school, v_route, btrim(p_values ->> 'name'), nullif(btrim(coalesce(p_values ->> 'ward', '')), ''),
      nullif(btrim(coalesce(p_values ->> 'municipality', '')), ''), v_fee,
      coalesce(v_sort, (select coalesce(max(sort_no), 0) + 1 from public.route_stops where route_id = v_route and deleted_at is null)),
      p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'route_stops', v_id::text, p_values || jsonb_build_object('route_id', v_route), p_ip);
    return v_id;
  end if;
  update public.route_stops set
    name = case when p_values ? 'name' then btrim(p_values ->> 'name') else name end,
    ward = case when p_values ? 'ward' then nullif(btrim(coalesce(p_values ->> 'ward', '')), '') else ward end,
    municipality = case when p_values ? 'municipality' then nullif(btrim(coalesce(p_values ->> 'municipality', '')), '') else municipality end,
    fee_paisa = coalesce(v_fee, fee_paisa),
    sort_no = coalesce(v_sort, sort_no),
    updated_by = p_actor
  where id = v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'route_stops', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_before) -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Student transport (Owner, Manager, Accountant)
-- ---------------------------------------------------------------------------
-- Assign (or change) a student's stop from a BS month. The fee plan line on the
-- Transport head gets the stop fee from that month (one line per student and head,
-- D-085: a change replaces the amount and start). Returns the seats picture.
create or replace function public.transport_assign(
  p_actor uuid, p_student uuid, p_stop uuid, p_start_bs_year smallint, p_start_bs_month smallint,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_student public.students;
  v_stop public.route_stops;
  v_route public.transport_routes;
  v_old public.student_transport;
  v_start date;
  v_head uuid;
  v_line uuid;
  v_id uuid;
  v_reason text;
  v_count integer;
  v_prev record;
begin
  select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null for update;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_student.status <> 'active' then
    raise exception 'only an active student can be given transport' using errcode = '22023';
  end if;
  select * into v_stop from public.route_stops where id = p_stop and school_id = v_school and deleted_at is null;
  if v_stop.id is null then
    raise exception 'stop not found' using errcode = 'P0002';
  end if;
  select * into v_route from public.transport_routes where id = v_stop.route_id;
  if not v_stop.is_active or not v_route.is_active or v_route.deleted_at is not null then
    raise exception 'this route or stop is archived; choose an active stop' using errcode = '22023';
  end if;
  select start_date into v_start from public.bs_month_bounds(p_start_bs_year, p_start_bs_month);
  if v_start is null then
    raise exception 'choose the fee start month (BS)' using errcode = '22023';
  end if;
  select * into v_old from public.student_transport where student_id = p_student and status = 'active' for update;
  if v_old.id is not null and v_old.stop_id = p_stop
     and v_old.start_bs_year = p_start_bs_year and v_old.start_bs_month = p_start_bs_month then
    v_count := public.route_student_count(v_route.id);
    return jsonb_build_object('id', v_old.id, 'fee_paisa', v_old.fee_paisa, 'unchanged', true,
      'route_students', v_count, 'capacity', v_route.capacity,
      'over_capacity', v_route.capacity is not null and v_count > v_route.capacity);
  end if;
  if v_old.id is not null then
    -- The old stop ends with the month before the new start (or the start itself).
    select b.bs_year, m.n as month into v_prev from public.bs_years b cross join generate_series(1, 12) m(n)
    cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
    where v_start - 1 between mb.start_date and mb.end_date;
    update public.student_transport set status = 'ended',
      end_bs_year = coalesce(v_prev.bs_year, p_start_bs_year), end_bs_month = coalesce(v_prev.month, p_start_bs_month),
      ended_at = now(), ended_by = p_actor
    where id = v_old.id;
  end if;

  v_head := public.transport_fee_head(v_school, p_actor);
  v_reason := 'Transport: ' || v_route.name || ' · ' || v_stop.name;
  select id into v_line from public.student_fee_plan_lines
  where student_id = p_student and fee_head_id = v_head and bs_month is null and deleted_at is null for update;
  if v_line is null then
    insert into public.student_fee_plan_lines (school_id, student_id, fee_head_id, bs_month, amount_paisa, reason,
      valid_from, valid_to, created_by, updated_by)
    values (v_school, p_student, v_head, null, v_stop.fee_paisa, v_reason, v_start, null, p_actor, p_actor)
    returning id into v_line;
  else
    update public.student_fee_plan_lines set amount_paisa = v_stop.fee_paisa, reason = v_reason,
      valid_from = v_start, valid_to = null, updated_by = p_actor
    where id = v_line;
  end if;
  insert into public.student_transport (school_id, student_id, route_id, stop_id, start_bs_year, start_bs_month,
    fee_paisa, plan_line_id, created_by)
  values (v_school, p_student, v_route.id, v_stop.id, p_start_bs_year, p_start_bs_month, v_stop.fee_paisa, v_line, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'assign', 'student_transport', p_student::text,
          case when v_old.id is null then null else jsonb_build_object('stop_id', v_old.stop_id,
            'start', v_old.start_bs_year || '-' || v_old.start_bs_month, 'fee_paisa', v_old.fee_paisa) end,
          jsonb_build_object('route', v_route.name, 'stop', v_stop.name, 'stop_id', v_stop.id,
            'start', p_start_bs_year || '-' || p_start_bs_month, 'fee_paisa', v_stop.fee_paisa, 'plan_line_id', v_line), p_ip);
  v_count := public.route_student_count(v_route.id);
  return jsonb_build_object('id', v_id, 'fee_paisa', v_stop.fee_paisa, 'unchanged', false,
    'route_students', v_count, 'capacity', v_route.capacity,
    'over_capacity', v_route.capacity is not null and v_count > v_route.capacity);
end;
$$;

-- End a student's transport after a BS month (the last month billed). The fee plan line
-- stops after that month; ended before it ever started, the line is removed.
create or replace function public.transport_end(
  p_actor uuid, p_student uuid, p_end_bs_year smallint, p_end_bs_month smallint, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_old public.student_transport;
  v_end date;
  v_start date;
begin
  select t.* into v_old from public.student_transport t
  where t.student_id = p_student and t.school_id = v_school and t.status = 'active' for update;
  if v_old.id is null then
    raise exception 'this student has no transport' using errcode = 'P0002';
  end if;
  select end_date into v_end from public.bs_month_bounds(p_end_bs_year, p_end_bs_month);
  if v_end is null then
    raise exception 'choose the last month of transport (BS)' using errcode = '22023';
  end if;
  select start_date into v_start from public.bs_month_bounds(v_old.start_bs_year, v_old.start_bs_month);
  update public.student_transport set status = 'ended', end_bs_year = p_end_bs_year, end_bs_month = p_end_bs_month,
    ended_at = now(), ended_by = p_actor
  where id = v_old.id;
  if v_end < v_start then
    update public.student_fee_plan_lines set deleted_at = now(), updated_by = p_actor
    where id = v_old.plan_line_id and deleted_at is null;
  else
    update public.student_fee_plan_lines set valid_to = v_end, updated_by = p_actor
    where id = v_old.plan_line_id and deleted_at is null;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'end', 'student_transport', p_student::text,
          jsonb_build_object('stop_id', v_old.stop_id, 'start', v_old.start_bs_year || '-' || v_old.start_bs_month),
          jsonb_build_object('last_month', p_end_bs_year || '-' || p_end_bs_month), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M/A)
-- ---------------------------------------------------------------------------
create or replace function public.list_transport_routes(
  p_q text default null, p_include_archived boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select r.* from public.transport_routes r
    where r.school_id = public.auth_school_id() and r.deleted_at is null and (p_include_archived or r.is_active)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(r.name) like '%' || lower(btrim(p_q)) || '%'
           or lower(coalesce(r.vehicle_no, '')) like '%' || lower(btrim(p_q)) || '%'
           or lower(coalesce(r.driver_name, '')) like '%' || lower(btrim(p_q)) || '%')),
  page as (
    select f.*,
      (select count(*) from public.route_stops s where s.route_id = f.id and s.deleted_at is null) as stops_count,
      public.route_student_count(f.id) as students_count,
      exists (select 1 from public.student_transport t where t.route_id = f.id) as used
    from f order by lower(f.name) offset greatest(coalesce(p_offset, 0), 0)
    limit least(greatest(coalesce(p_limit, 50), 1), 100))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'students_total', (select coalesce(sum(public.route_student_count(f.id)), 0) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id'
        || jsonb_build_object('over_capacity', x.capacity is not null and x.students_count > x.capacity,
                              'full', x.capacity is not null and x.students_count >= x.capacity)
        order by lower(x.name)) from page x), '[]'::jsonb)) end;
$$;

-- Stops of one route in order with the students at each (a route has at most a few
-- dozen stops; capped at 200).
create or replace function public.route_stops_list(p_route uuid, p_include_archived boolean default true)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() and exists (select 1 from public.transport_routes r
      where r.id = p_route and r.school_id = public.auth_school_id() and r.deleted_at is null) then
    coalesce((select jsonb_agg(to_jsonb(x) order by x.sort_no, lower(x.name)) from (
      select s.id, s.name, s.ward, s.municipality, s.fee_paisa, s.sort_no, s.is_active,
             public.route_student_count(p_route, s.id) as students_count,
             exists (select 1 from public.student_transport t where t.stop_id = s.id) as used
      from public.route_stops s
      where s.route_id = p_route and s.deleted_at is null and (p_include_archived or s.is_active)
      order by s.sort_no, lower(s.name) limit 200) x), '[]'::jsonb) end;
$$;

-- Pick list for the student form: active routes with their active stops and seats.
create or replace function public.transport_options()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'name', r.name, 'vehicle_no', r.vehicle_no, 'capacity', r.capacity,
      'students_count', public.route_student_count(r.id),
      'stops', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'fee_paisa', s.fee_paisa)
                 order by s.sort_no, lower(s.name))
               from public.route_stops s where s.route_id = r.id and s.deleted_at is null and s.is_active), '[]'::jsonb))
      order by lower(r.name))
    from (select * from public.transport_routes r
          where r.school_id = public.auth_school_id() and r.deleted_at is null and r.is_active
          order by lower(r.name) limit 200) r), '[]'::jsonb) end;
$$;

-- Students on a route (route list / driver's list): by stop order then class and name,
-- paged; optional one stop.
create or replace function public.route_students(
  p_route uuid, p_stop uuid default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with r as (select * from public.transport_routes
             where id = p_route and school_id = public.auth_school_id() and deleted_at is null),
  f as (
    select t.student_id, s.student_no, s.full_name, s.roll_no, c.name as class_name, c.display_order,
           x.name as section_name, st.name as stop_name, st.sort_no, t.stop_id, t.fee_paisa,
           t.start_bs_year, t.start_bs_month,
           (select g.phone from public.student_guardians g where g.student_id = s.id and g.deleted_at is null
            order by g.is_primary desc, g.created_at limit 1) as guardian_phone
    from public.student_transport t
    join r on r.id = t.route_id
    join public.students s on s.id = t.student_id and s.status = 'active' and s.deleted_at is null
    join public.classes c on c.id = s.class_id
    left join public.sections x on x.id = s.section_id
    join public.route_stops st on st.id = t.stop_id
    where t.status = 'active' and (p_stop is null or t.stop_id = p_stop))
  select case when public.is_office() and exists (select 1 from r) then jsonb_build_object(
    'route', (select jsonb_build_object('id', id, 'name', name, 'vehicle_no', vehicle_no, 'driver_name', driver_name,
                'driver_phone', driver_phone, 'capacity', capacity) from r),
    'school', (select jsonb_build_object('name', s.name, 'address', s.address)
               from public.schools s where s.id = public.auth_school_id()),
    'total', (select count(*) from f),
    'fee_total_paisa', (select coalesce(sum(fee_paisa), 0) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) - 'display_order' - 'sort_no'
        order by y.sort_no, y.stop_name, y.display_order, y.class_name, y.full_name)
      from (select * from f order by sort_no, stop_name, display_order, class_name, full_name
            offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) y),
      '[]'::jsonb)) end;
$$;

-- One student's current transport and history (student form and detail).
create or replace function public.student_transport_detail(p_student uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() and exists (select 1 from public.students
      where id = p_student and school_id = public.auth_school_id()) then jsonb_build_object(
    'current', (select jsonb_build_object('id', t.id, 'route_id', t.route_id, 'route_name', r.name,
        'stop_id', t.stop_id, 'stop_name', s.name, 'start_bs_year', t.start_bs_year, 'start_bs_month', t.start_bs_month,
        'fee_paisa', t.fee_paisa,
        'plan_amount_paisa', (select p.amount_paisa from public.student_fee_plan_lines p
                              where p.id = t.plan_line_id and p.deleted_at is null))
      from public.student_transport t join public.transport_routes r on r.id = t.route_id
      join public.route_stops s on s.id = t.stop_id
      where t.student_id = p_student and t.status = 'active'),
    'history', coalesce((select jsonb_agg(jsonb_build_object('route_name', r.name, 'stop_name', s.name,
        'start_bs_year', t.start_bs_year, 'start_bs_month', t.start_bs_month, 'end_bs_year', t.end_bs_year,
        'end_bs_month', t.end_bs_month, 'fee_paisa', t.fee_paisa, 'status', t.status) order by t.created_at desc)
      from (select * from public.student_transport where student_id = p_student order by created_at desc limit 20) t
      join public.transport_routes r on r.id = t.route_id join public.route_stops s on s.id = t.stop_id), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.route_student_count(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.transport_fee_head(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.transport_route_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.transport_set_active(uuid, text, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.transport_delete(uuid, text, uuid, text) from public, anon, authenticated;
revoke execute on function public.route_stop_save(uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.transport_assign(uuid, uuid, uuid, smallint, smallint, text) from public, anon, authenticated;
revoke execute on function public.transport_end(uuid, uuid, smallint, smallint, text) from public, anon, authenticated;
grant execute on function public.transport_route_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.transport_set_active(uuid, text, uuid, boolean, text) to service_role;
grant execute on function public.transport_delete(uuid, text, uuid, text) to service_role;
grant execute on function public.route_stop_save(uuid, uuid, uuid, jsonb, text) to service_role;
grant execute on function public.transport_assign(uuid, uuid, uuid, smallint, smallint, text) to service_role;
grant execute on function public.transport_end(uuid, uuid, smallint, smallint, text) to service_role;

revoke execute on function public.list_transport_routes(text, boolean, integer, integer) from public, anon;
revoke execute on function public.route_stops_list(uuid, boolean) from public, anon;
revoke execute on function public.transport_options() from public, anon;
revoke execute on function public.route_students(uuid, uuid, integer, integer) from public, anon;
revoke execute on function public.student_transport_detail(uuid) from public, anon;
grant execute on function public.list_transport_routes(text, boolean, integer, integer) to authenticated;
grant execute on function public.route_stops_list(uuid, boolean) to authenticated;
grant execute on function public.transport_options() to authenticated;
grant execute on function public.route_students(uuid, uuid, integer, integer) to authenticated;
grant execute on function public.student_transport_detail(uuid) to authenticated;
