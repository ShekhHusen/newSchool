-- Fixes A (D-147, owner's Later-fix list 2026-11-28). Small fixes, no new feature.
-- A1 Double click: laundry add, guardian visit add and health visit save take a request id
--    made when the form opens; (school_id, request_id) is unique; the same id again returns
--    the first row (idempotent), never a second one.
-- A2 Receipt reprint: receipt_print_log (insert-only) gets a row each time a student or
--    journal receipt print page opens (Owner, Manager, Accountant); a second and later print
--    is marked DUPLICATE on paper; every print is audited.
-- A3 Outpass: (a) approved but never Out after the return date = "expired" (does not block a
--    new outpass, listed, audited); (b) a student who leaves the hostel (vacate, left, TC):
--    Out = Returned "Student left the hostel", Requested / Approved = Cancelled, audited;
--    (c) a pick-up person who is not a saved guardian needs a confirm and gets a badge.
-- A4 Health room: optional "rest until" (at most 14 days after the visit day); the night roll
--    call pre-fills Sick from the visit day to that date (remark "Health room" only).
-- A5 Night attendance: a warden's night older than 7 days is refused with a plain message
--    (shown on Pending Sync); night_roll_calls counts only the night's roster.
-- Writes: service role with the actor checked inside; reads: authenticated, checked inside;
-- RLS on every new table; school_id everywhere; every change audited (D-072).

-- ===========================================================================
-- A1. Request ids (idempotent adds)
-- ===========================================================================
alter table public.laundry_logs add column request_id uuid;
alter table public.guardian_visits add column request_id uuid;
alter table public.health_visits add column request_id uuid;
create unique index laundry_logs_request_key on public.laundry_logs (school_id, request_id) where request_id is not null;
create unique index guardian_visits_request_key on public.guardian_visits (school_id, request_id) where request_id is not null;
create unique index health_visits_request_key on public.health_visits (school_id, request_id) where request_id is not null;

-- Laundry: same body as T6.3 plus p_request_id (the same id again = the first row's id).
drop function public.laundry_add(uuid, uuid, uuid, date, integer, text, text);
create function public.laundry_add(
  p_actor uuid, p_hostel uuid, p_student uuid, p_given_on date, p_items integer, p_note text default null,
  p_ip text default null, p_request_id uuid default null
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
  if p_request_id is not null then
    select id into v_id from public.laundry_logs where school_id = v_school and request_id = p_request_id;
    if v_id is not null then
      return v_id;
    end if;
  end if;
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
  insert into public.laundry_logs (school_id, hostel_id, student_id, given_on, items_count, note, created_by, updated_by, request_id)
  values (v_school, p_hostel, p_student, p_given_on, p_items, nullif(btrim(coalesce(p_note, '')), ''), p_actor, p_actor, p_request_id)
  on conflict (school_id, request_id) where request_id is not null do nothing
  returning id into v_id;
  if v_id is null then
    -- A second click that raced the first: the first one's row.
    select id into v_id from public.laundry_logs where school_id = v_school and request_id = p_request_id;
    return v_id;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'laundry_logs', v_id::text,
          jsonb_build_object('student_id', p_student, 'given_on', p_given_on, 'items', p_items), p_ip);
  return v_id;
end;
$$;

-- Guardian visit: same body as T6.4 plus p_request_id. A repeat answers the first visit
-- with duplicate = true (an UNREGISTERED_VISITOR refusal saves nothing, so its confirm may
-- send the same id).
drop function public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text);
create function public.guardian_visit_add(
  p_actor uuid, p_hostel uuid, p_student uuid, p_visitor_name text, p_relation text, p_phone text,
  p_purpose text, p_time_in timestamptz, p_confirm_unregistered boolean default false, p_ip text default null,
  p_request_id uuid default null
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
  v_old public.guardian_visits;
begin
  if p_request_id is not null then
    select * into v_old from public.guardian_visits where school_id = v_school and request_id = p_request_id;
    if v_old.id is not null then
      return jsonb_build_object('id', v_old.id, 'registered', v_old.guardian_id is not null, 'duplicate', true);
    end if;
  end if;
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
  v_guardian := public.saved_guardian_of(p_student, p_visitor_name, p_phone);
  if v_guardian is null and not coalesce(p_confirm_unregistered, false) then
    raise exception 'UNREGISTERED_VISITOR: % is not a guardian saved on this student; confirm to let the visit go ahead',
      btrim(p_visitor_name) using errcode = 'P0001';
  end if;
  insert into public.guardian_visits (school_id, hostel_id, student_id, visitor_name, relation, phone, purpose,
    guardian_id, unregistered_confirmed, time_in, created_by, request_id)
  values (v_school, p_hostel, p_student, btrim(p_visitor_name), nullif(btrim(coalesce(p_relation, '')), ''),
    nullif(btrim(coalesce(p_phone, '')), ''), nullif(btrim(coalesce(p_purpose, '')), ''), v_guardian,
    v_guardian is null, v_in, p_actor, p_request_id)
  on conflict (school_id, request_id) where request_id is not null do nothing
  returning id into v_id;
  if v_id is null then
    select * into v_old from public.guardian_visits where school_id = v_school and request_id = p_request_id;
    return jsonb_build_object('id', v_old.id, 'registered', v_old.guardian_id is not null, 'duplicate', true);
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'create', 'guardian_visits', v_id::text,
          jsonb_build_object('student_id', p_student, 'registered', v_guardian is not null), p_ip);
  return jsonb_build_object('id', v_id, 'registered', v_guardian is not null, 'duplicate', false);
end;
$$;

-- The guardian saved on a student that a person is (phone: last 10 digits, phone or
-- alternate phone; or the same name). Null = not a saved guardian. Shared by the visit log
-- and the outpass pick-up (A3c).
create or replace function public.saved_guardian_of(p_student uuid, p_name text, p_phone text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select g.id from public.student_guardians g
  where g.student_id = p_student and g.deleted_at is null
    and ((public.phone_key(p_phone) is not null
          and public.phone_key(p_phone) in (public.phone_key(g.phone), public.phone_key(g.alt_phone)))
         or (nullif(btrim(coalesce(p_name, '')), '') is not null and lower(btrim(g.full_name)) = lower(btrim(p_name))))
  order by g.is_primary desc, g.created_at limit 1;
$$;

-- ===========================================================================
-- A4. Health room: rest until (and A1 request id on the visit save)
-- ===========================================================================
alter table public.health_visits add column rest_until date;
alter table public.health_visits add constraint health_visits_rest_until check (rest_until is null or outcome = 'rest');

-- Same body as T6.5 plus rest_until (only with the outcome rest; from the visit day to 14
-- days after it; changing the outcome away from rest clears it) and p_request_id (create).
drop function public.health_visit_save(uuid, uuid, uuid, jsonb, text);
create function public.health_visit_save(
  p_actor uuid, p_id uuid, p_student uuid, p_values jsonb, p_ip text default null, p_request_id uuid default null
)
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
  v_rest date;
  v_outcome text;
  v_day date;
  v_id uuid := p_id;
begin
  for v_key in select jsonb_object_keys(coalesce(p_values, '{}'::jsonb)) loop
    if not (v_key = any (array['visit_at', 'complaint', 'temperature_c', 'treatment', 'outcome', 'follow_up', 'rest_until'])) then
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
  if p_values ? 'rest_until' then
    v_rest := nullif(p_values ->> 'rest_until', '')::date;
  end if;
  if v_id is null then
    if p_request_id is not null then
      select id into v_id from public.health_visits where school_id = v_school and request_id = p_request_id;
      if v_id is not null then
        return v_id;
      end if;
    end if;
    if not exists (select 1 from public.students where id = p_student and school_id = v_school and deleted_at is null) then
      raise exception 'student not found' using errcode = 'P0002';
    end if;
    if not (p_values ? 'complaint' and p_values ? 'outcome') then
      raise exception 'write the complaint and choose the outcome' using errcode = '22023';
    end if;
    v_outcome := p_values ->> 'outcome';
    v_day := (coalesce(v_at, now()) at time zone 'Asia/Kathmandu')::date;
    perform public.health_rest_until_check(v_outcome, v_day, v_rest);
    insert into public.health_visits (school_id, student_id, visit_at, complaint, temperature_c, treatment, outcome,
      follow_up, rest_until, created_by, updated_by, request_id)
    values (v_school, p_student, coalesce(v_at, now()), btrim(p_values ->> 'complaint'),
      nullif(p_values ->> 'temperature_c', '')::numeric, nullif(btrim(coalesce(p_values ->> 'treatment', '')), ''),
      v_outcome, nullif(btrim(coalesce(p_values ->> 'follow_up', '')), ''), v_rest, p_actor, p_actor, p_request_id)
    on conflict (school_id, request_id) where request_id is not null do nothing
    returning id into v_id;
    if v_id is null then
      select id into v_id from public.health_visits where school_id = v_school and request_id = p_request_id;
      return v_id;
    end if;
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
    values (v_school, p_actor, 'create', 'health_visits', v_id::text,
            jsonb_build_object('student_id', p_student, 'outcome', v_outcome, 'rest_until', v_rest), p_ip);
    return v_id;
  end if;
  select * into v_old from public.health_visits where id = v_id and school_id = v_school for update;
  if v_old.id is null then
    raise exception 'health visit not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'voided' then
    raise exception 'a voided visit cannot be changed' using errcode = '22023';
  end if;
  v_outcome := coalesce(p_values ->> 'outcome', v_old.outcome);
  if not (p_values ? 'rest_until') then
    v_rest := case when v_outcome = 'rest' then v_old.rest_until end;
  end if;
  v_day := (coalesce(v_at, v_old.visit_at) at time zone 'Asia/Kathmandu')::date;
  perform public.health_rest_until_check(v_outcome, v_day, v_rest);
  update public.health_visits set
    visit_at = coalesce(v_at, visit_at),
    complaint = case when p_values ? 'complaint' then btrim(p_values ->> 'complaint') else complaint end,
    temperature_c = case when p_values ? 'temperature_c' then nullif(p_values ->> 'temperature_c', '')::numeric else temperature_c end,
    treatment = case when p_values ? 'treatment' then nullif(btrim(coalesce(p_values ->> 'treatment', '')), '') else treatment end,
    outcome = v_outcome,
    follow_up = case when p_values ? 'follow_up' then nullif(btrim(coalesce(p_values ->> 'follow_up', '')), '') else follow_up end,
    rest_until = v_rest,
    updated_by = p_actor
  where id = v_id;
  -- The audit row names the fields that changed, never their medical text.
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'update', 'health_visits', v_id::text,
          jsonb_build_object('student_id', v_old.student_id, 'fields', (select jsonb_agg(k order by k) from jsonb_object_keys(p_values) k),
            'rest_until', v_rest), p_ip);
  return v_id;
end;
$$;

-- Rest until: only for "rest in the health room", from the visit day to 14 days after it.
create or replace function public.health_rest_until_check(p_outcome text, p_day date, p_rest date)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_rest is null then
    return;
  end if;
  if p_outcome is distinct from 'rest' then
    raise exception 'rest until is only for the outcome "rest in the health room"' using errcode = '22023';
  end if;
  if p_rest < p_day or p_rest > p_day + 14 then
    raise exception 'rest until is from the visit day to 14 days after it' using errcode = '22023';
  end if;
end;
$$;

-- Students resting in the health room on a date (night roll call): a recorded visit with the
-- outcome rest whose day is on or before the date and whose rest until (or the visit day
-- itself) is on or after it. Ids only.
create or replace function public.health_resting_on(p_school uuid, p_date date)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct v.student_id from public.health_visits v
  where v.school_id = p_school and v.status = 'recorded' and v.outcome = 'rest'
    and (v.visit_at at time zone 'Asia/Kathmandu')::date <= p_date
    and coalesce(v.rest_until, (v.visit_at at time zone 'Asia/Kathmandu')::date) >= p_date
    and v.visit_at >= (p_date - 15)::timestamp at time zone 'Asia/Kathmandu';
$$;

-- List (T6.5) with rest_until in the rows.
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
          f.complaint, f.temperature_c, f.treatment, f.outcome, f.follow_up, f.rest_until, f.status, f.void_reason,
          f.created_by_name
        from f order by f.visit_at desc, f.id limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), 'view', 'health_visits', 'list',
          jsonb_build_object('from', p_from, 'to', p_to, 'rows', jsonb_array_length(v_result -> 'rows')));
  return v_result;
end;
$$;

-- Student health page (T6.5) with rest_until on each visit.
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
        'rest_until', v.rest_until, 'status', v.status, 'void_reason', v.void_reason) order by v.visit_at desc)
      from (select * from public.health_visits z where z.student_id = p_student order by z.visit_at desc limit 100) v), '[]'::jsonb));
end;
$$;

-- ===========================================================================
-- A2. Receipt print log (insert-only) and the DUPLICATE mark
-- ===========================================================================
create table public.receipt_print_log (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  receipt_kind text not null check (receipt_kind in ('student', 'journal')),
  receipt_id uuid not null,
  printed_by uuid references auth.users (id),
  printed_at timestamptz not null default now()
);
create index receipt_print_log_receipt_idx on public.receipt_print_log (school_id, receipt_kind, receipt_id, printed_at);
create index receipt_print_log_printed_by_idx on public.receipt_print_log (printed_by);

alter table public.receipt_print_log enable row level security;
revoke all on public.receipt_print_log from public, anon, authenticated;
grant select on public.receipt_print_log to authenticated;
grant select, insert on public.receipt_print_log to service_role;
-- Supabase's default privileges give the service role everything on a new table; take the
-- changes back too (the trigger below refuses them for every role anyway).
revoke update, delete, truncate on public.receipt_print_log from service_role;
create policy receipt_print_log_select on public.receipt_print_log for select to authenticated
  using (school_id = (select public.auth_school_id()) and public.is_office());

-- Insert-only for every role, the database admin included (like audit_logs).
create or replace function public.receipt_print_log_block_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'receipt_print_log is insert-only' using errcode = '42501';
end;
$$;
create trigger receipt_print_log_no_update before update or delete on public.receipt_print_log
  for each row execute function public.receipt_print_log_block_change();
create trigger receipt_print_log_no_truncate before truncate on public.receipt_print_log
  for each statement execute function public.receipt_print_log_block_change();

-- One print of a receipt (the print page opened): Owner, Manager or Accountant of the
-- receipt's school. Logs it, audits it ('print' the first time, 'reprint' after) and says
-- which print this is: print_no 1 = the original, 2 = printed again once, and so on.
create or replace function public.receipt_print_mark(p_actor uuid, p_kind text, p_id uuid, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_no text;
  v_before integer;
  v_first timestamptz;
  v_at timestamptz;
begin
  if p_kind = 'student' then
    select receipt_no into v_no from public.payments where id = p_id and school_id = v_school;
  elsif p_kind = 'journal' then
    select receipt_no into v_no from public.journal_receipts where id = p_id and school_id = v_school;
  else
    raise exception 'the receipt kind is student or journal' using errcode = '22023';
  end if;
  if v_no is null then
    raise exception 'receipt not found' using errcode = 'P0002';
  end if;
  -- Two print pages opened at once still get print numbers 1 and 2.
  perform pg_advisory_xact_lock(hashtextextended('receipt_print:' || p_id::text, 0));
  select count(*), min(printed_at) into v_before, v_first from public.receipt_print_log
  where school_id = v_school and receipt_kind = p_kind and receipt_id = p_id;
  insert into public.receipt_print_log (school_id, receipt_kind, receipt_id, printed_by)
  values (v_school, p_kind, p_id, p_actor)
  returning printed_at into v_at;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, case when v_before = 0 then 'print' else 'reprint' end,
          case when p_kind = 'student' then 'payments' else 'journal_receipts' end, p_id::text,
          jsonb_build_object('receipt_no', v_no, 'print_no', v_before + 1), p_ip);
  return jsonb_build_object('receipt_no', v_no, 'print_no', v_before + 1, 'duplicate', v_before > 0,
    'reprints', v_before, 'printed_at', v_at, 'first_printed_at', coalesce(v_first, v_at));
end;
$$;

-- ===========================================================================
-- A3. Outpass: expired (not used), student left the hostel, pick-up person check
-- ===========================================================================
alter table public.outpasses drop constraint outpasses_status_check;
alter table public.outpasses add constraint outpasses_status_check
  check (status in ('requested', 'approved', 'rejected', 'cancelled', 'out', 'returned', 'expired'));
alter table public.outpasses add column return_note text check (return_note is null or length(return_note) <= 200);
alter table public.outpasses add column expired_at timestamptz;
alter table public.outpasses add column pickup_guardian_id uuid references public.student_guardians (id);
alter table public.outpasses add column pickup_unregistered boolean not null default false;
create index outpasses_pickup_guardian_idx on public.outpasses (pickup_guardian_id);
create index outpasses_approved_return_idx on public.outpasses (school_id, return_date) where status = 'approved';

-- Approved outpasses of a school (or of one student) whose return date has passed without
-- the student going Out become "expired" (not used). Audited with no user (the database
-- did it). Internal: called by the request, the step and the list sweep.
create or replace function public.outpass_expire_core(p_school uuid, p_student uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_today date := public.kathmandu_today();
  v_count integer;
begin
  with x as (
    update public.outpasses set status = 'expired', expired_at = now()
    where school_id = p_school and status = 'approved' and return_date < v_today
      and (p_student is null or student_id = p_student)
    returning id, school_id, return_date
  ), a as (
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after)
    select x.school_id, null::uuid, 'expire', 'outpasses', x.id::text, jsonb_build_object('status', 'approved'),
      jsonb_build_object('status', 'expired', 'note', 'Not used by the return date ' || x.return_date)
    from x
    returning 1
  )
  select count(*)::integer into v_count from a;
  return v_count;
end;
$$;

-- The list sweep (GET /api/v1/outpasses): an Owner, a Manager or a warden of the school.
create or replace function public.outpass_expire_unused(p_actor uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]);
begin
  if not public.actor_is_owner_or_manager(p_actor, v_school)
     and not exists (select 1 from public.warden_hostels_of(p_actor)) then
    raise exception 'only the Owner, the Manager or a warden can see outpasses' using errcode = '42501';
  end if;
  return public.outpass_expire_core(v_school, null);
end;
$$;

-- Request (T6.4) plus: the student's unused approved outpasses past their return date are
-- expired first (they do not block a new one); a pick-up person who is not a saved guardian
-- of the student (name or phone) is UNSAVED_PICKUP until p_confirm_pickup, then marked.
drop function public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text);
create function public.outpass_request(
  p_actor uuid, p_hostel uuid, p_student uuid, p_out_date date, p_return_date date, p_reason text,
  p_pickup_by text default null, p_pickup_phone text default null, p_ip text default null,
  p_confirm_pickup boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.hostel_actor_check(p_actor, p_hostel);
  v_today date := public.kathmandu_today();
  v_pick_name text := nullif(btrim(coalesce(p_pickup_by, '')), '');
  v_pick_phone text := nullif(btrim(coalesce(p_pickup_phone, '')), '');
  v_guardian uuid;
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
  perform public.outpass_expire_core(v_school, p_student);
  if exists (select 1 from public.outpasses where student_id = p_student and status in ('requested', 'approved', 'out')) then
    raise exception 'OPEN_OUTPASS: this student already has an open outpass' using errcode = 'P0001';
  end if;
  if v_pick_name is not null or v_pick_phone is not null then
    v_guardian := public.saved_guardian_of(p_student, v_pick_name, v_pick_phone);
    if v_guardian is null and not coalesce(p_confirm_pickup, false) then
      raise exception 'UNSAVED_PICKUP: % is not a guardian saved on this student; confirm to let them pick the student up',
        coalesce(v_pick_name, v_pick_phone) using errcode = 'P0001';
    end if;
  end if;
  begin
    insert into public.outpasses (school_id, hostel_id, student_id, out_date, return_date, reason, pickup_by, pickup_phone,
      pickup_guardian_id, pickup_unregistered, requested_by)
    values (v_school, p_hostel, p_student, p_out_date, p_return_date, btrim(p_reason), v_pick_name, v_pick_phone,
      v_guardian, (v_pick_name is not null or v_pick_phone is not null) and v_guardian is null, p_actor)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'OPEN_OUTPASS: this student already has an open outpass' using errcode = 'P0001';
  end;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'request', 'outpasses', v_id::text,
          jsonb_build_object('student_id', p_student, 'out_date', p_out_date, 'return_date', p_return_date,
            'pickup_saved_guardian', case when v_pick_name is null and v_pick_phone is null then null else v_guardian is not null end), p_ip);
  return v_id;
end;
$$;

-- One step (T6.4) plus: an approved outpass past its return date cannot be marked Out
-- (expired, not used); the student must ask for a new one.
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
    if v_o.status = 'approved' and v_today > v_o.return_date then
      raise exception 'STEP_NOT_ALLOWED: this outpass expired on % without being used; request a new one', v_o.return_date + 1
        using errcode = 'P0001';
    end if;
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

-- A student's stay ends (vacate, left, TC, passed out; not a move to another bed): an Out
-- outpass is Returned with "Student left the hostel" (not late), a Requested or Approved one
-- is Cancelled with the same note. One audit row each.
create or replace function public.outpasses_close_on_hostel_end()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_note constant text := 'Student left the hostel';
  v_today date := public.kathmandu_today();
begin
  with r as (
    update public.outpasses set status = 'returned', returned_at = now(),
      returned_on = greatest(least(new.end_date + 1, v_today), (out_at at time zone 'Asia/Kathmandu')::date),
      returned_by = new.ended_by, late = false, return_note = v_note
    where student_id = new.student_id and school_id = new.school_id and status = 'out'
    returning id, school_id
  )
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after)
  select r.school_id, new.ended_by, 'returned', 'outpasses', r.id::text, jsonb_build_object('status', 'out'),
    jsonb_build_object('status', 'returned', 'note', v_note, 'late', false)
  from r;
  with p as (
    select id, status as old_status from public.outpasses
    where student_id = new.student_id and school_id = new.school_id and status in ('requested', 'approved')
  ), c as (
    update public.outpasses o set status = 'cancelled', decision_note = v_note, decided_by = new.ended_by, decided_at = now()
    from p
    where o.id = p.id
    returning o.id, o.school_id, p.old_status
  )
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after)
  select c.school_id, new.ended_by, 'cancel', 'outpasses', c.id::text, jsonb_build_object('status', c.old_status),
    jsonb_build_object('status', 'cancelled', 'note', v_note)
  from c;
  return new;
end;
$$;

create trigger student_hostel_close_outpasses after update of status on public.student_hostel
  for each row when (old.status = 'active' and new.status = 'ended' and new.end_reason is distinct from 'moved')
  execute function public.outpasses_close_on_hostel_end();

-- List (T6.4) plus: expired (status expired, or approved past the return date before the
-- sweep), listed on the day after its return date; return_note; the pick-up check.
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
    with b as (
      select o.*, (o.status = 'expired' or (o.status = 'approved' and v_today > o.return_date)) as expired
      from public.outpasses o
      where o.school_id = v_school and public.night_readable(o.hostel_id)
    ), f as (
      select b.*, s.student_no, s.full_name, h.name as hostel_name, rq.full_name as requested_by_name,
        dc.full_name as decided_by_name,
        (b.status = 'out' and v_today > b.return_date) as overdue
      from b
      join public.students s on s.id = b.student_id
      join public.hostels h on h.id = b.hostel_id
      left join public.profiles rq on rq.user_id = b.requested_by
      left join public.profiles dc on dc.user_id = b.decided_by
      where (b.out_date between p_from and p_to
             or (b.status in ('requested', 'approved', 'out') and not b.expired)
             or (b.expired and b.return_date + 1 between p_from and p_to))
        and (v_hostel is null or b.hostel_id = v_hostel)
        and (v_status is null
             or (v_status = 'expired' and b.expired)
             or (v_status = 'approved' and b.status = 'approved' and not b.expired)
             or (v_status not in ('expired', 'approved') and b.status = v_status)
             or (v_status = 'overdue' and b.status = 'out' and v_today > b.return_date))
        and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.student_no ilike v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'can_decide', v_office,
      'totals', (select jsonb_build_object(
          'requested', count(*) filter (where status = 'requested'),
          'approved', count(*) filter (where status = 'approved' and not expired),
          'out', count(*) filter (where status = 'out'),
          'overdue', count(*) filter (where overdue),
          'returned', count(*) filter (where status = 'returned'),
          'late', count(*) filter (where status = 'returned' and late),
          'expired', count(*) filter (where expired)) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.sort_key, y.out_date desc, y.full_name, y.id) from (
        select f.id, f.hostel_id, f.hostel_name, f.student_id, f.student_no, f.full_name, f.out_date, f.return_date,
          f.reason, f.pickup_by, f.pickup_phone, f.pickup_unregistered,
          case when f.expired then 'expired' else f.status end as status, f.decision_note, f.return_note,
          f.requested_by_name, f.decided_by_name, f.out_at, f.returned_at, f.returned_on, f.late, f.overdue, f.expired,
          case when f.expired then 3 when f.status = 'requested' then 0 when f.status = 'out' then 1
               when f.status = 'approved' then 2 else 3 end as sort_key
        from f order by case when f.expired then 3 when f.status = 'requested' then 0 when f.status = 'out' then 1
               when f.status = 'approved' then 2 else 3 end,
          f.out_date desc, f.full_name, f.id
        limit v_limit offset greatest(coalesce(p_offset, 0), 0)) y), '[]'::jsonb)));
end;
$$;

-- Gate slip (T6.4) plus the expired status, return note and the pick-up check.
create or replace function public.outpass_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.night_assert_reader();
  v_today date := public.kathmandu_today();
begin
  return (select jsonb_build_object('id', o.id,
      'status', case when o.status = 'approved' and v_today > o.return_date then 'expired' else o.status end,
      'out_date', o.out_date, 'return_date', o.return_date,
      'reason', o.reason, 'pickup_by', o.pickup_by, 'pickup_phone', o.pickup_phone,
      'pickup_unregistered', o.pickup_unregistered, 'decision_note', o.decision_note, 'return_note', o.return_note,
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

-- ===========================================================================
-- A5. Night attendance: plain 7-day message; roll call counts on the roster only
-- ===========================================================================
-- Same as T6.2; only the warden's older-than-7-days message changes. It reaches the
-- Pending Sync screen as it is (422), so it is written for the warden.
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
    raise exception 'this night is older than 7 days. Ask the Manager to mark it' using errcode = '22023';
  end if;
  return v_school;
end;
$$;

-- Roll calls of one night (T6.2): every count is over the students on that night's roster
-- (a mark of a student who has since left the roster no longer counts).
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
      select h.id, h.name, h.hostel_type
      from public.hostels h
      where h.school_id = v_school and h.deleted_at is null and public.night_readable(h.id)
      order by h.name limit 100),
    c as (
      select h.id, h.name, h.hostel_type, m.*
      from h cross join lateral (
        select count(*) as students,
          count(n.id) as marked,
          count(*) filter (where n.status = 'present') as present,
          count(*) filter (where n.status = 'absent') as absent,
          count(*) filter (where n.status = 'on_leave') as on_leave,
          count(*) filter (where n.status = 'sick') as sick,
          max(n.marked_at) as last_marked_at
        from public.night_roster(h.id, p_date) r
        left join public.hostel_night_attendance n on n.student_id = r.student_id and n.date = p_date and n.hostel_id = h.id) m),
    f as (select * from c where students > 0 and (not coalesce(p_missing_only, false) or marked < students))
    select jsonb_build_object('date', p_date,
      'hostels', (select count(*) from f),
      'missing', (select count(*) from f where marked < students),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('hostel_id', f.id, 'hostel_name', f.name,
          'hostel_type', f.hostel_type, 'students', f.students, 'marked', f.marked, 'missing', f.students - f.marked,
          'present', f.present, 'absent', f.absent, 'on_leave', f.on_leave, 'sick', f.sick,
          'last_marked_at', f.last_marked_at) order by (f.marked < f.students) desc, f.name) from f), '[]'::jsonb)));
end;
$$;

-- ===========================================================================
-- Grants (D-072): revoke first; writes for the service role only.
-- ===========================================================================
revoke execute on function public.laundry_add(uuid, uuid, uuid, date, integer, text, text, uuid) from public, anon, authenticated;
revoke execute on function public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text, uuid) from public, anon, authenticated;
revoke execute on function public.saved_guardian_of(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.health_visit_save(uuid, uuid, uuid, jsonb, text, uuid) from public, anon, authenticated;
revoke execute on function public.health_rest_until_check(text, date, date) from public, anon, authenticated;
revoke execute on function public.health_resting_on(uuid, date) from public, anon, authenticated;
revoke execute on function public.health_visit_list(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.student_health(uuid) from public, anon;
revoke execute on function public.receipt_print_log_block_change() from public, anon, authenticated;
revoke execute on function public.receipt_print_mark(uuid, text, uuid, text) from public, anon, authenticated;
revoke execute on function public.outpass_expire_core(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.outpass_expire_unused(uuid) from public, anon, authenticated;
revoke execute on function public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.outpass_step(uuid, uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.outpasses_close_on_hostel_end() from public, anon, authenticated;
revoke execute on function public.outpass_list(date, date, jsonb, integer, integer) from public, anon;
revoke execute on function public.outpass_get(uuid) from public, anon;
revoke execute on function public.night_actor_check(uuid, uuid, date) from public, anon, authenticated;
revoke execute on function public.night_roll_calls(date, boolean) from public, anon;

grant execute on function public.laundry_add(uuid, uuid, uuid, date, integer, text, text, uuid) to service_role;
grant execute on function public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text, uuid) to service_role;
grant execute on function public.health_visit_save(uuid, uuid, uuid, jsonb, text, uuid) to service_role;
grant execute on function public.receipt_print_mark(uuid, text, uuid, text) to service_role;
grant execute on function public.outpass_expire_unused(uuid) to service_role;
grant execute on function public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text, boolean) to service_role;
grant execute on function public.outpass_step(uuid, uuid, text, text, text) to service_role;
grant execute on function public.health_visit_list(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.student_health(uuid) to authenticated;
grant execute on function public.outpass_list(date, date, jsonb, integer, integer) to authenticated;
grant execute on function public.outpass_get(uuid) to authenticated;
grant execute on function public.night_roll_calls(date, boolean) to authenticated;
