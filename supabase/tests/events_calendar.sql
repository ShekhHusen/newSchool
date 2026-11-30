-- T5.1 checks (D-128): events calendar types, audience and visibility; O/M write,
-- Accountant / Teacher / another school refused; holiday drafts count only after
-- confirm; a confirmed holiday is not a working day (result card automatic box and
-- the salary unmarked / working-days counts drop by the holiday count) and no absence
-- or leave can be created on it (staff who worked may be Present; students Holiday
-- only); weekly offs unchanged; closed years and verified salary
-- months are locked; delete refused for a used holiday (archive instead).
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (schools "Test School 5D" and "Test School 5E").

begin;

create temp table t_results (label text not null) on commit drop;

create function pg_temp.ok(p_label text, p_condition boolean, p_detail text default null)
returns void
language plpgsql as $$
begin
  if p_condition is distinct from true then
    raise exception 'FAIL: % %', p_label, coalesce('(' || p_detail || ')', '');
  end if;
  insert into t_results values (p_label);
end;
$$;

create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlstate;
end;
$$;

create function pg_temp.msg_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlerrm;
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  begin
    set local role authenticated;
    execute p_sql into v;
    reset role;
  exception when others then
    reset role;
    v := 'ERROR:' || sqlstate;
  end;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;

insert into auth.users (id, email) values
  ('5d000000-0000-0000-0000-000000000001', 'owner@5d.test'),
  ('5d000000-0000-0000-0000-000000000002', 'manager@5d.test'),
  ('5d000000-0000-0000-0000-000000000003', 'acct@5d.test'),
  ('5d000000-0000-0000-0000-000000000004', 'teacher@5d.test'),
  ('5e000000-0000-0000-0000-000000000001', 'owner@5e.test');
insert into public.schools (id, name) values
  ('5d111111-0000-0000-0000-000000000000', 'Test School 5D'),
  ('5e111111-0000-0000-0000-000000000000', 'Test School 5E');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('5d000000-0000-0000-0000-000000000001', '5d111111-0000-0000-0000-000000000000', '5D Owner', 'owner5d'),
  ('5d000000-0000-0000-0000-000000000002', '5d111111-0000-0000-0000-000000000000', '5D Manager', 'manager5d'),
  ('5d000000-0000-0000-0000-000000000003', '5d111111-0000-0000-0000-000000000000', '5D Acct', 'acct5d'),
  ('5d000000-0000-0000-0000-000000000004', '5d111111-0000-0000-0000-000000000000', '5D Teacher', 'teacher5d'),
  ('5e000000-0000-0000-0000-000000000001', '5e111111-0000-0000-0000-000000000000', '5E Owner', 'owner5e');
insert into public.user_roles (school_id, user_id, role) values
  ('5d111111-0000-0000-0000-000000000000', '5d000000-0000-0000-0000-000000000001', 'owner'),
  ('5d111111-0000-0000-0000-000000000000', '5d000000-0000-0000-0000-000000000002', 'manager'),
  ('5d111111-0000-0000-0000-000000000000', '5d000000-0000-0000-0000-000000000003', 'accountant'),
  ('5d111111-0000-0000-0000-000000000000', '5d000000-0000-0000-0000-000000000004', 'teacher'),
  ('5e111111-0000-0000-0000-000000000000', '5e000000-0000-0000-0000-000000000001', 'owner');

do $$
declare
  t_owner constant uuid := '5d000000-0000-0000-0000-000000000001';
  t_manager constant uuid := '5d000000-0000-0000-0000-000000000002';
  t_acct constant uuid := '5d000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := '5d000000-0000-0000-0000-000000000004';
  t_other constant uuid := '5e000000-0000-0000-0000-000000000001';
  v_school constant uuid := '5d111111-0000-0000-0000-000000000000';
  v_ms date; v_me date;          -- Bhadra 2083 (students)
  v_ss date; v_se date;          -- Shrawan 2083 (staff and salary)
  v_hol date[];                  -- three working days of Bhadra
  v_work date[];                 -- working days of Shrawan
  v_c uuid; v_sec uuid; v_s1 uuid; v_s2 uuid; v_e1 uuid; v_e2 uuid; v_e3 uuid; v_in jsonb;
  v_p uuid; v_a uuid; v_h uuid;
  v_ev uuid; v_staff uuid; v_stud uuid; v_meet uuid; v_draft uuid; v_tmp uuid;
  v_before jsonb; v_after jsonb; v_list jsonb; v_r jsonb;
  v_unmarked_before integer; v_unmarked_after integer;
  v_open_before integer; v_open_after integer;
  v_d date;
begin
  select start_date, end_date into v_ms, v_me from public.bs_month_bounds(2083, 5::smallint);
  select start_date, end_date into v_ss, v_se from public.bs_month_bounds(2083, 4::smallint);
  -- Sunday, Monday, Tuesday of the second week: three consecutive working days.
  v_d := v_ms + 7 + ((7 - extract(dow from v_ms + 7)::int) % 7);
  v_hol := array[v_d, v_d + 1, v_d + 2];
  select array_agg(d::date order by d) into v_work from generate_series(v_ss, v_se, interval '1 day') d
  where not public.is_weekly_off(v_school, d::date);
  v_p := public.attendance_type_id(v_school, 'P');
  v_a := public.attendance_type_id(v_school, 'A');
  v_h := public.attendance_type_id(v_school, 'H');

  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"5D Class 4","display_order":4}');
  v_sec := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c)::jsonb);
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"5D-1","joined_on":"2025-04-14","roll_no":1,"class_id":"%s","section_id":"%s","full_name":"5D Kid One"}', v_c, v_sec)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"5D-2","joined_on":"2025-04-14","roll_no":2,"class_id":"%s","section_id":"%s","full_name":"5D Kid Two"}', v_c, v_sec)::jsonb);
  v_e1 := public.employee_save(t_owner, null, '{"code":"5D-E1","full_name":"5D Staff One","employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_e2 := public.employee_save(t_owner, null, '{"code":"5D-E2","full_name":"5D Staff Two","employment_type":"permanent","designation":"Clerk","joined_on":"2025-04-14"}');

  -- 1. Who writes: O/M only; Accountant, Teacher and another school refused.
  perform pg_temp.ok('accountant cannot add an event',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_acct,
      jsonb_build_object('title', 'X', 'start_date', v_hol[1]))) = '42501');
  perform pg_temp.ok('teacher cannot add an event',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_teacher,
      jsonb_build_object('title', 'X', 'start_date', v_hol[1]))) = '42501');
  v_meet := public.calendar_event_save(t_manager, null, jsonb_build_object('title', '5D Parents meeting',
    'event_type', 'meeting', 'start_date', v_hol[1] - 2, 'all_day', false, 'start_time', '10:00',
    'end_time', '12:30', 'note', 'Hall', 'applies_to', 'all'));
  perform pg_temp.ok('manager adds a timed meeting for all (stored as both)',
    (select not is_holiday and event_type = 'meeting' and not all_day and start_time = '10:00'
       and end_time = '12:30' and applies_to = 'both' and note = 'Hall'
     from public.calendar_events where id = v_meet));
  perform pg_temp.ok('another school cannot edit it',
    pg_temp.state_of(format('select public.calendar_event_save(%L, %L, %L)', t_other, v_meet,
      '{"title":"Hijack"}')) = 'P0002');
  perform pg_temp.ok('another school cannot delete it',
    pg_temp.state_of(format('select public.calendar_event_delete(%L, %L)', t_other, v_meet)) = 'P0002');
  perform pg_temp.ok('teacher cannot archive or delete',
    pg_temp.state_of(format('select public.calendar_event_archive(%L, %L)', t_teacher, v_meet)) = '42501'
    and pg_temp.state_of(format('select public.calendar_event_delete(%L, %L)', t_teacher, v_meet)) = '42501');

  -- 2. Input rules.
  perform pg_temp.ok('a date beyond the BS table (after 2090 Chaitra, D-150) is refused with a clear message',
    pg_temp.msg_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Far', 'start_date', '2034-05-01'))) like '%outside the supported BS calendar%');
  perform pg_temp.ok('end before start is refused',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Bad', 'start_date', v_hol[2], 'end_date', v_hol[1]))) = '22023');
  perform pg_temp.ok('an unknown type is refused',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Bad', 'event_type', 'party', 'start_date', v_hol[1]))) = '22023');
  perform pg_temp.ok('a timed event needs a start time; times are HH:MM',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Bad', 'event_type', 'event', 'start_date', v_hol[1], 'all_day', false))) = '22023'
    and pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Bad', 'event_type', 'event', 'start_date', v_hol[1], 'all_day', false,
        'start_time', '25:00'))) = '22023');
  v_tmp := public.calendar_event_save(t_owner, null, jsonb_build_object('title', '5D Legacy',
    'is_holiday', false, 'start_date', v_hol[1] - 3));
  perform pg_temp.ok('the old is_holiday=false body still works (type other)',
    (select event_type = 'other' and not is_holiday from public.calendar_events where id = v_tmp));

  -- 3. Holidays: before / after counts for the result card (students).
  for v_d in select d::date from generate_series(v_ms, v_me, interval '1 day') d loop
    perform public.student_attendance_save(t_owner, v_sec, v_d, jsonb_build_array(
      jsonb_build_object('student_id', v_s1, 'type_id', v_p),
      jsonb_build_object('student_id', v_s2, 'type_id', case when v_d = v_hol[2] then v_a else v_p end)));
  end loop;
  v_before := public.student_result_days(v_school, v_s2, v_ms, v_me);
  v_ev := public.calendar_event_save(t_owner, null, jsonb_build_object('title', '5D Festival',
    'event_type', 'holiday', 'start_date', v_hol[1], 'end_date', v_hol[3], 'all_day', false,
    'start_time', '09:00', 'applies_to', 'both'));
  perform pg_temp.ok('a holiday is always all day (times dropped)',
    (select is_holiday and all_day and start_time is null from public.calendar_events where id = v_ev));
  v_after := public.student_result_days(v_school, v_s2, v_ms, v_me);
  perform pg_temp.ok('result-card working days drop by the holiday count (3)',
    (v_before ->> 'working_days')::int - (v_after ->> 'working_days')::int = 3
    and (v_before ->> 'working_days')::int = v_me - v_ms + 1, v_before::text || ' ' || v_after::text);
  perform pg_temp.ok('present days leave out the holidays too; the old absence no longer counts',
    (v_before ->> 'present_days')::int = v_me - v_ms
    and (v_after ->> 'present_days')::int = v_me - v_ms + 1 - 3
    and (v_after ->> 'working_days')::int - (v_after ->> 'present_days')::int = 0, v_after::text);
  perform pg_temp.ok('the marksheet automatic box uses the holiday-aware count',
    -- T5.3: the body moved to marksheet_core(), which marksheet_print() calls.
    pg_get_functiondef('public.marksheet_core(uuid, uuid, uuid, uuid, integer, integer)'::regprocedure)
      like '%student_result_days(v_school, p.student_id, v_from, v_to)%'
    and pg_get_functiondef('public.marksheet_print(uuid, uuid, uuid, integer, integer)'::regprocedure)
      like '%marksheet_core(v_school, p_publication%');
  perform pg_temp.ok('attendance already marked is not changed by the new holiday',
    (select count(*) from public.student_attendance where school_id = v_school
       and date between v_hol[1] and v_hol[3]) = 6
    and (select type_id from public.student_attendance where student_id = v_s2 and date = v_hol[2]) = v_a);

  -- 4. No absence on a holiday (every path): students and staff.
  perform pg_temp.ok('an absence on a holiday is refused (students)',
    pg_temp.msg_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_owner, v_sec, v_hol[3],
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_a))))
      like 'HOLIDAY: this day is a school holiday (5D Festival)%');
  perform pg_temp.ok('Present is refused on a holiday too; Holiday is allowed',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_owner, v_sec, v_hol[2],
      jsonb_build_array(jsonb_build_object('student_id', v_s2, 'type_id', v_p)))) = 'P0001'
    and (public.student_attendance_save(t_owner, v_sec, v_hol[3],
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_h))) ->> 'changed')::int = 1);
  perform pg_temp.ok('a direct insert of an absence on a holiday is refused (trigger)',
    pg_temp.state_of(format('insert into public.employee_attendance (school_id, employee_id, date, type_id, marked_by)
      values (%L, %L, %L, %L, %L)', v_school, v_e1, v_hol[1], v_a, t_acct)) = 'P0001');
  v_r := public.employee_attendance_fill(t_acct, v_hol[1]);
  perform pg_temp.ok('mark all on a holiday marks Holiday only, nobody absent',
    (v_r ->> 'filled')::int = 2 and (v_r ->> 'day_off') = '5D Festival'
    and not exists (select 1 from public.employee_attendance where school_id = v_school
                    and date between v_hol[1] and v_hol[3] and type_id <> v_h), v_r::text);
  perform pg_temp.ok('the staff save refuses Absent on a holiday',
    pg_temp.state_of(format('select public.employee_attendance_save(%L, %L, %L)', t_acct, v_hol[2],
      jsonb_build_array(jsonb_build_object('employee_id', v_e2, 'type_id', v_a)))) = 'P0001');
  perform pg_temp.ok('the staff save refuses Paid Leave on a holiday too',
    pg_temp.msg_of(format('select public.employee_attendance_save(%L, %L, %L)', t_acct, v_hol[2],
      jsonb_build_array(jsonb_build_object('employee_id', v_e2, 'type_id', public.attendance_type_id(v_school, 'PL')))))
      like 'HOLIDAY: this day is a school holiday (5D Festival); mark Holiday, or Present for staff who worked%');
  v_r := public.employee_attendance_save(t_acct, v_hol[2], jsonb_build_array(
    jsonb_build_object('employee_id', v_e2, 'type_id', v_p, 'remark', 'Worked on holiday')));
  perform pg_temp.ok('staff who worked may be marked Present on a holiday (note kept)',
    (v_r ->> 'applied')::int = 1
    and (select type_id = v_p and remark = 'Worked on holiday' from public.employee_attendance
         where employee_id = v_e2 and date = v_hol[2]), v_r::text);
  perform pg_temp.ok('a student still cannot be marked Present on a holiday (Holiday only)',
    pg_temp.state_of(format('insert into public.student_attendance (school_id, student_id, class_id, section_id, date, type_id, marked_by)
      values (%L, %L, %L, %L, %L, %L, %L) on conflict (student_id, date) do update set type_id = excluded.type_id',
      v_school, v_s1, v_c, v_sec, v_hol[3], v_p, t_owner)) = 'P0001');
  perform pg_temp.ok('no absence exists on the holiday days',
    not exists (select 1 from public.employee_attendance where school_id = v_school
                and date between v_hol[1] and v_hol[3] and type_id = v_a)
    and (select count(*) from public.student_attendance where school_id = v_school
           and date between v_hol[1] and v_hol[3] and type_id = v_a) = 1);
  v_r := pg_temp.as_user(t_owner, format('select public.student_attendance_sheet(%L, %L)::text', v_sec, v_hol[2]))::jsonb;
  perform pg_temp.ok('the student sheet answers the holiday title',
    v_r ->> 'holiday' = '5D Festival' and v_r ->> 'day_off' = '5D Festival', v_r::text);
  v_r := pg_temp.as_user(t_acct, format('select public.employee_attendance_sheet(%L)::text', v_hol[2]))::jsonb;
  perform pg_temp.ok('the staff sheet answers the holiday title', v_r ->> 'holiday' = '5D Festival', v_r::text);

  -- 5. Weekly off unchanged: a note, no holiday, marking still allowed.
  select d::date into v_d from generate_series(v_ms, v_me, interval '1 day') d
  where public.is_weekly_off(v_school, d::date) limit 1;
  v_r := pg_temp.as_user(t_owner, format('select public.student_attendance_sheet(%L, %L)::text', v_sec, v_d))::jsonb;
  perform pg_temp.ok('a weekly off is still a day off but not a holiday',
    v_r ->> 'day_off' = 'Weekly off' and v_r -> 'holiday' = 'null'::jsonb, v_r::text);
  perform pg_temp.ok('marking on a weekly off is still allowed',
    (public.student_attendance_save(t_owner, v_sec, v_d,
      jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_a))) ->> 'saved')::int = 1);

  -- 6. Salary: the unmarked and working-days counts drop by the staff holiday count.
  select public.salary_unmarked_days(e, v_ss, v_se) into v_unmarked_before from public.employees e where e.id = v_e1;
  select count(*) filter (where not (d ->> 'off')::boolean) into v_open_before
  from jsonb_array_elements(public.salary_run_inputs(t_acct, 2083, 4) -> 'days') d;
  v_staff := public.calendar_event_save(t_manager, null, jsonb_build_object('title', '5D Staff day',
    'event_type', 'holiday', 'start_date', v_work[5], 'end_date', v_work[6], 'applies_to', 'staff'));
  v_stud := public.calendar_event_save(t_manager, null, jsonb_build_object('title', '5D Students trip day',
    'event_type', 'holiday', 'start_date', v_work[8], 'applies_to', 'students'));
  select public.salary_unmarked_days(e, v_ss, v_se) into v_unmarked_after from public.employees e where e.id = v_e1;
  select count(*) filter (where not (d ->> 'off')::boolean) into v_open_after
  from jsonb_array_elements(public.salary_run_inputs(t_acct, 2083, 4) -> 'days') d;
  perform pg_temp.ok('salary working days (basis) drop by the 2 staff holiday days; a students-only holiday changes nothing',
    v_open_before - v_open_after = 2 and v_open_before = array_length(v_work, 1),
    v_open_before || ' -> ' || v_open_after);
  perform pg_temp.ok('salary unmarked days drop by the same 2',
    v_unmarked_before - v_unmarked_after = 2, v_unmarked_before || ' -> ' || v_unmarked_after);

  -- 6b. Worked on a holiday: the salary inputs carry a Present mark on a day off. The
  -- engine (Vitest "worked on a school holiday") pays it for a daily-wage worker and does
  -- not count it twice for a monthly salary.
  v_e3 := public.employee_save(t_owner, null, '{"code":"5D-E3","full_name":"5D Daily Worker","employment_type":"daily_wage","designation":"Helper","joined_on":"2025-04-14"}');
  perform public.employee_attendance_save(t_acct, v_work[5], jsonb_build_array(
    jsonb_build_object('employee_id', v_e3, 'type_id', v_p, 'remark', 'Worked on holiday'),
    jsonb_build_object('employee_id', v_e1, 'type_id', v_p, 'remark', 'Worked on holiday')));
  perform public.employee_attendance_save(t_acct, v_work[6], jsonb_build_array(
    jsonb_build_object('employee_id', v_e3, 'type_id', v_h)));
  v_in := public.salary_run_inputs(t_acct, 2083, 4);
  perform pg_temp.ok('the holiday is a day off in the salary inputs',
    (select bool_and((d ->> 'off')::boolean) from jsonb_array_elements(v_in -> 'days') d
     where (d ->> 'date')::date in (v_work[5], v_work[6])));
  perform pg_temp.ok('the daily worker''s holiday Present reaches the engine as a worked day (factor 1, not Holiday)',
    (select (m ->> 'factor')::numeric = 1 and not (m ->> 'holiday')::boolean
     from jsonb_array_elements(v_in -> 'employees') e, jsonb_array_elements(e -> 'attendance') m
     where e ->> 'id' = v_e3::text and (m ->> 'date')::date = v_work[5])
    and (select (m ->> 'holiday')::boolean
     from jsonb_array_elements(v_in -> 'employees') e, jsonb_array_elements(e -> 'attendance') m
     where e ->> 'id' = v_e3::text and (m ->> 'date')::date = v_work[6])
    and (select e ->> 'employment_type' from jsonb_array_elements(v_in -> 'employees') e
         where e ->> 'id' = v_e3::text) = 'daily_wage', (v_in -> 'employees')::text);
  perform pg_temp.ok('a Present on a holiday does not change the monthly unmarked count',
    (select public.salary_unmarked_days(e, v_ss, v_se) from public.employees e where e.id = v_e1) = v_unmarked_after);

  -- 7. Holiday drafts (new-year copy): not counted until confirmed.
  insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday, applies_to, archived_at, copied_from)
  values (v_school, '5D Copied holiday', v_work[10], v_work[10], true, 'both', now(), v_staff)
  returning id into v_draft;
  perform pg_temp.ok('a copied row arrives as a draft',
    (select is_draft from public.calendar_events where id = v_draft));
  perform pg_temp.ok('a draft is not a holiday and does not block marking',
    public.holiday_title(v_school, v_work[10], 'staff') is null
    and (public.employee_attendance_save(t_acct, v_work[10],
      jsonb_build_array(jsonb_build_object('employee_id', v_e2, 'type_id', v_a))) ->> 'saved')::int = 1);
  perform pg_temp.ok('a draft cannot be edited before it is confirmed',
    pg_temp.state_of(format('select public.calendar_event_save(%L, %L, %L)', t_owner, v_draft, '{"title":"Y"}')) = 'P0002');
  perform pg_temp.ok('the teacher never sees drafts',
    pg_temp.as_user(t_teacher, format('select public.list_calendar_events(%L, %L, null, null, %L)::text',
      v_ss, v_se, 'drafts')) = 'ERROR:42501'
    and not exists (select 1 from jsonb_array_elements((pg_temp.as_user(t_teacher,
      format('select public.list_calendar_events(%L, %L)::text', v_ss, v_se))::jsonb) -> 'rows') x
      where x ->> 'id' = v_draft::text));
  v_list := pg_temp.as_user(t_manager, format('select public.list_calendar_events(%L, %L, null, null, %L)::text',
    v_ss, v_se, 'drafts'))::jsonb;
  perform pg_temp.ok('the manager lists the drafts', (v_list ->> 'total')::int = 1, v_list::text);
  perform public.new_year_holiday_confirm(t_manager, v_draft);
  perform pg_temp.ok('a confirmed draft is a holiday',
    public.holiday_title(v_school, v_work[10], 'staff') = '5D Copied holiday'
    and not (select is_draft from public.calendar_events where id = v_draft));

  -- 8. Visibility (reads): audience, roles, another school, RLS.
  v_list := pg_temp.as_user(t_teacher, format('select public.list_calendar_events(%L, %L)::text', v_ss, v_me))::jsonb;
  perform pg_temp.ok('the teacher sees All and Staff events, not the students-only holiday',
    exists (select 1 from jsonb_array_elements(v_list -> 'rows') x where x ->> 'id' = v_staff::text)
    and exists (select 1 from jsonb_array_elements(v_list -> 'rows') x where x ->> 'id' = v_ev::text)
    and not exists (select 1 from jsonb_array_elements(v_list -> 'rows') x where x ->> 'id' = v_stud::text)
    and (select bool_and(x -> 'used' = 'null'::jsonb) from jsonb_array_elements(v_list -> 'rows') x), v_list::text);
  v_list := pg_temp.as_user(t_acct, format('select public.list_calendar_events(%L, %L)::text', v_ss, v_me))::jsonb;
  perform pg_temp.ok('the accountant also sees All and Staff only',
    not exists (select 1 from jsonb_array_elements(v_list -> 'rows') x where x ->> 'id' = v_stud::text)
    and (v_list ->> 'total')::int >= 4, v_list::text);
  v_list := pg_temp.as_user(t_owner, format('select public.list_calendar_events(%L, %L, null, %L)::text',
    v_ss, v_me, 'holiday'))::jsonb;
  perform pg_temp.ok('the owner sees every audience and filters by type',
    (v_list ->> 'total')::int = 4
    and exists (select 1 from jsonb_array_elements(v_list -> 'rows') x where x ->> 'id' = v_stud::text), v_list::text);
  perform pg_temp.ok('another school sees none of these events',
    (pg_temp.as_user(t_other, format('select public.list_calendar_events(%L, %L)::text', v_ss, v_me))::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('RLS: the teacher reads All/Staff active rows only',
    pg_temp.as_user(t_teacher, format('select count(*)::text from public.calendar_events where school_id = %L
      and (applies_to = ''students'' or is_draft or archived_at is not null)', v_school)) = '0'
    and pg_temp.as_user(t_teacher, format('select count(*)::text from public.calendar_events where id = %L', v_staff)) = '1');
  perform pg_temp.ok('RLS: another school reads nothing of this school',
    pg_temp.as_user(t_other, format('select count(*)::text from public.calendar_events where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('anon cannot list',
    not has_function_privilege('anon', 'public.list_calendar_events(date, date, text, text, text, integer, integer)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.list_calendar_events(date, date, text, text, text, integer, integer)', 'EXECUTE'));

  -- 9. Delete vs archive.
  perform pg_temp.ok('a used holiday cannot be deleted (IN_USE)',
    pg_temp.msg_of(format('select public.calendar_event_delete(%L, %L)', t_owner, v_ev)) like 'IN_USE:%');
  perform pg_temp.ok('the owner sees it as used',
    exists (select 1 from jsonb_array_elements((pg_temp.as_user(t_owner,
      format('select public.list_calendar_events(%L, %L)::text', v_hol[1], v_hol[1]))::jsonb) -> 'rows') x
      where x ->> 'id' = v_ev::text and (x ->> 'used')::boolean));
  perform public.calendar_event_delete(t_manager, v_meet);
  perform pg_temp.ok('an unused event is deleted (soft) and leaves every list',
    (select deleted_at is not null and archived_at is not null from public.calendar_events where id = v_meet)
    and not exists (select 1 from jsonb_array_elements((pg_temp.as_user(t_owner,
      format('select public.list_calendar_events(%L, %L, null, null, %L)::text', v_ms, v_me, 'archived'))::jsonb) -> 'rows') x
      where x ->> 'id' = v_meet::text));
  perform public.calendar_event_archive(t_owner, v_ev);
  perform pg_temp.ok('an archived holiday no longer counts; marks stay',
    public.holiday_title(v_school, v_hol[1], 'students') is null
    and (select count(*) from public.employee_attendance where school_id = v_school and date = v_hol[1]) = 2);

  -- 10. Locks: closed fiscal year, verified salary month.
  v_tmp := public.fiscal_year_for(v_school, date '2024-06-01');
  update public.fiscal_years set status = 'closed' where id = v_tmp;
  v_r := to_jsonb(pg_temp.msg_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
    jsonb_build_object('title', 'Old', 'start_date', '2024-06-03'))));
  perform pg_temp.ok('a holiday in a closed fiscal year is refused (CLOSED_PERIOD)',
    v_r #>> '{}' like 'CLOSED_PERIOD: the dates are in a closed fiscal year%', v_r #>> '{}');
  perform pg_temp.ok('a non-holiday event in a closed year is still allowed (it feeds nothing)',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Old note', 'event_type', 'other', 'start_date', '2024-06-03'))) = 'none');
  insert into public.salary_runs (school_id, bs_year, bs_month, period_start, period_end, status, basis, calculated_at)
  values (v_school, 2083, 4, v_ss, v_se, 'verified', 'bs_month_days', now());
  perform pg_temp.ok('a staff holiday in a verified salary month is refused',
    pg_temp.msg_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Late', 'start_date', v_work[12], 'applies_to', 'staff')))
      like 'CLOSED_PERIOD: the salary of Shrawan 2083 is already verified%');
  perform pg_temp.ok('moving or archiving a holiday of that month is refused',
    pg_temp.state_of(format('select public.calendar_event_save(%L, %L, %L)', t_manager, v_staff,
      jsonb_build_object('end_date', v_work[7]))) = 'P0001'
    and pg_temp.state_of(format('select public.calendar_event_archive(%L, %L)', t_manager, v_staff)) = 'P0001');
  perform pg_temp.ok('renaming it is allowed (days unchanged)',
    pg_temp.state_of(format('select public.calendar_event_save(%L, %L, %L)', t_manager, v_staff,
      '{"title":"5D Staff day (renamed)"}')) = 'none');
  perform pg_temp.ok('a students-only holiday in that month is still allowed',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, %L)', t_owner,
      jsonb_build_object('title', 'Kids only', 'start_date', v_work[13], 'applies_to', 'students'))) = 'none');

  -- 11. Audit and grants.
  perform pg_temp.ok('every change is audited',
    (select count(distinct action) from public.audit_logs where school_id = v_school and table_name = 'calendar_events'
       and action in ('create', 'update', 'archive', 'delete', 'confirm')) = 5);
  perform pg_temp.ok('writes and helpers are closed to app roles',
    not has_function_privilege('authenticated', 'public.calendar_event_delete(uuid, uuid, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.calendar_event_save(uuid, uuid, jsonb, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.holiday_title(uuid, date, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.student_result_days(uuid, uuid, date, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.holiday_period_lock(uuid, date, date, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.calendar_event_delete(uuid, uuid, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.calendar_event_delete(uuid, uuid, text)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T5.1 events calendar checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
