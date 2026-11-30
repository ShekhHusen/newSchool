-- T3.3 Roll numbers, symbol numbers and admit cards (GRADING §5-§6; D-107, D-108, D-111).
-- - student_rolls: roll number per student per academic year, unique within class +
--   section + year. Auto-assign (by name, idempotent) or set by hand. Rolls of the
--   current year are mirrored to students.roll_no (lists and attendance sort by it).
-- - exam_symbols: symbol number per student per exam, built from the saved
--   symbol_pattern (T3.2), unique within the exam. Locked once the exam is Open: then
--   only the Owner may change one, with a reason, and it is audited.
-- - exams can be opened (draft -> open, O/M) and put back to draft (Owner).
-- - grading_settings.admit_card_instructions: the instruction text on the admit card.
-- Writes: service-role functions with an O/M (or Owner) check inside, audited.
-- Reads: authenticated functions that check the school and the O/M role inside (D-072).

-- ---------------------------------------------------------------------------
-- Roll numbers
-- ---------------------------------------------------------------------------
create table public.student_rolls (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  section_id uuid references public.sections (id),
  student_id uuid not null references public.students (id),
  roll_no smallint not null check (roll_no between 1 and 9999),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint student_rolls_student_key unique (academic_year_id, student_id)
);
create unique index student_rolls_roll_key on public.student_rolls
  (academic_year_id, class_id, coalesce(section_id, '00000000-0000-0000-0000-000000000000'::uuid), roll_no);
create index student_rolls_school_idx on public.student_rolls (school_id);
create index student_rolls_class_idx on public.student_rolls (class_id);
create index student_rolls_section_idx on public.student_rolls (section_id);
create index student_rolls_student_idx on public.student_rolls (student_id);
create index student_rolls_created_by_idx on public.student_rolls (created_by);
create index student_rolls_updated_by_idx on public.student_rolls (updated_by);

-- ---------------------------------------------------------------------------
-- Symbol numbers
-- ---------------------------------------------------------------------------
create table public.exam_symbols (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  exam_id uuid not null references public.exams (id) on delete cascade,
  student_id uuid not null references public.students (id),
  section_id uuid references public.sections (id),
  roll_no smallint check (roll_no is null or roll_no between 1 and 9999),
  symbol_no text not null check (symbol_no ~ '^[A-Za-z0-9/-]{1,30}$'),
  is_manual boolean not null default false,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint exam_symbols_student_key unique (exam_id, student_id),
  constraint exam_symbols_symbol_key unique (exam_id, symbol_no)
);
create index exam_symbols_school_idx on public.exam_symbols (school_id);
create index exam_symbols_student_idx on public.exam_symbols (student_id);
create index exam_symbols_section_idx on public.exam_symbols (section_id);
create index exam_symbols_created_by_idx on public.exam_symbols (created_by);
create index exam_symbols_updated_by_idx on public.exam_symbols (updated_by);

create trigger student_rolls_set_updated_at before update on public.student_rolls
  for each row execute function public.set_updated_at();
create trigger exam_symbols_set_updated_at before update on public.exam_symbols
  for each row execute function public.set_updated_at();

alter table public.grading_settings
  add column admit_card_instructions text
    check (admit_card_instructions is null or length(admit_card_instructions) <= 600);

-- No restricted student columns live in these tables; app users read them through the
-- O/M read functions below, and through RLS for their own school only.
alter table public.student_rolls enable row level security;
alter table public.exam_symbols enable row level security;
revoke all on public.student_rolls, public.exam_symbols from public, anon, authenticated;
grant select on public.student_rolls, public.exam_symbols to authenticated;
grant select, insert, update, delete on public.student_rolls, public.exam_symbols to service_role;
create policy student_rolls_select on public.student_rolls for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));
create policy exam_symbols_select on public.exam_symbols for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- Existing rolls of the current academic year are copied in once (duplicates in a
-- section are skipped and must be fixed on the Roll Numbers screen).
insert into public.student_rolls (school_id, academic_year_id, class_id, section_id, student_id, roll_no)
select x.school_id, x.year_id, x.class_id, x.section_id, x.id, x.roll_no
from (
  select s.school_id, a.id as year_id, s.class_id, s.section_id, s.id, s.roll_no,
         count(*) over (partition by a.id, s.class_id, s.section_id, s.roll_no) as n
  from public.students s
  join public.academic_years a on a.school_id = s.school_id
    and public.kathmandu_today() between a.start_date and a.end_date
  where s.roll_no is not null and s.status = 'active' and s.deleted_at is null
) x
where x.n = 1;

-- ---------------------------------------------------------------------------
-- Internal helpers
-- ---------------------------------------------------------------------------

-- O/M of the caller's school for read functions; null otherwise.
create or replace function public.academic_reader_school()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner') or public.has_role('manager')
              then public.auth_school_id() end;
$$;

-- Mirror one student's roll of the current academic year to students.roll_no.
create or replace function public.roll_mirror(p_year uuid, p_student uuid, p_roll smallint, p_actor uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.students s set roll_no = p_roll, updated_by = p_actor
  where s.id = p_student and s.roll_no is distinct from p_roll
    and exists (select 1 from public.academic_years a where a.id = p_year
                and public.kathmandu_today() between a.start_date and a.end_date);
$$;

-- The last n digits, zero-padded on the left ('2083', 3 -> '083'; '7', 3 -> '007').
create or replace function public.digits_last(p_text text, p_n integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select right(lpad(p_text, greatest(length(p_text), p_n), '0'), p_n);
$$;

-- One symbol number from the pattern (T3.2 tokens). Raises 22023 when a needed value
-- (class code, roll, BS calendar of the exam start) is missing.
create or replace function public.symbol_build(
  p_pattern jsonb,
  p_year_label text,
  p_start date,
  p_class_code text,
  p_roll smallint,
  p_serial integer
)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_token jsonb;
  v_out text := '';
  v_month smallint;
  v_day integer;
begin
  select m.bs_month, (p_start - m.start_date + 1) into v_month, v_day
  from public.bs_month_of(p_start) m;
  for v_token in select * from jsonb_array_elements(p_pattern) loop
    case v_token ->> 'type'
      when 'year' then v_out := v_out || public.digits_last(p_year_label, 3);
      when 'month', 'day' then
        if v_month is null then
          raise exception 'the BS calendar for the exam start date is missing' using errcode = '22023';
        end if;
        v_out := v_out || lpad(case when v_token ->> 'type' = 'month' then v_month else v_day end::text, 2, '0');
      when 'class_code' then
        if p_class_code is null then
          raise exception 'set the 2-digit class code first (Academics > Classes)' using errcode = '22023';
        end if;
        v_out := v_out || p_class_code;
      when 'roll' then
        if p_roll is null then
          raise exception 'a student has no roll number' using errcode = '22023';
        end if;
        v_out := v_out || public.digits_last(p_roll::text, (v_token ->> 'digits')::integer);
      when 'serial' then
        v_out := v_out || public.digits_last(p_serial::text, (v_token ->> 'digits')::integer);
      when 'text' then v_out := v_out || (v_token ->> 'value');
      else raise exception 'unknown pattern part' using errcode = '22023';
    end case;
  end loop;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Roll numbers: set one, auto-assign a section (O/M)
-- ---------------------------------------------------------------------------
create or replace function public.roll_set(
  p_actor uuid,
  p_year uuid,
  p_student uuid,
  p_roll smallint,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_student public.students;
  v_before smallint;
begin
  if not exists (select 1 from public.academic_years where id = p_year and school_id = v_school) then
    raise exception 'academic year not found' using errcode = 'P0002';
  end if;
  select * into v_student from public.students
  where id = p_student and school_id = v_school and deleted_at is null and status = 'active';
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  select roll_no into v_before from public.student_rolls where academic_year_id = p_year and student_id = p_student;
  if v_before is not distinct from p_roll then
    return;
  end if;
  if p_roll is null then
    delete from public.student_rolls where academic_year_id = p_year and student_id = p_student;
  else
    insert into public.student_rolls as r (school_id, academic_year_id, class_id, section_id, student_id,
                                           roll_no, created_by, updated_by)
    values (v_school, p_year, v_student.class_id, v_student.section_id, p_student, p_roll, p_actor, p_actor)
    on conflict (academic_year_id, student_id) do update
      set roll_no = excluded.roll_no, class_id = excluded.class_id, section_id = excluded.section_id,
          updated_by = excluded.updated_by;
  end if;
  perform public.roll_mirror(p_year, p_student, p_roll, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'student_rolls', p_student::text,
          jsonb_build_object('roll_no', v_before, 'academic_year_id', p_year),
          jsonb_build_object('roll_no', p_roll, 'academic_year_id', p_year), p_ip);
end;
$$;

-- Numbers the active students of a class section 1..n by name (then student number).
-- Idempotent: a second run changes nothing. Returns the number of rolls that changed.
create or replace function public.roll_auto_assign(
  p_actor uuid,
  p_year uuid,
  p_class uuid,
  p_section uuid,
  p_ip text default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb;
  v_after jsonb;
  v_changed integer;
  v_row record;
begin
  if not exists (select 1 from public.academic_years where id = p_year and school_id = v_school) then
    raise exception 'academic year not found' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.classes where id = p_class and school_id = v_school)
     or (p_section is not null and not exists (select 1 from public.sections
           where id = p_section and class_id = p_class and school_id = v_school)) then
    raise exception 'class or section not found' using errcode = 'P0002';
  end if;

  -- The plan: student id -> roll, by name then student number.
  select coalesce(jsonb_object_agg(x.id, x.rn), '{}'::jsonb) into v_after
  from (select s.id, row_number() over (order by lower(s.full_name), s.student_no, s.id) as rn
        from public.students s
        where s.school_id = v_school and s.class_id = p_class and s.section_id is not distinct from p_section
          and s.status = 'active' and s.deleted_at is null) x;

  select coalesce(jsonb_object_agg(r.student_id, r.roll_no), '{}'::jsonb) into v_before
  from public.student_rolls r
  where r.academic_year_id = p_year
    and ((r.class_id = p_class and r.section_id is not distinct from p_section)
         or v_after ? r.student_id::text);
  if v_before = v_after then
    return 0;
  end if;

  delete from public.student_rolls r
  where r.academic_year_id = p_year
    and ((r.class_id = p_class and r.section_id is not distinct from p_section)
         or v_after ? r.student_id::text);
  insert into public.student_rolls (school_id, academic_year_id, class_id, section_id, student_id,
                                    roll_no, created_by, updated_by)
  select v_school, p_year, p_class, p_section, p.key::uuid, p.value::smallint, p_actor, p_actor
  from jsonb_each_text(v_after) p;
  for v_row in select key::uuid as student_id, value::smallint as roll_no from jsonb_each_text(v_after) loop
    perform public.roll_mirror(p_year, v_row.student_id, v_row.roll_no, p_actor);
  end loop;

  select count(*) into v_changed
  from (select key from jsonb_each(v_after) a
        where v_before -> a.key is distinct from a.value
        union
        select key from jsonb_each(v_before) b where not v_after ? b.key) x;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'auto_assign', 'student_rolls', coalesce(p_section, p_class)::text,
          jsonb_build_object('academic_year_id', p_year, 'rolls', v_before),
          jsonb_build_object('academic_year_id', p_year, 'rolls', v_after, 'changed', v_changed), p_ip);
  return v_changed;
end;
$$;

-- Active students of a class section with their roll in the year, paged (O/M).
create or replace function public.roll_list(
  p_year uuid,
  p_class uuid,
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
  with sc as (select public.academic_reader_school() as id),
  f as (
    select s.id, s.student_no, s.full_name, r.roll_no
    from public.students s
    cross join sc
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = p_year
    where sc.id is not null and s.school_id = sc.id and s.class_id = p_class
      and s.section_id is not distinct from p_section
      and s.status = 'active' and s.deleted_at is null
      and exists (select 1 from public.academic_years a where a.id = p_year and a.school_id = sc.id)
  )
  select case when (select id from sc) is null then null else jsonb_build_object(
    'total', (select count(*) from f),
    'without_roll', (select count(*) from f where roll_no is null),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('student_id', x.id, 'student_no', x.student_no,
               'full_name', x.full_name, 'roll_no', x.roll_no) order by x.o)
      from (select f.*, row_number() over (order by f.roll_no nulls last, lower(f.full_name), f.id) o
            from f order by o
            offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Exam status: draft -> open (O/M) locks symbol numbers; open -> draft (Owner).
-- ---------------------------------------------------------------------------
create or replace function public.exam_set_status(
  p_actor uuid,
  p_exam uuid,
  p_status text,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_exam public.exams;
begin
  select * into v_exam from public.exams where id = p_exam and school_id = v_school;
  if v_exam.id is null then
    raise exception 'exam not found' using errcode = 'P0002';
  end if;
  if v_exam.status = p_status then
    return;
  end if;
  if not ((v_exam.status = 'draft' and p_status = 'open') or (v_exam.status = 'open' and p_status = 'draft')) then
    raise exception 'this status change is not allowed' using errcode = '22023';
  end if;
  if p_status = 'draft' then
    perform public.actor_school(p_actor, array['owner']::public.app_role[]);
  end if;
  update public.exams set status = p_status, updated_by = p_actor where id = p_exam;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'status', 'exams', p_exam::text,
          jsonb_build_object('status', v_exam.status), jsonb_build_object('status', p_status), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Symbol numbers (O/M while the exam is a draft)
-- p_mode 'missing': only students without one; 'all': rebuild every generated
-- (non-manual) number. Students need a roll in the exam's year (unless the pattern has
-- no roll part). Serial = position by section, roll, name. Idempotent.
-- ---------------------------------------------------------------------------
create or replace function public.symbols_generate(
  p_actor uuid,
  p_exam uuid,
  p_mode text,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_exam public.exams;
  v_pattern jsonb;
  v_year text;
  v_code text;
  v_uses_roll boolean;
  v_before integer;
  v_made integer;
  v_skipped integer;
begin
  if p_mode not in ('missing', 'all') then
    raise exception 'unknown mode' using errcode = '22023';
  end if;
  select * into v_exam from public.exams where id = p_exam and school_id = v_school;
  if v_exam.id is null then
    raise exception 'exam not found' using errcode = 'P0002';
  end if;
  if v_exam.status <> 'draft' then
    raise exception 'symbol numbers are locked because the exam is open' using errcode = '23514';
  end if;
  v_pattern := public.grading_config_for(v_school) -> 'symbol_pattern';
  v_uses_roll := exists (select 1 from jsonb_array_elements(v_pattern) t where t ->> 'type' = 'roll');
  select label_bs into v_year from public.academic_years where id = v_exam.academic_year_id;
  select class_code into v_code from public.classes where id = v_exam.class_id;

  select count(*) into v_before from public.exam_symbols where exam_id = p_exam;
  if p_mode = 'all' then
    delete from public.exam_symbols where exam_id = p_exam and not is_manual;
  end if;

  select count(*) into v_skipped
  from public.students s
  left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = v_exam.academic_year_id
  where v_uses_roll and r.roll_no is null and s.school_id = v_school and s.class_id = v_exam.class_id
    and s.status = 'active' and s.deleted_at is null;

  begin
    with plan as (
      select s.id as student_id, s.section_id, r.roll_no,
             row_number() over (order by lower(coalesce(sec.name, '')), r.roll_no nulls last,
                                lower(s.full_name), s.id)::integer as serial
      from public.students s
      left join public.sections sec on sec.id = s.section_id
      left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = v_exam.academic_year_id
      where s.school_id = v_school and s.class_id = v_exam.class_id and s.status = 'active' and s.deleted_at is null
    )
    insert into public.exam_symbols (school_id, exam_id, student_id, section_id, roll_no, symbol_no,
                                     created_by, updated_by)
    select v_school, p_exam, t.student_id, t.section_id, t.roll_no,
           public.symbol_build(v_pattern, v_year, v_exam.start_date, v_code, t.roll_no, t.serial),
           p_actor, p_actor
    from plan t
    where not (v_uses_roll and t.roll_no is null)
      and not exists (select 1 from public.exam_symbols e where e.exam_id = p_exam and e.student_id = t.student_id);
    get diagnostics v_made = row_count;
  exception when unique_violation then
    raise exception 'two students would get the same symbol number; add a roll or serial part, or fix a manual number'
      using errcode = '23505';
  end;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'generate', 'exam_symbols', p_exam::text,
          jsonb_build_object('count', v_before),
          jsonb_build_object('mode', p_mode, 'generated', v_made, 'skipped_no_roll', v_skipped,
                             'pattern', v_pattern), p_ip);
  return jsonb_build_object('generated', v_made, 'skipped_no_roll', v_skipped);
end;
$$;

-- Edit one symbol number by hand. Draft exam: Owner or Manager. Open or closed exam
-- (locked): Owner only, with a reason. Always audited.
create or replace function public.symbol_set(
  p_actor uuid,
  p_exam uuid,
  p_student uuid,
  p_symbol text,
  p_reason text default null,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_exam public.exams;
  v_student public.students;
  v_before text;
  v_roll smallint;
begin
  select * into v_exam from public.exams where id = p_exam and school_id = v_school;
  if v_exam.id is null then
    raise exception 'exam not found' using errcode = 'P0002';
  end if;
  select * into v_student from public.students
  where id = p_student and school_id = v_school and class_id = v_exam.class_id and deleted_at is null;
  if v_student.id is null then
    raise exception 'student not found in this exam''s class' using errcode = 'P0002';
  end if;
  if coalesce(p_symbol, '') !~ '^[A-Za-z0-9/-]{1,30}$' then
    raise exception 'a symbol number is 1 to 30 letters, digits, - or /' using errcode = '22023';
  end if;
  if v_exam.status <> 'draft' then
    perform public.actor_school(p_actor, array['owner']::public.app_role[]);
    if length(btrim(coalesce(p_reason, ''))) < 3 then
      raise exception 'give a reason for changing a locked symbol number' using errcode = '22023';
    end if;
  end if;
  select symbol_no into v_before from public.exam_symbols where exam_id = p_exam and student_id = p_student;
  if v_before is not distinct from p_symbol then
    return;
  end if;
  select roll_no into v_roll from public.student_rolls
  where academic_year_id = v_exam.academic_year_id and student_id = p_student;
  begin
    insert into public.exam_symbols as e (school_id, exam_id, student_id, section_id, roll_no, symbol_no,
                                          is_manual, created_by, updated_by)
    values (v_school, p_exam, p_student, v_student.section_id, v_roll, p_symbol, true, p_actor, p_actor)
    on conflict (exam_id, student_id) do update
      set symbol_no = excluded.symbol_no, is_manual = true, updated_by = excluded.updated_by;
  exception when unique_violation then
    raise exception 'symbol number % is already used in this exam', p_symbol using errcode = '23505';
  end;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'exam_symbols', p_student::text,
          jsonb_build_object('exam_id', p_exam, 'symbol_no', v_before, 'locked', v_exam.status <> 'draft'),
          jsonb_build_object('exam_id', p_exam, 'symbol_no', p_symbol,
                             'reason', nullif(btrim(coalesce(p_reason, '')), '')), p_ip);
end;
$$;

create or replace function public.admit_card_instructions_save(p_actor uuid, p_text text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before text;
  v_text text := nullif(btrim(coalesce(p_text, '')), '');
begin
  if length(v_text) > 600 then
    raise exception 'instructions are at most 600 characters' using errcode = '22023';
  end if;
  select admit_card_instructions into v_before from public.grading_settings where school_id = v_school;
  if v_before is not distinct from v_text then
    return;
  end if;
  insert into public.grading_settings (school_id, admit_card_instructions, updated_by)
  values (v_school, v_text, p_actor)
  on conflict (school_id) do update
    set admit_card_instructions = excluded.admit_card_instructions, updated_by = excluded.updated_by;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'admit_card_instructions', v_school::text,
          jsonb_build_object('text', v_before), jsonb_build_object('text', v_text), p_ip);
end;
$$;

-- Symbol numbers of an exam, paged (O/M): every active student of the class, with or
-- without a number; plus counts and the admit card instructions.
create or replace function public.symbol_list(
  p_exam uuid,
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
  with sc as (select public.academic_reader_school() as id),
  ex as (select e.* from public.exams e, sc where e.id = p_exam and e.school_id = sc.id),
  f as (
    select s.id, s.student_no, s.full_name, sec.name as section_name, r.roll_no,
           y.symbol_no, y.is_manual
    from ex
    join public.students s on s.class_id = ex.class_id and s.school_id = ex.school_id
      and s.status = 'active' and s.deleted_at is null
    left join public.sections sec on sec.id = s.section_id
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = ex.academic_year_id
    left join public.exam_symbols y on y.exam_id = ex.id and y.student_id = s.id
    where p_section is null or s.section_id = p_section
  )
  select case when not exists (select 1 from ex) then null else jsonb_build_object(
    'total', (select count(*) from f),
    'without_symbol', (select count(*) from f where symbol_no is null),
    'without_roll', (select count(*) from f where roll_no is null),
    'locked', (select status <> 'draft' from ex),
    'instructions', (select g.admit_card_instructions from public.grading_settings g, ex where g.school_id = ex.school_id),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('student_id', x.id, 'student_no', x.student_no,
               'full_name', x.full_name, 'section_name', x.section_name, 'roll_no', x.roll_no,
               'symbol_no', x.symbol_no, 'is_manual', coalesce(x.is_manual, false)) order by x.o)
      from (select f.*, row_number() over (order by lower(coalesce(f.section_name, '')),
                   f.roll_no nulls last, lower(f.full_name), f.id) o
            from f order by o
            offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Admit cards of an exam (students with a symbol number), in chunks (O/M). Fields of
-- GRADING §5: school header, exam and year, full name, symbol, class and section,
-- roll, instructions (the principal signature image comes from the school profile).
create or replace function public.admit_cards_print(
  p_exam uuid,
  p_section uuid default null,
  p_offset integer default 0,
  p_limit integer default 200
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sc as (select public.academic_reader_school() as id),
  ex as (
    select e.*, c.name as class_name, a.label_bs
    from public.exams e
    join sc on e.school_id = sc.id
    join public.classes c on c.id = e.class_id
    join public.academic_years a on a.id = e.academic_year_id
    where e.id = p_exam
  ),
  f as (
    select s.full_name, y.symbol_no, sec.name as section_name, r.roll_no
    from ex
    join public.exam_symbols y on y.exam_id = ex.id
    join public.students s on s.id = y.student_id and s.status = 'active' and s.deleted_at is null
    left join public.sections sec on sec.id = s.section_id
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = ex.academic_year_id
    where p_section is null or s.section_id = p_section
  )
  select case when not exists (select 1 from ex) then null else jsonb_build_object(
    'exam', (select jsonb_build_object('name', ex.name, 'class_name', ex.class_name,
               'year_label', ex.label_bs, 'start_date', ex.start_date, 'end_date', ex.end_date) from ex),
    'instructions', (select g.admit_card_instructions from public.grading_settings g, ex where g.school_id = ex.school_id),
    'total', (select count(*) from f),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('full_name', x.full_name, 'symbol_no', x.symbol_no,
               'section_name', x.section_name, 'roll_no', x.roll_no) order by x.o)
      from (select f.*, row_number() over (order by lower(coalesce(f.section_name, '')),
                   f.roll_no nulls last, lower(f.full_name), f.symbol_no) o
            from f order by o
            offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 200), 1), 200)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.academic_reader_school() from public, anon, authenticated;
revoke execute on function public.digits_last(text, integer) from public, anon, authenticated;
revoke execute on function public.roll_mirror(uuid, uuid, smallint, uuid) from public, anon, authenticated;
revoke execute on function public.symbol_build(jsonb, text, date, text, smallint, integer) from public, anon, authenticated;
revoke execute on function public.roll_set(uuid, uuid, uuid, smallint, text) from public, anon, authenticated;
revoke execute on function public.roll_auto_assign(uuid, uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.roll_list(uuid, uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.exam_set_status(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.symbols_generate(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.symbol_set(uuid, uuid, uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.admit_card_instructions_save(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.symbol_list(uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.admit_cards_print(uuid, uuid, integer, integer) from public, anon, authenticated;

grant execute on function public.roll_set(uuid, uuid, uuid, smallint, text) to service_role;
grant execute on function public.roll_auto_assign(uuid, uuid, uuid, uuid, text) to service_role;
grant execute on function public.exam_set_status(uuid, uuid, text, text) to service_role;
grant execute on function public.symbols_generate(uuid, uuid, text, text) to service_role;
grant execute on function public.symbol_set(uuid, uuid, uuid, text, text, text) to service_role;
grant execute on function public.admit_card_instructions_save(uuid, text, text) to service_role;
grant execute on function public.roll_list(uuid, uuid, uuid, integer, integer) to authenticated;
grant execute on function public.symbol_list(uuid, uuid, integer, integer) to authenticated;
grant execute on function public.admit_cards_print(uuid, uuid, integer, integer) to authenticated;
