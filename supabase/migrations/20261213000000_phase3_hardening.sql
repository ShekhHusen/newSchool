-- T3.10 Phase 3 hardening (D-113 decided, D-120).
-- - results_compute(): in the YEARLY result an absent paper counts 0 and fails that subject
--   (the year is FAIL); the year is ABSENT only when the student was absent in every paper
--   of every included exam. Terminal results keep rule 9. Published results keep their
--   stored snapshot (nothing stored is recomputed).
-- - TC: outstanding dues shown; with dues the Owner must choose "issue anyway" (audited).
-- - School profile: optional "Estd." year, printed on marksheets and certificates.
-- - Year-end readiness: the BS calendar must contain the next year before the close.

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
  -- D-113: absent in every paper of an exam.
  pabs as (
    select student_id, exam_id, bool_and(absent) as all_absent from cells group by student_id, exam_id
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
           (select bool_and(a.all_absent) from pabs a where a.student_id = st.id) as absent_everywhere,
           count(*) filter (where psp.missing) as missing_subjects
    from st join psp on psp.student_id = st.id
    group by st.id, st.full_name, st.section_id, st.section_name, st.roll_no
  ),
  -- Rules 7, 8, 9.
  psr as (
    select pst.*,
           -- Rule 9 for a terminal: absent in any paper = ABSENT. Yearly (D-113): an absent
           -- paper counts 0 and fails that subject; ABSENT only when absent in every exam.
           case when (v_mode = 'terminal' and pst.any_absent)
                     or (v_mode <> 'terminal' and coalesce(pst.absent_everywhere, false)) then 'ABSENT'
                when pst.all_pass then 'PASS' else 'FAIL' end as result,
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
-- School profile: optional "Estd." year (BS or AD as the school writes it, 4 digits).
-- ---------------------------------------------------------------------------
alter table public.schools add column established_year text
  check (established_year is null or established_year ~ '^[0-9]{4}$');

create or replace function public.save_school_profile(p_actor uuid, p_values jsonb, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.account_owner_school(p_actor);
  v_allowed constant text[] := array['name', 'address', 'registration_no', 'phone', 'email',
    'website', 'principal_name', 'principal_designation', 'school_code', 'established_year',
    'logo_path', 'stamp_path', 'signature_path'];
  v_key text;
  v_before jsonb;
  v_after jsonb;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown school field %', v_key using errcode = '22023';
    end if;
    if v_key like '%_path' and p_values ->> v_key is not null
       and p_values ->> v_key not like v_school::text || '/%' then
      raise exception 'image is not in this school''s folder' using errcode = '22023';
    end if;
  end loop;
  if p_values ? 'name' and coalesce(btrim(p_values ->> 'name'), '') = '' then
    raise exception 'the school name is required' using errcode = '22023';
  end if;

  select to_jsonb(s) into v_before from public.schools s where s.id = v_school;
  update public.schools s set
    name = case when p_values ? 'name' then p_values ->> 'name' else s.name end,
    address = case when p_values ? 'address' then p_values ->> 'address' else s.address end,
    registration_no = case when p_values ? 'registration_no' then p_values ->> 'registration_no' else s.registration_no end,
    phone = case when p_values ? 'phone' then p_values ->> 'phone' else s.phone end,
    email = case when p_values ? 'email' then p_values ->> 'email' else s.email end,
    website = case when p_values ? 'website' then p_values ->> 'website' else s.website end,
    principal_name = case when p_values ? 'principal_name' then p_values ->> 'principal_name' else s.principal_name end,
    principal_designation = case when p_values ? 'principal_designation' then p_values ->> 'principal_designation' else s.principal_designation end,
    school_code = case when p_values ? 'school_code' then p_values ->> 'school_code' else s.school_code end,
    established_year = case when p_values ? 'established_year' then nullif(btrim(coalesce(p_values ->> 'established_year', '')), '') else s.established_year end,
    logo_path = case when p_values ? 'logo_path' then p_values ->> 'logo_path' else s.logo_path end,
    stamp_path = case when p_values ? 'stamp_path' then p_values ->> 'stamp_path' else s.stamp_path end,
    signature_path = case when p_values ? 'signature_path' then p_values ->> 'signature_path' else s.signature_path end,
    updated_by = p_actor
  where s.id = v_school;
  select to_jsonb(s) into v_after from public.schools s where s.id = v_school;

  -- Only the changed fields go into the audit entry.
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(v_allowed) as k
  where v_before -> k is distinct from v_after -> k;
  if v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', 'schools', v_school::text, v_before, v_after, p_ip);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Year-end readiness: the BS calendar must contain the next year (the close creates it).
-- ---------------------------------------------------------------------------
create or replace function public.year_end_readiness(p_school uuid, p_fy uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fy public.fiscal_years;
  v_ay public.academic_years;
  v_mode text := public.grading_config_for(p_school) #>> '{settings,yearly_mode}';
  v_days integer;
  v_day_sample jsonb;
  v_runs integer;
  v_results integer;
  v_result_sample jsonb;
  v_diff bigint;
  v_checks jsonb;
begin
  select * into v_fy from public.fiscal_years where id = p_fy and school_id = p_school;
  if v_fy.id is null then
    raise exception 'fiscal year not found' using errcode = 'P0002';
  end if;
  v_ay := public.year_end_academic(v_fy);

  select count(*), coalesce(jsonb_agg(d order by d) filter (where n <= 5), '[]'::jsonb)
  into v_days, v_day_sample
  from (select d, row_number() over (order by d) as n
        from (select distinct l.entry_date as d from public.journal_lines l
              where l.school_id = p_school and l.entry_date between v_fy.start_date and v_fy.end_date) x
        where not public.is_day_closed(p_school, x.d)) y;

  select count(*) into v_runs from public.salary_runs
  where school_id = p_school and period_end between v_fy.start_date and v_fy.end_date
    and status in ('draft', 'awaiting_approval');

  if v_mode = 'terminal_only' then
    select count(*), coalesce(jsonb_agg(e.name) filter (where true), '[]'::jsonb) into v_results, v_result_sample
    from public.exams e
    where e.school_id = p_school and e.academic_year_id = v_ay.id and e.kind in ('terminal', 'final')
      and e.status <> 'draft' and not public.exam_is_published(e.id);
  else
    select count(*), coalesce(jsonb_agg(c.name order by c.display_order), '[]'::jsonb) into v_results, v_result_sample
    from public.classes c
    where c.school_id = p_school and c.archived_at is null
      and exists (select 1 from public.students s where s.class_id = c.id and s.status = 'active' and s.deleted_at is null)
      and not exists (select 1 from public.result_publications p where p.class_id = c.id
                      and p.academic_year_id = v_ay.id and p.kind = 'year' and p.status = 'published');
  end if;

  select coalesce(sum(debit_paisa), 0) - coalesce(sum(credit_paisa), 0) into v_diff
  from public.journal_lines where school_id = p_school and entry_date <= v_fy.end_date;

  v_checks := jsonb_build_array(
    jsonb_build_object('key', 'day_book', 'label', 'Every day with entries is closed in the Day Book',
      'ok', v_days = 0, 'count', v_days, 'sample', v_day_sample),
    jsonb_build_object('key', 'salary', 'label', 'Every salary run of the year is verified',
      'ok', v_runs = 0, 'count', v_runs, 'sample', '[]'::jsonb),
    jsonb_build_object('key', 'results',
      'label', case when v_mode = 'terminal_only' then 'Every terminal and final result is published'
                    else 'The yearly result of every class with students is published' end,
      'ok', v_results = 0, 'count', v_results, 'sample', v_result_sample),
    jsonb_build_object('key', 'trial_balance', 'label', 'The trial balance is balanced',
      'ok', v_diff = 0, 'count', abs(v_diff), 'sample', '[]'::jsonb),
    jsonb_build_object('key', 'calendar', 'label', 'The BS calendar has the next year',
      'ok', exists (select 1 from public.bs_years b where b.start_date = v_fy.end_date + 1 and b.month_days is not null),
      'count', case when exists (select 1 from public.bs_years b where b.start_date = v_fy.end_date + 1
                                 and b.month_days is not null) then 0 else 1 end, 'sample', '[]'::jsonb));
  return jsonb_build_object('fiscal_year', v_fy.label_bs, 'status', v_fy.status,
    'ready', not exists (select 1 from jsonb_array_elements(v_checks) c where not (c ->> 'ok')::boolean),
    'checks', v_checks);
end;
$$;

-- ---------------------------------------------------------------------------
-- TC: outstanding dues (Student Receivable balance of the student).
-- ---------------------------------------------------------------------------
create or replace function public.student_outstanding_paisa(p_school uuid, p_student uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(l.debit_paisa - l.credit_paisa), 0)::bigint
  from public.journal_lines l
  join public.accounts a on a.id = l.account_id and a.system_key = 'student_receivable'
  where l.school_id = p_school and l.party_type = 'student' and l.party_id = p_student;
$$;

-- For the TC form (O/M): the student's outstanding dues in paisa, null for others.
create or replace function public.tc_dues(p_student uuid)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.academic_reader_school() is null
              or not exists (select 1 from public.students where id = p_student
                             and school_id = public.academic_reader_school()) then null
         else public.student_outstanding_paisa(public.academic_reader_school(), p_student) end;
$$;

drop function public.certificate_issue_tc(uuid, uuid, date, date, text, text, jsonb, text);
create or replace function public.certificate_issue_tc(
  p_actor uuid,
  p_student uuid,
  p_issued_on date,
  p_date_of_leaving date,
  p_reason text,
  p_confirm text,
  p_fields jsonb default null,
  p_issue_anyway boolean default false,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_student public.students;
  v_id uuid;
  v_no text;
  v_fields jsonb;
  v_dues bigint;
begin
  select * into v_student from public.students
  where id = p_student and school_id = v_school and deleted_at is null for update;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_student.status <> 'active' then
    raise exception 'this student is already inactive' using errcode = '23514';
  end if;
  if coalesce(btrim(p_confirm), '') <> v_student.student_no then
    raise exception 'type the student number % to confirm', v_student.student_no using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give the reason for the transfer certificate' using errcode = '22023';
  end if;
  if p_issued_on is null or p_date_of_leaving is null or p_issued_on > public.kathmandu_today()
     or p_date_of_leaving < v_student.joined_on then
    raise exception 'check the issue date and the date of leaving' using errcode = '22023';
  end if;
  v_dues := public.student_outstanding_paisa(v_school, p_student);
  if v_dues > 0 and not coalesce(p_issue_anyway, false) then
    raise exception 'DUES_OUTSTANDING: the student owes Rs. %; tick "Issue anyway" to issue the TC', round(v_dues / 100.0, 2)
      using errcode = '23514';
  end if;
  v_fields := public.certificate_fields(p_fields)
    || jsonb_build_object('date_of_leaving', p_date_of_leaving, 'reason_for_leaving', btrim(p_reason));
  v_no := public.next_document_no(v_school, 'transfer_certificate', p_issued_on);
  insert into public.certificates (school_id, kind, certificate_no, student_id, issued_on, issued_by, reason, snapshot)
  values (v_school, 'transfer', v_no, p_student, p_issued_on, p_actor, btrim(p_reason),
          public.certificate_snapshot(p_student, v_fields))
  returning id into v_id;
  perform public.student_deactivate(p_actor, p_student, 'tc_issued', p_date_of_leaving, btrim(p_reason), v_no, p_ip);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'issue', 'certificates', v_id::text,
          jsonb_build_object('kind', 'transfer', 'certificate_no', v_no, 'student_id', p_student,
                             'reason', btrim(p_reason), 'date_of_leaving', p_date_of_leaving,
                             'dues_outstanding_paisa', v_dues,
                             'issued_with_dues', v_dues > 0), p_ip);
  return v_id;
end;
$$;

revoke execute on function public.results_compute(uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.save_school_profile(uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.save_school_profile(uuid, jsonb, text) to service_role;
revoke execute on function public.year_end_readiness(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.student_outstanding_paisa(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.tc_dues(uuid) from public, anon, authenticated;
grant execute on function public.tc_dues(uuid) to authenticated;
revoke execute on function public.certificate_issue_tc(uuid, uuid, date, date, text, text, jsonb, boolean, text)
  from public, anon, authenticated;
grant execute on function public.certificate_issue_tc(uuid, uuid, date, date, text, text, jsonb, boolean, text) to service_role;

-- ---------------------------------------------------------------------------
-- Grants audit: app roles never write tables, so they need no sequence either (a stray
-- nextval() would only burn numbers). Closed now and for future sequences (D-072).
-- ---------------------------------------------------------------------------
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
