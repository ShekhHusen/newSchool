-- T3.5 Verification and results (GRADING §3 rules 1-12, §4; D-101 to D-105, D-113).
-- - marks_verify / marks_unverify: Manager or Owner verifies a submitted sheet; the Owner
--   can send a verified sheet back (reason) while the results are not published.
-- - results_compute(): THE single source of truth for every rule of GRADING §3, for a
--   terminal exam (from the marks) and for the yearly result (from the published
--   terminal results). Deterministic: same input, same output. Nothing else computes
--   results; screens and prints show what it returned (live preview) or what publish
--   stored from it.
-- - result_publications + student_results: a published result keeps its numbers (and
--   the settings and bands used). Publishing locks marks, sheets and Marks Setup of the
--   exam. Unpublish: Owner only, with a reason; history is kept.
-- Writes: service role with the role check inside; reads: authenticated, checked inside.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.result_publications (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  kind text not null check (kind in ('exam', 'year')),
  exam_id uuid references public.exams (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  mode text not null check (mode in ('terminal', 'weighted', 'unweighted')),
  status text not null default 'published' check (status in ('published', 'unpublished')),
  summary jsonb not null,
  published_by uuid references auth.users (id),
  published_at timestamptz not null default now(),
  unpublished_by uuid references auth.users (id),
  unpublished_at timestamptz,
  unpublish_reason text check (unpublish_reason is null or length(unpublish_reason) <= 300),
  constraint result_publications_kind check ((kind = 'exam') = (exam_id is not null))
);
create unique index result_publications_exam_live on public.result_publications (exam_id)
  where kind = 'exam' and status = 'published';
create unique index result_publications_year_live on public.result_publications (academic_year_id, class_id)
  where kind = 'year' and status = 'published';
create index result_publications_school_idx on public.result_publications (school_id, published_at desc, id);
create index result_publications_exam_idx on public.result_publications (exam_id);
create index result_publications_year_idx on public.result_publications (academic_year_id);
create index result_publications_class_idx on public.result_publications (class_id);
create index result_publications_published_by_idx on public.result_publications (published_by);
create index result_publications_unpublished_by_idx on public.result_publications (unpublished_by);

create table public.student_results (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  publication_id uuid not null references public.result_publications (id),
  student_id uuid not null references public.students (id),
  section_id uuid references public.sections (id),
  roll_no smallint,
  result text not null check (result in ('PASS', 'FAIL', 'ABSENT')),
  percentage numeric(5, 2),
  rank integer,
  data jsonb not null,
  constraint student_results_key unique (publication_id, student_id)
);
create index student_results_school_idx on public.student_results (school_id);
create index student_results_student_idx on public.student_results (student_id);
create index student_results_section_idx on public.student_results (section_id);
create index student_results_order_idx on public.student_results (publication_id, section_id, roll_no, id);

alter table public.result_publications enable row level security;
alter table public.student_results enable row level security;
revoke all on public.result_publications, public.student_results from public, anon, authenticated;
grant select on public.result_publications, public.student_results to authenticated;
grant select, insert, update on public.result_publications, public.student_results to service_role;
create policy result_publications_select on public.result_publications for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));
create policy student_results_select on public.student_results for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- ---------------------------------------------------------------------------
-- Lock: nothing that feeds a published exam result may change.
-- ---------------------------------------------------------------------------
create or replace function public.exam_is_published(p_exam uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.result_publications
                 where exam_id = p_exam and kind = 'exam' and status = 'published');
$$;

create or replace function public.results_lock_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_exam uuid;
begin
  if tg_table_name = 'exam_subject_components' then
    select exam_id into v_exam from public.exam_subjects
    where id = case when tg_op = 'DELETE' then old.exam_subject_id else new.exam_subject_id end;
  elsif tg_op = 'DELETE' then
    v_exam := old.exam_id;
  else
    v_exam := new.exam_id;
  end if;
  if public.exam_is_published(v_exam) then
    raise exception 'the results of this exam are published; the Owner must unpublish them first'
      using errcode = '23514';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
create trigger marks_results_lock before insert or update or delete on public.marks
  for each row execute function public.results_lock_guard();
create trigger marks_sheets_results_lock before insert or update or delete on public.marks_sheets
  for each row execute function public.results_lock_guard();
create trigger exam_subject_components_results_lock
  before insert or update or delete on public.exam_subject_components
  for each row execute function public.results_lock_guard();

-- ---------------------------------------------------------------------------
-- Verify (Manager or Owner) and send back (Owner, reason, not published)
-- ---------------------------------------------------------------------------
create or replace function public.marks_verify(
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
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
begin
  if not exists (select 1 from public.exam_subjects where id = p_exam_subject and school_id = v_school) then
    raise exception 'exam subject not found' using errcode = 'P0002';
  end if;
  if public.marks_sheet_status(p_exam_subject, p_section) <> 'submitted' then
    raise exception 'only submitted marks can be verified' using errcode = '23514';
  end if;
  update public.marks_sheets set status = 'verified', updated_by = p_actor
  where exam_subject_id = p_exam_subject and section_id is not distinct from p_section;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'verify', 'marks_sheets', p_exam_subject::text,
          jsonb_build_object('status', 'submitted', 'section_id', p_section),
          jsonb_build_object('status', 'verified', 'section_id', p_section), p_ip);
end;
$$;

create or replace function public.marks_unverify(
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
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
begin
  if not exists (select 1 from public.exam_subjects where id = p_exam_subject and school_id = v_school) then
    raise exception 'exam subject not found' using errcode = 'P0002';
  end if;
  if public.marks_sheet_status(p_exam_subject, p_section) <> 'verified' then
    raise exception 'these marks are not verified' using errcode = '23514';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason' using errcode = '22023';
  end if;
  update public.marks_sheets set status = 'open', updated_by = p_actor
  where exam_subject_id = p_exam_subject and section_id is not distinct from p_section;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'unverify', 'marks_sheets', p_exam_subject::text,
          jsonb_build_object('status', 'verified', 'section_id', p_section),
          jsonb_build_object('status', 'open', 'section_id', p_section, 'reason', btrim(p_reason)), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- results_compute: every rule of GRADING §3, in one place.
--   p_exam set            -> terminal result of that exam from the marks (rules 1-11)
--   p_exam null           -> yearly result of p_class in p_year (rule 12) from the
--                            published terminal and final results, by the yearly setting
-- Per component, subject and student it returns the figures, grades, pass/fail, the
-- highest per subject (absent ignored) and the rank. Internal: called by the read and
-- publish functions below only.
--
-- Aggregation over exams (one exam for a terminal result, so it reduces to rules 3-11):
--   unweighted: obtained, full and pass marks are summed; % = obtained / full
--   weighted:   each exam's weightage (must total 100) is applied to its percentages
--               per subject and overall; a component passes when the weighted share
--               of its marks reaches the weighted share of its pass marks
-- ---------------------------------------------------------------------------
create or replace function public.results_compute(
  p_school uuid,
  p_exam uuid,
  p_year uuid default null,
  p_class uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_cfg jsonb := public.grading_config_for(p_school);
  v_set jsonb := v_cfg -> 'settings';
  v_combine boolean := coalesce((v_set ->> 'combine_theory_practical')::boolean, false);
  v_extras text[] := array(select jsonb_array_elements_text(v_set -> 'extra_components'));
  v_mode text;
  v_exam public.exams;
  v_class uuid := p_class;
  v_year uuid := p_year;
  v_wsum numeric;
  v_wnull integer;
  v_exams jsonb;
  v_out jsonb;
begin
  if p_exam is not null then
    select * into v_exam from public.exams where id = p_exam and school_id = p_school;
    if v_exam.id is null then
      raise exception 'exam not found' using errcode = 'P0002';
    end if;
    v_mode := 'terminal';
    v_class := v_exam.class_id;
    v_year := v_exam.academic_year_id;
    v_exams := jsonb_build_array(jsonb_build_object('exam_id', v_exam.id, 'name', v_exam.name,
      'weightage', v_exam.weightage));
  else
    if not exists (select 1 from public.classes where id = v_class and school_id = p_school)
       or not exists (select 1 from public.academic_years where id = v_year and school_id = p_school) then
      raise exception 'class or academic year not found' using errcode = 'P0002';
    end if;
    v_mode := v_set ->> 'yearly_mode';
    if v_mode = 'terminal_only' then
      raise exception 'yearly results are switched off (Settings > Academics: terminal-wise only)'
        using errcode = '22023';
    end if;
    select jsonb_agg(jsonb_build_object('exam_id', e.id, 'name', e.name, 'weightage', e.weightage)
                     order by e.start_date),
           sum(e.weightage), count(*) filter (where e.weightage is null)
    into v_exams, v_wsum, v_wnull
    from public.result_publications p
    join public.exams e on e.id = p.exam_id
    where p.school_id = p_school and p.kind = 'exam' and p.status = 'published'
      and e.class_id = v_class and e.academic_year_id = v_year and e.kind in ('terminal', 'final');
    if v_exams is null then
      raise exception 'no published terminal or final results for this class and year' using errcode = '22023';
    end if;
    if v_mode = 'weighted' and (v_wnull > 0 or v_wsum <> 100) then
      raise exception 'the weightage of the published exams totals %; it must be 100%% (set it on each exam)',
        coalesce(v_wsum, 0)::text || '%' || case when v_wnull > 0 then ' and ' || v_wnull || ' exam(s) have none' else '' end
        using errcode = '22023';
    end if;
  end if;

  with
  bands as (
    select * from jsonb_to_recordset(v_cfg -> 'bands')
      as b(min_percent numeric, max_percent numeric, grade text, grade_point numeric, division text, remark text)
  ),
  st as (
    select s.id, s.full_name, s.section_id, sec.name as section_name, r.roll_no
    from public.students s
    left join public.sections sec on sec.id = s.section_id
    left join public.student_rolls r on r.student_id = s.id and r.academic_year_id = v_year
    where s.school_id = p_school and s.class_id = v_class and s.status = 'active' and s.deleted_at is null
  ),
  -- Rule 2: one row per student, exam, subject row and component (terminal: live marks).
  cells_t as (
    select st.id as student_id, v_exam.id as exam_id, v_exam.start_date as exam_start, 1::numeric as w,
           es.class_subject_id as cs_id, sb.name as subject_name, sb.code as subject_code,
           es.credit_hours as ch, k.component, k.full_marks as full_m, k.pass_marks as pass_m,
           coalesce(m.marks, 0) as obt, coalesce(m.absent, false) as absent, m.id is null as missing
    from st
    cross join public.exam_subjects es
    join public.class_subjects cs on cs.id = es.class_subject_id
    join public.subjects sb on sb.id = cs.subject_id
    join public.exam_subject_components k on k.exam_subject_id = es.id
    left join public.marks m on m.exam_subject_id = es.id and m.component = k.component and m.student_id = st.id
    where v_mode = 'terminal' and es.exam_id = v_exam.id
      and (not (k.component = any (public.extra_marks_components())) or k.component = any (v_extras))
  ),
  -- Rule 12: the yearly result reads the stored (published) terminal figures.
  pubs as (
    select p.id as pub_id, e.id as exam_id, e.start_date,
           case when v_mode = 'weighted' then e.weightage else 1 end::numeric as w
    from public.result_publications p
    join public.exams e on e.id = p.exam_id
    where v_mode <> 'terminal' and p.school_id = p_school and p.kind = 'exam' and p.status = 'published'
      and e.class_id = v_class and e.academic_year_id = v_year and e.kind in ('terminal', 'final')
  ),
  cells_y as (
    select r.student_id, pubs.exam_id, pubs.start_date as exam_start, pubs.w,
           (sj ->> 'class_subject_id')::uuid as cs_id, sj ->> 'subject_name' as subject_name,
           sj ->> 'subject_code' as subject_code, (sj ->> 'credit_hours')::numeric as ch,
           c ->> 'component' as component, (c ->> 'full_marks')::numeric as full_m,
           (c ->> 'pass_marks')::numeric as pass_m, (c ->> 'obtained')::numeric as obt,
           (c ->> 'absent')::boolean as absent, false as missing
    from pubs
    join public.student_results r on r.publication_id = pubs.pub_id
    join st on st.id = r.student_id
    cross join lateral jsonb_array_elements(r.data -> 'subjects') sj
    cross join lateral jsonb_array_elements(sj -> 'components') c
  ),
  cells as (select * from cells_t union all select * from cells_y),
  -- Per student, subject row and exam.
  pe as (
    select student_id, cs_id, exam_id, max(w) as w, max(exam_start) as exam_start,
           max(subject_name) as subject_name, max(subject_code) as subject_code, max(ch) as ch,
           sum(full_m) as full_e, sum(obt) as obt_e,
           round(sum(obt) / nullif(sum(full_m), 0) * 100, 2) as pct_e,
           bool_or(absent) as absent_e, bool_or(missing) as missing_e,
           count(*) filter (where component in ('theory', 'practical')) = 2 as has_tp,
           sum(obt) filter (where component in ('theory', 'practical')) as obt_tp,
           sum(pass_m) filter (where component in ('theory', 'practical')) as pass_tp,
           sum(full_m) filter (where component in ('theory', 'practical')) as full_tp
    from cells group by student_id, cs_id, exam_id
  ),
  -- Per student, subject row and component over the exams (rule 3, each component).
  pc as (
    select c.student_id, c.cs_id, c.component,
           case when v_mode = 'weighted' then round(sum(c.w * c.full_m) / sum(c.w), 2) else sum(c.full_m) end as full_m,
           case when v_mode = 'weighted' then round(sum(c.w * c.pass_m) / sum(c.w), 2) else sum(c.pass_m) end as pass_m,
           case when v_mode = 'weighted' then round(sum(c.w * c.obt) / sum(c.w), 2) else sum(c.obt) end as obt,
           bool_or(c.absent) as absent,
           case when v_mode = 'weighted' then sum(c.w * c.obt / c.full_m) >= sum(c.w * c.pass_m / c.full_m)
                else sum(c.obt) >= sum(c.pass_m) end as reaches_pass
    from cells c group by c.student_id, c.cs_id, c.component
  ),
  pcg as (
    select pc.*, round(pc.obt / nullif(pc.full_m, 0) * 100, 2) as pct,
           (select b.grade from bands b where round(pc.obt / nullif(pc.full_m, 0) * 100, 2)
              between b.min_percent and b.max_percent order by b.min_percent desc limit 1) as grade
    from pc
  ),
  -- Per student and subject row (rules 3, 4, 9).
  ps as (
    select pe.student_id, pe.cs_id, max(pe.subject_name) as subject_name, max(pe.subject_code) as subject_code,
           (array_agg(pe.ch order by pe.exam_start desc))[1] as ch,
           case when v_mode = 'weighted' then round(sum(pe.w * pe.obt_e) / sum(pe.w), 2) else sum(pe.obt_e) end as obt,
           case when v_mode = 'weighted' then round(sum(pe.w * pe.full_e) / sum(pe.w), 2) else sum(pe.full_e) end as full_m,
           case when v_mode = 'weighted' then round(sum(pe.w * pe.pct_e) / sum(pe.w), 2)
                else round(sum(pe.obt_e) / nullif(sum(pe.full_e), 0) * 100, 2) end as pct,
           bool_or(pe.absent_e) as absent, bool_or(pe.missing_e) as missing,
           bool_and(pe.has_tp) as has_tp,
           case when v_mode = 'weighted'
                then sum(pe.w * pe.obt_tp / nullif(pe.full_tp, 0)) >= sum(pe.w * pe.pass_tp / nullif(pe.full_tp, 0))
                else sum(pe.obt_tp) >= sum(pe.pass_tp) end as tp_reaches
    from pe group by pe.student_id, pe.cs_id
  ),
  psp as (
    select ps.*,
           not ps.absent
             and coalesce((select bool_and(pcg.reaches_pass) from pcg
                           where pcg.student_id = ps.student_id and pcg.cs_id = ps.cs_id
                             and not (v_combine and ps.has_tp and pcg.component in ('theory', 'practical'))), true)
             and (not (v_combine and ps.has_tp) or coalesce(ps.tp_reaches, false)) as passed,
           (select to_jsonb(b) from bands b where ps.pct between b.min_percent and b.max_percent
            order by b.min_percent desc limit 1) as band
    from ps
  ),
  -- Rule 10: highest per subject row, absent students ignored.
  high as (
    select cs_id, max(obt) filter (where not absent) as highest from psp group by cs_id
  ),
  -- Overall per exam (weighted overall percentage, rule 12).
  pex as (
    select student_id, exam_id, max(w) as w, round(sum(obt_e) / nullif(sum(full_e), 0) * 100, 2) as pct_x
    from pe group by student_id, exam_id
  ),
  -- Per student (rules 5, 6, 9).
  pst as (
    select st.id as student_id, st.full_name, st.section_id, st.section_name, st.roll_no,
           sum(psp.obt) as total, sum(psp.full_m) as full_total,
           case when v_mode = 'weighted'
                then (select round(sum(x.w * x.pct_x) / sum(x.w), 2) from pex x where x.student_id = st.id)
                else round(sum(psp.obt) / nullif(sum(psp.full_m), 0) * 100, 2) end as pct,
           round(sum((psp.band ->> 'grade_point')::numeric * psp.ch) / nullif(sum(psp.ch), 0), 2) as cgpa,
           bool_or(psp.absent) as any_absent, bool_and(psp.passed) as all_pass,
           count(*) filter (where psp.missing) as missing_subjects
    from st join psp on psp.student_id = st.id
    group by st.id, st.full_name, st.section_id, st.section_name, st.roll_no
  ),
  -- Rules 7, 8, 9.
  psr as (
    select pst.*,
           case when pst.any_absent then 'ABSENT' when pst.all_pass then 'PASS' else 'FAIL' end as result,
           case when v_set ->> 'overall_grade_from' = 'percentage'
                then (select to_jsonb(b) from bands b where pst.pct between b.min_percent and b.max_percent
                      order by b.min_percent desc limit 1)
                else (select to_jsonb(b) from bands b where b.grade_point <= pst.cgpa
                      order by b.grade_point desc, b.min_percent desc limit 1) end as overall,
           (select b.division from bands b where pst.pct between b.min_percent and b.max_percent
            order by b.min_percent desc limit 1) as band_division
    from pst
  ),
  -- Rule 11: rank within the scope; equal percentages share a rank, the next is skipped.
  pranked as (
    select psr.*,
           rank() over (
             partition by case when v_set ->> 'rank_scope' = 'section' then psr.section_id end
             order by case v_set ->> 'rank_order'
                        when 'pass_fail_absent' then case psr.result when 'PASS' then 1 when 'FAIL' then 2 else 3 end
                        when 'sat_together' then case psr.result when 'ABSENT' then 2 else 1 end
                        else 1 end,
                      psr.pct desc nulls last) as rank
    from psr
  )
  select jsonb_build_object(
    'mode', v_mode,
    'exams', v_exams,
    'settings', v_set,
    'bands', v_cfg -> 'bands',
    'missing', (select count(*) from cells where missing),
    'subjects', coalesce((
      select jsonb_agg(jsonb_build_object('class_subject_id', s.cs_id, 'subject_name', s.subject_name,
               'subject_code', s.subject_code, 'highest', h.highest) order by lower(s.subject_name), s.cs_id)
      from (select distinct on (cs_id) cs_id, subject_name, subject_code from psp order by cs_id) s
      join high h on h.cs_id = s.cs_id), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
          'student_id', r.student_id, 'full_name', r.full_name, 'section_id', r.section_id,
          'section_name', r.section_name, 'roll_no', r.roll_no,
          'total', r.total, 'full_total', r.full_total, 'percentage', r.pct, 'cgpa', r.cgpa,
          'grade', r.overall ->> 'grade', 'grade_point', (r.overall ->> 'grade_point')::numeric,
          'division', case when r.result = 'PASS' then r.band_division else 'Fail' end,
          'result', r.result, 'rank', r.rank, 'missing_subjects', r.missing_subjects,
          'subjects', (
            select jsonb_agg(jsonb_build_object(
                'class_subject_id', p.cs_id, 'subject_name', p.subject_name, 'subject_code', p.subject_code,
                'credit_hours', p.ch, 'full_marks', p.full_m, 'obtained', p.obt, 'percentage', p.pct,
                'grade', p.band ->> 'grade', 'grade_point', (p.band ->> 'grade_point')::numeric,
                'passed', p.passed, 'absent', p.absent, 'highest', h.highest,
                'components', (
                  select jsonb_agg(jsonb_build_object('component', g.component, 'full_marks', g.full_m,
                           'pass_marks', g.pass_m, 'obtained', g.obt, 'absent', g.absent,
                           'percentage', g.pct, 'grade', g.grade, 'reaches_pass', g.reaches_pass)
                           order by array_position(public.marks_components(), g.component))
                  from pcg g where g.student_id = p.student_id and g.cs_id = p.cs_id))
              order by lower(p.subject_name), p.cs_id)
            from psp p join high h on h.cs_id = p.cs_id where p.student_id = r.student_id))
        order by lower(coalesce(r.section_name, '')), r.roll_no nulls last, lower(r.full_name), r.student_id)
      from pranked r), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Readiness, publish, unpublish
-- ---------------------------------------------------------------------------

-- Sheets of an exam (subject row x section with students) not verified yet.
create or replace function public.exam_unverified_sheets(p_exam uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer
  from public.exam_subjects es
  join public.exams e on e.id = es.exam_id
  cross join lateral (
    select distinct s.section_id from public.students s
    where s.class_id = e.class_id and s.school_id = e.school_id and s.status = 'active' and s.deleted_at is null
  ) g
  where es.exam_id = p_exam
    and public.marks_sheet_status(es.id, g.section_id) <> 'verified';
$$;

-- Store a computed result as a publication with one row per student.
create or replace function public.results_store(
  p_school uuid, p_actor uuid, p_kind text, p_exam uuid, p_year uuid, p_class uuid, p_result jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pub uuid;
begin
  insert into public.result_publications (school_id, kind, exam_id, academic_year_id, class_id, mode,
                                          summary, published_by)
  values (p_school, p_kind, p_exam, p_year, p_class, p_result ->> 'mode', p_result - 'students', p_actor)
  returning id into v_pub;
  insert into public.student_results (school_id, publication_id, student_id, section_id, roll_no, result,
                                      percentage, rank, data)
  select p_school, v_pub, (x ->> 'student_id')::uuid, (x ->> 'section_id')::uuid, (x ->> 'roll_no')::smallint,
         x ->> 'result', (x ->> 'percentage')::numeric, (x ->> 'rank')::integer, x
  from jsonb_array_elements(p_result -> 'students') x;
  return v_pub;
end;
$$;

create or replace function public.results_publish_exam(p_actor uuid, p_exam uuid, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_exam public.exams;
  v_left integer;
  v_result jsonb;
  v_pub uuid;
begin
  select * into v_exam from public.exams where id = p_exam and school_id = v_school;
  if v_exam.id is null then
    raise exception 'exam not found' using errcode = 'P0002';
  end if;
  if v_exam.status = 'draft' then
    raise exception 'the exam is still a draft' using errcode = '23514';
  end if;
  if public.exam_is_published(p_exam) then
    raise exception 'the results of this exam are already published' using errcode = '23514';
  end if;
  v_left := public.exam_unverified_sheets(p_exam);
  if v_left > 0 then
    raise exception '% marks sheet(s) are not verified yet', v_left using errcode = '23514';
  end if;
  v_result := public.results_compute(v_school, p_exam);
  if (v_result ->> 'missing')::integer > 0 then
    raise exception '% marks are empty (students added after the sheets were verified?)', v_result ->> 'missing'
      using errcode = '23514';
  end if;
  if jsonb_array_length(v_result -> 'students') = 0 then
    raise exception 'there are no students with marks in this exam' using errcode = '23514';
  end if;
  v_pub := public.results_store(v_school, p_actor, 'exam', p_exam, v_exam.academic_year_id, v_exam.class_id, v_result);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'publish', 'result_publications', v_pub::text,
          jsonb_build_object('exam_id', p_exam, 'students', jsonb_array_length(v_result -> 'students')), p_ip);
  return v_pub;
end;
$$;

create or replace function public.results_publish_year(p_actor uuid, p_year uuid, p_class uuid, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_result jsonb;
  v_pub uuid;
begin
  if exists (select 1 from public.result_publications where academic_year_id = p_year and class_id = p_class
             and kind = 'year' and status = 'published' and school_id = v_school) then
    raise exception 'the yearly result of this class is already published' using errcode = '23514';
  end if;
  v_result := public.results_compute(v_school, null, p_year, p_class);
  v_pub := public.results_store(v_school, p_actor, 'year', null, p_year, p_class, v_result);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'publish', 'result_publications', v_pub::text,
          jsonb_build_object('academic_year_id', p_year, 'class_id', p_class, 'mode', v_result ->> 'mode',
                             'students', jsonb_array_length(v_result -> 'students')), p_ip);
  return v_pub;
end;
$$;

-- Owner only, with a reason. An exam inside a published yearly result cannot be
-- unpublished until the yearly result is.
create or replace function public.results_unpublish(p_actor uuid, p_publication uuid, p_reason text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_pub public.result_publications;
begin
  select * into v_pub from public.result_publications where id = p_publication and school_id = v_school;
  if v_pub.id is null then
    raise exception 'result not found' using errcode = 'P0002';
  end if;
  if v_pub.status <> 'published' then
    raise exception 'this result is not published' using errcode = '23514';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason to unpublish' using errcode = '22023';
  end if;
  if v_pub.kind = 'exam' and exists (
       select 1 from public.result_publications y
       where y.kind = 'year' and y.status = 'published' and y.class_id = v_pub.class_id
         and y.academic_year_id = v_pub.academic_year_id
         and y.summary -> 'exams' @> jsonb_build_array(jsonb_build_object('exam_id', v_pub.exam_id))) then
    raise exception 'the yearly result uses this exam; unpublish the yearly result first' using errcode = '23514';
  end if;
  update public.result_publications set status = 'unpublished', unpublished_by = p_actor,
    unpublished_at = now(), unpublish_reason = btrim(p_reason)
  where id = p_publication;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'unpublish', 'result_publications', p_publication::text,
          jsonb_build_object('status', 'published'),
          jsonb_build_object('status', 'unpublished', 'reason', btrim(p_reason)), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M; checked inside)
-- ---------------------------------------------------------------------------

-- Live preview of an exam (not stored) or the published one, students paged.
create or replace function public.exam_results_view(
  p_exam uuid,
  p_offset integer default 0,
  p_limit integer default 50
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_exam public.exams;
  v_pub public.result_publications;
  v_result jsonb;
  v_students jsonb;
  v_total integer;
begin
  if v_school is null then
    return null;
  end if;
  select * into v_exam from public.exams where id = p_exam and school_id = v_school;
  if v_exam.id is null then
    return null;
  end if;
  select * into v_pub from public.result_publications
  where exam_id = p_exam and kind = 'exam' and status = 'published';
  if v_pub.id is not null then
    select count(*), coalesce(jsonb_agg(x.data order by x.o), '[]'::jsonb)
    into v_total, v_students
    from (select r.data, row_number() over (order by lower(coalesce(r.data ->> 'section_name', '')),
                 r.roll_no nulls last, lower(r.data ->> 'full_name'), r.student_id) o
          from public.student_results r where r.publication_id = v_pub.id) x
    where x.o > greatest(coalesce(p_offset, 0), 0)
      and x.o <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 50), 1), 100);
    select count(*) into v_total from public.student_results where publication_id = v_pub.id;
    return v_pub.summary || jsonb_build_object('published', true, 'publication_id', v_pub.id,
      'published_at', v_pub.published_at, 'exam_name', v_exam.name, 'exam_status', v_exam.status,
      'unverified', 0, 'total', v_total, 'students', v_students);
  end if;
  v_result := public.results_compute(v_school, p_exam);
  select coalesce(jsonb_agg(x order by o), '[]'::jsonb) into v_students
  from jsonb_array_elements(v_result -> 'students') with ordinality as t(x, o)
  where o > greatest(coalesce(p_offset, 0), 0)
    and o <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 50), 1), 100);
  return (v_result - 'students') || jsonb_build_object('published', false, 'exam_name', v_exam.name,
    'exam_status', v_exam.status, 'unverified', public.exam_unverified_sheets(p_exam),
    'total', jsonb_array_length(v_result -> 'students'), 'students', v_students);
end;
$$;

-- Yearly preview (live, from the published exams) or the published yearly result, paged.
create or replace function public.year_results_view(
  p_year uuid,
  p_class uuid,
  p_offset integer default 0,
  p_limit integer default 50
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_pub public.result_publications;
  v_result jsonb;
  v_students jsonb;
begin
  if v_school is null or not exists (select 1 from public.classes where id = p_class and school_id = v_school) then
    return null;
  end if;
  select * into v_pub from public.result_publications
  where academic_year_id = p_year and class_id = p_class and kind = 'year' and status = 'published'
    and school_id = v_school;
  if v_pub.id is not null then
    select coalesce(jsonb_agg(x.data order by x.o), '[]'::jsonb) into v_students
    from (select r.data, row_number() over (order by lower(coalesce(r.data ->> 'section_name', '')),
                 r.roll_no nulls last, lower(r.data ->> 'full_name'), r.student_id) o
          from public.student_results r where r.publication_id = v_pub.id) x
    where x.o > greatest(coalesce(p_offset, 0), 0)
      and x.o <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 50), 1), 100);
    return v_pub.summary || jsonb_build_object('published', true, 'publication_id', v_pub.id,
      'published_at', v_pub.published_at,
      'total', (select count(*) from public.student_results where publication_id = v_pub.id),
      'students', v_students);
  end if;
  begin
    v_result := public.results_compute(v_school, null, p_year, p_class);
  exception when sqlstate '22023' then
    return jsonb_build_object('published', false, 'error', sqlerrm, 'total', 0, 'students', '[]'::jsonb);
  end;
  select coalesce(jsonb_agg(x order by o), '[]'::jsonb) into v_students
  from jsonb_array_elements(v_result -> 'students') with ordinality as t(x, o)
  where o > greatest(coalesce(p_offset, 0), 0)
    and o <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 50), 1), 100);
  return (v_result - 'students') || jsonb_build_object('published', false,
    'total', jsonb_array_length(v_result -> 'students'), 'students', v_students);
end;
$$;

-- Marks sheets of an exam with their status (for verification), paged.
create or replace function public.exam_sheets_list(p_exam uuid, p_offset integer default 0, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sc as (select public.academic_reader_school() as id),
  f as (
    select es.id as exam_subject_id, sb.name as subject_name, g.section_id, sec.name as section_name,
           public.marks_sheet_status(es.id, g.section_id) as status
    from sc
    join public.exams e on e.id = p_exam and e.school_id = sc.id
    join public.exam_subjects es on es.exam_id = e.id
    join public.class_subjects cs on cs.id = es.class_subject_id
    join public.subjects sb on sb.id = cs.subject_id
    cross join lateral (select distinct s.section_id from public.students s
                        where s.class_id = e.class_id and s.school_id = e.school_id
                          and s.status = 'active' and s.deleted_at is null) g
    left join public.sections sec on sec.id = g.section_id
  )
  select case when (select id from sc) is null then null else jsonb_build_object(
    'total', (select count(*) from f),
    'counts', (select coalesce(jsonb_object_agg(status, n), '{}'::jsonb)
               from (select status, count(*) n from f group by status) c),
    'rows', coalesce((
      select jsonb_agg(to_jsonb(x) - 'o' order by x.o)
      from (select f.*, row_number() over (order by lower(f.subject_name), lower(coalesce(f.section_name, ''))) o
            from f order by o
            offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.exam_is_published(uuid) from public, anon, authenticated;
revoke execute on function public.results_lock_guard() from public, anon, authenticated;
revoke execute on function public.marks_verify(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.marks_unverify(uuid, uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.results_compute(uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.exam_unverified_sheets(uuid) from public, anon, authenticated;
revoke execute on function public.results_store(uuid, uuid, text, uuid, uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.results_publish_exam(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.results_publish_year(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.results_unpublish(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.exam_results_view(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.year_results_view(uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.exam_sheets_list(uuid, integer, integer) from public, anon, authenticated;

grant execute on function public.marks_verify(uuid, uuid, uuid, text) to service_role;
grant execute on function public.marks_unverify(uuid, uuid, uuid, text, text) to service_role;
grant execute on function public.results_publish_exam(uuid, uuid, text) to service_role;
grant execute on function public.results_publish_year(uuid, uuid, uuid, text) to service_role;
grant execute on function public.results_unpublish(uuid, uuid, text, text) to service_role;
grant execute on function public.exam_results_view(uuid, integer, integer) to authenticated;
grant execute on function public.year_results_view(uuid, uuid, integer, integer) to authenticated;
grant execute on function public.exam_sheets_list(uuid, integer, integer) to authenticated;
