-- T2.4 checks: Owner/Manager/Accountant mark staff (bulk and "mark all"); a holiday or
-- weekly off auto-fills Holiday; a Teacher is refused everything (own row included);
-- holidays are managed by O/M only. Run: `pnpm db:test` or the SQL Editor. Pass = no
-- error. Rolled back. Own ids only (school "Test School FC").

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
  ('fc000000-0000-0000-0000-000000000001', 'owner@fc.test'),
  ('fc000000-0000-0000-0000-000000000002', 'manager@fc.test'),
  ('fc000000-0000-0000-0000-000000000003', 'acct@fc.test'),
  ('fc000000-0000-0000-0000-000000000004', 'teacher@fc.test');
insert into public.schools (id, name) values ('fc111111-0000-0000-0000-000000000000', 'Test School FC');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fc000000-0000-0000-0000-000000000001', 'fc111111-0000-0000-0000-000000000000', 'FC Owner', 'fcowner'),
  ('fc000000-0000-0000-0000-000000000002', 'fc111111-0000-0000-0000-000000000000', 'FC Manager', 'fcmanager'),
  ('fc000000-0000-0000-0000-000000000003', 'fc111111-0000-0000-0000-000000000000', 'FC Acct', 'fcacct'),
  ('fc000000-0000-0000-0000-000000000004', 'fc111111-0000-0000-0000-000000000000', 'FC Teacher', 'fcteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000001', 'owner'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000002', 'manager'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000003', 'accountant'),
  ('fc111111-0000-0000-0000-000000000000', 'fc000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'fc000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fc000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fc000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fc000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'fc111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_work date; v_hol date;
  v_e1 uuid; v_e2 uuid; v_e3 uuid; v_gone uuid; v_ev uuid;
  v_p uuid; v_a uuid; v_h uuid; v_r jsonb; v_sheet jsonb;
begin
  -- a working day (not Saturday) and a holiday a few days back
  v_work := v_today - case when extract(isodow from v_today) = 6 then 1 else 0 end;
  v_hol := v_work - 7;
  if extract(isodow from v_hol) = 6 then v_hol := v_hol - 1; end if;
  v_p := public.attendance_type_id(v_school, 'P');
  v_a := public.attendance_type_id(v_school, 'A');
  v_h := public.attendance_type_id(v_school, 'H');
  v_e1 := public.employee_save(t_owner, null, '{"code":"FC-1","full_name":"FC Anil","employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_e2 := public.employee_save(t_owner, null, '{"code":"FC-2","full_name":"FC Binu","employment_type":"permanent","designation":"Clerk","joined_on":"2025-04-14"}');
  v_e3 := public.employee_save(t_owner, null, '{"code":"FC-3","full_name":"FC Chet","employment_type":"permanent","designation":"Driver","joined_on":"2025-04-14"}');
  v_gone := public.employee_save(t_owner, null, '{"code":"FC-9","full_name":"FC Later","employment_type":"permanent","designation":"Cook","joined_on":"2099-01-01"}');
  update public.profiles set employee_id = v_e1 where user_id = t_teacher;

  -- Teacher: refused, own row included (FR-45)
  perform pg_temp.ok('teacher cannot mark all staff',
    pg_temp.state_of(format('select public.employee_attendance_fill(%L, %L)', t_teacher, v_work)) = '42501');
  perform pg_temp.ok('teacher cannot mark own attendance',
    pg_temp.state_of(format('select public.employee_attendance_save(%L, %L, %L)', t_teacher, v_work,
      jsonb_build_array(jsonb_build_object('employee_id', v_e1, 'type_id', v_p)))) = '42501');
  perform pg_temp.ok('teacher cannot open the staff sheet',
    pg_temp.as_user(t_teacher, format('select public.employee_attendance_sheet(%L)::text', v_work)) = 'ERROR:42501');

  -- Accountant marks all staff in one tap; exceptions after.
  v_r := public.employee_attendance_fill(t_acct, v_work);
  perform pg_temp.ok('accountant marks all staff present', (v_r ->> 'filled')::int = 3
    and (select count(*) from public.employee_attendance where school_id = v_school and date = v_work and type_id = v_p) = 3, v_r::text);
  perform pg_temp.ok('an employee joining later is not marked',
    not exists (select 1 from public.employee_attendance where employee_id = v_gone));
  v_r := public.employee_attendance_save(t_acct, v_work, jsonb_build_array(
    jsonb_build_object('employee_id', v_e2, 'type_id', v_a, 'remark', 'Sick'),
    jsonb_build_object('employee_id', v_e3, 'type_id', v_p)));
  perform pg_temp.ok('only the changed row is rewritten', (v_r ->> 'changed')::int = 1, v_r::text);
  perform pg_temp.ok('mark all again fills nothing', (public.employee_attendance_fill(t_acct, v_work) ->> 'filled')::int = 0);
  perform pg_temp.ok('manager marks staff too',
    pg_temp.state_of(format('select public.employee_attendance_save(%L, %L, %L)', t_manager, v_work,
      jsonb_build_array(jsonb_build_object('employee_id', v_e3, 'type_id', v_a)))) = 'none');
  perform pg_temp.ok('a student-only or unknown type is refused',
    pg_temp.state_of(format('select public.employee_attendance_save(%L, %L, %L)', t_acct, v_work,
      jsonb_build_array(jsonb_build_object('employee_id', v_e3, 'type_id', gen_random_uuid())))) = '22023');
  perform pg_temp.ok('a future day is refused',
    pg_temp.state_of(format('select public.employee_attendance_fill(%L, %L)', t_acct, v_today + 1)) = '23514');
  perform pg_temp.ok('an employee not yet joined is refused',
    pg_temp.state_of(format('select public.employee_attendance_save(%L, %L, %L)', t_acct, v_work,
      jsonb_build_array(jsonb_build_object('employee_id', v_gone, 'type_id', v_p)))) = '22023');

  -- Holidays: O/M manage; a staff holiday auto-fills Holiday.
  perform pg_temp.ok('accountant cannot add a holiday',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, ''{"title":"X","start_date":"%s"}'')', t_acct, v_hol)) = '42501');
  perform pg_temp.ok('teacher cannot add a holiday',
    pg_temp.state_of(format('select public.calendar_event_save(%L, null, ''{"title":"X","start_date":"%s"}'')', t_teacher, v_hol)) = '42501');
  v_ev := public.calendar_event_save(t_manager, null, jsonb_build_object('title', 'FC Festival', 'start_date', v_hol, 'applies_to', 'both'));
  v_sheet := pg_temp.as_user(t_acct, format('select public.employee_attendance_sheet(%L)::text', v_hol))::jsonb;
  perform pg_temp.ok('the sheet shows the holiday and suggests Holiday',
    v_sheet ->> 'day_off' = 'FC Festival' and (v_sheet #>> '{rows,0,suggested_type_id}')::uuid = v_h
    and (v_sheet ->> 'total')::int = 3 and (v_sheet ->> 'unmarked')::int = 3, v_sheet::text);
  v_r := public.employee_attendance_fill(t_acct, v_hol);
  perform pg_temp.ok('a holiday auto-fills Holiday for all staff',
    (v_r ->> 'filled')::int = 3 and (select count(*) from public.employee_attendance
      where school_id = v_school and date = v_hol and type_id = v_h and source = 'holiday' and remark = 'FC Festival') = 3, v_r::text);
  perform pg_temp.ok('a Saturday auto-fills Holiday (weekly off)',
    public.employee_attendance_fill(t_owner, (v_work - extract(isodow from v_work)::int - 1)) ->> 'day_off' = 'Weekly off');
  perform pg_temp.ok('the sheet pages (limit 2 of 3)',
    jsonb_array_length((pg_temp.as_user(t_acct, format('select public.employee_attendance_sheet(%L, null, 2, 0)::text', v_work))::jsonb) -> 'rows') = 2);
  perform pg_temp.ok('events list for everyone in range',
    (pg_temp.as_user(t_teacher, format('select public.list_calendar_events(%L, %L)::text', v_hol - 1, v_hol + 1))::jsonb ->> 'total')::int = 1);
  perform public.calendar_event_archive(t_owner, v_ev);
  perform pg_temp.ok('an archived holiday is no longer a day off',
    public.day_off_reason(v_school, v_hol, 'staff') is null);
  perform pg_temp.ok('staff marking and holidays are audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name in ('employee_attendance', 'calendar_events')) >= 8);
  perform pg_temp.ok('writes closed to app roles',
    not has_function_privilege('authenticated', 'public.employee_attendance_fill(uuid, date, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.calendar_event_save(uuid, uuid, jsonb, text)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'T2.4 employee attendance checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
