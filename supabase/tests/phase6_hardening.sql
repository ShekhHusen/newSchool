-- T6.6 Phase 6 hardening (D-138): one school with every boarding feature and these actors:
-- Owner, Manager, Accountant, a plain Teacher, warden 1 (hostel A), warden 2 (hostel B),
-- the nurse (health room staff, Teacher role), another school's Owner and anon.
--  1. Read matrix of every Phase 6 read function (who gets 42501).
--  2. Boundary: another school and the other hostel's warden see none of these rows (IDOR).
--  3. Write matrix of every Phase 6 write function (each write is undone).
--  4. Grants audit of every Phase 6 function and table (D-072).
--  5. Health data never reaches anyone outside the health list (warden screens, offline pack,
--     audit rows).
--  6. Rehearsal: hostel + mess fees billed, night roll call with outpass and health pre-fill
--     data, laundry, a visit, a TC that ends every boarding fee after the billed month, and
--     reconciliation() still OK.
-- Own ids only ("Test School P6"). Fake data only. Pass = no error. Rolled back.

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

-- Runs a write and always undoes it: 'ok' when it was allowed, else the SQLSTATE.
create function pg_temp.try_write(p_sql text) returns text
language plpgsql as $$
begin
  begin
    execute p_sql;
    raise exception 'ROLLBACK_OK' using errcode = 'P0099';
  exception when sqlstate 'P0099' then
    return 'ok';
  end;
exception when others then
  return sqlstate;
end;
$$;

create function pg_temp.as_role(p_role text, p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', p_role, 'aal', 'aal2')::text end, true);
  begin
    if p_role = 'anon' then set local role anon; else set local role authenticated; end if;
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
  ('fb000000-0000-0000-0000-000000000001', 'owner@p6.test'),
  ('fb000000-0000-0000-0000-000000000002', 'manager@p6.test'),
  ('fb000000-0000-0000-0000-000000000003', 'acct@p6.test'),
  ('fb000000-0000-0000-0000-000000000004', 'teacher@p6.test'),
  ('fb000000-0000-0000-0000-000000000005', 'warden1@p6.test'),
  ('fb000000-0000-0000-0000-000000000006', 'warden2@p6.test'),
  ('fb000000-0000-0000-0000-000000000007', 'nurse@p6.test'),
  ('fb000000-0000-0000-0000-000000000008', 'owner@x7.test');
insert into public.schools (id, name) values
  ('fb111111-0000-0000-0000-000000000000', 'Test School P6'),
  ('fb222222-0000-0000-0000-000000000000', 'Test School X7');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fb000000-0000-0000-0000-000000000001', 'fb111111-0000-0000-0000-000000000000', 'P6 Owner', 'p6owner'),
  ('fb000000-0000-0000-0000-000000000002', 'fb111111-0000-0000-0000-000000000000', 'P6 Manager', 'p6manager'),
  ('fb000000-0000-0000-0000-000000000003', 'fb111111-0000-0000-0000-000000000000', 'P6 Acct', 'p6acct'),
  ('fb000000-0000-0000-0000-000000000004', 'fb111111-0000-0000-0000-000000000000', 'P6 Teacher', 'p6teacher'),
  ('fb000000-0000-0000-0000-000000000005', 'fb111111-0000-0000-0000-000000000000', 'P6 Warden One', 'p6warden1'),
  ('fb000000-0000-0000-0000-000000000006', 'fb111111-0000-0000-0000-000000000000', 'P6 Warden Two', 'p6warden2'),
  ('fb000000-0000-0000-0000-000000000007', 'fb111111-0000-0000-0000-000000000000', 'P6 Nurse', 'p6nurse'),
  ('fb000000-0000-0000-0000-000000000008', 'fb222222-0000-0000-0000-000000000000', 'X7 Owner', 'x7owner');
insert into public.user_roles (school_id, user_id, role) values
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000001', 'owner'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000002', 'manager'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000003', 'accountant'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000004', 'teacher'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000005', 'teacher'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000006', 'teacher'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000007', 'teacher'),
  ('fb222222-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000008', 'owner');

create temp table t_actor (name text primary key, uid uuid, role text) on commit drop;
insert into t_actor values
  ('owner', 'fb000000-0000-0000-0000-000000000001', 'authenticated'),
  ('manager', 'fb000000-0000-0000-0000-000000000002', 'authenticated'),
  ('accountant', 'fb000000-0000-0000-0000-000000000003', 'authenticated'),
  ('teacher', 'fb000000-0000-0000-0000-000000000004', 'authenticated'),
  ('warden1', 'fb000000-0000-0000-0000-000000000005', 'authenticated'),
  ('warden2', 'fb000000-0000-0000-0000-000000000006', 'authenticated'),
  ('nurse', 'fb000000-0000-0000-0000-000000000007', 'authenticated'),
  ('other', 'fb000000-0000-0000-0000-000000000008', 'authenticated'),
  ('anon', null, 'anon');

do $$
declare
  t_owner constant uuid := 'fb000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fb000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fb000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fb000000-0000-0000-0000-000000000004';
  t_w1 constant uuid := 'fb000000-0000-0000-0000-000000000005';
  t_w2 constant uuid := 'fb000000-0000-0000-0000-000000000006';
  t_nurse constant uuid := 'fb000000-0000-0000-0000-000000000007';
  t_other constant uuid := 'fb000000-0000-0000-0000-000000000008';
  v_school constant uuid := 'fb111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_next record; v_next_year uuid;
  v_year uuid; v_class uuid; v_ha uuid; v_hb uuid; v_ra uuid; v_rb uuid; v_bed uuid[]; v_bedb uuid[];
  v_s1 uuid; v_s2 uuid; v_g uuid; v_plan uuid; v_op uuid; v_hv uuid; v_lg uuid; v_gv uuid;
  v_hostel_head uuid; v_mess_head uuid;
  v_actor record; v_row record;
  v_j jsonb; v_t text; v_n int; v_bad text;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_next
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_bs.end_date + 1 between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"P6 Class 10","display_order":10}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"P6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Board Suman","gender":"male","blood_group":"O+","medical_notes":"Fake note: peanut allergy"}', v_class)::jsonb,
    '[{"relation":"father","full_name":"Fake Father P6","phone":"9841600001","is_primary":true}]');
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"P6-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Board Ravi","gender":"male"}', v_class)::jsonb);
  v_g := public.student_save(t_owner, null, format('{"student_no":"P6-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Board Gita","gender":"female"}', v_class)::jsonb);
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class,
    'fee_head_id', public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Tuition"}'), 'amount_paisa', 500000));

  -- Set-up through the real functions.
  v_ha := public.hostel_save(t_owner, null, '{"name":"P6 Boys","hostel_type":"boys","monthly_fee_paisa":800000}');
  v_hb := public.hostel_save(t_owner, null, '{"name":"P6 Girls","hostel_type":"girls","monthly_fee_paisa":700000}');
  v_ra := public.hostel_room_save(t_manager, null, v_ha, '{"room_no":"A1","floor":1,"capacity":2}');
  v_rb := public.hostel_room_save(t_manager, null, v_hb, '{"room_no":"B1","floor":1,"capacity":1}');
  select array_agg(id order by bed_no) into v_bed from public.hostel_beds where room_id = v_ra;
  select array_agg(id order by bed_no) into v_bedb from public.hostel_beds where room_id = v_rb;
  perform public.hostel_warden_add(t_owner, v_ha, null, t_w1);
  perform public.hostel_warden_add(t_owner, v_hb, null, t_w2);
  perform public.health_staff_add(t_owner, t_nurse);
  perform public.hostel_allocate(t_owner, v_s1, v_bed[1], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_s2, v_bed[2], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_g, v_bedb[1], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  v_plan := public.mess_plan_save(t_owner, null, '{"name":"P6 Full board","monthly_fee_paisa":600000}');
  perform public.mess_assign(t_owner, v_s1, v_plan, v_bs.bs_year::smallint, v_bs.month);
  perform public.mess_assign(t_owner, v_s2, v_plan, v_bs.bs_year::smallint, v_bs.month);
  perform public.mess_menu_save(t_owner, '[{"weekday":0,"meal":"lunch","items":"Rice, dal"}]');
  v_op := public.outpass_request(t_w1, v_ha, v_s1, v_today, v_today + 2, 'Fake family visit');
  perform public.outpass_step(t_manager, v_op, 'approve');
  perform public.outpass_step(t_w1, v_op, 'out');
  v_hv := public.health_visit_save(t_nurse, null, v_s2, '{"complaint":"Fake stomach ache","treatment":"Fake ORS","outcome":"rest"}');
  v_lg := public.laundry_add(t_w1, v_ha, v_s2, v_today, 6, 'Fake uniforms');
  v_gv := (public.guardian_visit_add(t_w1, v_ha, v_s1, 'Fake Father P6', 'Father', '9841600001', 'Visit', now()) ->> 'id')::uuid;
  perform public.night_attendance_save(t_w2, v_hb, v_today, jsonb_build_array(jsonb_build_object('student_id', v_g, 'status', 'absent', 'remark', 'Fake: late bus')));

  -- 1. Read matrix: who is refused (42501) by each Phase 6 read.
  create temp table t_read (fn text, sql text, allowed text[]) on commit drop;
  insert into t_read values
    ('list_hostels', 'select public.list_hostels()::text', array['owner', 'manager', 'accountant', 'warden1', 'warden2', 'other']),
    ('hostel_occupancy', 'select public.hostel_occupancy()::text', array['owner', 'manager', 'accountant', 'warden1', 'warden2', 'other']),
    ('hostel_rooms_list', format('select public.hostel_rooms_list(%L)::text', v_ha), array['owner', 'manager', 'accountant', 'warden1', 'warden2', 'other']),
    ('student_hostel_detail', format('select public.student_hostel_detail(%L)::text', v_s1), array['owner', 'manager', 'accountant', 'warden1', 'warden2', 'other']),
    ('my_hostels', 'select public.my_hostels()::text', array['owner', 'manager', 'accountant', 'teacher', 'warden1', 'warden2', 'nurse', 'other']),
    ('night_roll_sheet', format('select public.night_roll_sheet(%L, %L)::text', v_ha, v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('night_roll_calls', format('select public.night_roll_calls(%L)::text', v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('night_absent_list', format('select public.night_absent_list(%L)::text', v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('report_night_attendance', format('select public.report_night_attendance(%L, %L)::text', v_today, v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('list_mess_plans', 'select public.list_mess_plans()::text', array['owner', 'manager', 'accountant', 'other']),
    ('mess_students', 'select public.mess_students()::text', array['owner', 'manager', 'accountant', 'other']),
    ('student_mess_detail', format('select public.student_mess_detail(%L)::text', v_s1), array['owner', 'manager', 'accountant', 'other']),
    ('mess_menu_get', 'select public.mess_menu_get()::text', array['owner', 'manager', 'accountant', 'warden1', 'warden2', 'other']),
    ('laundry_list', format('select public.laundry_list(%L, %L)::text', v_today, v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('laundry_student_options', format('select public.laundry_student_options(%L)::text', v_ha), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('outpass_list', format('select public.outpass_list(%L, %L)::text', v_today, v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('outpass_get', format('select public.outpass_get(%L)::text', v_op), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('guardian_visit_list', format('select public.guardian_visit_list(%L, %L)::text', v_today, v_today), array['owner', 'manager', 'warden1', 'warden2', 'other']),
    ('health_visit_list', format('select public.health_visit_list(%L, %L)::text', v_today, v_today), array['owner', 'manager', 'nurse', 'other']),
    ('student_health', format('select public.student_health(%L)::text', v_s1), array['owner', 'manager', 'nurse', 'other']),
    ('health_student_options', 'select public.health_student_options()::text', array['owner', 'manager', 'nurse', 'other']),
    ('health_staff_list', 'select public.health_staff_list()::text', array['owner', 'other']);
  v_bad := null;
  for v_row in select * from t_read loop
    for v_actor in select * from t_actor loop
      v_t := pg_temp.as_role(v_actor.role, v_actor.uid, v_row.sql);
      if (v_actor.name = any (v_row.allowed)) <> (v_t is distinct from 'ERROR:42501') then
        v_bad := concat_ws('; ', v_bad, v_row.fn || ' as ' || v_actor.name || ' -> ' || left(coalesce(v_t, 'null'), 40));
      end if;
    end loop;
  end loop;
  perform pg_temp.ok('read matrix: every Phase 6 read refuses exactly the expected actors (incl. anon)', v_bad is null, v_bad);

  -- 2. Boundary (IDOR): another school and the other hostel's warden see none of these rows.
  perform pg_temp.ok('another school: nothing of Test School P6 in any list',
    (pg_temp.as_role('authenticated', t_other, 'select public.list_hostels()::text')::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_other, 'select public.hostel_occupancy()::text')::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_other, format('select public.outpass_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_other, format('select public.laundry_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_other, format('select public.guardian_visit_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_other, format('select public.health_visit_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_other, 'select public.mess_students()::text')::jsonb ->> 'total')::int = 0
    and pg_temp.as_role('authenticated', t_other, format('select public.night_roll_sheet(%L, %L)::text', v_ha, v_today)) is null
    and pg_temp.as_role('authenticated', t_other, format('select public.outpass_get(%L)::text', v_op)) is null
    and pg_temp.as_role('authenticated', t_other, format('select public.student_health(%L)::text', v_s1)) is null
    and pg_temp.as_role('authenticated', t_other, format('select public.student_hostel_detail(%L)::text', v_s1)) is null);
  perform pg_temp.ok('warden 2 (girls) sees nothing of the boys hostel',
    (pg_temp.as_role('authenticated', t_w2, format('select public.hostel_occupancy(%L)::text', v_ha))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_w2, format('select public.outpass_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_w2, format('select public.laundry_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and (pg_temp.as_role('authenticated', t_w2, format('select public.guardian_visit_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0
    and pg_temp.as_role('authenticated', t_w2, format('select public.night_roll_sheet(%L, %L)::text', v_ha, v_today)) is null
    and pg_temp.as_role('authenticated', t_w2, format('select public.outpass_get(%L)::text', v_op)) is null
    and pg_temp.as_role('authenticated', t_w2, format('select public.student_hostel_detail(%L)::text', v_s1)) is null
    and jsonb_array_length(pg_temp.as_role('authenticated', t_w2, format('select public.laundry_student_options(%L)::text', v_ha))::jsonb -> 'rows') = 0);
  perform pg_temp.ok('RLS on the tables: warden 2, the accountant and another school select no boys rows',
    pg_temp.as_role('authenticated', t_w2, format('select count(*)::text from public.student_hostel where hostel_id = %L', v_ha)) = '0'
    and pg_temp.as_role('authenticated', t_w2, format('select count(*)::text from public.outpasses where hostel_id = %L', v_ha)) = '0'
    and pg_temp.as_role('authenticated', t_w2, format('select count(*)::text from public.laundry_logs where hostel_id = %L', v_ha)) = '0'
    and pg_temp.as_role('authenticated', t_acct, 'select count(*)::text from public.hostel_night_attendance') = '0'
    and pg_temp.as_role('authenticated', t_acct, 'select count(*)::text from public.guardian_visits') = '0'
    and pg_temp.as_role('authenticated', t_other, format('select count(*)::text from public.student_mess where school_id = %L', v_school)) = '0'
    and pg_temp.as_role('authenticated', t_teacher, 'select count(*)::text from public.hostels') = '0');

  -- 3. Write matrix: actors allowed per write (each write undone). "other" may create a
  -- hostel, plan or menu only in its own school (the rows above show it cannot touch ours).
  create temp table t_write (fn text, sql text, allowed text[]) on commit drop;
  insert into t_write values
    ('hostel_save', 'select public.hostel_save(%L, null, ''{"name":"Matrix block","hostel_type":"mixed","monthly_fee_paisa":1}'')', array['owner', 'manager', 'other']),
    ('hostel_room_save', format('select public.hostel_room_save(%%L, null, %L, ''{"room_no":"MX","capacity":1}'')', v_ha), array['owner', 'manager']),
    ('hostel_warden_add', format('select public.hostel_warden_add(%%L, %L, null, %L)', v_ha, t_teacher), array['owner', 'manager']),
    ('hostel_vacate', format('select public.hostel_vacate(%%L, %L, %L)', v_s2, v_today), array['owner', 'manager']),
    ('night_attendance_save', format('select public.night_attendance_save(%%L, %L, %L, %L)', v_ha, v_today,
       jsonb_build_array(jsonb_build_object('student_id', v_s2, 'status', 'present'))), array['owner', 'manager', 'warden1']),
    ('mess_plan_save', 'select public.mess_plan_save(%L, null, ''{"name":"Matrix plan","monthly_fee_paisa":1}'')', array['owner', 'manager', 'other']),
    ('mess_stop', format('select public.mess_stop(%%L, %L, %s::smallint, %s::smallint)', v_s2, v_bs.bs_year, v_bs.month), array['owner', 'manager']),
    ('mess_menu_save', 'select public.mess_menu_save(%L, ''[{"weekday":1,"meal":"dinner","items":"Roti"}]'')', array['owner', 'manager', 'other']),
    ('laundry_add', format('select public.laundry_add(%%L, %L, %L, %L, 2)', v_ha, v_s1, v_today), array['owner', 'manager', 'warden1']),
    ('laundry_close', format('select public.laundry_close(%%L, %L, ''return'', %L, 6, null)', v_lg, v_today), array['owner', 'manager', 'warden1']),
    ('outpass_request', format('select public.outpass_request(%%L, %L, %L, %L, %L, ''Matrix trip'')', v_ha, v_s2, v_today, v_today + 1), array['owner', 'manager', 'warden1']),
    ('outpass_step returned', format('select public.outpass_step(%%L, %L, ''returned'')', v_op), array['owner', 'manager', 'warden1']),
    ('guardian_visit_add', format('select public.guardian_visit_add(%%L, %L, %L, ''Matrix visitor'', null, null, null, now(), true)', v_ha, v_s2), array['owner', 'manager', 'warden1']),
    ('guardian_visit_close', format('select public.guardian_visit_close(%%L, %L)', v_gv), array['owner', 'manager', 'warden1']),
    ('health_visit_save', format('select public.health_visit_save(%%L, null, %L, ''{"complaint":"Matrix cough","outcome":"back_to_class"}'')', v_s1), array['owner', 'manager', 'nurse']),
    ('health_visit_void', format('select public.health_visit_void(%%L, %L, ''Matrix void'')', v_hv), array['owner', 'manager', 'nurse']),
    ('health_staff_add', format('select public.health_staff_add(%%L, %L)', t_teacher), array['owner']);
  v_bad := null;
  for v_row in select * from t_write loop
    for v_actor in select * from t_actor where name <> 'anon' loop
      v_t := pg_temp.try_write(format(v_row.sql, v_actor.uid));
      if (v_actor.name = any (v_row.allowed)) <> (v_t = 'ok') then
        v_bad := concat_ws('; ', v_bad, v_row.fn || ' as ' || v_actor.name || ' -> ' || v_t);
      end if;
    end loop;
  end loop;
  perform pg_temp.ok('write matrix: every Phase 6 write allows exactly the expected actors', v_bad is null, v_bad);
  perform pg_temp.ok('outpass approval: Owner and Manager only (wardens and the nurse refused)',
    pg_temp.try_write(format('select public.outpass_step(%L, %L, ''approve'')', t_w1,
      public.outpass_request(t_owner, v_ha, v_s2, v_today, v_today + 1, 'Matrix approve'))) = '42501');

  -- 4. Grants audit (D-072).
  v_t := (select string_agg(p.oid::regprocedure::text, ', ' order by 1) from pg_proc p
          where p.pronamespace = 'public'::regnamespace
            and p.proname ~ '^(hostel|night|mess|laundry|outpass|guardian_visit|health_(staff|visit|actor|reader|student|resting)|student_health|warden|student_hostel|student_mess|students_(vacate|end_mess)|fee_line|report_night|my_warden|my_hostels|phone_key|actor_is_owner)'
            and has_function_privilege('anon', p.oid, 'EXECUTE'));
  perform pg_temp.ok('no Phase 6 function is callable by anon', v_t is null, v_t);
  v_t := (select string_agg(p.proname, ', ' order by 1) from pg_proc p
          where p.pronamespace = 'public'::regnamespace
            and p.proname ~ '^(hostel|night|mess|laundry|outpass|guardian_visit|health_(staff|visit|actor|reader|student|resting)|student_health|warden|student_hostel|student_mess|fee_line|report_night|my_warden|my_hostels)'
            and has_function_privilege('authenticated', p.oid, 'EXECUTE')
            and p.proname not in ('hostel_readable', 'my_warden_hostels', 'my_hostels', 'list_hostels', 'hostel_rooms_list',
              'hostel_beds_list', 'hostel_occupancy', 'student_hostel_detail', 'night_readable', 'night_roll_sheet',
              'night_roll_calls', 'night_absent_list', 'night_summary', 'report_night_attendance', 'mess_students',
              'student_mess_detail', 'mess_menu_get', 'laundry_list', 'laundry_student_options', 'outpass_list',
              'outpass_get', 'guardian_visit_list', 'health_staff_list', 'health_visit_list', 'health_student_options',
              'student_health'));
  perform pg_temp.ok('authenticated may call only the Phase 6 reads (no write, no internal helper)', v_t is null, v_t);
  perform pg_temp.ok('the list_mess_plans and student_health reads are open to authenticated only',
    has_function_privilege('authenticated', 'public.list_mess_plans(text, boolean, integer, integer)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.student_health(uuid)', 'EXECUTE'));
  v_t := (select string_agg(c.relname, ', ' order by 1) from pg_class c
          where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
            and c.relname in ('hostels', 'hostel_rooms', 'hostel_beds', 'hostel_wardens', 'student_hostel', 'hostel_night_attendance',
              'mess_plans', 'student_mess', 'mess_menu', 'laundry_logs', 'outpasses', 'guardian_visits', 'health_staff', 'health_visits')
            and (not c.relrowsecurity
                 or not exists (select 1 from information_schema.columns k where k.table_schema = 'public'
                                and k.table_name = c.relname and k.column_name = 'school_id')
                 or exists (select 1 from information_schema.role_table_grants g where g.table_schema = 'public'
                            and g.table_name = c.relname and (g.grantee = 'anon'
                              or (g.grantee = 'authenticated' and g.privilege_type <> 'SELECT')))));
  perform pg_temp.ok('all 14 Phase 6 tables: RLS on, school_id, no anon grant, select-only for authenticated', v_t is null, v_t);
  perform pg_temp.ok('health tables: no grant at all for app users (every read is logged)',
    not exists (select 1 from information_schema.role_table_grants where table_name in ('health_visits', 'health_staff')
                and grantee in ('authenticated', 'anon')));

  -- 5. Health data never reaches anyone outside the health list.
  v_t := concat_ws(' ',
    pg_temp.as_role('authenticated', t_w1, format('select public.night_roll_sheet(%L, %L)::text', v_ha, v_today)),
    pg_temp.as_role('authenticated', t_w1, 'select public.my_offline_pack()::text'),
    pg_temp.as_role('authenticated', t_w1, 'select public.hostel_occupancy()::text'),
    pg_temp.as_role('authenticated', t_w1, format('select public.student_hostel_detail(%L)::text', v_s2)),
    pg_temp.as_role('authenticated', t_w1, format('select public.outpass_list(%L, %L)::text', v_today, v_today)),
    pg_temp.as_role('authenticated', t_acct, 'select public.mess_students()::text'),
    pg_temp.as_role('authenticated', t_manager, format('select public.night_absent_list(%L)::text', v_today)));
  perform pg_temp.ok('warden, accountant and roll-call screens hold no medical text',
    v_t !~* '(stomach|ORS|peanut|allergy|blood_group|O\+)' and v_t like '%health_rest%', left(v_t, 300));
  perform pg_temp.ok('the warden learns only "resting in the health room" for the student',
    exists (select 1 from jsonb_array_elements(pg_temp.as_role('authenticated', t_w1, format('select public.night_roll_sheet(%L, %L)::text', v_ha, v_today))::jsonb -> 'rows') r
            where (r ->> 'student_id')::uuid = v_s2 and (r ->> 'health_rest')::boolean));
  perform pg_temp.ok('no audit row of this school holds medical or remark-free health text',
    not exists (select 1 from public.audit_logs where school_id = v_school
                and (coalesce(after::text, '') || coalesce(before::text, '')) ~* '(stomach|ORS|peanut|allergy)'));

  -- 6. Rehearsal: fees billed, roll call, leave / TC ends every boarding fee, books balanced.
  v_hostel_head := (select id from public.fee_heads where school_id = v_school and category = 'hostel');
  v_mess_head := (select id from public.fee_heads where school_id = v_school and category = 'mess');
  v_j := public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-p6-dues-1');
  perform pg_temp.ok('the dues run bills tuition, hostel and mess for the boarders this month',
    (select count(*) from public.dues where student_id = v_s1 and bs_month = v_bs.month and status <> 'void'
       and fee_head_id in (v_hostel_head, v_mess_head)) = 2
    and (select sum(amount_paisa) from public.dues where student_id = v_s1 and bs_month = v_bs.month and status <> 'void') = 1900000
    and (select sum(amount_paisa) from public.dues where student_id = v_g and bs_month = v_bs.month and status <> 'void') = 1200000, v_j::text);
  v_j := pg_temp.as_role('authenticated', t_w1, format('select public.night_roll_sheet(%L, %L)::text', v_ha, v_today))::jsonb;
  perform pg_temp.ok('tonight: Suman on outpass, Ravi resting in the health room (pre-fill data)',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_s1 and r -> 'outpass' <> 'null'::jsonb)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_s2 and (r ->> 'health_rest')::boolean));
  perform public.night_attendance_save(t_w1, v_ha, v_today, jsonb_build_array(
    jsonb_build_object('student_id', v_s1, 'status', 'on_leave', 'remark', 'Outpass: Fake family visit'),
    jsonb_build_object('student_id', v_s2, 'status', 'sick', 'remark', 'Health room')));
  v_j := pg_temp.as_role('authenticated', t_manager, 'select public.night_summary()::text')::jsonb;
  perform pg_temp.ok('dashboard tonight: both roll calls done, 1 absent (girls), 1 sick (boys)',
    (v_j ->> 'missing')::int = 0 and (v_j ->> 'absent')::int = 1 and (v_j ->> 'sick')::int = 1, v_j::text);
  perform public.student_deactivate(t_owner, v_s2, 'tc_issued', v_today, 'Fake TC', 'TC-P6-1');
  perform pg_temp.ok('TC: bed vacated, mess stopped, both fee lines end with the billed month',
    not exists (select 1 from public.student_hostel where student_id = v_s2 and status = 'active')
    and not exists (select 1 from public.student_mess where student_id = v_s2 and status = 'active')
    and (select bool_and(valid_to = v_bs.end_date) from public.student_fee_plan_lines
         where student_id = v_s2 and fee_head_id in (v_hostel_head, v_mess_head) and deleted_at is null)
    and (select count(*) from public.student_fee_plan_lines
         where student_id = v_s2 and fee_head_id in (v_hostel_head, v_mess_head) and deleted_at is null) = 2);
  -- In Chaitra next month is in next academic year. Make sure it exists first, in its own
  -- statement (the app creates it 15 days before year end): fee_plan_for() is stable and
  -- does not see a year created inside the same statement.
  v_next_year := public.academic_year_for(v_school, v_next.start_date);
  perform pg_temp.ok('next month: Suman still has hostel and mess on the plan; Ravi has neither',
    (select count(*) from public.fee_plan_for(v_s1, v_next_year, v_next.month)
       where fee_head_id in (v_hostel_head, v_mess_head)) = 2
    and (select count(*) from public.fee_plan_for(v_s2, v_next_year, v_next.month)
         where fee_head_id in (v_hostel_head, v_mess_head) and net_paisa > 0) = 0);
  perform public.outpass_step(t_w1, v_op, 'returned');
  v_j := pg_temp.as_role('authenticated', t_acct, 'select public.reconciliation()::text')::jsonb;
  perform pg_temp.ok('reconciliation() is OK after the boarding month', (v_j ->> 'ok')::boolean, v_j::text);
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
