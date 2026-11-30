-- D-163 (D-039 routine, B3): the Routine page opens on last year's routine while this year
-- has none (viewing only, nothing copied; decided in the app). Here only the banner learns
-- it: new_year_fallback_status() adds `routine_sections`, the class sections with a routine
-- last year, counted only while this academic year has no routine entry at all.
-- Same signature, grant and role check as in 20270118000000 (D-072: authenticated,
-- allow-listed; Owner, Manager, Accountant only).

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
  ),
  routine as (
    select distinct r.class_id, r.section_id from public.class_routines r cross join y cross join p
    where r.academic_year_id = p.id
      and not exists (select 1 from public.class_routines c where c.academic_year_id = y.id)
  )
  select case when (select count(*) from fees) + (select count(*) from teachers) + (select count(*) from routine) = 0
         then null
         else jsonb_build_object(
           'year', (select label_bs from y),
           'from_year', (select label_bs from p),
           'fee_classes', (select count(*) from fees),
           'fee_class_names', coalesce((select jsonb_agg(f.name order by f.display_order, lower(f.name))
                                        from (select * from fees order by display_order, lower(name) limit 10) f),
                                       '[]'::jsonb),
           'class_teacher_sections', (select count(*) from teachers),
           'routine_sections', (select count(*) from routine)) end;
$$;

revoke execute on function public.new_year_fallback_status() from public, anon;
grant execute on function public.new_year_fallback_status() to authenticated;
