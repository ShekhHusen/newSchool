-- D-148 checks: one teacher, two devices (phone and PC), the same sheet offline. For
-- student attendance, the night roll call and marks:
--   1. phone 09:00 Absent + PC 09:05 Present, both sync orders: the end is Present;
--   2. an online Save always applies, and an older offline mark of the other device that
--      arrives later is a conflict (reason other_device, with the stored time);
--   3. old rows (client_marked_at / device_id null) and old clients (no device id) keep
--      the old rule (the user's own marks apply);
--   4. someone else's marks keep the old rule (reason other_user);
--   5. the same values again later: the mark does not change, only the time / device move
--      on (any device of the same user, 20270116 fix; an older retry never moves them back);
--   6. a client time ahead of the server is clamped to the server time;
--   7. another school is not touched and cannot read the rows;
--   8. signed-in reads use aal2 tokens; the functions are service-role only (D-072).
-- The same device keeps the old rule (its queue is oldest first). "09:00" is two hours
-- before the transaction time so no time is in the future. Own ids only ("Test School
-- D148" and "Test School E148"). Run: `pnpm db:test` or the SQL Editor. Pass = no error.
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

create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlstate;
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

-- One attendance save of one student through the sync wrapper (new batch each time).
-- p_at null = an online Save (no client_marked_at).
create function pg_temp.att(p_actor uuid, p_device uuid, p_section uuid, p_student uuid, p_type uuid,
                            p_at timestamptz) returns jsonb
language sql as $$
  select public.student_attendance_sync(p_actor, gen_random_uuid(), p_section, public.kathmandu_today(),
    jsonb_build_array(jsonb_build_object('student_id', p_student, 'type_id', p_type)
      || case when p_at is null then '{}'::jsonb else jsonb_build_object('client_marked_at', p_at) end),
    null, p_device);
$$;

create function pg_temp.night(p_actor uuid, p_device uuid, p_hostel uuid, p_student uuid, p_status text,
                              p_at timestamptz) returns jsonb
language sql as $$
  select public.night_attendance_sync(p_actor, gen_random_uuid(), p_hostel, public.kathmandu_today(),
    jsonb_build_array(jsonb_build_object('student_id', p_student, 'status', p_status)
      || case when p_at is null then '{}'::jsonb else jsonb_build_object('client_marked_at', p_at) end),
    null, p_device);
$$;

create function pg_temp.mark(p_actor uuid, p_device uuid, p_es uuid, p_section uuid, p_student uuid,
                             p_marks numeric, p_at timestamptz) returns jsonb
language sql as $$
  select public.marks_save(p_actor, gen_random_uuid(), p_es, p_section,
    jsonb_build_array(jsonb_build_object('student_id', p_student, 'component', 'theory', 'marks', p_marks)
      || case when p_at is null then '{}'::jsonb else jsonb_build_object('client_marked_at', p_at) end),
    null, null, p_device);
$$;

-- First conflict's reason, or 'none'.
create function pg_temp.reason(p_result jsonb) returns text
language sql as $$
  select coalesce(p_result #>> '{conflicts,0,reason}', 'none');
$$;

insert into auth.users (id, email) values
  ('d1480000-0000-0000-0000-000000000001', 'owner@d148.test'),
  ('d1480000-0000-0000-0000-000000000002', 'manager@d148.test'),
  ('d1480000-0000-0000-0000-000000000003', 'teacher@d148.test'),
  ('d1480000-0000-0000-0000-000000000009', 'owner@e148.test');
insert into public.schools (id, name) values
  ('d1481111-0000-0000-0000-000000000000', 'Test School D148'),
  ('d1482222-0000-0000-0000-000000000000', 'Test School E148');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('d1480000-0000-0000-0000-000000000001', 'd1481111-0000-0000-0000-000000000000', 'D148 Owner', 'd148owner'),
  ('d1480000-0000-0000-0000-000000000002', 'd1481111-0000-0000-0000-000000000000', 'D148 Manager', 'd148manager'),
  ('d1480000-0000-0000-0000-000000000003', 'd1481111-0000-0000-0000-000000000000', 'D148 Teacher', 'd148teacher'),
  ('d1480000-0000-0000-0000-000000000009', 'd1482222-0000-0000-0000-000000000000', 'E148 Owner', 'e148owner');
insert into public.user_roles (school_id, user_id, role) values
  ('d1481111-0000-0000-0000-000000000000', 'd1480000-0000-0000-0000-000000000001', 'owner'),
  ('d1481111-0000-0000-0000-000000000000', 'd1480000-0000-0000-0000-000000000002', 'manager'),
  ('d1481111-0000-0000-0000-000000000000', 'd1480000-0000-0000-0000-000000000003', 'teacher'),
  ('d1482222-0000-0000-0000-000000000000', 'd1480000-0000-0000-0000-000000000009', 'owner');

-- ---------------------------------------------------------------------------
-- Student attendance
-- ---------------------------------------------------------------------------
do $$
declare
  t_owner constant uuid := 'd1480000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'd1480000-0000-0000-0000-000000000002';
  t_teacher constant uuid := 'd1480000-0000-0000-0000-000000000003';
  e_owner constant uuid := 'd1480000-0000-0000-0000-000000000009';
  v_school constant uuid := 'd1481111-0000-0000-0000-000000000000';
  v_other constant uuid := 'd1482222-0000-0000-0000-000000000000';
  d_phone constant uuid := 'd148dddd-0000-0000-0000-00000000000a';
  d_pc constant uuid := 'd148dddd-0000-0000-0000-00000000000b';
  v_today date := public.kathmandu_today();
  t0 timestamptz := now() - interval '2 hours';          -- "09:00"
  t5 timestamptz := now() - interval '2 hours' + interval '5 minutes';  -- "09:05"
  v_c uuid; v_sec uuid; v_emp uuid; v_s uuid[] := '{}'; v_id uuid; i integer;
  v_p uuid; v_ab uuid; v_r jsonb; v_row public.student_attendance;
  e_c uuid; e_sec uuid; e_s uuid; e_p uuid;
begin
  v_p := public.attendance_type_id(v_school, 'P');
  v_ab := public.attendance_type_id(v_school, 'A');
  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"D148 Class 4","display_order":4}');
  v_sec := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"D148-T","full_name":"D148 Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_sec, v_emp);
  for i in 1..9 loop
    v_id := public.student_save(t_owner, null, format(
      '{"student_no":"D148-%s","joined_on":"2025-04-14","roll_no":%s,"class_id":"%s","section_id":"%s","full_name":"D148 Kid %s"}',
      i, i, v_c, v_sec, i)::jsonb);
    v_s := v_s || v_id;
  end loop;

  -- Before any save the new columns exist and are empty (no data rewritten).
  perform pg_temp.ok('attendance: new columns are nullable with no default',
    (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'student_attendance'
       and column_name in ('client_marked_at', 'device_id') and is_nullable = 'YES' and column_default is null) = 2);

  -- 1a. PC 09:05 Present syncs first, phone 09:00 Absent later: Present stays.
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[1], v_p, t5);
  perform pg_temp.ok('att 1a: PC 09:05 Present applies', (v_r ->> 'applied')::int = 1, v_r::text);
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[1], v_ab, t0);
  select * into v_row from public.student_attendance where student_id = v_s[1] and date = v_today;
  perform pg_temp.ok('att 1a: phone 09:00 Absent later is a conflict "other device"; Present stays',
    (v_r ->> 'applied')::int = 0 and jsonb_array_length(v_r -> 'conflicts') = 1
    and pg_temp.reason(v_r) = 'other_device'
    and (v_r #>> '{conflicts,0,client_marked_at}')::timestamptz = t5
    and (v_r #>> '{conflicts,0,type_id}')::uuid = v_p
    and v_row.type_id = v_p and v_row.device_id = d_pc and v_row.client_marked_at = t5, v_r::text);
  perform pg_temp.ok('att 1a: the conflict is audited with the device and the count',
    exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'student_attendance'
            and user_id = t_teacher and (after ->> 'device_id')::uuid = d_phone and (after ->> 'other_device')::int = 1));
  -- 1b. Phone first, PC later: Present.
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[2], v_ab, t0);
  perform pg_temp.ok('att 1b: phone 09:00 Absent applies first', (v_r ->> 'applied')::int = 1, v_r::text);
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[2], v_p, t5);
  select * into v_row from public.student_attendance where student_id = v_s[2] and date = v_today;
  perform pg_temp.ok('att 1b: PC 09:05 Present later applies; Present with the PC and 09:05',
    (v_r ->> 'applied')::int = 1 and jsonb_array_length(v_r -> 'conflicts') = 0
    and v_row.type_id = v_p and v_row.device_id = d_pc and v_row.client_marked_at = t5, v_r::text);
  perform pg_temp.ok('att: the batch keeps the device id',
    (select count(*) from public.attendance_sync_batches where school_id = v_school and device_id = d_pc) = 2
    and (select count(*) from public.attendance_sync_batches where school_id = v_school and device_id = d_phone) = 2);
  -- Same device keeps the old rule: its own older retry applies.
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[2], v_ab, t0);
  perform pg_temp.ok('att: the same device keeps the old rule (applies)',
    (v_r ->> 'applied')::int = 1
    and (select type_id from public.student_attendance where student_id = v_s[2] and date = v_today) = v_ab, v_r::text);

  -- 2. Online Save applies and keeps the server time; the other device's older mark is a conflict.
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[3], v_ab, now() + interval '1 day');  -- clamped to now
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[3], v_p, null);
  select * into v_row from public.student_attendance where student_id = v_s[3] and date = v_today;
  perform pg_temp.ok('att 2: online Save applies over a newer stored mark of the other device',
    (v_r ->> 'applied')::int = 1 and v_row.type_id = v_p and v_row.device_id = d_pc
    and v_row.client_marked_at = now(), v_r::text);
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[3], v_ab, t0);
  perform pg_temp.ok('att 2: an older offline mark of the other device after the online Save is a conflict',
    (v_r ->> 'applied')::int = 0 and pg_temp.reason(v_r) = 'other_device'
    and (v_r #>> '{conflicts,0,client_marked_at}')::timestamptz = now()
    and (select type_id from public.student_attendance where student_id = v_s[3] and date = v_today) = v_p, v_r::text);
  perform pg_temp.ok('att 2: an online Save without a batch also applies',
    (public.student_attendance_save(t_teacher, v_sec, v_today,
       jsonb_build_array(jsonb_build_object('student_id', v_s[3], 'type_id', v_ab)), null, d_phone) ->> 'applied')::int = 1);

  -- 3. Old rows (null time and device) and old clients (no device id): old rule.
  perform public.student_attendance_save(t_teacher, v_sec, v_today,
    jsonb_build_array(jsonb_build_object('student_id', v_s[4], 'type_id', v_p)));
  update public.student_attendance set client_marked_at = null, device_id = null
  where student_id = v_s[4] and date = v_today;  -- a row from before D-148
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[4], v_ab, t0);
  select * into v_row from public.student_attendance where student_id = v_s[4] and date = v_today;
  perform pg_temp.ok('att 3: an old row with null time and device keeps the old rule (own mark applies)',
    (v_r ->> 'applied')::int = 1 and v_row.type_id = v_ab and v_row.device_id = d_phone
    and v_row.client_marked_at = t0, v_r::text);
  v_r := pg_temp.att(t_teacher, null, v_sec, v_s[1], v_ab, t0);
  perform pg_temp.ok('att 3: an old client without a device id keeps the old rule (applies)',
    (v_r ->> 'applied')::int = 1 and jsonb_array_length(v_r -> 'conflicts') = 0, v_r::text);
  perform pg_temp.att(t_teacher, d_pc, v_sec, v_s[1], v_p, t5);  -- back to the PC's Present

  -- 4. Someone else's marks: the old rule (reason other_user).
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[5], v_p, t5);
  v_r := pg_temp.att(t_owner, d_phone, v_sec, v_s[5], v_ab, t0);
  perform pg_temp.ok('att 4: another user''s older queued mark is an "other user" conflict',
    (v_r ->> 'applied')::int = 0 and pg_temp.reason(v_r) = 'other_user'
    and (v_r #>> '{conflicts,0,marked_by_name}') = 'D148 Teacher', v_r::text);
  v_r := pg_temp.att(t_manager, d_phone, v_sec, v_s[5], v_ab, null);
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[5], v_p, t0);
  perform pg_temp.ok('att 4: after the Manager''s online Save the teacher''s older mark is "other user"',
    (v_r ->> 'applied')::int = 0 and pg_temp.reason(v_r) = 'other_user'
    and (select type_id from public.student_attendance where student_id = v_s[5] and date = v_today) = v_ab, v_r::text);
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[5], v_p, clock_timestamp());
  perform pg_temp.ok('att 4: a newer mark over someone else''s still applies',
    (v_r ->> 'applied')::int = 1, v_r::text);

  -- 5. The same values again from the other device: time and device move, the mark stays.
  perform pg_temp.att(t_teacher, d_phone, v_sec, v_s[6], v_ab, t0);
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[6], v_ab, t5);
  select * into v_row from public.student_attendance where student_id = v_s[6] and date = v_today;
  perform pg_temp.ok('att 5: same values from the other device: skipped, time and device move on',
    (v_r ->> 'applied')::int = 0 and (v_r ->> 'skipped')::int = 1 and jsonb_array_length(v_r -> 'conflicts') = 0
    and v_row.type_id = v_ab and v_row.marked_by = t_teacher and v_row.device_id = d_pc
    and v_row.client_marked_at = t5, v_r::text);
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[6], v_p, t0 + interval '3 minutes');
  perform pg_temp.ok('att 5: so the phone''s 09:03 mark cannot beat the PC''s 09:05 confirmation',
    (v_r ->> 'applied')::int = 0 and pg_temp.reason(v_r) = 'other_device'
    and (select type_id from public.student_attendance where student_id = v_s[6] and date = v_today) = v_ab, v_r::text);
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[6], v_ab, t0);
  perform pg_temp.ok('att 5: an older retry with the same values never moves the time back',
    (v_r ->> 'skipped')::int = 1
    and (select client_marked_at from public.student_attendance where student_id = v_s[6] and date = v_today) = t5, v_r::text);
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[6], v_ab, t5 + interval '1 minute');
  perform pg_temp.ok('att 5: same values later from the same device: the time moves on (fix 20270116)',
    (v_r ->> 'skipped')::int = 1
    and (select client_marked_at from public.student_attendance where student_id = v_s[6] and date = v_today)
        = t5 + interval '1 minute', v_r::text);
  -- Phone 09:00 Present synced, PC 09:05 Absent waiting, phone 09:10 Present again: Present.
  perform pg_temp.att(t_teacher, d_phone, v_sec, v_s[9], v_p, t0);
  perform pg_temp.att(t_teacher, d_phone, v_sec, v_s[9], v_p, t0 + interval '10 minutes');
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[9], v_ab, t5);
  perform pg_temp.ok('att 5: the phone''s 09:10 confirmation beats the PC''s waiting 09:05 mark',
    pg_temp.reason(v_r) = 'other_device'
    and (select type_id from public.student_attendance where student_id = v_s[9] and date = v_today) = v_p, v_r::text);
  perform pg_temp.att(t_manager, d_phone, v_sec, v_s[7], v_p, null);
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[7], v_p, t5);
  select * into v_row from public.student_attendance where student_id = v_s[7] and date = v_today;
  perform pg_temp.ok('att 5: same values over someone else''s mark: nothing moves',
    (v_r ->> 'skipped')::int = 1 and v_row.marked_by = t_manager and v_row.device_id = d_phone, v_r::text);

  -- 6. A client time ahead of the server is clamped.
  v_r := pg_temp.att(t_teacher, d_phone, v_sec, v_s[8], v_ab, now() + interval '1 day');
  select * into v_row from public.student_attendance where student_id = v_s[8] and date = v_today;
  perform pg_temp.ok('att 6: a future client time is clamped to the server time',
    (v_r ->> 'applied')::int = 1 and v_row.client_marked_at >= now() and v_row.client_marked_at <= clock_timestamp(), v_r::text);
  v_r := pg_temp.att(t_teacher, d_pc, v_sec, v_s[8], v_p, now() - interval '1 minute');
  perform pg_temp.ok('att 6: the other device''s mark a minute older than the clamped one is a conflict',
    pg_temp.reason(v_r) = 'other_device', v_r::text);

  -- 7. Another school: refused, nothing touched, rows not readable.
  e_p := public.attendance_type_id(v_other, 'P');
  e_c := public.academic_save(e_owner, 'classes', null, '{"name":"E148 Class 4","display_order":4}');
  e_sec := public.academic_save(e_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', e_c)::jsonb);
  e_s := public.student_save(e_owner, null, format(
    '{"student_no":"E148-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"E148 Kid"}', e_c, e_sec)::jsonb);
  perform pg_temp.ok('att 7: another school''s Owner cannot sync into this section',
    pg_temp.state_of(format('select pg_temp.att(%L, %L, %L, %L, %L, %L)', e_owner, d_phone, v_sec, v_s[1], e_p, now()))
      <> 'none'
    and (select type_id from public.student_attendance where student_id = v_s[1] and date = v_today) = v_p);
  v_r := pg_temp.att(e_owner, d_phone, e_sec, e_s, e_p, now());
  perform pg_temp.ok('att 7: the same device id in another school changes only that school',
    (v_r ->> 'applied')::int = 1
    and (select device_id from public.student_attendance where student_id = v_s[1] and date = v_today) = d_pc
    and (select school_id from public.student_attendance where student_id = e_s and date = v_today) = v_other);
  perform pg_temp.ok('att 7/8: another school''s Owner (aal2) reads none of these rows',
    pg_temp.as_user(e_owner, format('select count(*)::text from public.student_attendance where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('att 8: the own Owner (aal2) reads the rows with their time',
    pg_temp.as_user(t_owner, format(
      'select count(client_marked_at)::text from public.student_attendance where school_id = %L and date = %L',
      v_school, v_today))::int >= 8);
end;
$$;

-- ---------------------------------------------------------------------------
-- Night roll call (the teacher is the hostel's warden)
-- ---------------------------------------------------------------------------
do $$
declare
  t_owner constant uuid := 'd1480000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'd1480000-0000-0000-0000-000000000002';
  t_teacher constant uuid := 'd1480000-0000-0000-0000-000000000003';
  e_owner constant uuid := 'd1480000-0000-0000-0000-000000000009';
  v_school constant uuid := 'd1481111-0000-0000-0000-000000000000';
  v_other constant uuid := 'd1482222-0000-0000-0000-000000000000';
  d_phone constant uuid := 'd148dddd-0000-0000-0000-00000000000a';
  d_pc constant uuid := 'd148dddd-0000-0000-0000-00000000000b';
  v_today date := public.kathmandu_today();
  t0 timestamptz := now() - interval '2 hours';
  t5 timestamptz := now() - interval '2 hours' + interval '5 minutes';
  v_bs record; v_class uuid; v_h uuid; v_room uuid; v_bed uuid[]; v_s uuid[] := '{}'; v_id uuid; i integer;
  e_h uuid; e_room uuid; e_bed uuid; e_s uuid;
  v_r jsonb; v_row public.hostel_night_attendance;
begin
  select b.bs_year, m.n::smallint as month into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"D148 Class 9","display_order":9}');
  v_h := public.hostel_save(t_owner, null, '{"name":"D148 Boys","hostel_type":"boys","monthly_fee_paisa":500000}');
  v_room := public.hostel_room_save(t_owner, null, v_h, '{"room_no":"D1","floor":1,"capacity":8}');
  select array_agg(id order by bed_no) into v_bed from public.hostel_beds where room_id = v_room;
  for i in 1..8 loop
    v_id := public.student_save(t_owner, null, format(
      '{"student_no":"D148-N%s","joined_on":"2025-04-14","class_id":"%s","full_name":"D148 Boarder %s","gender":"male"}',
      i, v_class, i)::jsonb);
    perform public.hostel_allocate(t_owner, v_id, v_bed[i], v_today - 20, v_bs.bs_year::smallint, v_bs.month);
    v_s := v_s || v_id;
  end loop;
  perform public.hostel_warden_add(t_owner, v_h, null, t_teacher);

  perform pg_temp.ok('night: new columns are nullable with no default',
    (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'hostel_night_attendance'
       and column_name in ('client_marked_at', 'device_id') and is_nullable = 'YES' and column_default is null) = 2);

  -- 1. Both sync orders end Present.
  perform pg_temp.night(t_teacher, d_pc, v_h, v_s[1], 'present', t5);
  v_r := pg_temp.night(t_teacher, d_phone, v_h, v_s[1], 'absent', t0);
  select * into v_row from public.hostel_night_attendance where student_id = v_s[1] and date = v_today;
  perform pg_temp.ok('night 1a: PC first, phone''s older Absent is an "other device" conflict; Present stays',
    (v_r ->> 'applied')::int = 0 and pg_temp.reason(v_r) = 'other_device'
    and (v_r #>> '{conflicts,0,client_marked_at}')::timestamptz = t5 and (v_r #>> '{conflicts,0,status}') = 'present'
    and v_row.status = 'present' and v_row.device_id = d_pc, v_r::text);
  perform pg_temp.night(t_teacher, d_phone, v_h, v_s[2], 'absent', t0);
  v_r := pg_temp.night(t_teacher, d_pc, v_h, v_s[2], 'present', t5);
  perform pg_temp.ok('night 1b: phone first, PC later: Present',
    (v_r ->> 'applied')::int = 1
    and (select status from public.hostel_night_attendance where student_id = v_s[2] and date = v_today) = 'present', v_r::text);
  perform pg_temp.ok('night: the batch keeps the device id and the conflict is audited',
    exists (select 1 from public.attendance_sync_batches where school_id = v_school and kind = 'night' and device_id = d_phone)
    and exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'hostel_night_attendance'
                and (after ->> 'other_device')::int = 1));
  v_r := pg_temp.night(t_teacher, d_pc, v_h, v_s[2], 'absent', t0);
  perform pg_temp.ok('night: the same device keeps the old rule', (v_r ->> 'applied')::int = 1, v_r::text);

  -- 2. Online Save.
  perform pg_temp.night(t_teacher, d_phone, v_h, v_s[3], 'absent', now() + interval '1 day');
  v_r := pg_temp.night(t_teacher, d_pc, v_h, v_s[3], 'present', null);
  perform pg_temp.ok('night 2: online Save applies and keeps the server time',
    (v_r ->> 'applied')::int = 1
    and (select client_marked_at from public.hostel_night_attendance where student_id = v_s[3] and date = v_today) = now(), v_r::text);
  v_r := pg_temp.night(t_teacher, d_phone, v_h, v_s[3], 'absent', t0);
  perform pg_temp.ok('night 2: the other device''s older mark after the online Save is a conflict',
    pg_temp.reason(v_r) = 'other_device'
    and (select status from public.hostel_night_attendance where student_id = v_s[3] and date = v_today) = 'present', v_r::text);

  -- 3. Old rows and old clients.
  perform public.night_attendance_save(t_teacher, v_h, v_today,
    jsonb_build_array(jsonb_build_object('student_id', v_s[4], 'status', 'present')));
  update public.hostel_night_attendance set client_marked_at = null, device_id = null
  where student_id = v_s[4] and date = v_today;
  v_r := pg_temp.night(t_teacher, d_phone, v_h, v_s[4], 'absent', t0);
  perform pg_temp.ok('night 3: an old row with nulls keeps the old rule (applies)',
    (v_r ->> 'applied')::int = 1, v_r::text);
  v_r := pg_temp.night(t_teacher, null, v_h, v_s[1], 'absent', t0);
  perform pg_temp.ok('night 3: an old client without a device id keeps the old rule (applies)',
    (v_r ->> 'applied')::int = 1, v_r::text);
  perform pg_temp.night(t_teacher, d_pc, v_h, v_s[1], 'present', t5);

  -- 4. Someone else.
  perform pg_temp.night(t_manager, d_pc, v_h, v_s[5], 'sick', null);
  v_r := pg_temp.night(t_teacher, d_phone, v_h, v_s[5], 'present', t0);
  perform pg_temp.ok('night 4: the warden''s older mark over the Manager''s is "other user"',
    pg_temp.reason(v_r) = 'other_user'
    and (select status from public.hostel_night_attendance where student_id = v_s[5] and date = v_today) = 'sick', v_r::text);

  -- 5. Same values from the other device.
  perform pg_temp.night(t_teacher, d_phone, v_h, v_s[6], 'absent', t0);
  v_r := pg_temp.night(t_teacher, d_pc, v_h, v_s[6], 'absent', t5);
  select * into v_row from public.hostel_night_attendance where student_id = v_s[6] and date = v_today;
  perform pg_temp.ok('night 5: same values: skipped, time and device move on',
    (v_r ->> 'skipped')::int = 1 and (v_r ->> 'applied')::int = 0
    and v_row.status = 'absent' and v_row.device_id = d_pc and v_row.client_marked_at = t5, v_r::text);

  perform pg_temp.night(t_teacher, d_phone, v_h, v_s[8], 'present', t0);
  perform pg_temp.night(t_teacher, d_phone, v_h, v_s[8], 'present', t0 + interval '10 minutes');
  v_r := pg_temp.night(t_teacher, d_pc, v_h, v_s[8], 'absent', t5);
  perform pg_temp.ok('night 5: the phone''s 09:10 confirmation beats the PC''s waiting 09:05 mark',
    pg_temp.reason(v_r) = 'other_device'
    and (select status from public.hostel_night_attendance where student_id = v_s[8] and date = v_today) = 'present', v_r::text);

  -- 6. Clamp.
  perform pg_temp.night(t_teacher, d_phone, v_h, v_s[7], 'absent', now() + interval '3 hours');
  perform pg_temp.ok('night 6: a future client time is clamped',
    (select client_marked_at <= clock_timestamp() from public.hostel_night_attendance
     where student_id = v_s[7] and date = v_today));

  -- 7. Another school.
  e_h := public.hostel_save(e_owner, null, '{"name":"E148 Hostel","hostel_type":"mixed","monthly_fee_paisa":1}');
  e_room := public.hostel_room_save(e_owner, null, e_h, '{"room_no":"E","capacity":1}');
  select id into e_bed from public.hostel_beds where room_id = e_room;
  e_s := public.student_save(e_owner, null, format('{"student_no":"E148-N1","joined_on":"2025-04-14","class_id":"%s","full_name":"E148 Boarder"}',
    public.academic_save(e_owner, 'classes', null, '{"name":"E148 Class 9","display_order":9}'))::jsonb);
  perform public.hostel_allocate(e_owner, e_s, e_bed, v_today - 20, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('night 7: another school''s Owner cannot mark this hostel',
    pg_temp.state_of(format('select pg_temp.night(%L, %L, %L, %L, %L, %L)', e_owner, d_pc, v_h, v_s[1], 'absent', now())) <> 'none'
    and (select status from public.hostel_night_attendance where student_id = v_s[1] and date = v_today) = 'present');
  v_r := pg_temp.night(e_owner, d_pc, e_h, e_s, 'present', now());
  perform pg_temp.ok('night 7: the same device in another school changes only that school',
    (v_r ->> 'applied')::int = 1
    and (select count(*) from public.hostel_night_attendance where school_id = v_school and date = v_today) = 8);
  perform pg_temp.ok('night 7/8: another school''s Owner (aal2) reads none of these rows',
    pg_temp.as_user(e_owner, format('select count(*)::text from public.hostel_night_attendance where school_id = %L', v_school)) = '0');
end;
$$;

-- ---------------------------------------------------------------------------
-- Marks (the teacher teaches the subject; theory full 75)
-- ---------------------------------------------------------------------------
do $$
declare
  t_owner constant uuid := 'd1480000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'd1480000-0000-0000-0000-000000000002';
  t_teacher constant uuid := 'd1480000-0000-0000-0000-000000000003';
  e_owner constant uuid := 'd1480000-0000-0000-0000-000000000009';
  v_school constant uuid := 'd1481111-0000-0000-0000-000000000000';
  d_phone constant uuid := 'd148dddd-0000-0000-0000-00000000000a';
  d_pc constant uuid := 'd148dddd-0000-0000-0000-00000000000b';
  t0 timestamptz := now() - interval '2 hours';
  t5 timestamptz := now() - interval '2 hours' + interval '5 minutes';
  v_year uuid; v_start date; v_class uuid; v_sec uuid; v_emp uuid; v_math uuid; v_exam uuid; v_es uuid;
  v_s uuid[] := '{}'; v_id uuid; i integer; v_r jsonb; v_row public.marks;
begin
  v_year := public.academic_year_for(v_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  select employee_id into v_emp from public.profiles where user_id = t_teacher;
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"D148 Class 8","display_order":8}');
  v_sec := public.academic_save(t_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_math := public.academic_save(t_owner, 'subjects', null, '{"name":"D148 Mathematics","code":"D148MTH",
    "theory_full_marks":75,"theory_pass_marks":27,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  perform public.academic_save(t_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  for i in 1..9 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
    values (v_school, 'D148-M' || i, v_start, v_class, v_sec, 'D148 Pupil ' || i)
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;
  perform public.roll_auto_assign(t_owner, v_year, v_class, v_sec);
  v_exam := public.exam_save(t_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 30,
    'end_date', v_start + 35));
  select s.id into v_es from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
  where s.exam_id = v_exam and cs.subject_id = v_math;
  perform public.exam_set_status(t_owner, v_exam, 'open');

  perform pg_temp.ok('marks: new columns are nullable with no default',
    (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'marks'
       and column_name in ('client_marked_at', 'device_id') and is_nullable = 'YES' and column_default is null) = 2);

  -- 1. Phone 09:00 = 40, PC 09:05 = 60, both orders: 60.
  perform pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[1], 60, t5);
  v_r := pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[1], 40, t0);
  select * into v_row from public.marks where exam_subject_id = v_es and student_id = v_s[1] and component = 'theory';
  perform pg_temp.ok('marks 1a: PC first, phone''s older 40 is an "other device" conflict; 60 stays',
    (v_r ->> 'applied')::int = 0 and pg_temp.reason(v_r) = 'other_device'
    and (v_r #>> '{conflicts,0,client_marked_at}')::timestamptz = t5 and (v_r #>> '{conflicts,0,component}') = 'theory'
    and v_row.marks = 60 and v_row.device_id = d_pc and v_row.client_marked_at = t5, v_r::text);
  perform pg_temp.ok('marks 1a: the conflict is audited and the batch keeps the device',
    exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'marks'
            and (after ->> 'device_id')::uuid = d_phone and (after ->> 'other_device')::int = 1)
    and exists (select 1 from public.marks_sync_batches where school_id = v_school and device_id = d_phone));
  perform pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[2], 40, t0);
  v_r := pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[2], 60, t5);
  perform pg_temp.ok('marks 1b: phone first, PC later: 60',
    (v_r ->> 'applied')::int = 1
    and (select marks from public.marks where exam_subject_id = v_es and student_id = v_s[2]) = 60, v_r::text);
  v_r := pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[2], 41, t0);
  perform pg_temp.ok('marks: the same device keeps the old rule', (v_r ->> 'applied')::int = 1, v_r::text);

  -- 2. Online Save.
  perform pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[3], 40, now() + interval '1 day');
  v_r := pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[3], 60, null);
  perform pg_temp.ok('marks 2: online Save applies and keeps the server time',
    (v_r ->> 'applied')::int = 1
    and (select client_marked_at = now() and device_id = d_pc from public.marks
         where exam_subject_id = v_es and student_id = v_s[3]), v_r::text);
  v_r := pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[3], 40, t0);
  perform pg_temp.ok('marks 2: the other device''s older mark after the online Save is a conflict',
    pg_temp.reason(v_r) = 'other_device'
    and (select marks from public.marks where exam_subject_id = v_es and student_id = v_s[3]) = 60, v_r::text);

  -- 3. Old rows and old clients.
  perform public.marks_save(t_teacher, gen_random_uuid(), v_es, v_sec,
    jsonb_build_array(jsonb_build_object('student_id', v_s[4], 'component', 'theory', 'marks', 60)));
  update public.marks set client_marked_at = null, device_id = null
  where exam_subject_id = v_es and student_id = v_s[4];
  v_r := pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[4], 40, t0);
  perform pg_temp.ok('marks 3: an old row with nulls keeps the old rule (applies)',
    (v_r ->> 'applied')::int = 1, v_r::text);
  v_r := pg_temp.mark(t_teacher, null, v_es, v_sec, v_s[1], 40, t0);
  perform pg_temp.ok('marks 3: an old client without a device id keeps the old rule (applies)',
    (v_r ->> 'applied')::int = 1, v_r::text);
  perform pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[1], 60, t5);

  -- 4. Someone else.
  perform pg_temp.mark(t_manager, d_pc, v_es, v_sec, v_s[5], 70, null);
  v_r := pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[5], 40, t0);
  perform pg_temp.ok('marks 4: the teacher''s older mark over the Manager''s is "other user"',
    pg_temp.reason(v_r) = 'other_user'
    and (select marks from public.marks where exam_subject_id = v_es and student_id = v_s[5]) = 70, v_r::text);

  -- 5. Same values from the other device.
  perform pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[6], 40, t0);
  v_r := pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[6], 40, t5);
  select * into v_row from public.marks where exam_subject_id = v_es and student_id = v_s[6];
  perform pg_temp.ok('marks 5: same values: unchanged, time and device move on',
    (v_r ->> 'applied')::int = 0 and (v_r ->> 'unchanged')::int = 1
    and v_row.marks = 40 and v_row.device_id = d_pc and v_row.client_marked_at = t5, v_r::text);
  v_r := pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[6], 50, t0 + interval '3 minutes');
  perform pg_temp.ok('marks 5: so the phone''s 09:03 value cannot beat the PC''s 09:05 confirmation',
    pg_temp.reason(v_r) = 'other_device', v_r::text);

  perform pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[9], 60, t0);
  perform pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[9], 60, t0 + interval '10 minutes');
  v_r := pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[9], 40, t5);
  perform pg_temp.ok('marks 5: the phone''s 09:10 confirmation beats the PC''s waiting 09:05 value',
    pg_temp.reason(v_r) = 'other_device'
    and (select marks from public.marks where exam_subject_id = v_es and student_id = v_s[9]) = 60, v_r::text);

  -- 6. Clamp.
  perform pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[7], 40, now() + interval '1 day');
  perform pg_temp.ok('marks 6: a future client time is clamped to the server time',
    (select client_marked_at = now() from public.marks where exam_subject_id = v_es and student_id = v_s[7]));

  -- Owner correction of a locked sheet is not stopped by the device rule (old rule kept).
  -- Known gap (D-148): clearing a cell deletes the row, so the other device's older mark applies.
  perform pg_temp.mark(t_teacher, d_pc, v_es, v_sec, v_s[8], 60, t5);
  perform public.marks_save(t_teacher, gen_random_uuid(), v_es, v_sec, jsonb_build_array(jsonb_build_object(
    'student_id', v_s[8], 'component', 'theory', 'marks', null, 'client_marked_at', t5)), null, null, d_pc);
  v_r := pg_temp.mark(t_teacher, d_phone, v_es, v_sec, v_s[8], 40, t0);
  perform pg_temp.ok('marks known gap: after a clear the other device''s older value applies (documented)',
    (v_r ->> 'applied')::int = 1, v_r::text);

  -- 7. Another school.
  perform pg_temp.ok('marks 7: another school''s Owner cannot enter these marks',
    pg_temp.state_of(format('select pg_temp.mark(%L, %L, %L, %L, %L, 10, %L)', e_owner, d_pc, v_es, v_sec, v_s[1], now())) = 'P0002'
    and (select marks from public.marks where exam_subject_id = v_es and student_id = v_s[1]) = 60);
  perform pg_temp.ok('marks 7/8: another school''s Owner (aal2) reads none of these marks',
    pg_temp.as_user(e_owner, format('select count(*)::text from public.marks where school_id = %L', v_school)) = '0');
  perform pg_temp.ok('marks 8: the own Owner (aal2) reads the marks with their device',
    pg_temp.as_user(t_owner, format('select count(device_id)::text from public.marks where exam_subject_id = %L', v_es))::int >= 6);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
do $$
declare
  v_fn text;
begin
  foreach v_fn in array array[
    'public.student_attendance_save(uuid, uuid, date, jsonb, text, uuid)',
    'public.student_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid)',
    'public.night_attendance_save(uuid, uuid, date, jsonb, text, uuid)',
    'public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text, uuid)',
    'public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text, uuid)']
  loop
    perform pg_temp.ok('grant: ' || v_fn || ' is service-role only',
      not has_function_privilege('anon', v_fn, 'EXECUTE')
      and not has_function_privilege('authenticated', v_fn, 'EXECUTE')
      and has_function_privilege('service_role', v_fn, 'EXECUTE'));
  end loop;
  foreach v_fn in array array[
    'public.newer_on_other_device(uuid, uuid, timestamptz, uuid, uuid, timestamptz)',
    'public.confirms_on_other_device(uuid, uuid, timestamptz, uuid, uuid, timestamptz)']
  loop
    perform pg_temp.ok('grant: helper ' || v_fn || ' has no app grant',
      not has_function_privilege('anon', v_fn, 'EXECUTE')
      and not has_function_privilege('authenticated', v_fn, 'EXECUTE'));
  end loop;
  perform pg_temp.ok('grant: the old signatures are gone (no ambiguous overload)',
    to_regprocedure('public.student_attendance_save(uuid, uuid, date, jsonb, text)') is null
    and to_regprocedure('public.night_attendance_sync(uuid, uuid, uuid, date, jsonb, text)') is null
    and to_regprocedure('public.marks_save(uuid, uuid, uuid, uuid, jsonb, text, text)') is null);
  perform pg_temp.ok('grant: signed-in users (aal2) cannot call a save function',
    pg_temp.as_user('d1480000-0000-0000-0000-000000000001',
      'select public.night_attendance_save(null, null, null, null)::text') = 'ERROR:42501');
end;
$$;

do $$
begin
  raise notice 'D-148 two-device checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
