-- T6.2 checks (D-134): night roll call per hostel and date. Who marks (Owner, Manager any
-- hostel; warden own hostel, last 7 nights; Accountant, plain Teacher, other-hostel warden,
-- another school refused), who reads (same, the Accountant not), roster = students
-- allocated that night (move and vacate), statuses and remark, idempotent save, offline
-- conflict rule and batch dedupe, a holiday does not block, missing roll calls, absent
-- tonight, dashboard summary, the monthly report (and its totals), RLS on the table, the
-- warden's offline pack, grants. Own ids only ("Test School N6"). Pass = no error. Rolled back.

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

-- rows json for a list of student ids and one status
create function pg_temp.rows_of(p_ids uuid[], p_status text, p_at timestamptz default null) returns jsonb
language sql as $$
  select jsonb_agg(jsonb_build_object('student_id', i, 'status', p_status, 'remark', null)
         || case when p_at is null then '{}'::jsonb else jsonb_build_object('client_marked_at', p_at) end)
  from unnest(p_ids) i;
$$;

insert into auth.users (id, email) values
  ('f7000000-0000-0000-0000-000000000001', 'owner@n6.test'),
  ('f7000000-0000-0000-0000-000000000002', 'manager@n6.test'),
  ('f7000000-0000-0000-0000-000000000003', 'acct@n6.test'),
  ('f7000000-0000-0000-0000-000000000004', 'teacher@n6.test'),
  ('f7000000-0000-0000-0000-000000000005', 'warden1@n6.test'),
  ('f7000000-0000-0000-0000-000000000006', 'warden2@n6.test'),
  ('f7000000-0000-0000-0000-000000000007', 'owner@y6.test');
insert into public.schools (id, name) values
  ('f7111111-0000-0000-0000-000000000000', 'Test School N6'),
  ('f7222222-0000-0000-0000-000000000000', 'Test School Y6');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f7000000-0000-0000-0000-000000000001', 'f7111111-0000-0000-0000-000000000000', 'N6 Owner', 'n6owner'),
  ('f7000000-0000-0000-0000-000000000002', 'f7111111-0000-0000-0000-000000000000', 'N6 Manager', 'n6manager'),
  ('f7000000-0000-0000-0000-000000000003', 'f7111111-0000-0000-0000-000000000000', 'N6 Acct', 'n6acct'),
  ('f7000000-0000-0000-0000-000000000004', 'f7111111-0000-0000-0000-000000000000', 'N6 Teacher', 'n6teacher'),
  ('f7000000-0000-0000-0000-000000000005', 'f7111111-0000-0000-0000-000000000000', 'N6 Warden One', 'n6warden1'),
  ('f7000000-0000-0000-0000-000000000006', 'f7111111-0000-0000-0000-000000000000', 'N6 Warden Two', 'n6warden2'),
  ('f7000000-0000-0000-0000-000000000007', 'f7222222-0000-0000-0000-000000000000', 'Y6 Owner', 'y6owner');
insert into public.user_roles (school_id, user_id, role) values
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000001', 'owner'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000002', 'manager'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000003', 'accountant'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000004', 'teacher'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000005', 'teacher'),
  ('f7111111-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000006', 'teacher'),
  ('f7222222-0000-0000-0000-000000000000', 'f7000000-0000-0000-0000-000000000007', 'owner');

do $$
declare
  t_owner constant uuid := 'f7000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f7000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f7000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f7000000-0000-0000-0000-000000000004';
  t_w1 constant uuid := 'f7000000-0000-0000-0000-000000000005';
  t_w2 constant uuid := 'f7000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'f7000000-0000-0000-0000-000000000007';
  v_school constant uuid := 'f7111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_class uuid; v_h1 uuid; v_h2 uuid; v_hx uuid; v_r1 uuid; v_r2 uuid; v_rx uuid;
  v_a uuid; v_b uuid; v_c uuid; v_g uuid; v_late uuid; v_x uuid;
  v_bed uuid[]; v_bed2 uuid[]; v_bedx uuid;
  v_j jsonb; v_t text; v_batch uuid := 'f7999999-0000-0000-0000-000000000001';
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"N6 Class 9","display_order":9}');
  v_a := public.student_save(t_owner, null, format('{"student_no":"N6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Night Ana","gender":"male"}', v_class)::jsonb);
  v_b := public.student_save(t_owner, null, format('{"student_no":"N6-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Night Bibek","gender":"male"}', v_class)::jsonb);
  v_c := public.student_save(t_owner, null, format('{"student_no":"N6-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Night Chiran","gender":"male"}', v_class)::jsonb);
  v_g := public.student_save(t_owner, null, format('{"student_no":"N6-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Night Gita","gender":"female"}', v_class)::jsonb);
  v_late := public.student_save(t_owner, null, format('{"student_no":"N6-5","joined_on":"2025-04-14","class_id":"%s","full_name":"Night Late","gender":"male"}', v_class)::jsonb);
  v_h1 := public.hostel_save(t_owner, null, '{"name":"Night Boys","hostel_type":"boys","monthly_fee_paisa":500000}');
  v_h2 := public.hostel_save(t_owner, null, '{"name":"Night Girls","hostel_type":"girls","monthly_fee_paisa":500000}');
  v_hx := public.hostel_save(t_other, null, '{"name":"Other Night","hostel_type":"mixed","monthly_fee_paisa":1}');
  v_r1 := public.hostel_room_save(t_owner, null, v_h1, '{"room_no":"N1","floor":1,"capacity":4}');
  v_r2 := public.hostel_room_save(t_owner, null, v_h2, '{"room_no":"G1","floor":0,"capacity":2}');
  v_rx := public.hostel_room_save(t_other, null, v_hx, '{"room_no":"X","capacity":1}');
  select array_agg(id order by bed_no) into v_bed from public.hostel_beds where room_id = v_r1;
  select array_agg(id order by bed_no) into v_bed2 from public.hostel_beds where room_id = v_r2;
  select id into v_bedx from public.hostel_beds where room_id = v_rx;
  v_x := public.student_save(t_other, null, format('{"student_no":"Y6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Other Kid"}',
    public.academic_save(t_other, 'classes', null, '{"name":"Y6 Class","display_order":1}'))::jsonb);
  perform public.hostel_allocate(t_other, v_x, v_bedx, v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  -- Boys: A, B, C from 20 days ago; Late from today. Girls: G.
  perform public.hostel_allocate(t_owner, v_a, v_bed[1], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_b, v_bed[2], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_c, v_bed[3], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_late, v_bed[4], v_today, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_g, v_bed2[1], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_warden_add(t_owner, v_h1, null, t_w1);
  perform public.hostel_warden_add(t_owner, v_h2, null, t_w2);

  -- 1. Who marks.
  v_j := public.night_attendance_save(t_w1, v_h1, v_today, pg_temp.rows_of(array[v_a, v_b], 'present'));
  perform pg_temp.ok('warden 1 marks own hostel tonight', (v_j ->> 'applied')::int = 2, v_j::text);
  perform pg_temp.ok('warden 2 cannot mark the other hostel (42501)',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_w2, v_h1, v_today, pg_temp.rows_of(array[v_a], 'absent'))) = '42501');
  perform pg_temp.ok('accountant and plain teacher cannot mark',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_acct, v_h1, v_today, pg_temp.rows_of(array[v_a], 'absent'))) = '42501'
    and pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_teacher, v_h1, v_today, pg_temp.rows_of(array[v_a], 'absent'))) = '42501');
  perform pg_temp.ok('another school cannot mark this hostel (not found)',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_other, v_h1, v_today, pg_temp.rows_of(array[v_a], 'absent'))) = 'P0002');
  v_j := public.night_attendance_save(t_manager, v_h2, v_today, pg_temp.rows_of(array[v_g], 'sick'));
  perform pg_temp.ok('manager marks any hostel', (v_j ->> 'applied')::int = 1);
  perform pg_temp.ok('no night in the future',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today + 1, pg_temp.rows_of(array[v_a], 'present'))) = '22023');
  perform pg_temp.ok('a warden cannot mark 8 nights back; the Owner can',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_w1, v_h1, v_today - 8, pg_temp.rows_of(array[v_a], 'present'))) = '22023'
    and pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today - 8, pg_temp.rows_of(array[v_a], 'present'))) = 'ok');
  perform pg_temp.ok('a warden can mark 7 nights back',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_w1, v_h1, v_today - 7, pg_temp.rows_of(array[v_a, v_b], 'absent'))) = 'ok');

  -- 2. Roster and values.
  perform pg_temp.ok('a student of another hostel is refused',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today, pg_temp.rows_of(array[v_g], 'present'))) = '22023');
  perform pg_temp.ok('a student allocated from today is not on last night''s roster',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today - 1, pg_temp.rows_of(array[v_late], 'present'))) = '22023');
  perform pg_temp.ok('bad status, long remark, twice the same student refused',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today, pg_temp.rows_of(array[v_a], 'late'))) = '22023'
    and pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_a, 'status', 'absent', 'remark', repeat('x', 201))))) = '22023'
    and pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_owner, v_h1, v_today, pg_temp.rows_of(array[v_a, v_a], 'present'))) = '22023');
  v_j := public.night_attendance_save(t_w1, v_h1, v_today,
    jsonb_build_array(jsonb_build_object('student_id', v_c, 'status', 'on_leave', 'remark', 'Home for a wedding'),
                      jsonb_build_object('student_id', v_late, 'status', 'absent', 'remark', 'Not back by 9 PM')));
  perform pg_temp.ok('on leave and absent with remarks stored',
    (select status = 'on_leave' and remark = 'Home for a wedding' and marked_by = t_w1 from public.hostel_night_attendance where student_id = v_c and date = v_today)
    and (select status = 'absent' from public.hostel_night_attendance where student_id = v_late and date = v_today));

  -- 3. Idempotent save, offline conflict rule, batch dedupe.
  v_j := public.night_attendance_save(t_w1, v_h1, v_today, pg_temp.rows_of(array[v_a, v_b], 'present'));
  perform pg_temp.ok('the same marks again: nothing applied, all skipped',
    (v_j ->> 'applied')::int = 0 and (v_j ->> 'skipped')::int = 2, v_j::text);
  perform public.night_attendance_save(t_manager, v_h1, v_today, pg_temp.rows_of(array[v_b], 'absent'));
  v_j := public.night_attendance_save(t_w1, v_h1, v_today, pg_temp.rows_of(array[v_b], 'present', now() - interval '1 hour'));
  perform pg_temp.ok('an older offline mark does not overwrite a later mark by someone else',
    (v_j ->> 'applied')::int = 0 and jsonb_array_length(v_j -> 'conflicts') = 1
    and v_j -> 'conflicts' -> 0 ->> 'marked_by_name' = 'N6 Manager'
    and (select status = 'absent' from public.hostel_night_attendance where student_id = v_b and date = v_today), v_j::text);
  v_j := public.night_attendance_sync(t_w1, v_batch, v_h1, v_today - 1, pg_temp.rows_of(array[v_a, v_b, v_c], 'present', now()));
  perform pg_temp.ok('a batch applies once', (v_j ->> 'applied')::int = 3 and not (v_j ->> 'duplicate')::boolean, v_j::text);
  v_j := public.night_attendance_sync(t_w1, v_batch, v_h1, v_today - 1, pg_temp.rows_of(array[v_a, v_b, v_c], 'absent', now()));
  perform pg_temp.ok('the same batch again returns the first answer and changes nothing',
    (v_j ->> 'duplicate')::boolean and (v_j ->> 'applied')::int = 3
    and (select count(*) from public.hostel_night_attendance where date = v_today - 1 and hostel_id = v_h1 and status = 'present') = 3);
  perform pg_temp.ok('a batch id cannot be reused for another hostel or by another user',
    pg_temp.state_of(format('select public.night_attendance_sync(%L, %L, %L, %L, %L)', t_owner, v_batch, v_h2, v_today - 1, pg_temp.rows_of(array[v_g], 'present'))) = '23505');
  perform pg_temp.ok('marks are audited',
    exists (select 1 from public.audit_logs where table_name = 'hostel_night_attendance' and user_id = t_w1
            and record_id = v_h1::text || ':' || v_today::text));

  -- 4. A holiday does not block night attendance.
  insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday, applies_to)
  values (v_school, 'N6 Fake Festival', v_today - 2, v_today - 2, true, 'both');
  perform pg_temp.ok('a holiday night can be marked',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_w1, v_h1, v_today - 2, pg_temp.rows_of(array[v_a, v_b, v_c], 'present'))) = 'ok');
  v_j := pg_temp.as_user(t_w1, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today - 2))::jsonb;
  perform pg_temp.ok('the sheet names the holiday and still allows editing',
    v_j ->> 'holiday' = 'N6 Fake Festival' and (v_j ->> 'can_edit')::boolean, v_j::text);

  -- 5. Moves: a student moved tonight is on the new hostel's roster only.
  perform public.hostel_allocate(t_owner, v_c, v_bed2[2], v_today, v_bs.bs_year::smallint, v_bs.month, true);
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_sheet(%L, %L)::text', v_h2, v_today))::jsonb;
  perform pg_temp.ok('moved tonight: on the girls hostel roster tonight',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_c), v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today - 1))::jsonb;
  perform pg_temp.ok('...and still on the boys roster last night, with that night''s mark',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_c and r ->> 'status' = 'present'));
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today))::jsonb;
  perform pg_temp.ok('...and no longer on the boys roster tonight',
    not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_c)
    and jsonb_array_length(v_j -> 'rows') = 3, v_j::text);

  -- 6. Reads: Owner / Manager all, warden own, Accountant / Teacher / other warden / other school no.
  perform pg_temp.ok('warden 2 cannot read the boys sheet; accountant and teacher refused',
    pg_temp.as_user(t_w2, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today)) is null
    and pg_temp.as_user(t_acct, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.night_roll_calls(%L)::text', v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_other, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today)) is null);
  v_j := pg_temp.as_user(t_manager, format('select public.night_roll_calls(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('roll calls tonight: both hostels; boys complete (3/3), girls missing one (1/2)',
    (v_j ->> 'hostels')::int = 2 and (v_j ->> 'missing')::int = 1
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'hostel_name' = 'Night Boys'
                and (r ->> 'students')::int = 3 and (r ->> 'marked')::int = 3 and (r ->> 'absent')::int = 2)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'hostel_name' = 'Night Girls'
                and (r ->> 'missing')::int = 1 and (r ->> 'sick')::int = 1), v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_calls(%L, true)::text', v_today - 3))::jsonb;
  perform pg_temp.ok('missing roll call list: a night nobody marked lists every hostel with students',
    (v_j ->> 'missing')::int = 2 and jsonb_array_length(v_j -> 'rows') = 2, v_j::text);
  v_j := pg_temp.as_user(t_w1, format('select public.night_roll_calls(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('warden 1 roll calls: own hostel only', (v_j ->> 'hostels')::int = 1 and v_j -> 'rows' -> 0 ->> 'hostel_name' = 'Night Boys');
  v_j := pg_temp.as_user(t_owner, format('select public.night_absent_list(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('absent tonight for the Owner: 2 absent, 1 sick, with remarks',
    (v_j ->> 'absent')::int = 2 and (v_j ->> 'sick')::int = 1
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'remark' = 'Not back by 9 PM'), v_j::text);
  v_j := pg_temp.as_user(t_w2, format('select public.night_absent_list(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('warden 2 absent list: only the girls hostel', (v_j ->> 'total')::int = 1 and (v_j ->> 'sick')::int = 1, v_j::text);
  v_j := pg_temp.as_user(t_manager, 'select public.night_summary()::text')::jsonb;
  perform pg_temp.ok('dashboard summary for O/M: hostels, missing, absent, sick',
    (v_j ->> 'hostels')::int = 2 and (v_j ->> 'missing')::int = 1 and (v_j ->> 'absent')::int = 2 and (v_j ->> 'sick')::int = 1, v_j::text);
  perform pg_temp.ok('dashboard summary is null for a warden and the accountant',
    pg_temp.as_user(t_w1, 'select public.night_summary()::text') is null
    and pg_temp.as_user(t_acct, 'select public.night_summary()::text') is null);

  -- 7. RLS on the table.
  perform pg_temp.ok('RLS: warden 1 selects only boys rows; accountant and teacher none',
    pg_temp.as_user(t_w1, format('select count(*)::text from public.hostel_night_attendance where hostel_id <> %L', v_h1)) = '0'
    and pg_temp.as_user(t_w1, format('select count(*)::text from public.hostel_night_attendance where hostel_id = %L', v_h1))::int > 0
    and pg_temp.as_user(t_acct, 'select count(*)::text from public.hostel_night_attendance') = '0'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.hostel_night_attendance') = '0'
    and pg_temp.as_user(t_other, format('select count(*)::text from public.hostel_night_attendance where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('RLS: no app user writes the table directly',
    pg_temp.as_user(t_owner, format('update public.hostel_night_attendance set status = ''present'' where student_id = %L returning id::text', v_b)) = 'ERROR:42501');

  -- 8. Monthly report (report framework): per student and hostel; totals of the filter.
  v_j := pg_temp.as_user(t_owner, format('select public.report_night_attendance(%L, %L, %L)::text', v_today - 7, v_today,
           jsonb_build_object('hostelId', v_h1)))::jsonb;
  perform pg_temp.ok('report: boys hostel last 8 nights',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'full_name' = 'Night Ana'
            and (r ->> 'nights')::int = 8 and (r ->> 'present')::int = 3 and (r ->> 'absent')::int = 1
            and (r ->> 'unmarked')::int = 4)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'full_name' = 'Night Late'
            and (r ->> 'nights')::int = 1 and (r ->> 'absent')::int = 1 and (r ->> 'unmarked')::int = 0)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'full_name' = 'Night Chiran'
            and (r ->> 'nights')::int = 7 and (r ->> 'on_leave')::int = 0), v_j::text);
  perform pg_temp.ok('report totals add up (nights = present + absent + leave + sick + unmarked)',
    (v_j -> 'totals' ->> 'nights')::int = (v_j -> 'totals' ->> 'present')::int + (v_j -> 'totals' ->> 'absent')::int
      + (v_j -> 'totals' ->> 'on_leave')::int + (v_j -> 'totals' ->> 'sick')::int + (v_j -> 'totals' ->> 'unmarked')::int
    and (v_j ->> 'total')::int = 4, v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.report_night_attendance(%L, %L, ''{}'', 1, 0)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('report is paged with whole-filter totals', jsonb_array_length(v_j -> 'rows') = 1 and (v_j ->> 'total')::int = 6 and (v_j -> 'totals' ->> 'students')::int = 5, v_j::text);
  v_j := pg_temp.as_user(t_w2, format('select public.report_night_attendance(%L, %L)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('warden 2 report: girls hostel only',
    not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'hostel_name' <> 'Night Girls'), v_j::text);
  perform pg_temp.ok('report refused to the accountant and a plain teacher; export roles O/M',
    pg_temp.as_user(t_acct, format('select public.report_night_attendance(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_night_attendance(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and public.report_roles('night-attendance') = array['owner', 'manager']::public.app_role[]
    and pg_temp.state_of(format('select public.report_export_log(%L, ''night-attendance'', ''{}'', 1, 3)', t_acct)) = '42501'
    and pg_temp.state_of(format('select public.report_export_log(%L, ''night-attendance'', ''{}'', 1, 3)', t_manager)) = 'ok');

  -- 9. Offline pack: the warden gets today's roster of their hostel; others an empty list.
  v_j := pg_temp.as_user(t_w1, 'select public.my_offline_pack()::text')::jsonb;
  -- One check per part, with a short detail only (the CLI cuts long messages).
  perform pg_temp.ok('warden 1 pack: one hostel',
    jsonb_array_length(v_j -> 'hostels') = 1,
    'hostels=' || coalesce(jsonb_array_length(v_j -> 'hostels')::text, 'null'));
  perform pg_temp.ok('warden 1 pack: it is Night Boys',
    v_j -> 'hostels' -> 0 ->> 'hostel_name' = 'Night Boys',
    'hostel_name=' || coalesce(v_j -> 'hostels' -> 0 ->> 'hostel_name', 'null'));
  perform pg_temp.ok('warden 1 pack: today''s boys roster has 3 students (Ana, Bibek, Late)',
    jsonb_array_length(v_j -> 'hostels' -> 0 -> 'students') = 3,
    'students=' || coalesce(jsonb_array_length(v_j -> 'hostels' -> 0 -> 'students')::text, 'null')
      || ' names=' || left(coalesce((select string_agg(s ->> 'full_name', ',' order by s ->> 'full_name')
                                    from jsonb_array_elements(v_j -> 'hostels' -> 0 -> 'students') s), ''), 60)
      || ' today=' || v_today);
  -- Ids are random hex and can contain "fee" (e.g. "…-4fee-…", 9 of 200 runs before this
  -- fix): look for money words with the ids taken out.
  v_t := regexp_replace(v_j::text, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', '<id>', 'g');
  perform pg_temp.ok('warden 1 pack: nothing financial (no fee, paisa or amount)',
    v_t !~* '(fee|paisa|amount)',
    'found at ' || coalesce(substring(v_t from '(?i)(.{0,40}(fee|paisa|amount).{0,40})'), '-'));
  perform pg_temp.ok('warden 1 pack: has sections and holidays',
    v_j ? 'sections' and v_j ? 'holidays',
    'sections=' || (v_j ? 'sections')::text || ' holidays=' || (v_j ? 'holidays')::text);
  perform pg_temp.ok('the owner''s pack has no hostel roster',
    jsonb_array_length(pg_temp.as_user(t_owner, 'select public.my_offline_pack()::text')::jsonb -> 'hostels') = 0);

  -- 10. Vacate: a vacated student leaves the roster after the vacate night.
  perform public.hostel_vacate(t_owner, v_a, v_today - 1);
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_sheet(%L, %L)::text', v_h1, v_today))::jsonb;
  perform pg_temp.ok('vacated yesterday: not on tonight''s roster', not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_a));

  -- 11. Grants.
  perform pg_temp.ok('writes service role only; reads authenticated only; helpers closed',
    not has_function_privilege('authenticated', 'public.night_attendance_save(uuid, uuid, date, jsonb, text, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.night_roll_sheet(uuid, date)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.night_roll_sheet(uuid, date)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.report_night_attendance(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.night_actor_check(uuid, uuid, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.night_roster(uuid, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.my_offline_pack_t5()', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.my_offline_pack()', 'EXECUTE'));
  perform pg_temp.ok('table: RLS on, school_id, select-only for authenticated, nothing for anon',
    (select c.relrowsecurity from pg_class c where c.relname = 'hostel_night_attendance' and c.relnamespace = 'public'::regnamespace)
    and not exists (select 1 from information_schema.role_table_grants where table_name = 'hostel_night_attendance'
         and ((grantee = 'authenticated' and privilege_type <> 'SELECT') or grantee = 'anon')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
