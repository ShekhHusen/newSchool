-- T3.6 Marksheet and report card (GRADING §5, §7; D-106, D-108, D-114).
-- - Two display settings: show the rank and the symbol number on the marksheet.
-- - result_attendance_entries: working and present days typed for the marksheet when the
--   attendance box is "Entered by class teacher" (Owner, Manager or the class teacher).
-- - marksheet_print(): the data of the A4 marksheets of ONE published result, a page of
--   students at a time, straight from the stored result (no figure is recomputed), plus
--   the school header, the grading scale used, the band remark per subject grade, the
--   symbol number, date of birth and the attendance box. Owner and Manager only. Every
--   call (print or reprint) writes an audit row: who, when, which result and students.

alter table public.grading_settings
  add column marksheet_show_rank boolean not null default true,
  add column marksheet_show_symbol boolean not null default true;

create or replace function public.grading_default_settings()
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object(
    'result_display', 'both', 'overall_grade_from', 'cgpa', 'combine_theory_practical', false,
    'rank_scope', 'class', 'rank_order', 'pass_fail_absent', 'yearly_mode', 'weighted',
    'attendance_box', 'automatic', 'extra_components', '[]'::jsonb,
    'marksheet_show_rank', true, 'marksheet_show_symbol', true);
$$;

-- grading_config_for (T3.2) and grading_save (T3.1) now carry the two display settings.
create or replace function public.grading_config_for(p_school uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'settings', coalesce((
      select jsonb_build_object(
        'result_display', g.result_display, 'overall_grade_from', g.overall_grade_from,
        'combine_theory_practical', g.combine_theory_practical, 'rank_scope', g.rank_scope,
        'rank_order', g.rank_order, 'yearly_mode', g.yearly_mode,
        'attendance_box', g.attendance_box, 'extra_components', to_jsonb(g.extra_components),
        'marksheet_show_rank', g.marksheet_show_rank, 'marksheet_show_symbol', g.marksheet_show_symbol)
      from public.grading_settings g where g.school_id = p_school),
      public.grading_default_settings()),
    'bands', coalesce((
      select jsonb_agg(jsonb_build_object(
          'min_percent', b.min_percent, 'max_percent', b.max_percent, 'grade', b.grade,
          'grade_point', b.grade_point, 'division', b.division, 'remark', b.remark)
        order by b.min_percent desc)
      from public.grading_bands b where b.school_id = p_school),
      public.grading_default_bands()),
    'bands_are_default', not exists (select 1 from public.grading_bands b where b.school_id = p_school),
    'settings_are_default', not exists (select 1 from public.grading_settings g where g.school_id = p_school),
    'symbol_pattern', coalesce(
      (select g.symbol_pattern from public.grading_settings g where g.school_id = p_school),
      public.symbol_default_pattern()));
$$;


create or replace function public.grading_save(
  p_actor uuid,
  p_settings jsonb,
  p_bands jsonb,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb := public.grading_config_for(v_school);
  v_key text;
  v_settings jsonb;
begin
  if p_settings is not null then
    for v_key in select jsonb_object_keys(p_settings) loop
      if not (v_key = any (array['result_display', 'overall_grade_from', 'combine_theory_practical',
          'rank_scope', 'rank_order', 'yearly_mode', 'attendance_box', 'extra_components',
          'marksheet_show_rank', 'marksheet_show_symbol'])) then
        raise exception 'unknown grading setting %', v_key using errcode = '22023';
      end if;
    end loop;
    v_settings := (v_before -> 'settings') || p_settings;
    if jsonb_typeof(v_settings -> 'extra_components') <> 'array'
       or jsonb_typeof(v_settings -> 'combine_theory_practical') <> 'boolean'
       or jsonb_typeof(v_settings -> 'marksheet_show_rank') <> 'boolean'
       or jsonb_typeof(v_settings -> 'marksheet_show_symbol') <> 'boolean' then
      raise exception 'grading settings have the wrong type' using errcode = '22023';
    end if;
    insert into public.grading_settings as g (school_id, result_display, overall_grade_from,
      combine_theory_practical, rank_scope, rank_order, yearly_mode, attendance_box,
      extra_components, marksheet_show_rank, marksheet_show_symbol, updated_by)
    values (v_school, v_settings ->> 'result_display', v_settings ->> 'overall_grade_from',
      (v_settings ->> 'combine_theory_practical')::boolean, v_settings ->> 'rank_scope',
      v_settings ->> 'rank_order', v_settings ->> 'yearly_mode', v_settings ->> 'attendance_box',
      array(select distinct jsonb_array_elements_text(v_settings -> 'extra_components') order by 1),
      (v_settings ->> 'marksheet_show_rank')::boolean, (v_settings ->> 'marksheet_show_symbol')::boolean,
      p_actor)
    on conflict (school_id) do update set
      result_display = excluded.result_display, overall_grade_from = excluded.overall_grade_from,
      combine_theory_practical = excluded.combine_theory_practical, rank_scope = excluded.rank_scope,
      rank_order = excluded.rank_order, yearly_mode = excluded.yearly_mode,
      attendance_box = excluded.attendance_box, extra_components = excluded.extra_components,
      marksheet_show_rank = excluded.marksheet_show_rank,
      marksheet_show_symbol = excluded.marksheet_show_symbol, updated_by = excluded.updated_by;
  end if;

  if p_bands is not null then
    perform public.grading_check_bands(p_bands);
    delete from public.grading_bands where school_id = v_school;
    insert into public.grading_bands (school_id, min_percent, max_percent, grade, grade_point,
      division, remark, created_by)
    select v_school, x.min_percent, x.max_percent, btrim(x.grade), x.grade_point, btrim(x.division),
           nullif(btrim(coalesce(x.remark, '')), ''), p_actor
    from jsonb_to_recordset(p_bands) as x(min_percent numeric, max_percent numeric, grade text,
      grade_point numeric, division text, remark text);
  end if;

  declare
    v_after jsonb := public.grading_config_for(v_school);
  begin
    if v_after -> 'settings' is distinct from v_before -> 'settings' then
      insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
      values (v_school, p_actor, 'update', 'grading_settings', v_school::text,
              v_before -> 'settings', v_after -> 'settings', p_ip);
    end if;
    if v_after -> 'bands' is distinct from v_before -> 'bands' then
      insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
      values (v_school, p_actor, 'update', 'grading_bands', v_school::text,
              jsonb_build_object('bands', v_before -> 'bands'),
              jsonb_build_object('bands', v_after -> 'bands'), p_ip);
    end if;
  end;
end;
$$;


-- ---------------------------------------------------------------------------
-- Attendance typed for the marksheet ("Entered by class teacher", GRADING §7)
-- exam_id null = the yearly report card of that class and year.
-- ---------------------------------------------------------------------------
create table public.result_attendance_entries (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  exam_id uuid references public.exams (id),
  student_id uuid not null references public.students (id),
  working_days smallint not null check (working_days between 0 and 400),
  present_days smallint not null check (present_days >= 0),
  entered_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint result_attendance_present check (present_days <= working_days)
);
create unique index result_attendance_entries_key on public.result_attendance_entries
  (academic_year_id, coalesce(exam_id, '00000000-0000-0000-0000-000000000000'::uuid), student_id);
create index result_attendance_entries_school_idx on public.result_attendance_entries (school_id);
create index result_attendance_entries_class_idx on public.result_attendance_entries (class_id);
create index result_attendance_entries_exam_idx on public.result_attendance_entries (exam_id);
create index result_attendance_entries_student_idx on public.result_attendance_entries (student_id);
create index result_attendance_entries_entered_by_idx on public.result_attendance_entries (entered_by);
alter table public.result_attendance_entries enable row level security;
revoke all on public.result_attendance_entries from public, anon, authenticated;
grant select on public.result_attendance_entries to authenticated;
grant select, insert, update, delete on public.result_attendance_entries to service_role;
create policy result_attendance_entries_select on public.result_attendance_entries for select
  to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- p_rows: [{ "student_id", "working_days", "present_days" }] (null working = remove).
-- Owner and Manager any student; a class teacher only students of own sections today.
create or replace function public.result_attendance_save(
  p_actor uuid,
  p_year uuid,
  p_class uuid,
  p_exam uuid,
  p_rows jsonb,
  p_ip text default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'teacher']::public.app_role[]);
  v_office boolean := exists (select 1 from public.user_roles r where r.user_id = p_actor
                              and r.school_id = v_school and r.role in ('owner', 'manager'));
  v_row record;
  v_n integer := 0;
begin
  if not exists (select 1 from public.academic_years where id = p_year and school_id = v_school)
     or not exists (select 1 from public.classes where id = p_class and school_id = v_school)
     or (p_exam is not null and not exists (select 1 from public.exams where id = p_exam
           and school_id = v_school and class_id = p_class and academic_year_id = p_year)) then
    raise exception 'class, year or exam not found' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 500 then
    raise exception 'send between 1 and 500 rows' using errcode = '22023';
  end if;
  for v_row in
    select x.*, s.section_id
    from jsonb_to_recordset(p_rows) as x(student_id uuid, working_days integer, present_days integer)
    left join public.students s on s.id = x.student_id and s.school_id = v_school and s.class_id = p_class
      and s.status = 'active' and s.deleted_at is null
  loop
    if v_row.section_id is null and not exists (select 1 from public.students s where s.id = v_row.student_id
         and s.school_id = v_school and s.class_id = p_class and s.status = 'active' and s.deleted_at is null) then
      raise exception 'a student is not in this class' using errcode = '22023';
    end if;
    if not v_office and not public.actor_class_teacher_on(p_actor, v_row.section_id, public.kathmandu_today()) then
      raise exception 'only the class teacher of the section can enter these days' using errcode = '42501';
    end if;
    if v_row.working_days is not null and (v_row.working_days not between 0 and 400
         or v_row.present_days is null or v_row.present_days not between 0 and v_row.working_days) then
      raise exception 'present days must be between 0 and the working days' using errcode = '22023';
    end if;
    if v_row.working_days is null then
      delete from public.result_attendance_entries
      where academic_year_id = p_year and exam_id is not distinct from p_exam and student_id = v_row.student_id;
    else
      insert into public.result_attendance_entries as e (school_id, academic_year_id, class_id, exam_id, student_id,
                                                         working_days, present_days, entered_by)
      values (v_school, p_year, p_class, p_exam, v_row.student_id, v_row.working_days, v_row.present_days, p_actor)
      on conflict (academic_year_id, coalesce(exam_id, '00000000-0000-0000-0000-000000000000'::uuid), student_id)
      do update set working_days = excluded.working_days, present_days = excluded.present_days,
                    entered_by = excluded.entered_by, updated_at = now();
    end if;
    v_n := v_n + 1;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'update', 'result_attendance_entries', coalesce(p_exam, p_year)::text,
          jsonb_build_object('class_id', p_class, 'exam_id', p_exam, 'rows', p_rows), p_ip);
  return v_n;
end;
$$;

-- Students of a class with their entered days, paged (O/M).
create or replace function public.result_attendance_list(
  p_year uuid, p_class uuid, p_exam uuid default null, p_offset integer default 0, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sc as (select public.academic_reader_school() as id),
  f as (
    select s.id, s.full_name, sec.name as section_name, r.roll_no, e.working_days, e.present_days
    from sc
    join public.students s on s.school_id = sc.id and s.class_id = p_class and s.status = 'active'
      and s.deleted_at is null
    left join public.sections sec on sec.id = s.section_id
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = p_year
    left join public.result_attendance_entries e on e.student_id = s.id and e.academic_year_id = p_year
      and e.exam_id is not distinct from p_exam
  )
  select case when (select id from sc) is null then null else jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('student_id', x.id, 'full_name', x.full_name,
               'section_name', x.section_name, 'roll_no', x.roll_no, 'working_days', x.working_days,
               'present_days', x.present_days) order by x.o)
             from (select f.*, row_number() over (order by lower(coalesce(f.section_name, '')),
                          f.roll_no nulls last, lower(f.full_name), f.id) o
                   from f order by o
                   offset greatest(coalesce(p_offset, 0), 0)
                   limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Marksheet data of one published result, one page of students (O/M). Audited.
-- ---------------------------------------------------------------------------
create or replace function public.marksheet_print(
  p_publication uuid,
  p_section uuid default null,
  p_student uuid default null,
  p_offset integer default 0,
  p_limit integer default 25
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_pub public.result_publications;
  v_exam public.exams;
  v_year public.academic_years;
  v_cfg jsonb;
  v_from date;
  v_to date;
  v_total integer;
  v_students jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 50);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  if v_school is null then
    return null;
  end if;
  select * into v_pub from public.result_publications where id = p_publication and school_id = v_school;
  if v_pub.id is null or v_pub.status <> 'published' then
    return null;
  end if;
  select * into v_year from public.academic_years where id = v_pub.academic_year_id;
  select * into v_exam from public.exams where id = v_pub.exam_id;
  v_cfg := public.grading_config_for(v_school) -> 'settings';
  -- Attendance period (GRADING §7): year start to the exam end (yearly: the last exam end).
  v_from := v_year.start_date;
  v_to := coalesce(v_exam.end_date, (select max(e.end_date) from public.exams e
            where e.id in (select (x ->> 'exam_id')::uuid from jsonb_array_elements(v_pub.summary -> 'exams') x)));

  select count(*) into v_total from public.student_results r
  where r.publication_id = v_pub.id and (p_section is null or r.section_id = p_section)
    and (p_student is null or r.student_id = p_student);

  with page as (
    select r.*, row_number() over (order by lower(coalesce(r.data ->> 'section_name', '')),
                  r.roll_no nulls last, lower(r.data ->> 'full_name'), r.student_id) as o
    from public.student_results r
    where r.publication_id = v_pub.id and (p_section is null or r.section_id = p_section)
      and (p_student is null or r.student_id = p_student)
    order by o offset v_offset limit v_limit
  ),
  bands as (
    select * from jsonb_to_recordset(v_pub.summary -> 'bands')
      as b(min_percent numeric, max_percent numeric, grade text, remark text)
  ),
  att as (
    select p.student_id,
           case v_cfg ->> 'attendance_box'
             when 'automatic' then (
               select jsonb_build_object('working_days', count(*) filter (where t.code <> 'H'),
                        'present_days', count(*) filter (where t.code = 'P'))
               from public.student_attendance a join public.attendance_types t on t.id = a.type_id
               where a.student_id = p.student_id and a.date between v_from and v_to)
             when 'entered' then (
               select jsonb_build_object('working_days', e.working_days, 'present_days', e.present_days)
               from public.result_attendance_entries e
               where e.student_id = p.student_id and e.academic_year_id = v_pub.academic_year_id
                 and e.exam_id is not distinct from v_pub.exam_id)
           end as days
    from page p
  )
  select coalesce(jsonb_agg(
      (p.data - 'subjects')
      || jsonb_build_object(
           'symbol_no', case when v_pub.exam_id is not null and (v_cfg ->> 'marksheet_show_symbol')::boolean
                             then (select y.symbol_no from public.exam_symbols y
                                   where y.exam_id = v_pub.exam_id and y.student_id = p.student_id) end,
           'rank', case when (v_cfg ->> 'marksheet_show_rank')::boolean then p.rank end,
           'date_of_birth', s.date_of_birth,
           'attendance', case when a.days is null or (a.days ->> 'working_days') is null then null
                              else a.days || jsonb_build_object(
                                'absent_days', (a.days ->> 'working_days')::integer - (a.days ->> 'present_days')::integer,
                                'percentage', round((a.days ->> 'present_days')::numeric
                                  / nullif((a.days ->> 'working_days')::numeric, 0) * 100, 2)) end,
           'subjects', (
             select jsonb_agg(sj || jsonb_build_object('remark', (
                      select b.remark from bands b where b.grade = sj ->> 'grade'
                        and (sj ->> 'percentage')::numeric between b.min_percent and b.max_percent limit 1))
                      order by n)
             from jsonb_array_elements(p.data -> 'subjects') with ordinality as q(sj, n)))
      order by p.o), '[]'::jsonb)
  into v_students
  from page p
  join public.students s on s.id = p.student_id
  left join att a on a.student_id = p.student_id;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), 'print', 'student_results', v_pub.id::text,
          jsonb_build_object('kind', v_pub.kind, 'exam_id', v_pub.exam_id, 'section_id', p_section,
                             'student_id', p_student, 'offset', v_offset,
                             'students', (select jsonb_agg(x ->> 'student_id') from jsonb_array_elements(v_students) x)));

  return jsonb_build_object(
    'school', (select jsonb_build_object('name', sc.name, 'address', sc.address, 'phone', sc.phone,
                 'registration_no', sc.registration_no, 'school_code', sc.school_code,
                 'principal_name', sc.principal_name, 'principal_designation', sc.principal_designation)
               from public.schools sc where sc.id = v_school),
    'publication', jsonb_build_object('id', v_pub.id, 'kind', v_pub.kind, 'mode', v_pub.mode,
                     'published_at', v_pub.published_at, 'exams', v_pub.summary -> 'exams'),
    'exam', case when v_exam.id is not null then jsonb_build_object('name', v_exam.name, 'kind', v_exam.kind,
              'terminal_no', v_exam.terminal_no, 'start_date', v_exam.start_date, 'end_date', v_exam.end_date) end,
    'year_label', v_year.label_bs,
    'class_name', (select name from public.classes where id = v_pub.class_id),
    'settings', jsonb_build_object('result_display', v_pub.summary #>> '{settings,result_display}',
                  'attendance_box', v_cfg ->> 'attendance_box',
                  'show_rank', (v_cfg ->> 'marksheet_show_rank')::boolean,
                  'show_symbol', (v_cfg ->> 'marksheet_show_symbol')::boolean),
    'bands', v_pub.summary -> 'bands',
    'issued_on', public.kathmandu_today(),
    'total', v_total,
    'offset', v_offset,
    'limit', v_limit,
    'students', v_students);
end;
$$;

-- Published results a printout can be made from (O/M), newest first, paged.
create or replace function public.published_results_list(
  p_year uuid default null, p_class uuid default null, p_offset integer default 0, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sc as (select public.academic_reader_school() as id),
  f as (
    select p.id, p.kind, p.mode, p.published_at, p.class_id, c.name as class_name, y.label_bs as year_label,
           e.name as exam_name, (select count(*) from public.student_results r where r.publication_id = p.id) as students
    from sc
    join public.result_publications p on p.school_id = sc.id and p.status = 'published'
    join public.classes c on c.id = p.class_id
    join public.academic_years y on y.id = p.academic_year_id
    left join public.exams e on e.id = p.exam_id
    where (p_year is null or p.academic_year_id = p_year) and (p_class is null or p.class_id = p_class)
  )
  select case when (select id from sc) is null then null else jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'o' order by x.o)
             from (select f.*, row_number() over (order by f.published_at desc, f.id) o from f order by o
                   offset greatest(coalesce(p_offset, 0), 0)
                   limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.grading_default_settings() from public, anon, authenticated;
revoke execute on function public.grading_config_for(uuid) from public, anon, authenticated;
revoke execute on function public.grading_save(uuid, jsonb, jsonb, text) from public, anon, authenticated;
revoke execute on function public.result_attendance_save(uuid, uuid, uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.result_attendance_list(uuid, uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.marksheet_print(uuid, uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.published_results_list(uuid, uuid, integer, integer) from public, anon, authenticated;

grant execute on function public.grading_config_for(uuid) to service_role;
grant execute on function public.grading_save(uuid, jsonb, jsonb, text) to service_role;
grant execute on function public.result_attendance_save(uuid, uuid, uuid, uuid, jsonb, text) to service_role;
grant execute on function public.result_attendance_list(uuid, uuid, uuid, integer, integer) to authenticated;
grant execute on function public.marksheet_print(uuid, uuid, uuid, integer, integer) to authenticated;
grant execute on function public.published_results_list(uuid, uuid, integer, integer) to authenticated;
