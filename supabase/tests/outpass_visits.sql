-- T6.4 checks (D-136): outpass requested by the warden (or O/M), approved / rejected by the
-- Owner or Manager only, Out and Returned by the warden or O/M, cancel before Out; the state
-- machine; one open outpass per student; late return; the night sheet shows the outpass
-- (pre-fill, nothing written); guardian visits with the registered-guardian warning and
-- confirm, time out; lists (warden own hostel, O/M all; Accountant, plain Teacher, other
-- hostel warden, other school refused); RLS; grants. Own ids only ("Test School O6").
-- Pass = no error. Rolled back.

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
  return 'ok';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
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
  ('f9000000-0000-0000-0000-000000000001', 'owner@o6.test'),
  ('f9000000-0000-0000-0000-000000000002', 'manager@o6.test'),
  ('f9000000-0000-0000-0000-000000000003', 'acct@o6.test'),
  ('f9000000-0000-0000-0000-000000000004', 'teacher@o6.test'),
  ('f9000000-0000-0000-0000-000000000005', 'warden1@o6.test'),
  ('f9000000-0000-0000-0000-000000000006', 'warden2@o6.test'),
  ('f9000000-0000-0000-0000-000000000007', 'owner@q6.test');
insert into public.schools (id, name) values
  ('f9111111-0000-0000-0000-000000000000', 'Test School O6'),
  ('f9222222-0000-0000-0000-000000000000', 'Test School Q6');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f9000000-0000-0000-0000-000000000001', 'f9111111-0000-0000-0000-000000000000', 'O6 Owner', 'o6owner'),
  ('f9000000-0000-0000-0000-000000000002', 'f9111111-0000-0000-0000-000000000000', 'O6 Manager', 'o6manager'),
  ('f9000000-0000-0000-0000-000000000003', 'f9111111-0000-0000-0000-000000000000', 'O6 Acct', 'o6acct'),
  ('f9000000-0000-0000-0000-000000000004', 'f9111111-0000-0000-0000-000000000000', 'O6 Teacher', 'o6teacher'),
  ('f9000000-0000-0000-0000-000000000005', 'f9111111-0000-0000-0000-000000000000', 'O6 Warden One', 'o6warden1'),
  ('f9000000-0000-0000-0000-000000000006', 'f9111111-0000-0000-0000-000000000000', 'O6 Warden Two', 'o6warden2'),
  ('f9000000-0000-0000-0000-000000000007', 'f9222222-0000-0000-0000-000000000000', 'Q6 Owner', 'q6owner');
insert into public.user_roles (school_id, user_id, role) values
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000001', 'owner'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000002', 'manager'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000003', 'accountant'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000004', 'teacher'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000005', 'teacher'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000006', 'teacher'),
  ('f9222222-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000007', 'owner');

do $$
declare
  t_owner constant uuid := 'f9000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f9000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f9000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f9000000-0000-0000-0000-000000000004';
  t_w1 constant uuid := 'f9000000-0000-0000-0000-000000000005';
  t_w2 constant uuid := 'f9000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'f9000000-0000-0000-0000-000000000007';
  v_school constant uuid := 'f9111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_class uuid; v_h1 uuid; v_h2 uuid; v_r1 uuid; v_r2 uuid; v_bed uuid[]; v_bed2 uuid[];
  v_a uuid; v_b uuid; v_c uuid; v_g uuid;
  v_o1 uuid; v_o2 uuid; v_o3 uuid; v_o4 uuid; v_v1 uuid;
  v_j jsonb;
begin
  select b.bs_year, m.n::smallint as month into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"O6 Class 6","display_order":6}');
  v_a := public.student_save(t_owner, null, format('{"student_no":"O6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Out Anil","gender":"male"}', v_class)::jsonb,
    '[{"relation":"father","full_name":"Ram Father","phone":"9841000001","is_primary":true},{"relation":"mother","full_name":"Sita Mother","phone":"9841000002"}]');
  v_b := public.student_save(t_owner, null, format('{"student_no":"O6-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Out Bikash","gender":"male"}', v_class)::jsonb);
  v_c := public.student_save(t_owner, null, format('{"student_no":"O6-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Out Chandra","gender":"male"}', v_class)::jsonb);
  v_g := public.student_save(t_owner, null, format('{"student_no":"O6-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Out Gauri","gender":"female"}', v_class)::jsonb);
  v_h1 := public.hostel_save(t_owner, null, '{"name":"O6 Boys","hostel_type":"boys","monthly_fee_paisa":1}');
  v_h2 := public.hostel_save(t_owner, null, '{"name":"O6 Girls","hostel_type":"girls","monthly_fee_paisa":1}');
  v_r1 := public.hostel_room_save(t_owner, null, v_h1, '{"room_no":"B1","capacity":3}');
  v_r2 := public.hostel_room_save(t_owner, null, v_h2, '{"room_no":"G1","capacity":1}');
  select array_agg(id order by bed_no) into v_bed from public.hostel_beds where room_id = v_r1;
  select array_agg(id order by bed_no) into v_bed2 from public.hostel_beds where room_id = v_r2;
  perform public.hostel_allocate(t_owner, v_a, v_bed[1], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_b, v_bed[2], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_c, v_bed[3], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_g, v_bed2[1], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_warden_add(t_owner, v_h1, null, t_w1);
  perform public.hostel_warden_add(t_owner, v_h2, null, t_w2);

  -- 1. Request: warden own hostel, O/M any; others refused; checks.
  v_o1 := public.outpass_request(t_w1, v_h1, v_a, v_today, v_today + 3, 'Sister''s wedding', 'Ram Father', '9841000001');
  perform pg_temp.ok('warden 1 requests for own hostel; audited',
    (select status = 'requested' and requested_by = t_w1 from public.outpasses where id = v_o1)
    and exists (select 1 from public.audit_logs where table_name = 'outpasses' and record_id = v_o1::text and action = 'request'));
  perform pg_temp.ok('warden 2, accountant, plain teacher cannot request for the boys hostel',
    pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_w2, v_h1, v_b, v_today, v_today + 1)) = '42501'
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_acct, v_h1, v_b, v_today, v_today + 1)) = '42501'
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_teacher, v_h1, v_b, v_today, v_today + 1)) = '42501');
  perform pg_temp.ok('another school: not found',
    pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_other, v_h1, v_b, v_today, v_today + 1)) = 'P0002');
  perform pg_temp.ok('a second open outpass for the same student refused',
    pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Again'')', t_owner, v_h1, v_a, v_today + 5, v_today + 6)) = 'P0001:OPEN_OUTPASS');
  perform pg_temp.ok('bad dates, short reason, student of another hostel refused',
    pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_w1, v_h1, v_b, v_today - 1, v_today + 1)) = '22023'
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_w1, v_h1, v_b, v_today + 2, v_today + 1)) = '22023'
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Hi'')', t_w1, v_h1, v_b, v_today, v_today + 1)) = '22023'
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Home visit'')', t_w1, v_h1, v_g, v_today, v_today + 1)) = '22023');

  -- 2. Decide: Owner / Manager only; reject needs a reason; the state machine.
  perform pg_temp.ok('the warden cannot approve (42501); Out before approval refused',
    pg_temp.state_of(format('select public.outpass_step(%L, %L, ''approve'')', t_w1, v_o1)) = '42501'
    and pg_temp.state_of(format('select public.outpass_step(%L, %L, ''out'')', t_w1, v_o1)) = 'P0001:STEP_NOT_ALLOWED');
  perform pg_temp.ok('the accountant cannot approve',
    pg_temp.state_of(format('select public.outpass_step(%L, %L, ''approve'')', t_acct, v_o1)) = '42501');
  v_j := public.outpass_step(t_manager, v_o1, 'approve', 'OK, back by Friday');
  perform pg_temp.ok('manager approves', v_j ->> 'status' = 'approved'
    and (select decided_by = t_manager and decision_note = 'OK, back by Friday' from public.outpasses where id = v_o1));
  perform pg_temp.ok('approving twice refused', pg_temp.state_of(format('select public.outpass_step(%L, %L, ''approve'')', t_owner, v_o1)) = 'P0001:STEP_NOT_ALLOWED');
  v_o2 := public.outpass_request(t_w1, v_h1, v_b, v_today, v_today + 1, 'Dentist in town');
  perform pg_temp.ok('reject needs a reason',
    pg_temp.state_of(format('select public.outpass_step(%L, %L, ''reject'')', t_owner, v_o2)) = '22023');
  perform public.outpass_step(t_owner, v_o2, 'reject', 'Exams this week');
  perform pg_temp.ok('rejected: final, and a new request is allowed again',
    (select status = 'rejected' from public.outpasses where id = v_o2)
    and pg_temp.state_of(format('select public.outpass_step(%L, %L, ''out'')', t_w1, v_o2)) = 'P0001:STEP_NOT_ALLOWED'
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Dentist again'')', t_w1, v_h1, v_b, v_today, v_today + 1)) = 'ok');
  v_o3 := (select id from public.outpasses where student_id = v_b and status = 'requested');
  perform pg_temp.ok('cancel needs a reason; the warden cancels a requested one',
    pg_temp.state_of(format('select public.outpass_step(%L, %L, ''cancel'')', t_w1, v_o3)) = '22023'
    and pg_temp.state_of(format('select public.outpass_step(%L, %L, ''cancel'', ''Not needed'')', t_w1, v_o3)) = 'ok');

  -- 3. Out and Returned; night sheet pre-fill; late flag.
  perform pg_temp.ok('warden 2 cannot mark the boys outpass Out',
    pg_temp.state_of(format('select public.outpass_step(%L, %L, ''out'')', t_w2, v_o1)) = '42501');
  perform public.outpass_step(t_w1, v_o1, 'out');
  perform pg_temp.ok('marked Out; cancel after Out refused',
    (select status = 'out' and out_by = t_w1 and out_at is not null from public.outpasses where id = v_o1)
    and pg_temp.state_of(format('select public.outpass_step(%L, %L, ''cancel'', ''Too late'')', t_owner, v_o1)) = 'P0001:STEP_NOT_ALLOWED');
  v_j := pg_temp.as_user(t_w1, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today))::jsonb;
  perform pg_temp.ok('night sheet: the outpass shows on Anil''s row, others none; nothing written',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r
            where (r ->> 'student_id')::uuid = v_a and r -> 'outpass' ->> 'reason' = 'Sister''s wedding' and r ->> 'status' is null)
    and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r
            where (r ->> 'student_id')::uuid = v_b and r -> 'outpass' <> 'null'::jsonb)
    and not exists (select 1 from public.hostel_night_attendance where student_id = v_a), v_j::text);
  perform pg_temp.ok('the warden can then save On leave with the outpass remark',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_w1, v_h1, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_a, 'status', 'on_leave', 'remark', 'Outpass: Sister''s wedding')))) = 'ok');
  v_o4 := public.outpass_request(t_owner, v_h1, v_c, v_today, v_today, 'Family function');
  perform public.outpass_step(t_owner, v_o4, 'approve');
  perform public.outpass_step(t_owner, v_o4, 'out');
  -- Test only: move the trip into the past so the return is late.
  update public.outpasses set out_date = v_today - 4, return_date = v_today - 2, out_at = now() - interval '4 days' where id = v_o4;
  v_j := pg_temp.as_user(t_owner, format('select public.outpass_list(%L, %L, ''{"status":"overdue"}'')::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('overdue filter lists the student not back by the return date',
    (v_j ->> 'total')::int = 1 and (v_j -> 'rows' -> 0 ->> 'overdue')::boolean, v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today - 3))::jsonb;
  perform pg_temp.ok('an earlier night inside the trip also shows the outpass',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_c and r -> 'outpass' <> 'null'::jsonb));
  v_j := public.outpass_step(t_w1, v_o4, 'returned');
  perform pg_temp.ok('returned after the return date is flagged late',
    v_j ->> 'status' = 'returned' and (v_j ->> 'late')::boolean
    and (select returned_by = t_w1 and returned_on = v_today from public.outpasses where id = v_o4));
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today))::jsonb;
  perform pg_temp.ok('tonight (the return day) no longer shows that outpass',
    not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_c and r -> 'outpass' <> 'null'::jsonb), v_j::text);

  -- 4. Lists.
  v_j := pg_temp.as_user(t_manager, format('select public.outpass_list(%L, %L)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('manager list: open first, counts of the filter, can decide',
    (v_j ->> 'can_decide')::boolean and (v_j -> 'totals' ->> 'out')::int = 1 and (v_j -> 'totals' ->> 'late')::int = 1
    and v_j -> 'rows' -> 0 ->> 'status' = 'out', v_j::text);
  v_j := pg_temp.as_user(t_w2, format('select public.outpass_list(%L, %L)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('warden 2 list: nothing of the boys hostel, cannot decide',
    (v_j ->> 'total')::int = 0 and not (v_j ->> 'can_decide')::boolean, v_j::text);
  perform pg_temp.ok('accountant and plain teacher refused the lists and the slip',
    pg_temp.as_user(t_acct, format('select public.outpass_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.guardian_visit_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_acct, format('select public.outpass_get(%L)::text', v_o1)) = 'ERROR:42501');
  perform pg_temp.ok('slip: warden 1 reads it, warden 2 and another school get nothing',
    pg_temp.as_user(t_w1, format('select public.outpass_get(%L)::text', v_o1))::jsonb ->> 'full_name' = 'Out Anil'
    and pg_temp.as_user(t_w2, format('select public.outpass_get(%L)::text', v_o1)) is null
    and pg_temp.as_user(t_other, format('select public.outpass_get(%L)::text', v_o1)) is null);

  -- 5. Guardian visits.
  v_j := public.guardian_visit_add(t_w1, v_h1, v_a, 'Sita Mother', 'Mother', '+977 984-1000002', 'Brought clothes', now());
  perform pg_temp.ok('a saved guardian (by phone) is registered',
    (v_j ->> 'registered')::boolean
    and (select g.full_name = 'Sita Mother' from public.guardian_visits v join public.student_guardians g on g.id = v.guardian_id where v.id = (v_j ->> 'id')::uuid));
  v_v1 := (v_j ->> 'id')::uuid;
  perform pg_temp.ok('a saved guardian by name (no phone) is registered too',
    (public.guardian_visit_add(t_owner, v_h1, v_a, 'ram father', null, null, null, now()) ->> 'registered')::boolean);
  perform pg_temp.ok('an unknown visitor needs a confirm',
    pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''Hari Uncle'', ''Uncle'', ''9800000099'', ''Visit'', now())', t_w1, v_h1, v_b)) = 'P0001:UNREGISTERED_VISITOR');
  v_j := public.guardian_visit_add(t_w1, v_h1, v_b, 'Hari Uncle', 'Uncle', '9800000099', 'Visit', now(), true);
  perform pg_temp.ok('confirmed: logged as unregistered, audited',
    not (v_j ->> 'registered')::boolean
    and (select unregistered_confirmed and guardian_id is null from public.guardian_visits where id = (v_j ->> 'id')::uuid)
    and exists (select 1 from public.audit_logs where table_name = 'guardian_visits' and record_id = v_j ->> 'id'));
  perform pg_temp.ok('warden 2, accountant, teacher, other school cannot log a boys visit',
    pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''X'', null, null, null, now(), true)', t_w2, v_h1, v_b)) = '42501'
    and pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''X'', null, null, null, now(), true)', t_acct, v_h1, v_b)) = '42501'
    and pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''X'', null, null, null, now(), true)', t_teacher, v_h1, v_b)) = '42501'
    and pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''X'', null, null, null, now(), true)', t_other, v_h1, v_b)) = 'P0002');
  perform pg_temp.ok('a future time in, a student of another hostel refused',
    pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''X'', null, null, null, now() + interval ''1 hour'', true)', t_w1, v_h1, v_b)) = '22023'
    and pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''X'', null, null, null, now(), true)', t_w1, v_h1, v_g)) = '22023');
  perform public.guardian_visit_close(t_w1, v_v1);
  perform pg_temp.ok('time out saved; closing twice refused',
    (select time_out is not null and closed_by = t_w1 from public.guardian_visits where id = v_v1)
    and pg_temp.state_of(format('select public.guardian_visit_close(%L, %L)', t_w1, v_v1)) = 'P0001:STEP_NOT_ALLOWED');
  v_j := pg_temp.as_user(t_w1, format('select public.guardian_visit_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('visit list: 3 today, 2 still inside, 1 unregistered',
    (v_j ->> 'total')::int = 3 and (v_j -> 'totals' ->> 'inside')::int = 2 and (v_j -> 'totals' ->> 'unregistered')::int = 1, v_j::text);
  perform pg_temp.ok('warden 2 visit list: none of the boys visits',
    (pg_temp.as_user(t_w2, format('select public.guardian_visit_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0);

  -- 6. RLS and grants.
  perform pg_temp.ok('RLS: warden 1 own rows only; accountant, teacher none; no direct writes',
    pg_temp.as_user(t_w1, format('select count(*)::text from public.outpasses where hostel_id <> %L', v_h1)) = '0'
    and pg_temp.as_user(t_w1, 'select count(*)::text from public.guardian_visits')::int = 3
    and pg_temp.as_user(t_acct, 'select count(*)::text from public.outpasses') = '0'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.guardian_visits') = '0'
    and pg_temp.as_user(t_owner, format('update public.outpasses set status = ''approved'' where id = %L returning id::text', v_o1)) = 'ERROR:42501');
  perform pg_temp.ok('grants: writes service role only, reads authenticated, helpers closed',
    not has_function_privilege('authenticated', 'public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text, boolean)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.outpass_step(uuid, uuid, text, text, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text, uuid)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.outpass_list(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.guardian_visit_list(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.hostel_actor_check(uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.outpass_on_night(uuid, date)', 'EXECUTE'));
  perform pg_temp.ok('tables: RLS on, school_id, select-only for authenticated, nothing for anon',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relname in ('outpasses', 'guardian_visits') and c.relnamespace = 'public'::regnamespace)
    and not exists (select 1 from information_schema.role_table_grants where table_name in ('outpasses', 'guardian_visits')
         and ((grantee = 'authenticated' and privilege_type <> 'SELECT') or grantee = 'anon')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
