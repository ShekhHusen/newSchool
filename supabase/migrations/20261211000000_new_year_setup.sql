-- T3.9b New-year setup copy (D-037, ARCHITECTURE §16.2; D-118).
-- Copies from one academic year into the next, never overwriting what the new year has:
--   fees     (Owner, Accountant): class fee structure lines; student fee plan lines that
--            end with the old year are extended to the new year's end (one line per
--            student, head and month); concessions that end with the old year are copied
--            for the new year's dates; open-ended lines and concessions stay valid.
--   academic (Owner, Manager): class teachers per section, the class routine, and last
--            year's holidays as drafts (archived) moved to the same BS day next year;
--            a draft becomes a holiday only when confirmed.
-- Class-subject-teacher mapping and the weekly off are not year-bound: they carry over.
-- Preview shows the counts; run copies and stores a report; running again copies nothing.

alter table public.calendar_events add column copied_from uuid references public.calendar_events (id);
create index calendar_events_copied_from_idx on public.calendar_events (copied_from);

create table public.new_year_setups (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  from_academic_year_id uuid not null references public.academic_years (id),
  to_academic_year_id uuid not null references public.academic_years (id),
  sections text[] not null,
  counts jsonb not null,
  run_by uuid references auth.users (id),
  run_at timestamptz not null default now()
);
create index new_year_setups_school_idx on public.new_year_setups (school_id, run_at desc);
create index new_year_setups_from_idx on public.new_year_setups (from_academic_year_id);
create index new_year_setups_to_idx on public.new_year_setups (to_academic_year_id);
create index new_year_setups_run_by_idx on public.new_year_setups (run_by);
alter table public.new_year_setups enable row level security;
revoke all on public.new_year_setups from public, anon, authenticated;
grant select on public.new_year_setups to authenticated;
grant select, insert on public.new_year_setups to service_role;
create policy new_year_setups_select on public.new_year_setups for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')
         or public.has_role('accountant')));

-- The same BS month and day one year later (last day of the month when shorter); null
-- when the BS calendar of either year is missing.
create or replace function public.bs_next_year_date(p_date date)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  select least(n.start_date + (p_date - m.start_date), n.end_date)
  from public.bs_month_of(p_date) m
  cross join lateral public.bs_month_bounds(m.bs_year + 1, m.bs_month) n;
$$;

-- What a copy would add (p_apply false) or adds (true), per section. Internal.
create or replace function public.new_year_copy_core(
  p_school uuid, p_actor uuid, p_from uuid, p_to uuid, p_sections text[], p_apply boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_from public.academic_years;
  v_to public.academic_years;
  v_out jsonb := '{}'::jsonb;
  v_n integer;
begin
  select * into v_from from public.academic_years where id = p_from and school_id = p_school;
  select * into v_to from public.academic_years where id = p_to and school_id = p_school;
  if v_from.id is null or v_to.id is null then
    raise exception 'academic year not found' using errcode = 'P0002';
  end if;
  if v_to.start_date <= v_from.start_date then
    raise exception 'copy into a later year' using errcode = '22023';
  end if;
  if v_to.status = 'closed' then
    raise exception 'the target year is closed' using errcode = '23514';
  end if;

  if 'fee_structures' = any (p_sections) then
    with src as (
      select f.* from public.fee_structure_lines f
      where f.school_id = p_school and f.academic_year_id = p_from and f.deleted_at is null
        and not exists (select 1 from public.fee_structure_lines t where t.academic_year_id = p_to
          and t.class_id = f.class_id and t.fee_head_id = f.fee_head_id and t.deleted_at is null
          and t.bs_month is not distinct from f.bs_month and t.applies_to = f.applies_to)
    ), ins as (
      insert into public.fee_structure_lines (school_id, academic_year_id, class_id, fee_head_id, bs_month,
                                              amount_paisa, due_day, applies_to)
      select p_school, p_to, class_id, fee_head_id, bs_month, amount_paisa, due_day, applies_to
      from src where p_apply
      returning 1
    )
    select case when p_apply then (select count(*) from ins) else (select count(*) from src) end into v_n;
    v_out := v_out || jsonb_build_object('fee_structures', v_n);
  end if;

  if 'fee_plans' = any (p_sections) then
    -- A plan line is unique per student, head and month, so a line that ends with the old
    -- year is extended to the new year's end (same amount; the old year keeps it too).
    with src as (
      select l.id from public.student_fee_plan_lines l
      join public.students s on s.id = l.student_id and s.status = 'active' and s.deleted_at is null
      where l.school_id = p_school and l.deleted_at is null and l.valid_to = v_from.end_date
    ), upd as (
      update public.student_fee_plan_lines l set valid_to = v_to.end_date
      from src where l.id = src.id and p_apply
      returning 1
    )
    select case when p_apply then (select count(*) from upd) else (select count(*) from src) end into v_n;
    v_out := v_out || jsonb_build_object('fee_plans', v_n);
  end if;

  if 'concessions' = any (p_sections) then
    with src as (
      select c.* from public.concessions c
      join public.students s on s.id = c.student_id and s.status = 'active' and s.deleted_at is null
      where c.school_id = p_school and c.deleted_at is null and c.is_active and c.valid_to = v_from.end_date
        and not exists (select 1 from public.concessions t where t.student_id = c.student_id
          and t.concession_type = c.concession_type and t.fee_head_id is not distinct from c.fee_head_id
          and t.deleted_at is null and t.valid_from = v_to.start_date)
    ), ins as (
      insert into public.concessions (school_id, student_id, concession_type, fee_head_id, value_kind,
        amount_paisa, percent_bp, valid_from, valid_to, reason, is_active, approved_by, sponsor_name)
      select p_school, student_id, concession_type, fee_head_id, value_kind, amount_paisa, percent_bp,
             v_to.start_date, v_to.end_date, reason, true, approved_by, sponsor_name
      from src where p_apply
      returning 1
    )
    select case when p_apply then (select count(*) from ins) else (select count(*) from src) end into v_n;
    v_out := v_out || jsonb_build_object('concessions', v_n);
  end if;

  if 'class_teachers' = any (p_sections) then
    with src as (
      select ct.* from public.class_teachers ct
      join public.sections sec on sec.id = ct.section_id and sec.archived_at is null
      join public.employees e on e.id = ct.teacher_employee_id and e.status = 'active' and e.deleted_at is null
      where ct.school_id = p_school and ct.academic_year_id = p_from
        and not exists (select 1 from public.class_teachers t where t.academic_year_id = p_to and t.section_id = ct.section_id)
    ), ins as (
      insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id,
                                         created_by, updated_by)
      select p_school, p_to, class_id, section_id, teacher_employee_id, p_actor, p_actor from src where p_apply
      returning 1
    )
    select case when p_apply then (select count(*) from ins) else (select count(*) from src) end into v_n;
    v_out := v_out || jsonb_build_object('class_teachers', v_n);
  end if;

  if 'routine' = any (p_sections) then
    with src as (
      select r.* from public.class_routines r
      join public.class_subjects cs on cs.id = r.class_subject_id
      where r.school_id = p_school and r.academic_year_id = p_from
        and not exists (select 1 from public.class_routines t where t.academic_year_id = p_to
          and t.class_id = r.class_id and t.section_id is not distinct from r.section_id
          and t.weekday = r.weekday and t.period_no = r.period_no)
    ), ins as (
      insert into public.class_routines (school_id, academic_year_id, class_id, section_id, weekday, period_no,
        start_time, end_time, class_subject_id, teacher_employee_id, room, created_by, updated_by)
      select p_school, p_to, class_id, section_id, weekday, period_no, start_time, end_time, class_subject_id,
             teacher_employee_id, room, p_actor, p_actor from src where p_apply
      returning 1
    )
    select case when p_apply then (select count(*) from ins) else (select count(*) from src) end into v_n;
    v_out := v_out || jsonb_build_object('routine', v_n);
  end if;

  if 'holidays' = any (p_sections) then
    with src as (
      select e.*, public.bs_next_year_date(e.start_date) as new_start, public.bs_next_year_date(e.end_date) as new_end
      from public.calendar_events e
      where e.school_id = p_school and e.is_holiday and e.archived_at is null and e.copied_from is null
        and e.start_date between v_from.start_date and v_from.end_date
        and not exists (select 1 from public.calendar_events t where t.copied_from = e.id)
    ), ok as (
      select * from src where new_start is not null and new_end is not null and new_end >= new_start
        and new_start between v_to.start_date and v_to.end_date
    ), ins as (
      insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday, event_type,
                                          applies_to, archived_at, copied_from)
      select p_school, title, new_start, new_end, true, event_type, applies_to, now(), id from ok where p_apply
      returning 1
    )
    select case when p_apply then (select count(*) from ins) else (select count(*) from ok) end into v_n;
    v_out := v_out || jsonb_build_object('holidays', v_n);
  end if;
  return v_out;
end;
$$;

-- Which sections the actor may copy: fees O/A, academic O/M (D-037).
create or replace function public.new_year_sections_allowed(p_actor uuid, p_school uuid, p_sections text[])
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_section text;
  v_roles text[] := array(select r.role::text from public.user_roles r where r.user_id = p_actor and r.school_id = p_school);
begin
  if p_sections is null or cardinality(p_sections) = 0 then
    raise exception 'choose what to copy' using errcode = '22023';
  end if;
  foreach v_section in array p_sections loop
    if v_section in ('fee_structures', 'fee_plans', 'concessions') then
      if not (v_roles && array['owner', 'accountant']) then
        raise exception 'fees are copied by the Owner or Accountant' using errcode = '42501';
      end if;
    elsif v_section in ('class_teachers', 'routine', 'holidays') then
      if not (v_roles && array['owner', 'manager']) then
        raise exception 'academic setup is copied by the Owner or Manager' using errcode = '42501';
      end if;
    else
      raise exception 'unknown section %', v_section using errcode = '22023';
    end if;
  end loop;
end;
$$;

-- Preview (authenticated O/M/A, own sections only): counts that a run would copy.
create or replace function public.new_year_preview(p_from uuid, p_to uuid, p_sections text[])
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null then
    return null;
  end if;
  begin
    perform public.new_year_sections_allowed(auth.uid(), v_school, p_sections);
  exception when sqlstate '42501' then
    return null;
  end;
  return public.new_year_copy_core(v_school, auth.uid(), p_from, p_to, p_sections, false);
end;
$$;

create or replace function public.new_year_copy(
  p_actor uuid, p_from uuid, p_to uuid, p_sections text[], p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_counts jsonb;
  v_id uuid;
begin
  perform public.new_year_sections_allowed(p_actor, v_school, p_sections);
  v_counts := public.new_year_copy_core(v_school, p_actor, p_from, p_to, p_sections, true);
  insert into public.new_year_setups (school_id, from_academic_year_id, to_academic_year_id, sections, counts, run_by)
  values (v_school, p_from, p_to, p_sections, v_counts, p_actor) returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'copy', 'new_year_setups', v_id::text,
          jsonb_build_object('from', p_from, 'to', p_to, 'sections', p_sections, 'counts', v_counts), p_ip);
  return v_counts || jsonb_build_object('run_id', v_id);
end;
$$;

-- Copied holiday drafts of a year (O/M), paged; confirm one to make it a real holiday.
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
    join public.calendar_events e on e.school_id = sc.id and e.copied_from is not null and e.archived_at is not null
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
begin
  update public.calendar_events set archived_at = null
  where id = p_event and school_id = v_school and copied_from is not null and archived_at is not null;
  if not found then
    raise exception 'holiday draft not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'confirm', 'calendar_events', p_event::text, jsonb_build_object('draft', false), p_ip);
end;
$$;

revoke execute on function public.bs_next_year_date(date) from public, anon, authenticated;
revoke execute on function public.new_year_copy_core(uuid, uuid, uuid, uuid, text[], boolean) from public, anon, authenticated;
revoke execute on function public.new_year_sections_allowed(uuid, uuid, text[]) from public, anon, authenticated;
revoke execute on function public.new_year_preview(uuid, uuid, text[]) from public, anon, authenticated;
revoke execute on function public.new_year_copy(uuid, uuid, uuid, text[], text) from public, anon, authenticated;
revoke execute on function public.new_year_holiday_drafts(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.new_year_holiday_confirm(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.new_year_preview(uuid, uuid, text[]) to authenticated;
grant execute on function public.new_year_holiday_drafts(uuid, integer, integer) to authenticated;
grant execute on function public.new_year_copy(uuid, uuid, uuid, text[], text) to service_role;
grant execute on function public.new_year_holiday_confirm(uuid, uuid, text) to service_role;
