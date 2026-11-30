-- T6.5 Health room, restricted (PRD FR-90; SECURITY §5; D-137, owner's choices 2026-11-27).
-- - health_staff: users the Owner names (e.g. the school nurse). Only they, the Owner and the
--   Manager can see or write health records. No new app role.
-- - health_visits: sick-room visits (time, complaint, temperature, treatment, outcome,
--   follow-up). Never deleted: a wrong visit is voided with a reason.
-- - Every view is logged: app users have no read grant on these tables at all; every read
--   goes through a function that writes an audit row ('view'). Audit rows name the student
--   and the fields changed, never the complaint or treatment text.
-- - Night roll call (T6.2): a hostel student resting in the sick room that day is pre-filled
--   "Sick" with the remark "Health room" (no medical detail reaches the warden).
-- - Nobody else (teachers, wardens, the Accountant) learns about visits.

create table public.health_staff (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  user_id uuid not null references auth.users (id),
  added_by uuid references auth.users (id),
  added_at timestamptz not null default now(),
  removed_by uuid references auth.users (id),
  removed_at timestamptz
);
create unique index health_staff_active_key on public.health_staff (school_id, user_id) where removed_at is null;
create index health_staff_user_idx on public.health_staff (user_id);
create index health_staff_added_by_idx on public.health_staff (added_by);
create index health_staff_removed_by_idx on public.health_staff (removed_by);

create table public.health_visits (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  visit_at timestamptz not null,
  complaint text not null check (length(btrim(complaint)) between 2 and 300),
  temperature_c numeric(4, 1) check (temperature_c is null or temperature_c between 30 and 45),
  treatment text check (treatment is null or length(treatment) <= 500),
  outcome text not null check (outcome in ('back_to_class', 'rest', 'sent_home', 'hospital')),
  follow_up text check (follow_up is null or length(follow_up) <= 300),
  status text not null default 'recorded' check (status in ('recorded', 'voided')),
  void_reason text check (void_reason is null or length(void_reason) <= 200),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint health_visits_void check ((status = 'voided') = (void_reason is not null))
);
create index health_visits_school_at_idx on public.health_visits (school_id, visit_at);
create index health_visits_student_idx on public.health_visits (student_id, visit_at);
create index health_visits_created_by_idx on public.health_visits (created_by);
create index health_visits_updated_by_idx on public.health_visits (updated_by);
create trigger health_visits_set_updated_at before update on public.health_visits
  for each row execute function public.set_updated_at();

-- RLS on, no policy and no read grant for app users: every read is a logged function.
alter table public.health_staff enable row level security;
alter table public.health_visits enable row level security;
revoke all on public.health_staff, public.health_visits from public, anon, authenticated;
grant select, insert, update on public.health_staff, public.health_visits to service_role;

-- ---------------------------------------------------------------------------
-- Who may see health records: Owner, Manager or named health staff (active profile).
-- ---------------------------------------------------------------------------
create or replace function public.health_actor_school(p_actor uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]);
begin
  if not public.actor_is_owner_or_manager(p_actor, v_school)
     and not exists (select 1 from public.health_staff h where h.school_id = v_school and h.user_id = p_actor
                     and h.removed_at is null) then
    raise exception 'only the Owner, the Manager or health room staff can open health records' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

-- Reads are called with the signed-in user (auth.uid()); the same check, then an audit row.
create or replace function public.health_reader_school()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or public.auth_school_id() is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  return public.health_actor_school(auth.uid());
end;
$$;

-- ---------------------------------------------------------------------------
-- Health room staff (Owner only)
-- ---------------------------------------------------------------------------
create or replace function public.health_staff_add(p_actor uuid, p_user uuid, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_id uuid;
begin
  if not exists (select 1 from public.profiles where user_id = p_user and school_id = v_school) then
    raise exception 'user not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.health_staff where school_id = v_school and user_id = p_user and removed_at is null) then
    raise exception 'this user is already health room staff' using errcode = '23505';
  end if;
  insert into public.health_staff (school_id, user_id, added_by) values (v_school, p_user, p_actor) returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'health_staff', v_id::text, jsonb_build_object('user_id', p_user), p_ip);
  return v_id;
end;
$$;

create or replace function public.health_staff_remove(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
begin
  update public.health_staff set removed_at = now(), removed_by = p_actor
  where id = p_id and school_id = v_school and removed_at is null;
  if not found then
    raise exception 'health room staff not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'remove', 'health_staff', p_id::text, p_ip);
end;
$$;

create or replace function public.health_staff_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.has_role('owner') then
    raise exception 'only the Owner manages health room staff' using errcode = '42501';
  end if;
  return jsonb_build_object('rows', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'user_id', h.user_id,
      'full_name', p.full_name, 'username', p.username, 'added_at', h.added_at) order by p.full_name)
    from public.health_staff h join public.profiles p on p.user_id = h.user_id
    where h.school_id = v_school and h.removed_at is null), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Visits (Owner, Manager, health staff)
-- ---------------------------------------------------------------------------
create or replace function public.health_visit_check(p_values jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_values ? 'complaint' and length(btrim(coalesce(p_values ->> 'complaint', ''))) not between 2 and 300 then
    raise exception 'write the complaint (2 to 300 characters)' using errcode = '22023';
  end if;
  if p_values ? 'outcome' and coalesce(p_values ->> 'outcome', '') not in ('back_to_class', 'rest', 'sent_home', 'hospital') then
    raise exception 'choose the outcome: back to class, rest in the health room, sent home or sent to hospital'
      using errcode = '22023';
  end if;
  if nullif(p_values ->> 'temperature_c', '') is not null
     and (p_values ->> 'temperature_c')::numeric not between 30 and 45 then
    raise exception 'the temperature is from 30 to 45 °C' using errcode = '22023';
  end if;
  if length(coalesce(p_values ->> 'treatment', '')) > 500 or length(coalesce(p_values ->> 'follow_up', '')) > 300 then
    raise exception 'treatment at most 500, follow-up at most 300 characters' using errcode = '22023';
  end if;
end;
$$;

create or replace function public.health_visit_save(p_actor uuid, p_id uuid, p_student uuid, p_values jsonb, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.health_actor_school(p_actor);
  v_old public.health_visits;
  v_key text;
  v_at timestamptz;
  v_id uuid := p_id;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (array['visit_at', 'complaint', 'temperature_c', 'treatment', 'outcome', 'follow_up'])) then
      raise exception 'unknown health visit field %', v_key using errcode = '22023';
    end if;
  end loop;
  perform public.health_visit_check(p_values);
  if p_values ? 'visit_at' then
    v_at := (p_values ->> 'visit_at')::timestamptz;
    if v_at is null or v_at > now() + interval '5 minutes' or v_at < now() - interval '30 days' then
      raise exception 'the visit time is within the last 30 days and not in the future' using errcode = '22023';
    end if;
  end if;
  if v_id is null then
    if not exists (select 1 from public.students where id = p_student and school_id = v_school and deleted_at is null) then
      raise exception 'student not found' using errcode = 'P0002';
    end if;
    if not (p_values ? 'complaint' and p_values ? 'outcome') then
      raise exception 'write the complaint and choose the outcome' using errcode = '22023';
    end if;
    insert into public.health_visits (school_id, student_id, visit_at, complaint, temperature_c, treatment, outcome,
      follow_up, created_by, updated_by)
    values (v_school, p_student, coalesce(v_at, now()), btrim(p_values ->> 'complaint'),
      nullif(p_values ->> 'temperature_c', '')::numeric, nullif(btrim(coalesce(p_values ->> 'treatment', '')), ''),
      p_values ->> 'outcome', nullif(btrim(coalesce(p_values ->> 'follow_up', '')), ''), p_actor, p_actor)
    returning id into v_id;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'health_visits', v_id::text,
            jsonb_build_object('student_id', p_student, 'outcome', p_values ->> 'outcome'), p_ip);
    return v_id;
  end if;
  select * into v_old from public.health_visits where id = v_id and school_id = v_school for update;
  if v_old.id is null then
    raise exception 'health visit not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'voided' then
    raise exception 'a voided visit cannot be changed' using errcode = '22023';
  end if;
  update public.health_visits set
    visit_at = coalesce(v_at, visit_at),
    complaint = case when p_values ? 'complaint' then btrim(p_values ->> 'complaint') else complaint end,
    temperature_c = case when p_values ? 'temperature_c' then nullif(p_values ->> 'temperature_c', '')::numeric else temperature_c end,
    treatment = case when p_values ? 'treatment' then nullif(btrim(coalesce(p_values ->> 'treatment', '')), '') else treatment end,
    outcome = coalesce(p_values ->> 'outcome', outcome),
    follow_up = case when p_values ? 'follow_up' then nullif(btrim(coalesce(p_values ->> 'follow_up', '')), '') else follow_up end,
    updated_by = p_actor
  where id = v_id;
  -- The audit row names the fields that changed, never their medical text.
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'update', 'health_visits', v_id::text,
          jsonb_build_object('student_id', v_old.student_id, 'fields', (select jsonb_agg(k order by k) from jsonb_object_keys(p_values) k)), p_ip);
  return v_id;
end;
$$;

create or replace function public.health_visit_void(p_actor uuid, p_id uuid, p_reason text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.health_actor_school(p_actor);
begin
  if length(btrim(coalesce(p_reason, ''))) not between 3 and 200 then
    raise exception 'give the reason (3 to 200 characters)' using errcode = '22023';
  end if;
  update public.health_visits set status = 'voided', void_reason = btrim(p_reason), updated_by = p_actor
  where id = p_id and school_id = v_school and status = 'recorded';
  if not found then
    raise exception 'health visit not found or already voided' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, ip)
  values (v_school, p_actor, 'void', 'health_visits', p_id::text, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Logged reads (authenticated; volatile because each one writes an audit row)
-- ---------------------------------------------------------------------------
-- Visits of a range (Nepal days), filters outcome, q, voided; paged; one 'view' audit row.
create or replace function public.health_visit_list(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.health_reader_school();
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_outcome text := nullif(p_filter ->> 'outcome', '');
  v_q text := nullif(btrim(coalesce(p_filter ->> 'q', '')), '');
  v_voided boolean := coalesce((p_filter ->> 'voided')::boolean, false);
  v_result jsonb;
begin
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'choose a date range' using errcode = '22023';
  end if;
  v_result := (
    with f as (
      select v.*, s.student_no, s.full_name, s.residence_type, c.name as class_name, x.name as section_name,
        cb.full_name as created_by_name
      from public.health_visits v
      join public.students s on s.id = v.student_id
      left join public.classes c on c.id = s.class_id
      left join public.sections x on x.id = s.section_id
      left join public.profiles cb on cb.user_id = v.created_by
      where v.school_id = v_school and (v.visit_at at time zone 'Asia/Kathmandu')::date between p_from and p_to
        and (v_voided or v.status = 'recorded')
        and (v_outcome is null or v.outcome = v_outcome)
        and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'totals', (select jsonb_build_object(
          'rest', count(*) filter (where outcome = 'rest' and status = 'recorded'),
          'sent_home', count(*) filter (where outcome = 'sent_home' and status = 'recorded'),
          'hospital', count(*) filter (where outcome = 'hospital' and status = 'recorded'),
          'students', count(distinct student_id)) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.visit_at desc, y.id) from (
        select f.id, f.student_id, f.student_no, f.full_name, f.class_name, f.section_name, f.residence_type, f.visit_at,
          f.complaint, f.temperature_c, f.treatment, f.outcome, f.follow_up, f.status, f.void_reason, f.created_by_name
        from f order by f.visit_at desc, f.id limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), 'view', 'health_visits', 'list',
          jsonb_build_object('from', p_from, 'to', p_to, 'rows', jsonb_array_length(v_result -> 'rows')));
  return v_result;
end;
$$;

-- One student's health page: restricted fields (blood group, medical notes, emergency
-- contact) and visits, latest first (at most 100). One 'view' audit row naming the student.
create or replace function public.student_health(p_student uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.health_reader_school();
  v_s public.students;
begin
  select * into v_s from public.students where id = p_student and school_id = v_school and deleted_at is null;
  if v_s.id is null then
    return null;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), 'view', 'health_visits', p_student::text, jsonb_build_object('student', true));
  return jsonb_build_object(
    'student', jsonb_build_object('id', v_s.id, 'full_name', v_s.full_name, 'student_no', v_s.student_no,
      'blood_group', v_s.blood_group, 'medical_notes', v_s.medical_notes,
      'emergency_contact_name', v_s.emergency_contact_name, 'emergency_contact_phone', v_s.emergency_contact_phone,
      'emergency_contact_relation', v_s.emergency_contact_relation, 'residence_type', v_s.residence_type),
    'visits', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'visit_at', v.visit_at, 'complaint', v.complaint,
        'temperature_c', v.temperature_c, 'treatment', v.treatment, 'outcome', v.outcome, 'follow_up', v.follow_up,
        'status', v.status, 'void_reason', v.void_reason) order by v.visit_at desc)
      from (select * from public.health_visits z where z.student_id = p_student order by z.visit_at desc limit 100) v), '[]'::jsonb));
end;
$$;

-- Students of the school for the health room picker (health readers only), max 20; not logged
-- (names and numbers only, the same as the student list).
create or replace function public.health_student_options(p_q text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.health_reader_school();
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  return jsonb_build_object('rows', coalesce((select jsonb_agg(jsonb_build_object('value', y.id,
      'label', y.full_name || ' (' || y.student_no || ')') order by y.full_name) from (
    select s.id, s.full_name, s.student_no from public.students s
    where s.school_id = v_school and s.deleted_at is null and s.status = 'active'
      and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%')
    order by s.full_name limit 20) y), '[]'::jsonb));
end;
$$;

-- Students resting in the health room on a date (for the night roll call): ids only.
create or replace function public.health_resting_on(p_school uuid, p_date date)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct v.student_id from public.health_visits v
  where v.school_id = p_school and v.status = 'recorded' and v.outcome = 'rest'
    and (v.visit_at at time zone 'Asia/Kathmandu')::date = p_date;
$$;

-- Night roll call sheet (T6.2 / T6.4) plus health_rest: true when the student rests in the
-- health room that day. No complaint, treatment or other medical detail reaches the warden.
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
                        else jsonb_build_object('id', op.id, 'reason', op.reason, 'return_date', op.return_date) end,
        'health_rest', s.id in (select public.health_resting_on(v_school, p_date)))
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

-- get_me(): also says whether the user is health room staff (menu). Same body as T6.1 plus 'isHealthStaff'.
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
    'isWarden', exists (select 1 from public.warden_hostels_of(p.user_id)),
    'isHealthStaff', exists (select 1 from public.health_staff h where h.school_id = p.school_id
                             and h.user_id = p.user_id and h.removed_at is null)
  )
  from public.profiles p
  join public.schools s on s.id = p.school_id
  where p.user_id = auth.uid() and p.status = 'active';
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first.
-- ---------------------------------------------------------------------------
revoke execute on function public.health_actor_school(uuid) from public, anon, authenticated;
revoke execute on function public.health_reader_school() from public, anon, authenticated;
revoke execute on function public.health_staff_add(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.health_staff_remove(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.health_staff_list() from public, anon;
revoke execute on function public.health_visit_check(jsonb) from public, anon, authenticated;
revoke execute on function public.health_visit_save(uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.health_visit_void(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.health_visit_list(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.student_health(uuid) from public, anon;
revoke execute on function public.health_student_options(text) from public, anon;
revoke execute on function public.health_resting_on(uuid, date) from public, anon, authenticated;
revoke execute on function public.night_roll_sheet(uuid, date) from public, anon;
revoke execute on function public.get_me() from public, anon;

grant execute on function public.health_staff_add(uuid, uuid, text) to service_role;
grant execute on function public.health_staff_remove(uuid, uuid, text) to service_role;
grant execute on function public.health_visit_save(uuid, uuid, uuid, jsonb, text) to service_role;
grant execute on function public.health_visit_void(uuid, uuid, text, text) to service_role;
grant execute on function public.health_staff_list() to authenticated;
grant execute on function public.health_visit_list(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.student_health(uuid) to authenticated;
grant execute on function public.health_student_options(text) to authenticated;
grant execute on function public.night_roll_sheet(uuid, date) to authenticated;
grant execute on function public.get_me() to authenticated;
