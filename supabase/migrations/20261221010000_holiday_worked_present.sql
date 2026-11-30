-- T5.1 follow-up (owner, 2026-11-27; D-128, D-099 Q7): on a confirmed staff holiday an
-- employee may be marked Present (worked on the holiday: a daily-wage worker is paid for
-- it; a monthly salary does not count the day twice). Absent, leave and every other type
-- stay refused. Student attendance stays fully blocked on a holiday (Holiday only).
-- Only the guard function changes; the triggers and every row stay as they are.

create or replace function public.attendance_holiday_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_title text;
  v_code text;
  v_staff boolean := tg_table_name = 'employee_attendance';
begin
  if tg_op = 'UPDATE' and new.type_id is not distinct from old.type_id and new.date = old.date then
    return new;
  end if;
  v_title := public.holiday_title(new.school_id, new.date, case when v_staff then 'staff' else 'students' end);
  if v_title is null then
    return new;
  end if;
  select t.code into v_code from public.attendance_types t where t.id = new.type_id;
  if v_code = 'H' or (v_staff and v_code = 'P') then
    return new;
  end if;
  if v_staff then
    raise exception 'HOLIDAY: this day is a school holiday (%); mark Holiday, or Present for staff who worked', v_title
      using errcode = 'P0001';
  end if;
  raise exception 'HOLIDAY: this day is a school holiday (%); attendance is not taken', v_title
    using errcode = 'P0001';
end;
$$;

revoke execute on function public.attendance_holiday_guard() from public, anon, authenticated;
