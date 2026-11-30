-- D-148 One teacher, two devices, the same sheet offline (owner's approval 2026-11-29).
-- * Every device makes a random device id once (IndexedDB) and sends it with each batch;
--   attendance_sync_batches and marks_sync_batches store it.
-- * student_attendance, hostel_night_attendance and marks keep client_marked_at and
--   device_id of the save that wrote the row. New nullable columns: existing rows stay
--   null, no data is rewritten.
-- * Rule (save functions): a queued row (with client_marked_at) of the SAME user from
--   ANOTHER device is not applied when the stored row is newer
--   (stored.client_marked_at > incoming.client_marked_at). It comes back in conflicts[]
--   with reason 'other_device' and the stored client time. The same device keeps the old
--   rule (its queue is oldest first); someone else's marks keep the old rule (D-140); a
--   stored row with a null time or device (old rows, old clients) keeps the old rule.
-- * An online Save sends no client_marked_at: it always applies (the teacher is looking at
--   the sheet now) and the row keeps the server time as client_marked_at.
-- * The same values again are still skipped; when the same user confirms them from another
--   device later, only client_marked_at / device_id move forward (no mark change).
-- * The client time is clamped to the server time (never in the future).
-- * Known gap: clearing a marks cell deletes the row, so its time is gone; an older queued
--   mark of the other device is then applied (owner's decision 2026-11-29: kept as is).
-- * Signatures: the save / sync functions get a last parameter p_device uuid default null;
--   the old ones are dropped (an overload would make named calls ambiguous). Grants per
--   D-072: service role only. Employee attendance is not changed.

-- ---------------------------------------------------------------------------
-- Columns (nullable, no default, no backfill)
-- ---------------------------------------------------------------------------
alter table public.student_attendance
  add column client_marked_at timestamptz,
  add column device_id uuid;
alter table public.hostel_night_attendance
  add column client_marked_at timestamptz,
  add column device_id uuid;
alter table public.marks
  add column client_marked_at timestamptz,
  add column device_id uuid;
alter table public.attendance_sync_batches add column device_id uuid;
alter table public.marks_sync_batches add column device_id uuid;

comment on column public.student_attendance.client_marked_at is
  'D-148: device time of the save that wrote the row (server time for an online Save); null on rows before D-148.';
comment on column public.student_attendance.device_id is 'D-148: random id of the device that saved the row.';
comment on column public.hostel_night_attendance.client_marked_at is
  'D-148: device time of the save that wrote the row (server time for an online Save); null on rows before D-148.';
comment on column public.hostel_night_attendance.device_id is 'D-148: random id of the device that saved the row.';
comment on column public.marks.client_marked_at is
  'D-148: device time of the save that wrote the row (server time for an online Save); null on rows before D-148.';
comment on column public.marks.device_id is 'D-148: random id of the device that saved the row.';

drop function public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text);
drop function public.student_attendance_save(uuid, uuid, date, jsonb, text);
drop function public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text);
drop function public.night_attendance_save(uuid, uuid, date, jsonb, text);
drop function public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text);

-- Same user, another device, stored mark newer than the incoming queued one?
create or replace function public.newer_on_other_device(
  p_actor uuid, p_device uuid, p_at timestamptz,
  p_stored_by uuid, p_stored_device uuid, p_stored_at timestamptz)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_at is not null and p_device is not null and p_stored_device is not null
     and p_stored_at is not null and p_stored_by = p_actor
     and p_stored_device <> p_device and p_stored_at > p_at;
$$;

-- Same values from the same user on another device, later: move the time forward only.
create or replace function public.confirms_on_other_device(
  p_actor uuid, p_device uuid, p_stamp timestamptz,
  p_stored_by uuid, p_stored_device uuid, p_stored_at timestamptz)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p_device is not null and p_stored_by = p_actor
     and p_stored_device is distinct from p_device
     and (p_stored_at is null or p_stamp > p_stored_at);
$$;

-- ---------------------------------------------------------------------------
-- Student attendance
-- ---------------------------------------------------------------------------
create or replace function public.student_attendance_save(
  p_actor uuid, p_section uuid, p_date date, p_rows jsonb, p_ip text default null,
  p_device uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.student_attendance_check(p_actor, p_section, p_date);
  v_class uuid := (select class_id from public.sections where id = p_section);
  v_bad text;
  v_count integer;
  v_distinct integer;
  v_applied integer;
  v_skipped integer;
  v_conflicts jsonb;
begin
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0
     or jsonb_array_length(p_rows) > 300 then
    raise exception 'send between 1 and 300 rows' using errcode = '22023';
  end if;

  select count(*), count(distinct m.student_id) into v_count, v_distinct
  from jsonb_to_recordset(p_rows) as m(student_id uuid);
  if v_count <> v_distinct then
    raise exception 'a student is listed twice' using errcode = '22023';
  end if;

  select m.student_id::text into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid)
  where m.student_id is null or not exists (
    select 1 from public.students st where st.id = m.student_id and st.school_id = v_school
      and st.deleted_at is null
      and ((st.section_id = p_section and st.status = 'active' and st.joined_on <= p_date)
           or exists (select 1 from public.student_attendance a
                      where a.student_id = st.id and a.date = p_date and a.section_id = p_section)))
  limit 1;
  if v_bad is not null then
    raise exception 'a student is not in this section on this day' using errcode = '22023';
  end if;
  select coalesce(m.student_id::text, '?') into v_bad
  from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text)
  where m.type_id is null or length(btrim(coalesce(m.remark, ''))) > 200 or not exists (
    select 1 from public.attendance_types t where t.id = m.type_id and t.school_id = v_school
      and t.is_active and t.applies_to in ('student', 'both'))
  limit 1;
  if v_bad is not null then
    raise exception 'choose Present, Absent or Leave for every student (remark up to 200 characters)'
      using errcode = '22023';
  end if;

  -- Lock the stored rows so the comparison below sees the latest committed marks.
  perform 1 from public.student_attendance a
  where a.date = p_date and a.student_id in (select m.student_id from jsonb_to_recordset(p_rows) as m(student_id uuid))
  for update;

  -- Judge every row against the stored mark, write the applied ones, count the rest.
  with i as (
    select m.student_id as id, m.type_id, nullif(btrim(coalesce(m.remark, '')), '') as remark,
           case when m.client_marked_at is null then null
                else least(m.client_marked_at, clock_timestamp()) end as at
    from jsonb_to_recordset(p_rows) as m(student_id uuid, type_id uuid, remark text, client_marked_at timestamptz)
  ), j as (
    select i.id, i.type_id, i.remark, coalesce(i.at, now()) as stamp,
           a.type_id as cur_type, a.remark as cur_remark,
           a.marked_at as cur_at, a.client_marked_at as cur_client_at, p.full_name as cur_by_name,
           case when a.id is null then 'apply'
                when (a.type_id, a.remark) is not distinct from (i.type_id, i.remark) then
                  case when public.confirms_on_other_device(p_actor, p_device, coalesce(i.at, now()),
                         a.marked_by, a.device_id, a.client_marked_at) then 'touch' else 'skip' end
                when public.newer_on_other_device(p_actor, p_device, i.at, a.marked_by, a.device_id,
                       a.client_marked_at) then 'other_device'
                when i.at is not null and a.marked_at >= i.at and a.marked_by is distinct from p_actor
                  then 'conflict'
                else 'apply' end as verdict
    from i
    left join public.student_attendance a on a.student_id = i.id and a.date = p_date
    left join public.profiles p on p.user_id = a.marked_by
  ), up as (
    insert into public.student_attendance as a
      (school_id, student_id, class_id, section_id, date, type_id, remark, source, marked_by, marked_at,
       client_marked_at, device_id)
    select v_school, j.id, v_class, p_section, p_date, j.type_id, j.remark, 'manual', p_actor, now(),
           j.stamp, p_device
    from j where j.verdict = 'apply'
    on conflict (student_id, date) do update
      set type_id = excluded.type_id, remark = excluded.remark, source = 'manual',
          class_id = excluded.class_id, section_id = excluded.section_id,
          marked_by = excluded.marked_by, marked_at = excluded.marked_at,
          client_marked_at = excluded.client_marked_at, device_id = excluded.device_id
    returning 1
  ), touched as (
    -- Runs even though nothing reads it (data-modifying WITH runs once, always).
    update public.student_attendance a set client_marked_at = j.stamp, device_id = p_device
    from j where j.verdict = 'touch' and a.student_id = j.id and a.date = p_date
    returning 1
  )
  select (select count(*) from up)::integer,
         (count(*) filter (where j.verdict in ('skip', 'touch')))::integer,
         coalesce(jsonb_agg(jsonb_build_object(
           'id', j.id, 'type_id', j.cur_type, 'remark', j.cur_remark, 'marked_at', j.cur_at,
           'marked_by_name', j.cur_by_name,
           'reason', case when j.verdict = 'other_device' then 'other_device' else 'other_user' end,
           'client_marked_at', j.cur_client_at) order by j.id)
           filter (where j.verdict in ('conflict', 'other_device')), '[]'::jsonb)
  into v_applied, v_skipped, v_conflicts
  from j;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'student_attendance', p_section::text || ':' || p_date::text,
          jsonb_build_object('date', p_date, 'section_id', p_section, 'rows', v_count, 'changed', v_applied,
                             'conflicts', jsonb_array_length(v_conflicts), 'device_id', p_device,
                             'other_device', (select count(*) from jsonb_array_elements(v_conflicts) c
                                              where c->>'reason' = 'other_device')), p_ip);
  return jsonb_build_object('applied', v_applied, 'skipped', v_skipped, 'conflicts', v_conflicts,
                            'saved', v_count, 'changed', v_applied);
end;
$$;

-- One student batch (API PUT /attendance/students with batchId).
create or replace function public.student_attendance_sync(
  p_actor uuid, p_batch uuid, p_section uuid, p_date date, p_rows jsonb, p_ip text default null,
  p_device uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.student_attendance_check(p_actor, p_section, p_date);
  v_seen jsonb := public.attendance_batch_claim(p_actor, v_school, p_batch, 'students', p_section, p_date);
  v_result jsonb;
begin
  if v_seen is not null then
    return v_seen;
  end if;
  v_result := public.student_attendance_save(p_actor, p_section, p_date, p_rows, p_ip, p_device);
  update public.attendance_sync_batches set result = v_result, device_id = p_device where batch_id = p_batch;
  return v_result || jsonb_build_object('duplicate', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Night roll call
-- ---------------------------------------------------------------------------
create or replace function public.night_attendance_save(
  p_actor uuid, p_hostel uuid, p_date date, p_rows jsonb, p_ip text default null,
  p_device uuid default null)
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
    select i.id, i.status, i.remark, coalesce(i.at, now()) as stamp,
           a.status as cur_status, a.remark as cur_remark, a.marked_at as cur_at,
           a.client_marked_at as cur_client_at, p.full_name as cur_by_name,
           case when a.id is null then 'apply'
                when (a.status, a.remark, a.hostel_id) is not distinct from (i.status, i.remark, p_hostel) then
                  case when public.confirms_on_other_device(p_actor, p_device, coalesce(i.at, now()),
                         a.marked_by, a.device_id, a.client_marked_at) then 'touch' else 'skip' end
                when public.newer_on_other_device(p_actor, p_device, i.at, a.marked_by, a.device_id,
                       a.client_marked_at) then 'other_device'
                when i.at is not null and a.marked_at >= i.at and a.marked_by is distinct from p_actor then 'conflict'
                else 'apply' end as verdict
    from i
    left join public.hostel_night_attendance a on a.student_id = i.id and a.date = p_date
    left join public.profiles p on p.user_id = a.marked_by
  ), up as (
    insert into public.hostel_night_attendance as a
      (school_id, hostel_id, student_id, date, status, remark, marked_by, marked_at, client_marked_at, device_id)
    select v_school, p_hostel, j.id, p_date, j.status, j.remark, p_actor, now(), j.stamp, p_device
    from j where j.verdict = 'apply'
    on conflict (student_id, date) do update
      set hostel_id = excluded.hostel_id, status = excluded.status, remark = excluded.remark,
          marked_by = excluded.marked_by, marked_at = excluded.marked_at,
          client_marked_at = excluded.client_marked_at, device_id = excluded.device_id
    returning 1
  ), touched as (
    -- Runs even though nothing reads it (data-modifying WITH runs once, always).
    update public.hostel_night_attendance a set client_marked_at = j.stamp, device_id = p_device
    from j where j.verdict = 'touch' and a.student_id = j.id and a.date = p_date
    returning 1
  )
  select (select count(*) from up)::integer,
         (count(*) filter (where j.verdict in ('skip', 'touch')))::integer,
         coalesce(jsonb_agg(jsonb_build_object('id', j.id, 'status', j.cur_status, 'remark', j.cur_remark,
           'marked_at', j.cur_at, 'marked_by_name', j.cur_by_name,
           'reason', case when j.verdict = 'other_device' then 'other_device' else 'other_user' end,
           'client_marked_at', j.cur_client_at) order by j.id)
           filter (where j.verdict in ('conflict', 'other_device')), '[]'::jsonb)
  into v_applied, v_skipped, v_conflicts
  from j;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'mark', 'hostel_night_attendance', p_hostel::text || ':' || p_date::text,
          jsonb_build_object('date', p_date, 'hostel_id', p_hostel, 'rows', v_count, 'changed', v_applied,
                             'conflicts', jsonb_array_length(v_conflicts), 'device_id', p_device,
                             'other_device', (select count(*) from jsonb_array_elements(v_conflicts) c
                                              where c->>'reason' = 'other_device')), p_ip);
  return jsonb_build_object('applied', v_applied, 'skipped', v_skipped, 'conflicts', v_conflicts,
                            'saved', v_count, 'changed', v_applied);
end;
$$;

-- One night batch (offline queue / PUT with batchId): the first answer is returned again.
create or replace function public.night_attendance_sync(
  p_actor uuid, p_batch uuid, p_hostel uuid, p_date date, p_rows jsonb, p_ip text default null,
  p_device uuid default null)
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
  insert into public.attendance_sync_batches (batch_id, school_id, user_id, kind, hostel_id, date, device_id)
  values (p_batch, v_school, p_actor, 'night', p_hostel, p_date, p_device)
  on conflict (batch_id) do nothing;
  if not found then
    select * into v_row from public.attendance_sync_batches where batch_id = p_batch;
    if v_row.user_id <> p_actor or v_row.kind <> 'night' or v_row.school_id <> v_school
       or v_row.hostel_id is distinct from p_hostel or v_row.date <> p_date then
      raise exception 'this batch id is already used for other attendance' using errcode = '23505';
    end if;
    return coalesce(v_row.result, '{}'::jsonb) || jsonb_build_object('duplicate', true);
  end if;
  v_result := public.night_attendance_save(p_actor, p_hostel, p_date, p_rows, p_ip, p_device);
  update public.attendance_sync_batches set result = v_result where batch_id = p_batch;
  return v_result || jsonb_build_object('duplicate', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Marks
-- ---------------------------------------------------------------------------
create or replace function public.marks_save(
  p_actor uuid,
  p_batch uuid,
  p_exam_subject uuid,
  p_section uuid,
  p_rows jsonb,
  p_reason text default null,
  p_ip text default null,
  p_device uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.marks_actor_school(p_actor, p_exam_subject);
  v_es public.exam_subjects;
  v_exam public.exams;
  v_status text := public.marks_sheet_status(p_exam_subject, p_section);
  v_correction boolean := false;
  v_claim public.marks_sync_batches;
  v_row record;
  v_old public.marks;
  v_full numeric;
  v_at timestamptz;
  v_stamp timestamptz;
  v_applied integer := 0;
  v_unchanged integer := 0;
  v_other_device integer := 0;
  v_conflicts jsonb := '[]'::jsonb;
  v_changes jsonb := '[]'::jsonb;
  v_result jsonb;
begin
  if p_batch is null then
    raise exception 'batchId is required' using errcode = '22023';
  end if;
  select * into v_claim from public.marks_sync_batches where batch_id = p_batch;
  if v_claim.batch_id is not null then
    if v_claim.user_id <> p_actor or v_claim.exam_subject_id <> p_exam_subject
       or v_claim.section_id is distinct from p_section then
      raise exception 'this batch id is already used for other marks' using errcode = '23505';
    end if;
    return coalesce(v_claim.result, '{}'::jsonb) || jsonb_build_object('duplicate', true);
  end if;

  select * into v_es from public.exam_subjects where id = p_exam_subject;
  select * into v_exam from public.exams where id = v_es.exam_id;
  if v_exam.status <> 'open' then
    raise exception 'the exam is not open for marks' using errcode = '23514';
  end if;
  if p_section is not null and not exists (select 1 from public.sections
       where id = p_section and class_id = v_exam.class_id and school_id = v_school) then
    raise exception 'section not found in this class' using errcode = 'P0002';
  end if;
  if v_status <> 'open' then
    if not public.actor_is_owner(p_actor, v_school) then
      raise exception 'these marks are locked (%); ask the Owner or Manager to unlock', v_status
        using errcode = '23514';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
      raise exception 'give a reason to correct locked marks' using errcode = '22023';
    end if;
    v_correction := true;
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 2000 then
    raise exception 'send between 1 and 2000 marks' using errcode = '22023';
  end if;

  -- Validate every row first: the whole batch is refused on one bad row.
  for v_row in
    select x.* from jsonb_to_recordset(p_rows)
      as x(student_id uuid, component text, marks numeric, absent boolean, client_marked_at timestamptz)
  loop
    if v_row.student_id is null or not exists (
         select 1 from public.students s where s.id = v_row.student_id and s.school_id = v_school
           and s.class_id = v_exam.class_id and s.section_id is not distinct from p_section
           and s.status = 'active' and s.deleted_at is null) then
      raise exception 'a student is not in this class section' using errcode = '22023';
    end if;
    select full_marks into v_full from public.exam_subject_components
    where exam_subject_id = p_exam_subject and component = v_row.component;
    if v_full is null then
      raise exception 'component % is not in this subject''s Marks Setup', coalesce(v_row.component, '?')
        using errcode = '22023';
    end if;
    if coalesce(v_row.absent, false) and v_row.marks is not null then
      raise exception 'an absent student has no marks' using errcode = '22023';
    end if;
    if v_row.marks is not null and (v_row.marks < 0 or v_row.marks > v_full or v_row.marks <> round(v_row.marks, 2)) then
      raise exception 'marks must be from 0 to % (2 decimals) for %', v_full, v_row.component using errcode = '22023';
    end if;
  end loop;
  if (select count(*) <> count(distinct (x.student_id, x.component))
      from jsonb_to_recordset(p_rows) as x(student_id uuid, component text)) then
    raise exception 'each student and component once per save' using errcode = '22023';
  end if;

  insert into public.marks_sync_batches (batch_id, school_id, user_id, exam_subject_id, section_id, device_id)
  values (p_batch, v_school, p_actor, p_exam_subject, p_section, p_device);

  for v_row in
    select x.student_id, x.component, x.marks, coalesce(x.absent, false) as absent,
           case when x.client_marked_at is null then null
                else least(x.client_marked_at, now()) end as client_at
    from jsonb_to_recordset(p_rows)
      as x(student_id uuid, component text, marks numeric, absent boolean, client_marked_at timestamptz)
  loop
    v_stamp := coalesce(v_row.client_at, now());
    select * into v_old from public.marks
    where exam_subject_id = p_exam_subject and component = v_row.component and student_id = v_row.student_id
    for update;
    if v_old.id is not null and v_old.marks is not distinct from v_row.marks and v_old.absent = v_row.absent then
      if public.confirms_on_other_device(p_actor, p_device, v_stamp, v_old.entered_by, v_old.device_id,
                                         v_old.client_marked_at) then
        update public.marks set client_marked_at = v_stamp, device_id = p_device where id = v_old.id;
      end if;
      v_unchanged := v_unchanged + 1;
      continue;
    end if;
    if v_old.id is null and v_row.marks is null and not v_row.absent then
      v_unchanged := v_unchanged + 1;
      continue;
    end if;
    if v_old.id is not null and not v_correction
       and public.newer_on_other_device(p_actor, p_device, v_row.client_at, v_old.entered_by,
                                        v_old.device_id, v_old.client_marked_at) then
      v_other_device := v_other_device + 1;
      v_conflicts := v_conflicts || jsonb_build_object('student_id', v_row.student_id, 'component', v_row.component,
        'reason', 'other_device', 'client_marked_at', v_old.client_marked_at);
      continue;
    end if;
    if v_old.id is not null and v_old.entered_by is distinct from p_actor
       and v_row.client_at is not null and v_row.client_at < v_old.entered_at and not v_correction then
      v_conflicts := v_conflicts || jsonb_build_object('student_id', v_row.student_id, 'component', v_row.component,
        'reason', 'other_user');
      continue;
    end if;
    v_at := now();
    if v_row.marks is null and not v_row.absent then
      delete from public.marks where id = v_old.id;
    else
      insert into public.marks as m (school_id, exam_id, exam_subject_id, component, student_id, marks,
                                     absent, entered_by, entered_at, client_marked_at, device_id)
      values (v_school, v_exam.id, p_exam_subject, v_row.component, v_row.student_id, v_row.marks,
              v_row.absent, p_actor, v_at, v_stamp, p_device)
      on conflict (exam_subject_id, component, student_id) do update
        set marks = excluded.marks, absent = excluded.absent, entered_by = excluded.entered_by,
            entered_at = excluded.entered_at, source = 'entered',
            client_marked_at = excluded.client_marked_at, device_id = excluded.device_id;
    end if;
    v_applied := v_applied + 1;
    v_changes := v_changes || jsonb_build_object('student_id', v_row.student_id, 'component', v_row.component,
      'before', case when v_old.id is null then null
                     else jsonb_build_object('marks', v_old.marks, 'absent', v_old.absent) end,
      'after', case when v_row.marks is null and not v_row.absent then null
                    else jsonb_build_object('marks', v_row.marks, 'absent', v_row.absent) end);
  end loop;

  v_result := jsonb_build_object('applied', v_applied, 'unchanged', v_unchanged, 'conflicts', v_conflicts);
  update public.marks_sync_batches set result = v_result where batch_id = p_batch;
  if v_applied > 0 or v_other_device > 0 then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when v_correction then 'correct' else 'update' end, 'marks',
            p_exam_subject::text,
            jsonb_build_object('exam_id', v_exam.id, 'section_id', p_section, 'status', v_status),
            jsonb_build_object('changes', v_changes,
                               'reason', case when v_correction then btrim(p_reason) end,
                               'device_id', p_device, 'other_device', v_other_device), p_ip);
  end if;
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): closed by default, service role only
-- ---------------------------------------------------------------------------
revoke execute on function public.newer_on_other_device(uuid, uuid, timestamptz, uuid, uuid, timestamptz)
  from public, anon, authenticated;
revoke execute on function public.confirms_on_other_device(uuid, uuid, timestamptz, uuid, uuid, timestamptz)
  from public, anon, authenticated;
revoke execute on function public.student_attendance_save(uuid, uuid, date, jsonb, text, uuid) from public, anon, authenticated;
revoke execute on function public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid) from public, anon, authenticated;
revoke execute on function public.night_attendance_save(uuid, uuid, date, jsonb, text, uuid) from public, anon, authenticated;
revoke execute on function public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid) from public, anon, authenticated;
revoke execute on function public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text, uuid) from public, anon, authenticated;
grant execute on function public.student_attendance_save(uuid, uuid, date, jsonb, text, uuid) to service_role;
grant execute on function public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid) to service_role;
grant execute on function public.night_attendance_save(uuid, uuid, date, jsonb, text, uuid) to service_role;
grant execute on function public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid) to service_role;
grant execute on function public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text, uuid) to service_role;
