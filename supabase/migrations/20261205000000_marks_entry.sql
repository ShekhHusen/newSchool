-- T3.4 Marks entry (GRADING §3 rule 1, D-022, D-101, D-102, D-112).
-- - marks: one row per exam subject + component + student. numeric(6,2); "absent" is its
--   own flag (marks stay null), never 0. Source entered | imported (T3.4b).
-- - marks_sheets: state of one exam subject for one section: open -> submitted (sent for
--   verification, locked) -> verified (T3.5). Owner/Manager unlock a submitted sheet
--   with a reason. While locked only the Owner may correct, with a reason (audited).
-- - marks_sync_batches: batch ids of saves (offline queue); a repeated batch changes
--   nothing and returns the first answer.
-- - Who may enter: Owner and Manager for any subject; a Teacher only for exam subjects
--   whose class subject they teach. Checked inside every function (42501 otherwise).
-- - Marks Setup of a subject cannot change once marks exist for it (trigger).
-- - my_offline_pack() also carries the subject teacher's open exam subjects (D-112).

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.marks (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  exam_id uuid not null references public.exams (id),
  exam_subject_id uuid not null references public.exam_subjects (id),
  component text not null check (component in ('theory', 'practical', 'internal',
    'discipline', 'homework', 'attendance', 'handwriting', 'presentation')),
  student_id uuid not null references public.students (id),
  marks numeric(6, 2) check (marks is null or marks between 0 and 1000),
  absent boolean not null default false,
  source text not null default 'entered' check (source in ('entered', 'imported')),
  entered_by uuid references auth.users (id),
  entered_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint marks_absent_or_value check ((absent and marks is null) or (not absent and marks is not null)),
  constraint marks_key unique (exam_subject_id, component, student_id)
);
create index marks_school_idx on public.marks (school_id);
create index marks_exam_idx on public.marks (exam_id);
create index marks_student_idx on public.marks (student_id);
create index marks_entered_by_idx on public.marks (entered_by);

create table public.marks_sheets (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  exam_id uuid not null references public.exams (id),
  exam_subject_id uuid not null references public.exam_subjects (id),
  section_id uuid references public.sections (id),
  status text not null default 'open' check (status in ('open', 'submitted', 'verified')),
  submitted_by uuid references auth.users (id),
  submitted_at timestamptz,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index marks_sheets_key on public.marks_sheets
  (exam_subject_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid));
create index marks_sheets_school_idx on public.marks_sheets (school_id);
create index marks_sheets_exam_idx on public.marks_sheets (exam_id);
create index marks_sheets_section_idx on public.marks_sheets (section_id);
create index marks_sheets_submitted_by_idx on public.marks_sheets (submitted_by);
create index marks_sheets_updated_by_idx on public.marks_sheets (updated_by);
create trigger marks_sheets_set_updated_at before update on public.marks_sheets
  for each row execute function public.set_updated_at();

create table public.marks_sync_batches (
  batch_id uuid primary key,
  school_id uuid not null references public.schools (id),
  user_id uuid not null references auth.users (id),
  exam_subject_id uuid not null references public.exam_subjects (id),
  section_id uuid references public.sections (id),
  result jsonb,
  created_at timestamptz not null default now()
);
create index marks_sync_batches_school_idx on public.marks_sync_batches (school_id, created_at);
create index marks_sync_batches_user_idx on public.marks_sync_batches (user_id);
create index marks_sync_batches_subject_idx on public.marks_sync_batches (exam_subject_id);
create index marks_sync_batches_section_idx on public.marks_sync_batches (section_id);

alter table public.marks enable row level security;
alter table public.marks_sheets enable row level security;
alter table public.marks_sync_batches enable row level security;
revoke all on public.marks, public.marks_sheets, public.marks_sync_batches from public, anon, authenticated;
-- App users read marks through marks_sheet() (scope checked); direct reads: O/M only.
grant select on public.marks, public.marks_sheets to authenticated;
grant select, insert, update, delete on public.marks, public.marks_sheets to service_role;
grant select, insert, update on public.marks_sync_batches to service_role;
create policy marks_select on public.marks for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));
create policy marks_sheets_select on public.marks_sheets for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- Full marks of a component are frozen once marks exist for it (pass marks may change).
create or replace function public.exam_components_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (tg_op = 'DELETE' or new.full_marks is distinct from old.full_marks or new.component <> old.component)
     and exists (select 1 from public.marks m
                 where m.exam_subject_id = old.exam_subject_id and m.component = old.component) then
    raise exception 'marks are already entered for this subject; its setup cannot change'
      using errcode = '23514';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
create trigger exam_subject_components_guard
  before update of full_marks, component or delete on public.exam_subject_components
  for each row execute function public.exam_components_guard();

-- ---------------------------------------------------------------------------
-- Scope helpers (internal)
-- ---------------------------------------------------------------------------

-- The user teaches the class subject of this exam subject (via the linked employee).
create or replace function public.user_teaches_exam_subject(p_user uuid, p_exam_subject uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.exam_subjects es
    join public.class_subjects cs on cs.id = es.class_subject_id
    join public.profiles p on p.employee_id = cs.teacher_employee_id and p.school_id = es.school_id
    where es.id = p_exam_subject and p.user_id = p_user and p.status = 'active');
$$;

-- School of an actor who may enter marks for this exam subject: Owner or Manager of its
-- school, or a Teacher assigned to it. 42501 otherwise; P0002 for another school's id.
create or replace function public.marks_actor_school(p_actor uuid, p_exam_subject uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'teacher']::public.app_role[]);
begin
  if not exists (select 1 from public.exam_subjects where id = p_exam_subject and school_id = v_school) then
    raise exception 'exam subject not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = v_school
             and r.role in ('owner', 'manager')) then
    return v_school;
  end if;
  if not public.user_teaches_exam_subject(p_actor, p_exam_subject) then
    raise exception 'you can enter marks only for the subjects you teach' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

create or replace function public.actor_is_owner(p_actor uuid, p_school uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = p_school
                 and r.role = 'owner');
$$;

-- Status of a sheet ('open' when no row yet).
create or replace function public.marks_sheet_status(p_exam_subject uuid, p_section uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select status from public.marks_sheets
                   where exam_subject_id = p_exam_subject and section_id is not distinct from p_section), 'open');
$$;

-- ---------------------------------------------------------------------------
-- Save (idempotent by batch id). p_rows: [{ "student_id", "component", "marks",
-- "absent", "client_marked_at" }]. marks null + absent false clears an entry.
-- A row is skipped as a conflict when someone else changed it after client_marked_at.
-- Returns { applied, unchanged, conflicts: [{student_id, component}], duplicate? }.
-- ---------------------------------------------------------------------------
create or replace function public.marks_save(
  p_actor uuid,
  p_batch uuid,
  p_exam_subject uuid,
  p_section uuid,
  p_rows jsonb,
  p_reason text default null,
  p_ip text default null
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
  v_applied integer := 0;
  v_unchanged integer := 0;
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

  insert into public.marks_sync_batches (batch_id, school_id, user_id, exam_subject_id, section_id)
  values (p_batch, v_school, p_actor, p_exam_subject, p_section);

  for v_row in
    select x.student_id, x.component, x.marks, coalesce(x.absent, false) as absent,
           least(x.client_marked_at, now()) as client_at
    from jsonb_to_recordset(p_rows)
      as x(student_id uuid, component text, marks numeric, absent boolean, client_marked_at timestamptz)
  loop
    select * into v_old from public.marks
    where exam_subject_id = p_exam_subject and component = v_row.component and student_id = v_row.student_id;
    if v_old.id is not null and v_old.marks is not distinct from v_row.marks and v_old.absent = v_row.absent then
      v_unchanged := v_unchanged + 1;
      continue;
    end if;
    if v_old.id is null and v_row.marks is null and not v_row.absent then
      v_unchanged := v_unchanged + 1;
      continue;
    end if;
    if v_old.id is not null and v_old.entered_by is distinct from p_actor
       and v_row.client_at is not null and v_row.client_at < v_old.entered_at and not v_correction then
      v_conflicts := v_conflicts || jsonb_build_object('student_id', v_row.student_id, 'component', v_row.component);
      continue;
    end if;
    v_at := now();
    if v_row.marks is null and not v_row.absent then
      delete from public.marks where id = v_old.id;
    else
      insert into public.marks as m (school_id, exam_id, exam_subject_id, component, student_id, marks,
                                     absent, entered_by, entered_at)
      values (v_school, v_exam.id, p_exam_subject, v_row.component, v_row.student_id, v_row.marks,
              v_row.absent, p_actor, v_at)
      on conflict (exam_subject_id, component, student_id) do update
        set marks = excluded.marks, absent = excluded.absent, entered_by = excluded.entered_by,
            entered_at = excluded.entered_at, source = 'entered';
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
  if v_applied > 0 then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when v_correction then 'correct' else 'update' end, 'marks',
            p_exam_subject::text,
            jsonb_build_object('exam_id', v_exam.id, 'section_id', p_section, 'status', v_status),
            jsonb_build_object('changes', v_changes,
                               'reason', case when v_correction then btrim(p_reason) end), p_ip);
  end if;
  return v_result;
end;
$$;

-- Submit a sheet for verification (locks it). Every active student needs a mark or
-- the absent flag in every component.
create or replace function public.marks_submit(
  p_actor uuid,
  p_exam_subject uuid,
  p_section uuid,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.marks_actor_school(p_actor, p_exam_subject);
  v_exam public.exams;
  v_missing integer;
begin
  select e.* into v_exam from public.exams e join public.exam_subjects s on s.exam_id = e.id
  where s.id = p_exam_subject;
  if v_exam.status <> 'open' then
    raise exception 'the exam is not open for marks' using errcode = '23514';
  end if;
  if public.marks_sheet_status(p_exam_subject, p_section) <> 'open' then
    raise exception 'these marks are already submitted' using errcode = '23514';
  end if;
  select count(*) into v_missing
  from public.students s
  cross join public.exam_subject_components k
  where k.exam_subject_id = p_exam_subject
    and s.school_id = v_school and s.class_id = v_exam.class_id and s.section_id is not distinct from p_section
    and s.status = 'active' and s.deleted_at is null
    and not exists (select 1 from public.marks m where m.exam_subject_id = p_exam_subject
                    and m.component = k.component and m.student_id = s.id);
  if v_missing > 0 then
    raise exception '% marks are still empty; enter them or tick Absent', v_missing using errcode = '23514';
  end if;
  insert into public.marks_sheets as m (school_id, exam_id, exam_subject_id, section_id, status,
                                        submitted_by, submitted_at, updated_by)
  values (v_school, v_exam.id, p_exam_subject, p_section, 'submitted', p_actor, now(), p_actor)
  on conflict (exam_subject_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid))
  do update set status = 'submitted', submitted_by = excluded.submitted_by,
                submitted_at = excluded.submitted_at, updated_by = excluded.updated_by;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'submit', 'marks_sheets', p_exam_subject::text,
          jsonb_build_object('status', 'open', 'section_id', p_section),
          jsonb_build_object('status', 'submitted', 'section_id', p_section), p_ip);
end;
$$;

-- Unlock a submitted sheet (Owner or Manager, with a reason).
create or replace function public.marks_unlock(
  p_actor uuid,
  p_exam_subject uuid,
  p_section uuid,
  p_reason text,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_status text;
begin
  if not exists (select 1 from public.exam_subjects where id = p_exam_subject and school_id = v_school) then
    raise exception 'exam subject not found' using errcode = 'P0002';
  end if;
  v_status := public.marks_sheet_status(p_exam_subject, p_section);
  if v_status <> 'submitted' then
    raise exception 'only submitted marks can be unlocked here' using errcode = '23514';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason to unlock' using errcode = '22023';
  end if;
  update public.marks_sheets set status = 'open', updated_by = p_actor
  where exam_subject_id = p_exam_subject and section_id is not distinct from p_section;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'unlock', 'marks_sheets', p_exam_subject::text,
          jsonb_build_object('status', v_status, 'section_id', p_section),
          jsonb_build_object('status', 'open', 'section_id', p_section, 'reason', btrim(p_reason)), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (authenticated; scope checked inside)
-- ---------------------------------------------------------------------------

-- Sheets the caller may enter: Teacher = own exam subjects in open exams; Owner and
-- Manager = every exam subject of open exams. One row per exam subject and section. Paged.
create or replace function public.my_marks_assignments(p_offset integer default 0, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select auth.uid() as uid, public.auth_school_id() as school,
           (public.has_role('owner') or public.has_role('manager')) as office
  ),
  f as (
    select es.id as exam_subject_id, e.id as exam_id, e.name as exam_name, c.name as class_name,
           sb.name as subject_name, sec.id as section_id, sec.name as section_name, e.start_date,
           c.display_order
    from me
    join public.exams e on e.school_id = me.school and e.status = 'open'
    join public.classes c on c.id = e.class_id
    join public.exam_subjects es on es.exam_id = e.id
    join public.class_subjects cs on cs.id = es.class_subject_id
    join public.subjects sb on sb.id = cs.subject_id
    left join public.sections sec on sec.class_id = c.id and sec.archived_at is null
    where me.uid is not null and me.school is not null
      and (me.office or public.user_teaches_exam_subject(me.uid, es.id))
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('exam_subject_id', x.exam_subject_id, 'exam_id', x.exam_id,
               'exam_name', x.exam_name, 'class_name', x.class_name, 'subject_name', x.subject_name,
               'section_id', x.section_id, 'section_name', x.section_name,
               'status', public.marks_sheet_status(x.exam_subject_id, x.section_id)) order by x.o)
      from (select f.*, row_number() over (order by f.start_date desc, f.exam_name, f.display_order,
                   lower(f.class_name), lower(f.subject_name), lower(coalesce(f.section_name, ''))) o
            from f order by o
            offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb));
$$;

-- One sheet: header (exam, subject, components, status, rights) and students paged with
-- their marks. Null when the caller may not see it.
create or replace function public.marks_sheet(
  p_exam_subject uuid,
  p_section uuid default null,
  p_offset integer default 0,
  p_limit integer default 50
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select auth.uid() as uid, public.auth_school_id() as school,
           (public.has_role('owner') or public.has_role('manager')) as office,
           public.has_role('owner') as owner
  ),
  es as (
    select s.*, e.name as exam_name, e.status as exam_status, e.class_id, e.academic_year_id,
           c.name as class_name, sb.name as subject_name, sb.code as subject_code
    from me
    join public.exam_subjects s on s.id = p_exam_subject and s.school_id = me.school
    join public.exams e on e.id = s.exam_id
    join public.classes c on c.id = e.class_id
    join public.class_subjects cs on cs.id = s.class_subject_id
    join public.subjects sb on sb.id = cs.subject_id
    where me.uid is not null and (me.office or public.user_teaches_exam_subject(me.uid, s.id))
      and (p_section is null or exists (select 1 from public.sections x where x.id = p_section and x.class_id = e.class_id))
  ),
  st as (
    select s.id, s.full_name, r.roll_no
    from es
    join public.students s on s.class_id = es.class_id and s.school_id = es.school_id
      and s.section_id is not distinct from p_section and s.status = 'active' and s.deleted_at is null
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = es.academic_year_id
  )
  select case when not exists (select 1 from es) then null else (
    select jsonb_build_object(
      'exam_subject_id', es.id, 'exam_id', es.exam_id, 'exam_name', es.exam_name,
      'exam_status', es.exam_status, 'class_name', es.class_name,
      'subject_name', es.subject_name, 'subject_code', es.subject_code, 'section_id', p_section,
      'section_name', (select name from public.sections where id = p_section),
      'status', public.marks_sheet_status(es.id, p_section),
      'is_owner', (select owner from me), 'is_office', (select office from me),
      'components', coalesce((select jsonb_agg(jsonb_build_object('component', k.component,
                       'full_marks', k.full_marks, 'pass_marks', k.pass_marks)
                       order by array_position(public.marks_components(), k.component))
                     from public.exam_subject_components k where k.exam_subject_id = es.id), '[]'::jsonb),
      'total', (select count(*) from st),
      'empty', (select count(*) from st cross join public.exam_subject_components k
                where k.exam_subject_id = es.id
                  and not exists (select 1 from public.marks m where m.exam_subject_id = es.id
                                  and m.component = k.component and m.student_id = st.id)),
      'rows', coalesce((
        select jsonb_agg(jsonb_build_object('student_id', x.id, 'full_name', x.full_name, 'roll_no', x.roll_no,
                 'marks', coalesce((select jsonb_object_agg(m.component,
                             jsonb_build_object('marks', m.marks, 'absent', m.absent))
                           from public.marks m where m.exam_subject_id = es.id and m.student_id = x.id), '{}'::jsonb))
                 order by x.o)
        from (select st.*, row_number() over (order by st.roll_no nulls last, lower(st.full_name), st.id) o
              from st order by o
              offset greatest(coalesce(p_offset, 0), 0)
              limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb))
    from es) end;
$$;

-- ---------------------------------------------------------------------------
-- Offline pack (T2.2b) + the subject teacher's open exam subjects for marks (D-112):
-- per exam subject its components and the students of each section (ids, rolls,
-- names only). At most 30 exam subjects and 300 students per section.
-- ---------------------------------------------------------------------------
create or replace function public.my_offline_pack()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_school uuid := public.auth_school_id();
  v_today date := public.kathmandu_today();
begin
  if v_user is null or v_school is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'user_id', v_user,
    'today', v_today,
    'generated_at', now(),
    'types', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', t.id, 'code', t.code, 'name', t.name, 'short_code', t.short_code,
          'is_leave', t.is_leave, 'display_order', t.display_order)
        order by t.display_order, t.code)
      from public.attendance_types t
      where t.school_id = v_school and t.is_active and t.applies_to in ('student', 'both')), '[]'::jsonb),
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
          'section_id', x.section_id, 'class_id', x.class_id, 'class_name', x.class_name,
          'section_name', x.section_name, 'students', x.students)
        order by x.display_order, lower(x.class_name), lower(x.section_name))
      from (
        select s.id as section_id, c.id as class_id, c.name as class_name, s.name as section_name,
               c.display_order,
               coalesce((
                 select jsonb_agg(jsonb_build_object('id', st.id, 'roll_no', st.roll_no, 'full_name', st.full_name)
                   order by st.roll_no nulls last, lower(st.full_name), st.id)
                 from (select st.id, st.roll_no, st.full_name from public.students st
                       where st.school_id = v_school and st.section_id = s.id and st.deleted_at is null
                         and st.status = 'active' and st.joined_on <= v_today
                       order by st.roll_no nulls last, lower(st.full_name), st.id
                       limit 300) st), '[]'::jsonb) as students
        from public.sections s
        join public.classes c on c.id = s.class_id
        where s.school_id = v_school and s.archived_at is null and c.archived_at is null
          and public.actor_class_teacher_on(v_user, s.id, v_today)
        order by c.display_order, lower(c.name), lower(s.name)
        limit 20
      ) x), '[]'::jsonb),
    'marks', coalesce((
      select jsonb_agg(jsonb_build_object(
          'exam_subject_id', y.id, 'exam_id', y.exam_id, 'exam_name', y.exam_name,
          'class_name', y.class_name, 'subject_name', y.subject_name, 'components', y.components,
          'sections', y.sections) order by y.start_date desc, lower(y.class_name), lower(y.subject_name))
      from (
        select es.id, e.id as exam_id, e.name as exam_name, e.start_date, c.name as class_name,
               sb.name as subject_name,
               coalesce((select jsonb_agg(jsonb_build_object('component', k.component, 'full_marks', k.full_marks)
                           order by array_position(public.marks_components(), k.component))
                         from public.exam_subject_components k where k.exam_subject_id = es.id), '[]'::jsonb)
                 as components,
               coalesce((
                 select jsonb_agg(jsonb_build_object('section_id', g.section_id, 'section_name', g.section_name,
                          'status', public.marks_sheet_status(es.id, g.section_id), 'students', g.students)
                          order by lower(coalesce(g.section_name, '')))
                 from (
                   select sec.id as section_id, sec.name as section_name,
                          coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'roll_no', q.roll_no,
                                      'full_name', q.full_name) order by q.roll_no nulls last, lower(q.full_name), q.id)
                                    from (select st.id, r.roll_no, st.full_name from public.students st
                                          left join public.student_rolls r on r.student_id = st.id
                                            and r.academic_year_id = e.academic_year_id
                                          where st.school_id = v_school and st.class_id = c.id
                                            and st.section_id is not distinct from sec.id
                                            and st.status = 'active' and st.deleted_at is null
                                          order by r.roll_no nulls last, lower(st.full_name), st.id
                                          limit 300) q), '[]'::jsonb) as students
                   from (select x.id, x.name from public.sections x
                         where x.class_id = c.id and x.archived_at is null
                         union all
                         select null::uuid, null::text
                         where not exists (select 1 from public.sections x
                                           where x.class_id = c.id and x.archived_at is null)) sec
                 ) g), '[]'::jsonb) as sections
        from public.exam_subjects es
        join public.exams e on e.id = es.exam_id and e.status = 'open'
        join public.classes c on c.id = e.class_id
        join public.class_subjects cs on cs.id = es.class_subject_id
        join public.subjects sb on sb.id = cs.subject_id
        where es.school_id = v_school and public.user_teaches_exam_subject(v_user, es.id)
        order by e.start_date desc
        limit 30
      ) y), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.exam_components_guard() from public, anon, authenticated;
revoke execute on function public.user_teaches_exam_subject(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.marks_actor_school(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.actor_is_owner(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.marks_sheet_status(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text) from public, anon, authenticated;
revoke execute on function public.marks_submit(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.marks_unlock(uuid, uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.my_marks_assignments(integer, integer) from public, anon, authenticated;
revoke execute on function public.marks_sheet(uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.my_offline_pack() from public, anon;

grant execute on function public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text) to service_role;
grant execute on function public.marks_submit(uuid, uuid, uuid, text) to service_role;
grant execute on function public.marks_unlock(uuid, uuid, uuid, text, text) to service_role;
grant execute on function public.my_marks_assignments(integer, integer) to authenticated;
grant execute on function public.marks_sheet(uuid, uuid, integer, integer) to authenticated;
grant execute on function public.my_offline_pack() to authenticated;
