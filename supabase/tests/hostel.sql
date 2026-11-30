-- T6.1 checks (D-133): hostels, rooms, beds and wardens; who writes (Owner, Manager) and who
-- reads (office all, a warden only their own hostel, Teacher nothing, another school
-- nothing); allocation with the one-student-per-bed rule (also against a race), gender
-- warning with confirm, capacity warning; the fee plan line on the Hostel head and the next
-- dues run; move (new fee from the first unbilled month), vacate, leave / TC; archive and
-- delete; get_me isWarden; grants. Own ids only ("Test School H6"). Pass = no error.
-- Rolled back.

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

-- A service-role call made as postgres: 'ok' or 'SQLSTATE[:CODE]'.
create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

-- A read as a signed-in user; ERROR:<state> when refused.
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
  ('f6000000-0000-0000-0000-000000000001', 'owner@h6.test'),
  ('f6000000-0000-0000-0000-000000000002', 'manager@h6.test'),
  ('f6000000-0000-0000-0000-000000000003', 'acct@h6.test'),
  ('f6000000-0000-0000-0000-000000000004', 'teacher@h6.test'),
  ('f6000000-0000-0000-0000-000000000005', 'warden1@h6.test'),
  ('f6000000-0000-0000-0000-000000000006', 'warden2@h6.test'),
  ('f6000000-0000-0000-0000-000000000007', 'owner@x6.test');
insert into public.schools (id, name) values
  ('f6111111-0000-0000-0000-000000000000', 'Test School H6'),
  ('f6222222-0000-0000-0000-000000000000', 'Test School X6');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on) values
  ('f6333333-0000-0000-0000-000000000001', 'f6111111-0000-0000-0000-000000000000', 'H6-W1', 'Warden One', 'permanent', 'Teacher', '2020-01-01'),
  ('f6333333-0000-0000-0000-000000000002', 'f6111111-0000-0000-0000-000000000000', 'H6-W3', 'Warden Nologin', 'permanent', 'Helper', '2020-01-01');
insert into public.profiles (user_id, school_id, full_name, username, employee_id) values
  ('f6000000-0000-0000-0000-000000000001', 'f6111111-0000-0000-0000-000000000000', 'H6 Owner', 'h6owner', null),
  ('f6000000-0000-0000-0000-000000000002', 'f6111111-0000-0000-0000-000000000000', 'H6 Manager', 'h6manager', null),
  ('f6000000-0000-0000-0000-000000000003', 'f6111111-0000-0000-0000-000000000000', 'H6 Acct', 'h6acct', null),
  ('f6000000-0000-0000-0000-000000000004', 'f6111111-0000-0000-0000-000000000000', 'H6 Teacher', 'h6teacher', null),
  ('f6000000-0000-0000-0000-000000000005', 'f6111111-0000-0000-0000-000000000000', 'H6 Warden One', 'h6warden1', 'f6333333-0000-0000-0000-000000000001'),
  ('f6000000-0000-0000-0000-000000000006', 'f6111111-0000-0000-0000-000000000000', 'H6 Warden Two', 'h6warden2', null),
  ('f6000000-0000-0000-0000-000000000007', 'f6222222-0000-0000-0000-000000000000', 'X6 Owner', 'x6owner', null);
insert into public.user_roles (school_id, user_id, role) values
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000001', 'owner'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000002', 'manager'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000003', 'accountant'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000004', 'teacher'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000005', 'teacher'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000006', 'teacher'),
  ('f6222222-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000007', 'owner');

do $$
declare
  t_owner constant uuid := 'f6000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f6000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f6000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f6000000-0000-0000-0000-000000000004';
  t_w1 constant uuid := 'f6000000-0000-0000-0000-000000000005';
  t_w2 constant uuid := 'f6000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'f6000000-0000-0000-0000-000000000007';
  e_w1 constant uuid := 'f6333333-0000-0000-0000-000000000001';
  e_nologin constant uuid := 'f6333333-0000-0000-0000-000000000002';
  v_school constant uuid := 'f6111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_next record;
  v_year uuid; v_class uuid; v_tuition uuid; v_head uuid;
  v_boy1 uuid; v_boy2 uuid; v_boy3 uuid; v_girl uuid; v_boy4 uuid; v_left uuid; v_tc uuid;
  v_h1 uuid; v_h2 uuid; v_hx uuid; v_unused uuid;
  v_r101 uuid; v_r102 uuid; v_r201 uuid; v_rg uuid; v_rx uuid;
  v_bed1 uuid; v_bed2 uuid; v_bed3 uuid; v_bed4 uuid; v_bedx uuid; v_extra uuid; v_g1 uuid;
  v_j jsonb; v_t text; v_line uuid; v_n int; v_w uuid;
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
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"H6 Class 8","display_order":8}');
  v_boy1 := public.student_save(t_owner, null, format('{"student_no":"H6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Boy One","gender":"male"}', v_class)::jsonb);
  v_boy2 := public.student_save(t_owner, null, format('{"student_no":"H6-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Boy Two","gender":"male"}', v_class)::jsonb);
  v_boy3 := public.student_save(t_owner, null, format('{"student_no":"H6-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Boy Three","gender":"male"}', v_class)::jsonb);
  v_boy4 := public.student_save(t_owner, null, format('{"student_no":"H6-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Boy Four","gender":"male"}', v_class)::jsonb);
  v_girl := public.student_save(t_owner, null, format('{"student_no":"H6-5","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Girl Five","gender":"female"}', v_class)::jsonb);
  v_left := public.student_save(t_owner, null, format('{"student_no":"H6-6","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Leaver Six","gender":"male"}', v_class)::jsonb);
  v_tc := public.student_save(t_owner, null, format('{"student_no":"H6-7","joined_on":"2025-04-14","class_id":"%s","full_name":"Bed Tc Seven","gender":"male"}', v_class)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));

  -- 1. Masters: Owner and Manager write; Accountant, Teacher (also a warden) refused.
  v_h1 := public.hostel_save(t_manager, null, '{"name":"Everest Block","hostel_type":"boys","monthly_fee_paisa":800000}');
  v_h2 := public.hostel_save(t_owner, null, '{"name":"Annapurna Block","hostel_type":"girls","monthly_fee_paisa":750000}');
  v_unused := public.hostel_save(t_owner, null, '{"name":"Never Used Block","hostel_type":"mixed","monthly_fee_paisa":0}');
  v_hx := public.hostel_save(t_other, null, '{"name":"Other School Block","hostel_type":"mixed","monthly_fee_paisa":100}');
  perform pg_temp.ok('accountant cannot save a hostel',
    pg_temp.state_of(format('select public.hostel_save(%L, null, ''{"name":"A","hostel_type":"boys","monthly_fee_paisa":1}'')', t_acct)) = '42501');
  perform pg_temp.ok('teacher cannot save a hostel',
    pg_temp.state_of(format('select public.hostel_save(%L, null, ''{"name":"B","hostel_type":"boys","monthly_fee_paisa":1}'')', t_teacher)) = '42501');
  perform pg_temp.ok('bad type and missing fee refused',
    pg_temp.state_of(format('select public.hostel_save(%L, null, ''{"name":"C","hostel_type":"co-ed","monthly_fee_paisa":1}'')', t_owner)) = '22023'
    and pg_temp.state_of(format('select public.hostel_save(%L, null, ''{"name":"D","hostel_type":"boys"}'')', t_owner)) = '22023');
  perform pg_temp.ok('duplicate hostel name refused',
    pg_temp.state_of(format('select public.hostel_save(%L, null, ''{"name":" everest block ","hostel_type":"boys","monthly_fee_paisa":1}'')', t_owner)) = '23505');
  v_r101 := public.hostel_room_save(t_manager, null, v_h1, '{"room_no":"101","floor":1,"capacity":2}');
  v_r102 := public.hostel_room_save(t_manager, null, v_h1, '{"room_no":"102","floor":1,"capacity":1,"room_type":"Single","fee_paisa":950000}');
  v_r201 := public.hostel_room_save(t_owner, null, v_h1, '{"room_no":"201","floor":2,"capacity":3}');
  v_rg := public.hostel_room_save(t_owner, null, v_h2, '{"room_no":"G1","floor":0,"capacity":2}');
  perform pg_temp.ok('a new room gets one bed per place, numbered 1..n',
    (select count(*) = 2 and min(bed_no) = '1' and max(bed_no) = '2' from public.hostel_beds where room_id = v_r101)
    and (select count(*) from public.hostel_beds where room_id = v_r201) = 3);
  perform public.hostel_room_save(t_owner, v_r201, null, '{"capacity":4}');
  perform pg_temp.ok('raising the capacity adds the missing bed',
    (select count(*) from public.hostel_beds where room_id = v_r201) = 4);
  perform pg_temp.ok('duplicate room number refused, bad capacity refused',
    pg_temp.state_of(format('select public.hostel_room_save(%L, null, %L, ''{"room_no":"101","capacity":1}'')', t_owner, v_h1)) = '23505'
    and pg_temp.state_of(format('select public.hostel_room_save(%L, null, %L, ''{"room_no":"999","capacity":0}'')', t_owner, v_h1)) = '22023');
  perform pg_temp.ok('another school cannot add a room here',
    pg_temp.state_of(format('select public.hostel_room_save(%L, null, %L, ''{"room_no":"X","capacity":1}'')', t_other, v_h1)) = 'P0002');
  perform pg_temp.ok('accountant cannot add a room or bed',
    pg_temp.state_of(format('select public.hostel_room_save(%L, null, %L, ''{"room_no":"Y","capacity":1}'')', t_acct, v_h1)) = '42501'
    and pg_temp.state_of(format('select public.hostel_bed_add(%L, %L, null)', t_acct, v_r101)) = '42501');
  v_extra := public.hostel_bed_add(t_manager, v_r102, null);
  perform pg_temp.ok('an extra bed over the capacity is allowed and numbered next',
    (select bed_no from public.hostel_beds where id = v_extra) = '2');
  perform pg_temp.ok('saves are audited',
    (select count(*) from public.audit_logs where table_name = 'hostels' and record_id = v_h1::text) = 1
    and (select count(*) from public.audit_logs where table_name = 'hostel_rooms' and record_id = v_r201::text) = 2);
  select id into v_bed1 from public.hostel_beds where room_id = v_r101 and bed_no = '1';
  select id into v_bed2 from public.hostel_beds where room_id = v_r101 and bed_no = '2';
  select id into v_bed3 from public.hostel_beds where room_id = v_r102 and bed_no = '1';
  select id into v_bed4 from public.hostel_beds where room_id = v_r201 and bed_no = '1';
  select id into v_g1 from public.hostel_beds where room_id = v_rg and bed_no = '1';
  v_rx := public.hostel_room_save(t_other, null, v_hx, '{"room_no":"X1","capacity":1}');
  select id into v_bedx from public.hostel_beds where room_id = v_rx;

  -- 2. Wardens: Owner / Manager assign an employee (login through the employee) or a user.
  v_j := public.hostel_warden_add(t_manager, v_h1, e_w1, null);
  perform pg_temp.ok('employee warden added, has a login', (v_j ->> 'has_login')::boolean);
  perform public.hostel_warden_add(t_owner, v_h2, null, t_w2);
  perform pg_temp.ok('an employee without a login can be a warden (has_login false)',
    not (public.hostel_warden_add(t_owner, v_h2, e_nologin, null) ->> 'has_login')::boolean);
  perform pg_temp.ok('the same warden twice refused; accountant / teacher cannot assign',
    pg_temp.state_of(format('select public.hostel_warden_add(%L, %L, %L, null)', t_owner, v_h1, e_w1)) = '23505'
    and pg_temp.state_of(format('select public.hostel_warden_add(%L, %L, null, %L)', t_acct, v_h1, t_teacher)) = '42501'
    and pg_temp.state_of(format('select public.hostel_warden_add(%L, %L, null, %L)', t_w1, v_h1, t_teacher)) = '42501');
  perform pg_temp.ok('another school cannot make a warden of this hostel',
    pg_temp.state_of(format('select public.hostel_warden_add(%L, %L, null, %L)', t_other, v_h1, t_other)) = 'P0002');
  perform pg_temp.ok('get_me says warden for the wardens only',
    (pg_temp.as_user(t_w1, 'select public.get_me()::text')::jsonb ->> 'isWarden')::boolean
    and (pg_temp.as_user(t_w2, 'select public.get_me()::text')::jsonb ->> 'isWarden')::boolean
    and not (pg_temp.as_user(t_teacher, 'select public.get_me()::text')::jsonb ->> 'isWarden')::boolean
    and not (pg_temp.as_user(t_owner, 'select public.get_me()::text')::jsonb ->> 'isWarden')::boolean);

  -- 3. Allocation: Owner / Manager only; a bed holds one active student.
  perform pg_temp.ok('warden, accountant, teacher cannot allocate',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_w1, v_boy1, v_bed1, v_today, v_bs.bs_year, v_bs.month)) = '42501'
    and pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_acct, v_boy1, v_bed1, v_today, v_bs.bs_year, v_bs.month)) = '42501'
    and pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_teacher, v_boy1, v_bed1, v_today, v_bs.bs_year, v_bs.month)) = '42501');
  perform pg_temp.ok('another school cannot allocate to this bed / student',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_other, v_boy1, v_bedx, v_today, v_bs.bs_year, v_bs.month)) = 'P0002');
  v_j := public.hostel_allocate(t_manager, v_boy1, v_bed1, v_bs.start_date, v_bs.bs_year::smallint, v_bs.month);
  v_head := (select fee_head_id from public.student_fee_plan_lines where id =
             (select plan_line_id from public.student_hostel where student_id = v_boy1 and status = 'active'));
  perform pg_temp.ok('a Hostel Fee head was made (category hostel)',
    (select name = 'Hostel Fee' and category = 'hostel' from public.fee_heads where id = v_head));
  perform pg_temp.ok('allocation writes the fee line: hostel fee from the start month',
    (select amount_paisa = 800000 and bs_month is null and valid_from = v_bs.start_date and valid_to is null
       and reason like 'Hostel: Everest Block · Room 101 · Bed 1'
     from public.student_fee_plan_lines where student_id = v_boy1 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('student becomes a hostel student', (select residence_type = 'hostel' from public.students where id = v_boy1));
  perform pg_temp.ok('fee plan this month = tuition + hostel',
    (select count(*) = 2 and sum(amount_paisa) = 1300000 from public.fee_plan_for(v_boy1, v_year, v_bs.month)));
  perform pg_temp.ok('allocation answer: room students and capacity, no warning',
    (v_j ->> 'room_students')::int = 1 and (v_j ->> 'capacity')::int = 2 and not (v_j ->> 'over_capacity')::boolean);
  perform pg_temp.ok('the same bed again is "unchanged"',
    (public.hostel_allocate(t_owner, v_boy1, v_bed1, v_bs.start_date, v_bs.bs_year::smallint, v_bs.month) ->> 'unchanged')::boolean);
  perform pg_temp.ok('a taken bed is refused (BED_TAKEN)',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_owner, v_boy2, v_bed1, v_today, v_bs.bs_year, v_bs.month)) = 'P0001:BED_TAKEN');
  -- The race: two transactions that both passed the check; the partial unique index stops the second.
  perform pg_temp.ok('DB constraint: a second active row on one bed fails (race-safe)',
    pg_temp.state_of(format('insert into public.student_hostel (school_id, student_id, hostel_id, room_id, bed_id, start_date, fee_from_bs_year, fee_from_bs_month, fee_paisa) values (%L, %L, %L, %L, %L, %L, 2083, 1, 0)',
      v_school, v_boy2, v_h1, v_r101, v_bed1, v_today)) = '23505');
  perform pg_temp.ok('DB constraint: a second active bed for one student fails',
    pg_temp.state_of(format('insert into public.student_hostel (school_id, student_id, hostel_id, room_id, bed_id, start_date, fee_from_bs_year, fee_from_bs_month, fee_paisa) values (%L, %L, %L, %L, %L, %L, 2083, 1, 0)',
      v_school, v_boy1, v_h1, v_r101, v_bed2, v_today)) = '23505');
  perform pg_temp.ok('gender mismatch needs a confirm',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_owner, v_girl, v_bed2, v_today, v_bs.bs_year, v_bs.month)) = 'P0001:GENDER_MISMATCH'
    and not exists (select 1 from public.student_hostel where student_id = v_girl));
  v_j := public.hostel_allocate(t_owner, v_girl, v_bed2, v_today, v_bs.bs_year::smallint, v_bs.month, true);
  perform pg_temp.ok('confirmed: allocated with the warning in the answer and the audit',
    (v_j ->> 'gender_warning')::boolean
    and exists (select 1 from public.audit_logs where table_name = 'student_hostel' and record_id = v_girl::text
                and action = 'allocate' and (after ->> 'gender_confirmed')::boolean));
  v_j := public.hostel_allocate(t_owner, v_boy2, v_bed3, v_today, v_next.bs_year::smallint, v_next.month);
  perform pg_temp.ok('room override fee used; fee from next month',
    (v_j ->> 'fee_paisa')::bigint = 950000
    and (select amount_paisa = 950000 and valid_from = v_next.start_date from public.student_fee_plan_lines
         where student_id = v_boy2 and fee_head_id = v_head and deleted_at is null));
  v_j := public.hostel_allocate(t_owner, v_boy3, v_extra, v_today, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('extra bed over the capacity: allowed, over_capacity warning',
    (v_j ->> 'over_capacity')::boolean and (v_j ->> 'room_students')::int = 2 and (v_j ->> 'capacity')::int = 1);

  -- 4. Fee: the dues run bills the hostel line; a move with another fee changes it from the
  -- first unbilled month and never touches the posted due.
  v_j := public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-h6-dues-1');
  perform pg_temp.ok('dues run bills the hostel fee this month',
    (select amount_paisa = 800000 from public.dues where student_id = v_boy1 and fee_head_id = v_head
       and bs_month = v_bs.month and status <> 'void'), v_j::text);
  perform pg_temp.ok('a fee starting next month is not billed this month',
    not exists (select 1 from public.dues where student_id = v_boy2 and fee_head_id = v_head and status <> 'void'));
  v_j := public.hostel_allocate(t_manager, v_boy1, v_bed4, v_today, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('move: history kept, old stay ended the day before',
    (v_j ->> 'moved')::boolean
    and (select status = 'ended' and end_reason = 'moved' and end_date = v_today - 1 from public.student_hostel
         where student_id = v_boy1 and bed_id = v_bed1)
    and (select count(*) from public.student_hostel where student_id = v_boy1) = 2);
  perform pg_temp.ok('move to the same fee: one line runs on, reason updated',
    not (v_j ->> 'fee_moved')::boolean
    and (select count(*) = 1 and min(valid_from) = v_bs.start_date and min(reason) like '%Room 201%'
         from public.student_fee_plan_lines where student_id = v_boy1 and fee_head_id = v_head and deleted_at is null));
  -- Change the room's fee, then move within: the new fee starts after the billed month.
  perform public.hostel_room_save(t_owner, v_r101, null, '{"fee_paisa":1000000}');
  v_j := public.hostel_allocate(t_manager, v_boy1, v_bed1, v_today, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('move to another fee: new amount from the first unbilled month (next month)',
    (v_j ->> 'fee_moved')::boolean and (v_j ->> 'fee_from_bs_month')::int = v_next.month
    and (select amount_paisa = 1000000 and valid_from = v_next.start_date from public.student_fee_plan_lines
         where student_id = v_boy1 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('the posted due of this month is unchanged',
    (select amount_paisa = 800000 from public.dues where student_id = v_boy1 and fee_head_id = v_head
       and bs_month = v_bs.month and status <> 'void'));
  perform pg_temp.ok('the bed freed by the move can be taken again',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_owner, v_boy4, v_bed4, v_today, v_bs.bs_year, v_bs.month)) = 'ok');

  -- 5. Vacate: through the vacate month (never less than billed); never billed → line removed.
  perform pg_temp.ok('warden / accountant cannot vacate',
    pg_temp.state_of(format('select public.hostel_vacate(%L, %L, %L)', t_w1, v_boy4, v_today)) = '42501'
    and pg_temp.state_of(format('select public.hostel_vacate(%L, %L, %L)', t_acct, v_boy4, v_today)) = '42501');
  v_j := public.hostel_vacate(t_manager, v_boy4, v_today);
  perform pg_temp.ok('vacate this month: the line bills this month and ends there; day scholar again',
    (select valid_to = v_bs.end_date from public.student_fee_plan_lines
     where student_id = v_boy4 and fee_head_id = v_head and deleted_at is null)
    and (select residence_type = 'day_scholar' from public.students where id = v_boy4)
    and (select status = 'ended' and end_reason = 'vacated' and end_date = v_today from public.student_hostel where student_id = v_boy4));
  v_j := public.hostel_vacate(t_owner, v_boy2, v_today);
  perform pg_temp.ok('vacate before the fee start, never billed: the line is removed',
    (v_j ->> 'fee_line_removed')::boolean
    and not exists (select 1 from public.student_fee_plan_lines where student_id = v_boy2 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('vacate twice: not found',
    pg_temp.state_of(format('select public.hostel_vacate(%L, %L, %L)', t_owner, v_boy2, v_today)) = 'P0002');
  perform pg_temp.ok('vacate is audited',
    exists (select 1 from public.audit_logs where table_name = 'student_hostel' and record_id = v_boy4::text and action = 'vacate'));
end;
$$;

-- Part 2: leave / TC, reads, archive, grants (ids looked up again).
do $$
declare
  t_owner constant uuid := 'f6000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f6000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f6000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f6000000-0000-0000-0000-000000000004';
  t_w1 constant uuid := 'f6000000-0000-0000-0000-000000000005';
  t_w2 constant uuid := 'f6000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'f6000000-0000-0000-0000-000000000007';
  v_school constant uuid := 'f6111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_h1 uuid := (select id from public.hostels where name = 'Everest Block' and school_id = v_school);
  v_h2 uuid := (select id from public.hostels where name = 'Annapurna Block' and school_id = v_school);
  v_unused uuid := (select id from public.hostels where name = 'Never Used Block' and school_id = v_school);
  v_r201 uuid; v_rg uuid; v_bedl uuid; v_bedt uuid; v_bedg uuid; v_free uuid;
  v_left uuid := (select id from public.students where student_no = 'H6-6' and school_id = v_school);
  v_tc uuid := (select id from public.students where student_no = 'H6-7' and school_id = v_school);
  v_girl uuid := (select id from public.students where student_no = 'H6-5' and school_id = v_school);
  v_head uuid := (select id from public.fee_heads where school_id = v_school and category = 'hostel');
  v_class uuid := (select id from public.classes where school_id = v_school and name = 'H6 Class 8');
  v_j jsonb; v_t text; v_n int;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  perform pg_temp.ok('part 1 ran (three hostels, girl allocated)',
    v_h1 is not null and v_h2 is not null and exists (select 1 from public.student_hostel where student_id = v_girl and status = 'active'));
  select id into v_r201 from public.hostel_rooms where hostel_id = v_h1 and room_no = '201';
  select id into v_rg from public.hostel_rooms where hostel_id = v_h2 and room_no = 'G1';
  select id into v_bedl from public.hostel_beds where room_id = v_r201 and bed_no = '2';
  select id into v_bedt from public.hostel_beds where room_id = v_r201 and bed_no = '3';
  select id into v_bedg from public.hostel_beds where room_id = v_rg and bed_no = '1';

  -- 6. Leave / TC (trigger on students).
  perform public.hostel_allocate(t_owner, v_left, v_bedl, v_today, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_tc, v_bedt, v_today, v_bs.bs_year::smallint, v_bs.month);
  perform public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-h6-dues-2');
  perform public.student_deactivate(t_manager, v_left, 'left', v_today, 'Moved city');
  perform pg_temp.ok('left: vacated on the status date, fee ends after the last billed month',
    (select status = 'ended' and end_reason = 'left' and end_date = v_today from public.student_hostel where student_id = v_left)
    and (select valid_to = v_bs.end_date from public.student_fee_plan_lines
         where student_id = v_left and fee_head_id = v_head and deleted_at is null)
    and exists (select 1 from public.audit_logs where table_name = 'student_hostel' and record_id = v_left::text
                and action = 'vacate_on_leave' and user_id = t_manager));
  perform public.student_deactivate(t_owner, v_tc, 'tc_issued', v_today, 'TC', 'TC-H6-1');
  perform pg_temp.ok('TC: vacated too, bed free',
    not exists (select 1 from public.student_hostel where bed_id = v_bedt and status = 'active'));
  perform public.student_readmit(t_owner, v_left, v_today, v_class, null, null::smallint, 'Came back');
  perform pg_temp.ok('re-admission does not give the bed back',
    not exists (select 1 from public.student_hostel where student_id = v_left and status = 'active'));
  perform pg_temp.ok('an inactive student cannot be allocated',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint)', t_owner, v_tc, v_bedt, v_today, v_bs.bs_year, v_bs.month)) = '22023');

  -- 7. Reads: office sees all (fee for office), a warden only their own hostel (no fee),
  -- Teacher nothing, another school nothing.
  v_j := pg_temp.as_user(t_acct, 'select public.list_hostels()::text')::jsonb;
  perform pg_temp.ok('accountant lists every hostel with fees',
    (v_j ->> 'total')::int = 3 and (v_j -> 'rows' -> 0 ->> 'monthly_fee_paisa') is not null, v_j::text);
  v_j := pg_temp.as_user(t_w1, 'select public.list_hostels()::text')::jsonb;
  perform pg_temp.ok('warden 1 lists only Everest Block, no fee, no warden names',
    (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'name' = 'Everest Block'
    and (v_j -> 'rows' -> 0 ->> 'monthly_fee_paisa') is null and (v_j -> 'rows' -> 0 -> 'wardens') = '[]'::jsonb, v_j::text);
  v_j := pg_temp.as_user(t_w2, format('select public.hostel_occupancy(%L)::text', v_h1))::jsonb;
  perform pg_temp.ok('warden 2 (other hostel) sees nothing of Everest Block', (v_j ->> 'total')::int = 0, v_j::text);
  v_j := pg_temp.as_user(t_w2, 'select public.hostel_occupancy()::text')::jsonb;
  perform pg_temp.ok('warden 2 sees only Annapurna beds, with the girl and no fee',
    (v_j ->> 'total')::int = 2 and (v_j ->> 'occupied')::int = 0
    and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'hostel_name' <> 'Annapurna Block'), v_j::text);
  v_j := pg_temp.as_user(t_w1, 'select public.hostel_occupancy()::text')::jsonb;
  perform pg_temp.ok('warden 1 occupancy: own hostel only, students shown, fee hidden',
    not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'hostel_name' <> 'Everest Block')
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'student_name' = 'Bed Girl Five')
    and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'fee_paisa' is not null), v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.hostel_occupancy(%L, 1::smallint, true)::text', v_h1))::jsonb;
  perform pg_temp.ok('filters: hostel + floor 1 + vacant only',
    not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'floor')::int <> 1 or r ->> 'student_id' is not null)
    and (v_j ->> 'occupied')::int = 0, v_j::text);
  v_j := pg_temp.as_user(t_owner, 'select public.hostel_occupancy(null, null, false, null, 2, 0)::text')::jsonb;
  perform pg_temp.ok('occupancy is paged (2 rows) with the whole-filter total',
    jsonb_array_length(v_j -> 'rows') = 2 and (v_j ->> 'total')::int > 2, v_j::text);
  perform pg_temp.ok('plain teacher is refused every hostel read',
    pg_temp.as_user(t_teacher, 'select public.list_hostels()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.hostel_occupancy()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.student_hostel_detail(%L)::text', v_girl)) = 'ERROR:42501');
  v_j := pg_temp.as_user(t_other, 'select public.list_hostels()::text')::jsonb;
  perform pg_temp.ok('another school sees only its own hostel',
    (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'name' = 'Other School Block');
  perform pg_temp.ok('another school: rooms / beds / detail of this school are null',
    pg_temp.as_user(t_other, format('select public.hostel_rooms_list(%L)::text', v_h1)) is null
    and pg_temp.as_user(t_other, format('select public.hostel_beds_list(%L)::text', v_r201)) is null
    and pg_temp.as_user(t_other, format('select public.student_hostel_detail(%L)::text', v_girl)) is null);
  perform pg_temp.ok('warden 2 cannot read Everest rooms or a student there',
    pg_temp.as_user(t_w2, format('select public.hostel_rooms_list(%L)::text', v_h1)) is null
    and pg_temp.as_user(t_w2, format('select public.student_hostel_detail(%L)::text', v_girl)) is null);
  perform pg_temp.ok('warden 1 reads the girl''s stay (own hostel), without the fee',
    (pg_temp.as_user(t_w1, format('select public.student_hostel_detail(%L)::text', v_girl))::jsonb
       -> 'history' -> 0 ->> 'fee_paisa') is null
    and pg_temp.as_user(t_w1, format('select public.student_hostel_detail(%L)::text', v_girl))::jsonb
       -> 'history' -> 0 ->> 'hostel_name' = 'Everest Block');
  -- RLS on the tables themselves.
  perform pg_temp.ok('RLS: warden 1 selects only Everest allocations',
    pg_temp.as_user(t_w1, format('select count(*)::text from public.student_hostel where hostel_id <> %L', v_h1)) = '0'
    and pg_temp.as_user(t_w1, format('select count(*)::text from public.student_hostel where hostel_id = %L', v_h1))::int > 0);
  perform pg_temp.ok('RLS: teacher selects no hostel row; warden cannot read the wardens table',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.hostels') = '0'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.student_hostel') = '0'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.hostel_beds') = '0'
    and pg_temp.as_user(t_w1, 'select count(*)::text from public.hostel_wardens') = '0');
  perform pg_temp.ok('RLS: another school selects none of this school''s rows',
    pg_temp.as_user(t_other, format('select count(*)::text from public.hostel_beds where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('RLS: no app user can write the tables',
    pg_temp.as_user(t_owner, format('update public.hostels set name = ''x'' where id = %L returning id::text', v_h1)) = 'ERROR:42501');
  v_j := pg_temp.as_user(t_owner, format('select public.hostel_rooms_list(%L)::text', v_h1))::jsonb;
  perform pg_temp.ok('rooms list: effective fee (override or hostel), beds and students',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'room_no' = '102'
            and (r ->> 'effective_fee_paisa')::bigint = 950000 and (r ->> 'beds_count')::int = 2)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'room_no' = '201'
            and (r ->> 'effective_fee_paisa')::bigint = 800000), v_j::text);
  v_j := pg_temp.as_user(t_w1, 'select public.my_hostels()::text')::jsonb;
  perform pg_temp.ok('my_hostels for warden 1 = Everest only', jsonb_array_length(v_j) = 1 and v_j -> 0 ->> 'name' = 'Everest Block');
  perform public.hostel_warden_remove(t_owner, (select id from public.hostel_wardens where hostel_id = v_h1 and removed_at is null limit 1));
  perform pg_temp.ok('a removed warden loses access at once',
    pg_temp.as_user(t_w1, 'select public.list_hostels()::text') = 'ERROR:42501'
    and not (pg_temp.as_user(t_w1, 'select public.get_me()::text')::jsonb ->> 'isWarden')::boolean);

  -- 8. Archive and delete: used → archive only; an occupied bed cannot be archived.
  perform pg_temp.ok('a used hostel / room / bed cannot be deleted (IN_USE)',
    pg_temp.state_of(format('select public.hostel_delete(%L, ''hostel'', %L)', t_owner, v_h1)) = 'P0001:IN_USE'
    and pg_temp.state_of(format('select public.hostel_delete(%L, ''room'', %L)', t_owner, v_r201)) = 'P0001:IN_USE'
    and pg_temp.state_of(format('select public.hostel_delete(%L, ''bed'', %L)', t_owner, v_bedl)) = 'P0001:IN_USE');
  perform public.hostel_delete(t_manager, 'hostel', v_unused);
  perform pg_temp.ok('an unused hostel is (soft) deleted', (select deleted_at is not null from public.hostels where id = v_unused));
  perform pg_temp.ok('an occupied bed cannot be archived',
    pg_temp.state_of(format('select public.hostel_set_active(%L, ''bed'', (select bed_id from public.student_hostel where student_id = %L and status = ''active''), false)', t_owner, v_girl)) = 'P0001:IN_USE');
  perform public.hostel_set_active(t_owner, 'room', v_rg, false);
  perform pg_temp.ok('an archived room takes no new student',
    pg_temp.state_of(format('select public.hostel_allocate(%L, %L, %L, %L, %s::smallint, %s::smallint, true)', t_owner, v_tc, v_bedg, v_today, v_bs.bs_year, v_bs.month)) = '22023');
  perform pg_temp.ok('accountant cannot archive or delete',
    pg_temp.state_of(format('select public.hostel_set_active(%L, ''room'', %L, true)', t_acct, v_rg)) = '42501'
    and pg_temp.state_of(format('select public.hostel_delete(%L, ''hostel'', %L)', t_acct, v_h2)) = '42501');

  -- 9. Grants: writes service role only; reads authenticated only; helpers closed.
  perform pg_temp.ok('writes closed to app users, open to the service role',
    not has_function_privilege('authenticated', 'public.hostel_allocate(uuid, uuid, uuid, date, smallint, smallint, boolean, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.hostel_vacate(uuid, uuid, date, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.hostel_save(uuid, uuid, jsonb, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.hostel_warden_add(uuid, uuid, uuid, uuid, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.hostel_allocate(uuid, uuid, uuid, date, smallint, smallint, boolean, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.hostel_delete(uuid, text, uuid, text)', 'EXECUTE'));
  perform pg_temp.ok('reads for authenticated, not anon; internal helpers closed',
    has_function_privilege('authenticated', 'public.hostel_occupancy(uuid, smallint, boolean, text, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.hostel_occupancy(uuid, smallint, boolean, text, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.hostel_end_core(uuid, uuid, uuid, date, text, text, date, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.warden_hostels_of(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.hostel_fee_head(uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.fee_line_next_unbilled(uuid, uuid, uuid)', 'EXECUTE'));
  perform pg_temp.ok('tables: RLS on, school_id everywhere, select-only for authenticated',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relname in ('hostels', 'hostel_rooms', 'hostel_beds', 'hostel_wardens', 'student_hostel') and c.relnamespace = 'public'::regnamespace)
    and (select count(*) from information_schema.columns where table_schema = 'public' and column_name = 'school_id'
         and table_name in ('hostels', 'hostel_rooms', 'hostel_beds', 'hostel_wardens', 'student_hostel')) = 5
    and not exists (select 1 from information_schema.role_table_grants where grantee in ('authenticated', 'anon')
         and table_name in ('hostels', 'hostel_rooms', 'hostel_beds', 'hostel_wardens', 'student_hostel') and privilege_type <> 'SELECT')
    and not exists (select 1 from information_schema.role_table_grants where grantee = 'anon'
         and table_name in ('hostels', 'hostel_rooms', 'hostel_beds', 'hostel_wardens', 'student_hostel')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
