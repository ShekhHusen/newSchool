-- T6.3 Mess and laundry (PRD FR-90; D-135, owner's choices 2026-11-27).
-- - mess_plans: e.g. "Full board", "Lunch only", each with a monthly fee. Used ones are
--   archived, never deleted.
-- - student_mess: one active plan per student (history kept). Assigning writes the
--   student's fee plan line on the school's Mess fee head from a BS start month; a change
--   never leaves an unbilled month without a fee (starts at the first unbilled month when
--   later); stopping never ends before the last month billed; a student who leaves is
--   stopped after the last month billed (like transport, D-123 / D-127). Posted dues are
--   never changed. Day scholars may take a plan too (e.g. lunch).
-- - mess_menu: one weekly menu for the school (day × meal → items), A4 print.
-- - laundry_logs: given / returned log per student (count, missing or damaged note); no fee.
-- Roles as the hostel (D-133): Owner and Manager set up and assign; the Accountant reads
-- plans and assignments (the fee part); a warden reads the menu and keeps the laundry log of
-- their own hostel; a Teacher who is not a warden gets nothing.

-- Mess fee heads get their own category.
alter table public.fee_heads drop constraint fee_heads_category_check;
alter table public.fee_heads add constraint fee_heads_category_check check (category is null or category in
  ('tuition', 'admission', 'exam', 'transport', 'hostel', 'mess', 'computer', 'library', 'sports', 'other'));

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.mess_plans (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  monthly_fee_paisa bigint not null check (monthly_fee_paisa between 0 and 100000000000),
  note text check (note is null or length(note) <= 300),
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index mess_plans_school_name_key on public.mess_plans (school_id, lower(btrim(name))) where deleted_at is null;
create index mess_plans_created_by_idx on public.mess_plans (created_by);
create index mess_plans_updated_by_idx on public.mess_plans (updated_by);
create trigger mess_plans_set_updated_at before update on public.mess_plans
  for each row execute function public.set_updated_at();

create table public.student_mess (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  plan_id uuid not null references public.mess_plans (id),
  start_bs_year smallint not null check (start_bs_year between 2000 and 2200),
  start_bs_month smallint not null check (start_bs_month between 1 and 12),
  end_bs_year smallint check (end_bs_year is null or end_bs_year between 2000 and 2200),
  end_bs_month smallint check (end_bs_month is null or end_bs_month between 1 and 12),
  fee_paisa bigint not null check (fee_paisa >= 0),
  plan_line_id uuid references public.student_fee_plan_lines (id),
  status text not null default 'active' check (status in ('active', 'ended')),
  end_reason text check (end_reason is null or end_reason in ('changed', 'stopped', 'left')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  ended_at timestamptz,
  ended_by uuid references auth.users (id),
  constraint student_mess_end check ((status = 'ended') = (end_reason is not null))
);
create unique index student_mess_active_key on public.student_mess (student_id) where status = 'active';
create index student_mess_school_idx on public.student_mess (school_id);
create index student_mess_plan_idx on public.student_mess (plan_id) where status = 'active';
create index student_mess_plan_all_idx on public.student_mess (plan_id);
create index student_mess_line_idx on public.student_mess (plan_line_id);
create index student_mess_created_by_idx on public.student_mess (created_by);
create index student_mess_ended_by_idx on public.student_mess (ended_by);

create table public.mess_menu (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  weekday smallint not null check (weekday between 0 and 6),
  meal text not null check (meal in ('breakfast', 'lunch', 'snacks', 'dinner')),
  items text not null check (length(btrim(items)) between 1 and 300),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index mess_menu_key on public.mess_menu (school_id, weekday, meal);
create index mess_menu_updated_by_idx on public.mess_menu (updated_by);

create table public.laundry_logs (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  hostel_id uuid not null references public.hostels (id),
  student_id uuid not null references public.students (id),
  given_on date not null,
  items_count smallint not null check (items_count between 1 and 100),
  note text check (note is null or length(note) <= 200),
  status text not null default 'given' check (status in ('given', 'returned', 'cancelled')),
  returned_on date,
  returned_count smallint check (returned_count is null or returned_count between 0 and 100),
  issue text check (issue is null or length(issue) <= 200),
  cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 200),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint laundry_logs_returned check ((status = 'returned') = (returned_on is not null and returned_count is not null)),
  constraint laundry_logs_dates check (returned_on is null or returned_on >= given_on)
);
create index laundry_logs_school_given_idx on public.laundry_logs (school_id, given_on);
create index laundry_logs_hostel_idx on public.laundry_logs (hostel_id, status);
create index laundry_logs_student_idx on public.laundry_logs (student_id);
create index laundry_logs_created_by_idx on public.laundry_logs (created_by);
create index laundry_logs_updated_by_idx on public.laundry_logs (updated_by);
create trigger laundry_logs_set_updated_at before update on public.laundry_logs
  for each row execute function public.set_updated_at();

alter table public.mess_plans enable row level security;
alter table public.student_mess enable row level security;
alter table public.mess_menu enable row level security;
alter table public.laundry_logs enable row level security;
revoke all on public.mess_plans, public.student_mess, public.mess_menu, public.laundry_logs from public, anon, authenticated;
grant select on public.mess_plans, public.student_mess, public.mess_menu, public.laundry_logs to authenticated;
grant select, insert, update on public.mess_plans, public.student_mess, public.mess_menu, public.laundry_logs to service_role;
create policy mess_plans_select on public.mess_plans for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy student_mess_select on public.student_mess for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy mess_menu_select on public.mess_menu for select to authenticated
  using (school_id = (select public.auth_school_id())
         and ((select public.is_office()) or exists (select 1 from public.my_warden_hostels())));
create policy laundry_logs_select on public.laundry_logs for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.night_readable(hostel_id));

-- ---------------------------------------------------------------------------
-- Mess fee head
-- ---------------------------------------------------------------------------
create or replace function public.mess_fee_head(p_school uuid, p_actor uuid)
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
  where school_id = p_school and is_active and category = 'mess'
  order by display_order, created_at limit 1;
  if v_id is not null then
    return v_id;
  end if;
  v_name := case when exists (select 1 from public.fee_heads where school_id = p_school and lower(name) = 'mess fee')
                 then 'Mess Fee (plan)' else 'Mess Fee' end;
  insert into public.fee_heads (school_id, name, income_account_id, category, default_frequency,
    display_order, created_by, updated_by)
  values (p_school, v_name, public.add_child_account(p_school, p_actor, 'fee_income', v_name),
    'mess', 'monthly', 52, p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (p_school, p_actor, 'create', 'fee_heads', v_id::text,
          jsonb_build_object('name', v_name, 'category', 'mess', 'by', 'mess'));
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Plans (Owner, Manager)
-- ---------------------------------------------------------------------------
create or replace function public.mess_plan_save(p_actor uuid, p_id uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_key text;
  v_before public.mess_plans;
  v_id uuid := p_id;
  v_fee bigint;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (array['name', 'monthly_fee_paisa', 'note'])) then
      raise exception 'unknown mess plan field %', v_key using errcode = '22023';
    end if;
  end loop;
  if v_id is not null then
    select * into v_before from public.mess_plans where id = v_id and school_id = v_school and deleted_at is null for update;
    if v_before.id is null then
      raise exception 'mess plan not found' using errcode = 'P0002';
    end if;
  end if;
  if (v_id is null or p_values ? 'name') and length(btrim(coalesce(p_values ->> 'name', ''))) = 0 then
    raise exception 'the plan name is required' using errcode = '22023';
  end if;
  if v_id is null or p_values ? 'monthly_fee_paisa' then
    v_fee := (p_values ->> 'monthly_fee_paisa')::bigint;
    if v_fee is null or v_fee < 0 or v_fee > 100000000000 then
      raise exception 'enter the monthly fee of the plan (zero or more)' using errcode = '22023';
    end if;
  end if;
  if length(coalesce(p_values ->> 'note', '')) > 300 then
    raise exception 'the note is at most 300 characters' using errcode = '22023';
  end if;
  if p_values ? 'name' and exists (select 1 from public.mess_plans where school_id = v_school and deleted_at is null
             and lower(btrim(name)) = lower(btrim(p_values ->> 'name')) and id is distinct from v_id) then
    raise exception 'a mess plan with this name already exists' using errcode = '23505';
  end if;
  if v_id is null then
    insert into public.mess_plans (school_id, name, monthly_fee_paisa, note, created_by, updated_by)
    values (v_school, btrim(p_values ->> 'name'), v_fee, nullif(btrim(coalesce(p_values ->> 'note', '')), ''), p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'mess_plans', v_id::text, p_values, p_ip);
    return v_id;
  end if;
  update public.mess_plans set
    name = case when p_values ? 'name' then btrim(p_values ->> 'name') else name end,
    monthly_fee_paisa = coalesce(v_fee, monthly_fee_paisa),
    note = case when p_values ? 'note' then nullif(btrim(coalesce(p_values ->> 'note', '')), '') else note end,
    updated_by = p_actor
  where id = v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'mess_plans', v_id::text,
          (select jsonb_object_agg(k, to_jsonb(v_before) -> k) from jsonb_object_keys(p_values) k), p_values, p_ip);
  return v_id;
end;
$$;

create or replace function public.mess_plan_set_active(p_actor uuid, p_id uuid, p_active boolean, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  update public.mess_plans set is_active = p_active, updated_by = p_actor
  where id = p_id and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'mess plan not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, case when p_active then 'restore' else 'archive' end, 'mess_plans', p_id::text,
          jsonb_build_object('is_active', p_active), p_ip);
end;
$$;

create or replace function public.mess_plan_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  perform 1 from public.mess_plans where id = p_id and school_id = v_school and deleted_at is null for update;
  if not found then
    raise exception 'mess plan not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.student_mess where plan_id = p_id) then
    raise exception 'IN_USE: a student has used this plan; archive it instead' using errcode = 'P0001';
  end if;
  update public.mess_plans set deleted_at = now(), updated_by = p_actor where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'delete', 'mess_plans', p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Assign, change, stop (Owner, Manager) and the fee plan line
-- ---------------------------------------------------------------------------
-- Ends the active plan; the fee line bills through p_through (never before the last month
-- billed); null = after the last month billed (a student leaving). Never billed and ending
-- before its start: the line is removed.
create or replace function public.mess_end_core(
  p_school uuid, p_actor uuid, p_student uuid, p_through date, p_reason text, p_action text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old public.student_mess;
  v_line public.student_fee_plan_lines;
  v_next date;
  v_to date;
  v_y integer;
  v_m smallint;
  v_removed boolean := false;
begin
  select * into v_old from public.student_mess where student_id = p_student and school_id = p_school
    and status = 'active' for update;
  if v_old.id is null then
    raise exception 'this student has no mess plan' using errcode = 'P0002';
  end if;
  select * into v_line from public.student_fee_plan_lines where id = v_old.plan_line_id and deleted_at is null for update;
  if v_line.id is not null then
    v_next := public.fee_line_next_unbilled(p_school, p_student, v_line.id);
    v_to := greatest(coalesce(p_through, v_next - 1), v_next - 1);
    if v_line.valid_from is not null and v_to < v_line.valid_from then
      update public.student_fee_plan_lines set deleted_at = now(), updated_by = p_actor where id = v_line.id;
      v_removed := true;
    else
      update public.student_fee_plan_lines set valid_to = v_to, updated_by = p_actor where id = v_line.id;
    end if;
  end if;
  if v_to is not null and not v_removed then
    select m.bs_year, m.bs_month into v_y, v_m from public.bs_month_of(v_to) m;
  else
    -- Never billed: the plan ends with the month before its start.
    select m.bs_year, m.bs_month into v_y, v_m
    from public.bs_month_of((select start_date from public.bs_month_bounds(v_old.start_bs_year, v_old.start_bs_month)) - 1) m;
  end if;
  update public.student_mess set status = 'ended', end_reason = p_reason, end_bs_year = v_y, end_bs_month = v_m,
    ended_at = now(), ended_by = p_actor
  where id = v_old.id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (p_school, p_actor, p_action, 'student_mess', p_student::text,
          jsonb_build_object('plan_id', v_old.plan_id, 'start', v_old.start_bs_year || '-' || v_old.start_bs_month),
          jsonb_build_object('last_month', v_y || '-' || v_m, 'reason', p_reason, 'fee_line_removed', v_removed), p_ip);
  return jsonb_build_object('last_bs_year', v_y, 'last_bs_month', v_m, 'fee_line_removed', v_removed);
end;
$$;

-- Assign (or change) a student's mess plan from a BS month. A change with a later start is
-- moved to the first month not yet billed on the old plan (start_moved), so no month goes
-- without a mess fee. One fee line per student and head (D-085).
create or replace function public.mess_assign(
  p_actor uuid, p_student uuid, p_plan uuid, p_start_bs_year smallint, p_start_bs_month smallint, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_student public.students;
  v_plan public.mess_plans;
  v_old public.student_mess;
  v_start date;
  v_next date;
  v_y smallint := p_start_bs_year;
  v_m smallint := p_start_bs_month;
  v_moved boolean := false;
  v_head uuid;
  v_line uuid;
  v_id uuid;
  v_reason text;
begin
  select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null for update;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_student.status <> 'active' then
    raise exception 'only an active student can be given a mess plan' using errcode = '22023';
  end if;
  select * into v_plan from public.mess_plans where id = p_plan and school_id = v_school and deleted_at is null;
  if v_plan.id is null then
    raise exception 'mess plan not found' using errcode = 'P0002';
  end if;
  if not v_plan.is_active then
    raise exception 'this mess plan is archived; choose an active plan' using errcode = '22023';
  end if;
  select start_date into v_start from public.bs_month_bounds(p_start_bs_year, p_start_bs_month);
  if v_start is null then
    raise exception 'choose the mess fee start month (BS)' using errcode = '22023';
  end if;
  select * into v_old from public.student_mess where student_id = p_student and status = 'active' for update;
  if v_old.id is not null and v_old.plan_id = p_plan then
    return jsonb_build_object('id', v_old.id, 'unchanged', true, 'fee_paisa', v_old.fee_paisa);
  end if;
  if v_old.id is not null and v_old.plan_line_id is not null then
    v_next := public.fee_line_next_unbilled(v_school, p_student, v_old.plan_line_id);
    if v_start > v_next then
      v_start := v_next;
      select m.bs_year::smallint, m.bs_month into v_y, v_m from public.bs_month_of(v_next) m;
      v_moved := true;
    end if;
  end if;
  v_head := public.mess_fee_head(v_school, p_actor);
  if v_old.id is not null then
    select m.bs_year, m.bs_month into v_y, v_m from public.bs_month_of(v_start) m;
    update public.student_mess set status = 'ended', end_reason = 'changed', ended_at = now(), ended_by = p_actor,
      end_bs_year = (select b.bs_year from public.bs_month_of(v_start - 1) b),
      end_bs_month = (select b.bs_month from public.bs_month_of(v_start - 1) b)
    where id = v_old.id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
    values (v_school, p_actor, 'change', 'student_mess', p_student::text,
            jsonb_build_object('plan_id', v_old.plan_id, 'fee_paisa', v_old.fee_paisa), p_ip);
  end if;
  v_reason := 'Mess: ' || v_plan.name;
  select id into v_line from public.student_fee_plan_lines
  where student_id = p_student and fee_head_id = v_head and bs_month is null and deleted_at is null for update;
  if v_line is null then
    insert into public.student_fee_plan_lines (school_id, student_id, fee_head_id, bs_month, amount_paisa, reason,
      valid_from, valid_to, created_by, updated_by)
    values (v_school, p_student, v_head, null, v_plan.monthly_fee_paisa, v_reason, v_start, null, p_actor, p_actor)
    returning id into v_line;
  else
    update public.student_fee_plan_lines set amount_paisa = v_plan.monthly_fee_paisa, reason = v_reason,
      valid_from = v_start, valid_to = null, updated_by = p_actor
    where id = v_line;
  end if;
  insert into public.student_mess (school_id, student_id, plan_id, start_bs_year, start_bs_month, fee_paisa, plan_line_id, created_by)
  values (v_school, p_student, p_plan, v_y, v_m, v_plan.monthly_fee_paisa, v_line, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'assign', 'student_mess', p_student::text,
          jsonb_build_object('plan', v_plan.name, 'plan_id', p_plan, 'start', v_y || '-' || v_m,
            'fee_paisa', v_plan.monthly_fee_paisa, 'plan_line_id', v_line), p_ip);
  return jsonb_build_object('id', v_id, 'unchanged', false, 'fee_paisa', v_plan.monthly_fee_paisa,
    'start_bs_year', v_y, 'start_bs_month', v_m, 'start_moved', v_moved);
end;
$$;

-- Stop after a BS month (never before the last month already billed).
create or replace function public.mess_stop(
  p_actor uuid, p_student uuid, p_end_bs_year smallint, p_end_bs_month smallint, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_end date;
begin
  select end_date into v_end from public.bs_month_bounds(p_end_bs_year, p_end_bs_month);
  if v_end is null then
    raise exception 'choose the last month of the mess plan (BS)' using errcode = '22023';
  end if;
  return public.mess_end_core(v_school, p_actor, p_student, v_end, 'stopped', 'stop', p_ip);
end;
$$;

-- A student who leaves (left, TC, passed out) stops the mess plan after the last month billed.
create or replace function public.students_end_mess_on_leave()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.student_mess where student_id = new.id and status = 'active') then
    perform public.mess_end_core(new.school_id, coalesce(new.updated_by, auth.uid()), new.id, null, 'left', 'end_on_leave', null);
  end if;
  return new;
end;
$$;

create trigger students_end_mess_on_leave after update of status on public.students
  for each row when (old.status = 'active' and new.status <> 'active')
  execute function public.students_end_mess_on_leave();

-- ---------------------------------------------------------------------------
-- Weekly menu (Owner, Manager write; office and wardens read)
-- ---------------------------------------------------------------------------
-- rows: [{ weekday 0-6 (Sunday = 0), meal, items }]; empty items = remove that meal.
create or replace function public.mess_menu_save(p_actor uuid, p_rows jsonb, p_ip text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_bad text;
  v_n integer;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 28 then
    raise exception 'send at most 28 menu cells' using errcode = '22023';
  end if;
  select coalesce(m.meal, '?') into v_bad from jsonb_to_recordset(p_rows) as m(weekday integer, meal text, items text)
  where m.weekday is null or m.weekday not between 0 and 6 or m.meal is null
     or m.meal not in ('breakfast', 'lunch', 'snacks', 'dinner') or length(coalesce(m.items, '')) > 300
  limit 1;
  if v_bad is not null then
    raise exception 'each cell needs a day (0-6), a meal (breakfast, lunch, snacks, dinner) and at most 300 characters'
      using errcode = '22023';
  end if;
  delete from public.mess_menu x using jsonb_to_recordset(p_rows) as m(weekday integer, meal text, items text)
  where x.school_id = v_school and x.weekday = m.weekday and x.meal = m.meal and btrim(coalesce(m.items, '')) = '';
  insert into public.mess_menu as x (school_id, weekday, meal, items, updated_by, updated_at)
  select v_school, m.weekday, m.meal, btrim(m.items), p_actor, now()
  from jsonb_to_recordset(p_rows) as m(weekday integer, meal text, items text)
  where btrim(coalesce(m.items, '')) <> ''
  on conflict (school_id, weekday, meal) do update set items = excluded.items, updated_by = excluded.updated_by,
    updated_at = excluded.updated_at;
  get diagnostics v_n = row_count;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'update', 'mess_menu', v_school::text, jsonb_build_object('cells', jsonb_array_length(p_rows)), p_ip);
  return jsonb_array_length(p_rows);
end;
$$;

-- ---------------------------------------------------------------------------
-- Laundry (Owner, Manager any hostel; a warden their own)
-- ---------------------------------------------------------------------------
create or replace function public.laundry_actor_check(p_actor uuid, p_hostel uuid)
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
  if not exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = v_school
                 and r.role in ('owner', 'manager'))
     and p_hostel not in (select public.warden_hostels_of(p_actor)) then
    raise exception 'only the Owner, the Manager or this hostel''s warden can keep its laundry log' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

create or replace function public.laundry_add(
  p_actor uuid, p_hostel uuid, p_student uuid, p_given_on date, p_items integer, p_note text default null, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.laundry_actor_check(p_actor, p_hostel);
  v_id uuid;
begin
  if p_given_on is null or p_given_on > public.kathmandu_today() then
    raise exception 'choose the date the clothes were given (not in the future)' using errcode = '22023';
  end if;
  if p_items is null or p_items not between 1 and 100 then
    raise exception 'the number of items is from 1 to 100' using errcode = '22023';
  end if;
  if length(coalesce(p_note, '')) > 200 then
    raise exception 'the note is at most 200 characters' using errcode = '22023';
  end if;
  if p_student not in (select r.student_id from public.night_roster(p_hostel, p_given_on) r) then
    raise exception 'this student is not in this hostel on that date' using errcode = '22023';
  end if;
  insert into public.laundry_logs (school_id, hostel_id, student_id, given_on, items_count, note, created_by, updated_by)
  values (v_school, p_hostel, p_student, p_given_on, p_items, nullif(btrim(coalesce(p_note, '')), ''), p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'laundry_logs', v_id::text,
          jsonb_build_object('student_id', p_student, 'given_on', p_given_on, 'items', p_items), p_ip);
  return v_id;
end;
$$;

-- Returned (count back and a missing / damaged note), or cancelled (a wrong entry, reason).
create or replace function public.laundry_close(
  p_actor uuid, p_id uuid, p_action text, p_date date, p_count integer, p_text text, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_log public.laundry_logs;
  v_school uuid;
begin
  select * into v_log from public.laundry_logs where id = p_id for update;
  if v_log.id is null then
    raise exception 'laundry entry not found' using errcode = 'P0002';
  end if;
  v_school := public.laundry_actor_check(p_actor, v_log.hostel_id);
  if v_log.school_id <> v_school then
    raise exception 'laundry entry not found' using errcode = 'P0002';
  end if;
  if v_log.status <> 'given' then
    raise exception 'this entry is already %', v_log.status using errcode = '22023';
  end if;
  if length(coalesce(p_text, '')) > 200 then
    raise exception 'the note is at most 200 characters' using errcode = '22023';
  end if;
  if p_action = 'return' then
    if p_date is null or p_date < v_log.given_on or p_date > public.kathmandu_today() then
      raise exception 'the return date is between the given date and today' using errcode = '22023';
    end if;
    if p_count is null or p_count < 0 or p_count > 100 then
      raise exception 'enter how many items came back (0 to 100)' using errcode = '22023';
    end if;
    if p_count < v_log.items_count and length(btrim(coalesce(p_text, ''))) < 3 then
      raise exception 'fewer items came back: write what is missing or damaged' using errcode = '22023';
    end if;
    update public.laundry_logs set status = 'returned', returned_on = p_date, returned_count = p_count,
      issue = nullif(btrim(coalesce(p_text, '')), ''), updated_by = p_actor
    where id = p_id;
  elsif p_action = 'cancel' then
    if length(btrim(coalesce(p_text, ''))) < 3 then
      raise exception 'give a reason to cancel (at least 3 characters)' using errcode = '22023';
    end if;
    update public.laundry_logs set status = 'cancelled', cancel_reason = btrim(p_text), updated_by = p_actor where id = p_id;
  else
    raise exception 'unknown action %', p_action using errcode = '22023';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, p_action, 'laundry_logs', p_id::text, jsonb_build_object('status', v_log.status),
          jsonb_build_object('date', p_date, 'count', p_count, 'note', p_text), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads
-- ---------------------------------------------------------------------------
create or replace function public.list_mess_plans(
  p_q text default null, p_include_archived boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return (
    with f as (
      select p.* from public.mess_plans p
      where p.school_id = v_school and p.deleted_at is null and (p_include_archived or p.is_active)
        and (v_q is null or p.name ilike '%' || v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.name, x.id) from (
        select f.id, f.name, f.monthly_fee_paisa, f.note, f.is_active,
          (select count(*) from public.student_mess s join public.students st on st.id = s.student_id
           where s.plan_id = f.id and s.status = 'active') as students_count
        from f order by f.name, f.id limit v_limit offset greatest(coalesce(p_offset, 0), 0)) x), '[]'::jsonb)));
end;
$$;

-- Students on mess plans (office), paged, with the monthly fee total of the filter.
create or replace function public.mess_students(
  p_plan uuid default null, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return (
    with f as (
      select s.student_id, st.student_no, st.full_name, st.residence_type, c.name as class_name, x.name as section_name,
        p.id as plan_id, p.name as plan_name, s.start_bs_year, s.start_bs_month, s.fee_paisa,
        (select l.amount_paisa from public.student_fee_plan_lines l where l.id = s.plan_line_id and l.deleted_at is null) as plan_amount_paisa
      from public.student_mess s
      join public.students st on st.id = s.student_id and st.deleted_at is null
      join public.mess_plans p on p.id = s.plan_id
      left join public.classes c on c.id = st.class_id
      left join public.sections x on x.id = st.section_id
      where s.school_id = v_school and s.status = 'active' and (p_plan is null or s.plan_id = p_plan)
        and (v_q is null or st.full_name ilike '%' || v_q || '%' or st.student_no ilike v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'fee_total_paisa', (select coalesce(sum(coalesce(plan_amount_paisa, fee_paisa)), 0) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.plan_name, y.full_name, y.student_id) from (
        select * from f order by f.plan_name, f.full_name, f.student_id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

create or replace function public.student_mess_detail(p_student uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  if not exists (select 1 from public.students where id = p_student and school_id = v_school and deleted_at is null) then
    return null;
  end if;
  return jsonb_build_object('history', coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'status', s.status, 'plan_id', s.plan_id, 'plan_name', p.name,
      'start_bs_year', s.start_bs_year, 'start_bs_month', s.start_bs_month,
      'end_bs_year', s.end_bs_year, 'end_bs_month', s.end_bs_month, 'end_reason', s.end_reason, 'fee_paisa', s.fee_paisa)
      order by s.created_at desc)
    from (select * from public.student_mess z where z.student_id = p_student order by z.created_at desc limit 50) s
    join public.mess_plans p on p.id = s.plan_id), '[]'::jsonb));
end;
$$;

create or replace function public.mess_menu_get()
returns jsonb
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
  return jsonb_build_object('school_name', (select name from public.schools where id = v_school),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('weekday', m.weekday, 'meal', m.meal, 'items', m.items)
      order by m.weekday, array_position(array['breakfast', 'lunch', 'snacks', 'dinner'], m.meal))
      from public.mess_menu m where m.school_id = v_school), '[]'::jsonb),
    'updated_at', (select max(updated_at) from public.mess_menu where school_id = v_school));
end;
$$;

-- Laundry log of a date range (given_on), Owner / Manager all hostels, a warden own:
-- filter hostelId, status (given / returned / cancelled), q; paged; counts of the filter.
create or replace function public.laundry_list(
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
begin
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range' using errcode = '22023';
  end if;
  return (
    with f as (
      select l.*, s.student_no, s.full_name, h.name as hostel_name, cb.full_name as created_by_name
      from public.laundry_logs l
      join public.students s on s.id = l.student_id
      join public.hostels h on h.id = l.hostel_id
      left join public.profiles cb on cb.user_id = l.created_by
      where l.school_id = v_school and l.given_on between p_from and p_to and public.night_readable(l.hostel_id)
        and (v_hostel is null or l.hostel_id = v_hostel)
        and (v_status is null or l.status = v_status)
        and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'totals', (select jsonb_build_object(
          'given', count(*) filter (where status = 'given'),
          'returned', count(*) filter (where status = 'returned'),
          'items_out', coalesce(sum(items_count) filter (where status = 'given'), 0),
          'with_issue', count(*) filter (where status = 'returned' and (returned_count < items_count or issue is not null)))
        from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.given_on desc, y.full_name, y.id) from (
        select f.id, f.hostel_id, f.hostel_name, f.student_id, f.student_no, f.full_name, f.given_on, f.items_count,
          f.note, f.status, f.returned_on, f.returned_count, f.issue, f.cancel_reason, f.created_by_name
        from f order by f.given_on desc, f.full_name, f.id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- Students of a hostel today for the laundry picker (Owner / Manager / its warden), max 20.
create or replace function public.laundry_student_options(p_hostel uuid, p_q text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  if not exists (select 1 from public.hostels where id = p_hostel and school_id = v_school) or not public.night_readable(p_hostel) then
    return jsonb_build_object('rows', '[]'::jsonb);
  end if;
  return jsonb_build_object('rows', coalesce((select jsonb_agg(jsonb_build_object('value', y.id,
      'label', y.full_name || ' (' || y.student_no || ') · Room ' || y.room_no) order by y.full_name) from (
    select s.id, s.full_name, s.student_no, rm.room_no
    from public.night_roster(p_hostel, public.kathmandu_today()) r
    join public.students s on s.id = r.student_id
    join public.hostel_rooms rm on rm.id = r.room_id
    where v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%' or rm.room_no ilike v_q || '%'
    order by s.full_name limit 20) y), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first.
-- ---------------------------------------------------------------------------
revoke execute on function public.mess_fee_head(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.mess_plan_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.mess_plan_set_active(uuid, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.mess_plan_delete(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.mess_end_core(uuid, uuid, uuid, date, text, text, text) from public, anon, authenticated;
revoke execute on function public.mess_assign(uuid, uuid, uuid, smallint, smallint, text) from public, anon, authenticated;
revoke execute on function public.mess_stop(uuid, uuid, smallint, smallint, text) from public, anon, authenticated;
revoke execute on function public.students_end_mess_on_leave() from public, anon, authenticated;
revoke execute on function public.mess_menu_save(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.laundry_actor_check(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.laundry_add(uuid, uuid, uuid, date, integer, text, text) from public, anon, authenticated;
revoke execute on function public.laundry_close(uuid, uuid, text, date, integer, text, text) from public, anon, authenticated;
revoke execute on function public.list_mess_plans(text, boolean, integer, integer) from public, anon;
revoke execute on function public.mess_students(uuid, text, integer, integer) from public, anon;
revoke execute on function public.student_mess_detail(uuid) from public, anon;
revoke execute on function public.mess_menu_get() from public, anon;
revoke execute on function public.laundry_list(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.laundry_student_options(uuid, text) from public, anon;

grant execute on function public.mess_plan_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.mess_plan_set_active(uuid, uuid, boolean, text) to service_role;
grant execute on function public.mess_plan_delete(uuid, uuid, text) to service_role;
grant execute on function public.mess_assign(uuid, uuid, uuid, smallint, smallint, text) to service_role;
grant execute on function public.mess_stop(uuid, uuid, smallint, smallint, text) to service_role;
grant execute on function public.mess_menu_save(uuid, jsonb, text) to service_role;
grant execute on function public.laundry_add(uuid, uuid, uuid, date, integer, text, text) to service_role;
grant execute on function public.laundry_close(uuid, uuid, text, date, integer, text, text) to service_role;
grant execute on function public.list_mess_plans(text, boolean, integer, integer) to authenticated;
grant execute on function public.mess_students(uuid, text, integer, integer) to authenticated;
grant execute on function public.student_mess_detail(uuid) to authenticated;
grant execute on function public.mess_menu_get() to authenticated;
grant execute on function public.laundry_list(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.laundry_student_options(uuid, text) to authenticated;
