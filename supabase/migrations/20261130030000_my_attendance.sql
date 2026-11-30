-- T2.5 My Attendance (FR-45): every signed-in user sees only the attendance of the
-- employee linked to their own login. No employee id is accepted, so nobody can ask
-- for another person. Paged (D-047); the summary is an SQL aggregate over the range.

create or replace function public.my_attendance(
  p_from date, p_to date, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select e.id, e.code, e.full_name
    from public.profiles p
    join public.employees e on e.id = p.employee_id and e.school_id = p.school_id
    where p.user_id = auth.uid() and p.school_id = public.auth_school_id()
  ), hit as (
    select a.id, a.date, a.remark, a.source, t.code, t.short_code, t.name, t.paid_fraction
    from public.employee_attendance a
    join me on me.id = a.employee_id
    join public.attendance_types t on t.id = a.type_id
    where a.date between p_from and p_to
  )
  select jsonb_build_object(
    'employee', (select jsonb_build_object('code', code, 'full_name', full_name) from me),
    'total', (select count(*) from hit),
    'paid_days', (select coalesce(sum(paid_fraction), 0) from hit),
    'summary', coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'days', n) order by code)
                         from (select code, name, count(*) as n from hit group by code, name) s), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.date desc) from (
      select date, code, short_code, name, remark, source from hit
      order by date desc, id desc
      limit least(greatest(coalesce(p_limit, 50), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) r),
      '[]'::jsonb));
$$;

revoke execute on function public.my_attendance(date, date, integer, integer) from public, anon;
grant execute on function public.my_attendance(date, date, integer, integer) to authenticated;
