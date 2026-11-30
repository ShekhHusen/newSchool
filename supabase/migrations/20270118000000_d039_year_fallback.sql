-- D-039 fallback: until the new-year setup is done, class teachers and class fees
-- continue from the previous academic year (D-162).
--
-- B1 class teachers. A section's class teacher on a day is the one set for that day's
--    academic year; when that year has no class teacher for the section yet, the one of
--    the year just before it. One year back only, per section: as soon as a class teacher
--    is set in the new year (New-Year Setup or by hand) that one applies, and nobody else
--    gets anything from the fallback.
-- B2 class fees. A class with no fee structure line at all in the current academic year
--    uses the previous year's lines, only when that previous year has really ended (its
--    last day is before today). One year back only. The dues run says so: a preview for
--    the confirmation, the classes in its answer and on the run, and an audit row on every
--    due billed from last year's lines.
-- The banner (new_year_fallback_status) shows while either fallback is in use.
-- Routine (B3) is not changed here.

-- ---------------------------------------------------------------------------
-- B1 class teachers
-- ---------------------------------------------------------------------------

-- The academic year whose class teacher applies to the section on p_date: the date's own
-- year when it has a class teacher for the section, otherwise the year just before it
-- when that one has; null when neither has. Internal (no grant to app roles).
create or replace function public.class_teacher_year(p_section uuid, p_date date)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  with y as (
    select a.id, a.school_id, a.start_date
    from public.sections s
    join public.academic_years a on a.school_id = s.school_id
      and p_date between a.start_date and a.end_date
    where s.id = p_section
  )
  select case
    when exists (select 1 from public.class_teachers ct
                 where ct.academic_year_id = y.id and ct.section_id = p_section) then y.id
    else (select p.id from public.academic_years p
          where p.school_id = y.school_id and p.end_date = y.start_date - 1
            and exists (select 1 from public.class_teachers ct
                        where ct.academic_year_id = p.id and ct.section_id = p_section))
  end
  from y;
$$;

-- Same signature and grants as before (D-072: authenticated only); the year now comes
-- from class_teacher_year().
create or replace function public.is_class_teacher(p_class_id uuid, p_section_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.class_teachers ct
    join public.profiles p on p.employee_id = ct.teacher_employee_id
    where p.user_id = auth.uid()
      and ct.school_id = public.auth_school_id()
      and ct.class_id = p_class_id
      and (p_section_id is null or ct.section_id = p_section_id)
      and ct.academic_year_id = public.class_teacher_year(ct.section_id, public.kathmandu_today())
  );
$$;

-- Used by attendance save and sync, leave, the offline pack and the marks snapshot.
create or replace function public.actor_class_teacher_on(p_actor uuid, p_section uuid, p_date date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.class_teachers ct
    join public.profiles p on p.employee_id = ct.teacher_employee_id
    where p.user_id = p_actor and ct.school_id = p.school_id
      and ct.section_id = p_section
      and ct.academic_year_id = public.class_teacher_year(p_section, p_date)
  );
$$;

-- ---------------------------------------------------------------------------
-- B2 class fees
-- ---------------------------------------------------------------------------

-- The previous academic year whose class fee lines the class uses in the academic year
-- that starts on p_year_start, or null when there is no fallback. A fallback needs all of:
-- that year is the current one (today is inside it); the year just before it has ended;
-- the class has no fee line in the current year; the class has lines in the year before.
-- Internal (no grant to app roles).
create or replace function public.fee_fallback_year(p_school uuid, p_year_start date, p_class uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select p.id
  from public.academic_years p
  cross join lateral public.bs_year_bounds(p_year_start) b
  where p.school_id = p_school
    and p.end_date = p_year_start - 1
    and p.end_date < public.kathmandu_today()
    and public.kathmandu_today() between p_year_start and b.end_date
    and not exists (
      select 1 from public.fee_structure_lines l
      join public.academic_years a on a.id = l.academic_year_id
      where a.school_id = p_school and a.start_date = p_year_start
        and l.class_id = p_class and l.deleted_at is null)
    and exists (
      select 1 from public.fee_structure_lines l
      where l.academic_year_id = p.id and l.class_id = p_class and l.deleted_at is null);
$$;

-- The effective plan, as before; the class lines come from the previous year when
-- fee_fallback_year() says so. Student plan lines and concessions are date-based and
-- unchanged. Same signature and grants (service_role only).
create or replace function public.fee_plan_for(p_student uuid, p_academic_year uuid, p_month smallint)
returns table (
  fee_head_id uuid,
  fee_head_name text,
  display_order smallint,
  class_amount_paisa bigint,
  plan_amount_paisa bigint,
  amount_paisa bigint,
  concession_paisa bigint,
  net_paisa bigint
)
language sql
stable
security definer
set search_path = ''
as $$
  with s as (select * from public.students where id = p_student),
  y as (
    select a.id, a.start_date, b.bs_year,
           coalesce(public.fee_fallback_year(a.school_id, a.start_date, s.class_id), a.id) as lines_year
    from public.academic_years a
    join public.bs_years b on b.start_date = a.start_date
    join s on s.school_id = a.school_id
    where a.id = p_academic_year),
  m as (select * from public.bs_month_bounds((select bs_year from y), p_month)),
  base as (
    select h.id as head_id, h.name as head_name, h.display_order as head_order,
           cls.amount as class_amount, pl.amount as plan_amount, coalesce(pl.amount, cls.amount) as amount
    from public.fee_heads h
    cross join s cross join y cross join m
    left join lateral (
      select l.amount_paisa as amount from public.fee_structure_lines l
      where l.academic_year_id = y.lines_year and l.class_id = s.class_id and l.fee_head_id = h.id
        and l.deleted_at is null and (l.bs_month = p_month or l.bs_month is null)
        and (l.applies_to = 'all' or (l.applies_to = 'new') = (s.joined_on >= y.start_date))
      order by l.bs_month nulls last, (l.applies_to = 'all') limit 1) cls on true
    left join lateral (
      select p.amount_paisa as amount from public.student_fee_plan_lines p
      where p.student_id = s.id and p.fee_head_id = h.id and p.deleted_at is null
        and (p.bs_month = p_month or p.bs_month is null)
        and (p.valid_from is null or p.valid_from <= m.end_date)
        and (p.valid_to is null or p.valid_to >= m.start_date)
      order by p.bs_month nulls last limit 1) pl on true
    where h.school_id = s.school_id and h.is_active and coalesce(pl.amount, cls.amount) is not null),
  valid_c as (
    select c.* from public.concessions c cross join m
    where c.student_id = p_student and c.is_active and c.deleted_at is null
      and c.valid_from <= m.end_date and (c.valid_to is null or c.valid_to >= m.start_date)),
  pct as (
    select b.*, least(b.amount, coalesce((
      select sum((b.amount * c.percent_bp + 5000) / 10000) from valid_c c
      where c.value_kind = 'percent' and (c.fee_head_id is null or c.fee_head_id = b.head_id)), 0)) as pct_c
    from base b),
  head_fixed as (
    select p.*, least(p.amount - p.pct_c, coalesce((
      select sum(c.amount_paisa) from valid_c c
      where c.value_kind = 'fixed' and c.fee_head_id = p.head_id), 0)) as head_c
    from pct p),
  spread as (
    select h.*, h.amount - h.pct_c - h.head_c as room,
           coalesce(sum(h.amount - h.pct_c - h.head_c) over (
             order by h.head_order, h.head_name, h.head_id
             rows between unbounded preceding and 1 preceding), 0) as used_before,
           (select coalesce(sum(c.amount_paisa), 0) from valid_c c
            where c.value_kind = 'fixed' and c.fee_head_id is null) as pool
    from head_fixed h),
  final as (
    select sp.*, sp.pct_c + sp.head_c + greatest(0, least(sp.room, sp.pool - sp.used_before)) as total_c
    from spread sp)
  select f.head_id, f.head_name, f.head_order, f.class_amount, f.plan_amount, f.amount,
         f.total_c, f.amount - f.total_c
  from final f
  order by f.head_order, f.head_name;
$$;

-- The chosen classes that would use last year's fees for a BS month, in display order.
-- Internal: the run and the preview both use it, so the popup and the run agree.
create or replace function public.dues_fallback_classes(p_school uuid, p_bs_year smallint,
  p_bs_month smallint, p_class_ids uuid[])
returns table (class_id uuid, class_name text, from_year_id uuid, from_year_label text)
language sql
stable
security definer
set search_path = ''
as $$
  with m as (select start_date from public.bs_month_bounds(p_bs_year, p_bs_month)),
  yb as (select b.start_date from m cross join lateral public.bs_year_bounds(m.start_date) b)
  select c.id, c.name, p.id, p.label_bs
  from public.classes c
  cross join yb
  cross join lateral (select public.fee_fallback_year(p_school, yb.start_date, c.id) as id) f
  join public.academic_years p on p.id = f.id
  where c.school_id = p_school and c.id = any (coalesce(p_class_ids, '{}'))
  order by c.display_order, lower(c.name);
$$;

-- The run keeps which classes used last year's fees (shown in the runs list).
alter table public.dues_runs add column fallback_class_ids uuid[] not null default '{}';

-- Preview for the dues confirmation (Owner, Accountant; checked here). D-072: open to
-- authenticated, allow-listed in rls_platform.sql. No year is created by a preview.
create or replace function public.dues_run_fallback(p_bs_year smallint, p_bs_month smallint, p_class_ids uuid[])
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.auth_school_id() is null
              or not (public.has_role('owner') or public.has_role('accountant')) then null
         else jsonb_build_object(
           'from_year', (select min(f.from_year_label)
                         from public.dues_fallback_classes(public.auth_school_id(), p_bs_year, p_bs_month, p_class_ids) f),
           'classes', coalesce((select jsonb_agg(jsonb_build_object('id', f.class_id, 'name', f.class_name))
                                from public.dues_fallback_classes(public.auth_school_id(), p_bs_year, p_bs_month, p_class_ids) f),
                               '[]'::jsonb)) end;
$$;

-- T1.13 dues run, unchanged except for the D-039 fallback: the classes using last year's
-- fees are found once (dues_fallback_classes), kept on the run, returned (also on a
-- repeated call), and every fee due billed from last year's class lines gets its own
-- audit row "fallback: previous-year fees".
create or replace function public.generate_dues(
  p_actor uuid,
  p_bs_year smallint,
  p_bs_month smallint,
  p_class_ids uuid[],
  p_due_date date,
  p_exclude uuid[] default '{}',
  p_remarks text default null,
  p_idempotency_key text default null,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_start date;
  v_end date;
  v_year uuid;
  v_run uuid;
  v_settings jsonb;
  v_fine bigint := 0;
  v_grace integer := 15;
  v_student record;
  v_line record;
  v_new uuid[];
  v_lines jsonb;
  v_entry uuid;
  v_net bigint;
  v_conc bigint;
  v_students integer := 0;
  v_dues integer := 0;
  v_total bigint := 0;
  v_label text;
  v_month_name text;
  v_fb_ids uuid[] := '{}';
  v_fb_label text;
  v_fb jsonb := '[]'::jsonb;
begin
  if p_idempotency_key is not null then
    select id into v_run from public.dues_runs where school_id = v_school and idempotency_key = p_idempotency_key;
    if v_run is not null then
      return (select jsonb_build_object('run_id', r.id, 'students', r.students_count, 'dues', r.dues_count,
                                        'total_paisa', r.total_paisa, 'repeated', true,
                                        'fallback_classes', coalesce((
                                          select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name)
                                                           order by c.display_order, lower(c.name))
                                          from public.classes c where c.id = any (r.fallback_class_ids)), '[]'::jsonb))
              from public.dues_runs r where r.id = v_run);
    end if;
  end if;
  select start_date, end_date into v_start, v_end from public.bs_month_bounds(p_bs_year, p_bs_month);
  if v_start is null then
    raise exception 'this BS month is outside the supported calendar' using errcode = '22023';
  end if;
  if v_start > public.kathmandu_today() then
    raise exception 'dues can be generated only for a month that has started' using errcode = '22023';
  end if;
  if coalesce(array_length(p_class_ids, 1), 0) = 0 then
    raise exception 'choose at least one class' using errcode = '22023';
  end if;
  if p_due_date is null or p_due_date < v_start then
    raise exception 'the due date must be inside or after the month' using errcode = '22023';
  end if;
  v_year := public.academic_year_for(v_school, v_start);
  v_month_name := (array['Baisakh', 'Jestha', 'Asar', 'Shrawan', 'Bhadra', 'Ashwin', 'Kartik', 'Mangsir',
                         'Poush', 'Magh', 'Falgun', 'Chaitra'])[p_bs_month];
  v_settings := public.effective_settings(v_school, public.kathmandu_today());
  if coalesce((v_settings ->> 'late_fine_enabled')::boolean, false) then
    v_fine := coalesce((v_settings ->> 'late_fine_rupees')::bigint, 0) * 100;
    v_grace := coalesce((v_settings ->> 'late_fine_grace_days')::integer, 15);
  end if;

  select coalesce(array_agg(f.class_id), '{}'), min(f.from_year_label),
         coalesce(jsonb_agg(jsonb_build_object('id', f.class_id, 'name', f.class_name)), '[]'::jsonb)
  into v_fb_ids, v_fb_label, v_fb
  from public.dues_fallback_classes(v_school, p_bs_year, p_bs_month, p_class_ids) f;

  insert into public.dues_runs (school_id, bs_year, bs_month, period_start, period_end, due_date, class_ids,
    excluded_student_ids, remarks, idempotency_key, created_by, fallback_class_ids)
  values (v_school, p_bs_year, p_bs_month, v_start, v_end, p_due_date, p_class_ids, coalesce(p_exclude, '{}'),
    nullif(btrim(coalesce(p_remarks, '')), ''), p_idempotency_key, p_actor, v_fb_ids)
  returning id into v_run;

  for v_student in
    select s.id, s.full_name, s.student_no, s.class_id from public.students s
    where s.school_id = v_school and s.deleted_at is null and s.status = 'active'
      and s.class_id = any (p_class_ids) and not (s.id = any (coalesce(p_exclude, '{}')))
      and s.joined_on <= v_end
    order by s.id
  loop
    v_new := '{}';
    for v_line in select * from public.fee_plan_for(v_student.id, v_year, p_bs_month) f where f.amount_paisa > 0 loop
      continue when exists (select 1 from public.dues d where d.student_id = v_student.id and d.kind = 'fee'
                            and d.fee_head_id = v_line.fee_head_id and d.period_start = v_start and d.status <> 'void');
      insert into public.dues (school_id, student_id, kind, fee_head_id, label, bs_year, bs_month, period_start,
        period_end, due_date, amount_paisa, concession_paisa, dues_run_id, remarks, created_by)
      values (v_school, v_student.id, 'fee', v_line.fee_head_id, v_line.fee_head_name || ' · ' || v_month_name || ' ' || p_bs_year,
        p_bs_year, p_bs_month, v_start, v_end, p_due_date, v_line.amount_paisa, v_line.concession_paisa, v_run,
        nullif(btrim(coalesce(p_remarks, '')), ''), p_actor)
      returning id into v_label;
      v_new := v_new || v_label::uuid;
      -- Billed from last year's class line (a student's own plan line is not a fallback).
      if v_student.class_id = any (v_fb_ids) and v_line.plan_amount_paisa is null then
        insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
        values (v_school, p_actor, 'generate', 'dues', v_label,
                jsonb_build_object('fallback', 'previous-year fees', 'from_year', v_fb_label,
                                   'dues_run_id', v_run, 'class_id', v_student.class_id,
                                   'fee_head_id', v_line.fee_head_id, 'amount_paisa', v_line.amount_paisa), p_ip);
      end if;
    end loop;
    -- Late fine: earlier dues still unpaid after their due date plus the grace days.
    if v_fine > 0 and exists (
         select 1 from public.dues d where d.student_id = v_student.id and d.status in ('open', 'partial')
           and d.period_start < v_start and d.due_date + v_grace < p_due_date)
       and not exists (select 1 from public.dues d where d.student_id = v_student.id and d.kind = 'fine'
                       and d.period_start = v_start and d.status <> 'void') then
      insert into public.dues (school_id, student_id, kind, label, bs_year, bs_month, period_start, period_end,
        due_date, amount_paisa, dues_run_id, created_by)
      values (v_school, v_student.id, 'fine', 'Late fine · ' || v_month_name || ' ' || p_bs_year, p_bs_year,
        p_bs_month, v_start, v_end, p_due_date, v_fine, v_run, p_actor)
      returning id into v_label;
      v_new := v_new || v_label::uuid;
    end if;
    continue when array_length(v_new, 1) is null;

    select coalesce(sum(d.amount_paisa - d.concession_paisa), 0), coalesce(sum(d.concession_paisa), 0)
    into v_net, v_conc from public.dues d where d.id = any (v_new);
    select jsonb_agg(x) into v_lines from (
      select jsonb_build_object('account_id', public.system_account(v_school, 'student_receivable'),
        'debit_paisa', v_net, 'party_type', 'student', 'party_id', v_student.id) as x where v_net > 0
      union all
      select jsonb_build_object('account_id', public.system_account(v_school, 'concessions_allowed'),
        'debit_paisa', v_conc, 'party_type', 'student', 'party_id', v_student.id) where v_conc > 0
      union all
      select jsonb_build_object('account_id', coalesce(h.income_account_id, public.system_account(v_school, 'late_fine_income')),
        'credit_paisa', sum(d.amount_paisa), 'memo', coalesce(h.name, 'Late fine'))
      from public.dues d left join public.fee_heads h on h.id = d.fee_head_id
      where d.id = any (v_new)
      group by h.income_account_id, h.name) lines;
    v_entry := public.post_journal(v_school, p_actor, public.kathmandu_today(),
      'Dues ' || v_month_name || ' ' || p_bs_year || ' · ' || v_student.student_no || ' ' || v_student.full_name,
      'dues', v_run, v_lines, null, null, null);
    update public.dues set journal_entry_id = v_entry where id = any (v_new);
    perform public.apply_student_credit(v_student.id);
    v_students := v_students + 1;
    v_dues := v_dues + array_length(v_new, 1);
    v_total := v_total + v_net;
  end loop;

  update public.dues_runs set students_count = v_students, dues_count = v_dues, total_paisa = v_total
  where id = v_run;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'generate', 'dues_runs', v_run::text,
          jsonb_build_object('bs_year', p_bs_year, 'bs_month', p_bs_month, 'classes', array_length(p_class_ids, 1),
                             'students', v_students, 'dues', v_dues, 'total_paisa', v_total,
                             'fallback_classes', cardinality(v_fb_ids), 'fallback_from_year', v_fb_label), p_ip);
  return jsonb_build_object('run_id', v_run, 'students', v_students, 'dues', v_dues, 'total_paisa', v_total,
                            'repeated', false, 'fallback_classes', v_fb, 'fallback_from_year', v_fb_label);
end;
$$;

-- ---------------------------------------------------------------------------
-- Banner: what still runs on last year's set-up (Owner, Manager, Accountant).
-- ---------------------------------------------------------------------------
-- Null when nothing falls back (or for any other role). Counts only, and up to ten class
-- names; the banner links to New-Year Setup. D-072: open to authenticated, allow-listed.
create or replace function public.new_year_fallback_status()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select public.auth_school_id() as school
    where public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
  ),
  y as (
    select a.id, a.school_id, a.start_date, a.label_bs from public.academic_years a
    join me on me.school = a.school_id
    where public.kathmandu_today() between a.start_date and a.end_date
  ),
  p as (
    select a.id, a.label_bs from public.academic_years a join y on a.school_id = y.school_id
    where a.end_date = y.start_date - 1 and a.end_date < public.kathmandu_today()
  ),
  fees as (
    select c.name, c.display_order from public.classes c cross join y
    where c.school_id = y.school_id and c.archived_at is null
      and public.fee_fallback_year(y.school_id, y.start_date, c.id) is not null
  ),
  teachers as (
    select s.id from public.sections s cross join y cross join p
    where s.school_id = y.school_id and s.archived_at is null
      and not exists (select 1 from public.class_teachers ct where ct.academic_year_id = y.id and ct.section_id = s.id)
      and exists (select 1 from public.class_teachers ct where ct.academic_year_id = p.id and ct.section_id = s.id)
  )
  select case when (select count(*) from fees) + (select count(*) from teachers) = 0 then null
         else jsonb_build_object(
           'year', (select label_bs from y),
           'from_year', (select label_bs from p),
           'fee_classes', (select count(*) from fees),
           'fee_class_names', coalesce((select jsonb_agg(f.name order by f.display_order, lower(f.name))
                                        from (select * from fees order by display_order, lower(name) limit 10) f),
                                       '[]'::jsonb),
           'class_teacher_sections', (select count(*) from teachers)) end;
$$;

-- D-072: internal helpers closed; the two reads open to authenticated (role checked
-- inside); the run stays service_role only.
revoke execute on function public.class_teacher_year(uuid, date) from public, anon, authenticated;
revoke execute on function public.fee_fallback_year(uuid, date, uuid) from public, anon, authenticated;
revoke execute on function public.dues_fallback_classes(uuid, smallint, smallint, uuid[]) from public, anon, authenticated;
revoke execute on function public.dues_run_fallback(smallint, smallint, uuid[]) from public, anon;
revoke execute on function public.new_year_fallback_status() from public, anon;
revoke execute on function public.generate_dues(uuid, smallint, smallint, uuid[], date, uuid[], text, text, text)
  from public, anon, authenticated;
grant execute on function public.dues_run_fallback(smallint, smallint, uuid[]) to authenticated;
grant execute on function public.new_year_fallback_status() to authenticated;
grant execute on function public.generate_dues(uuid, smallint, smallint, uuid[], date, uuid[], text, text, text)
  to service_role;
