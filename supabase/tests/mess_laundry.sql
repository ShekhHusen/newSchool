-- T6.3 checks (D-135): mess plans (who writes, archive / delete), assigning a plan writes the
-- Mess fee line and the dues run bills it, change (start moved to the first unbilled
-- month), stop (never before the last month billed; never billed = line removed), leave
-- trigger; weekly menu (O/M write, office and wardens read); laundry log (warden own hostel,
-- O/M any; Accountant, plain Teacher, other-hostel warden, other school refused; return with
-- missing items needs a note, cancel needs a reason); paged lists with totals; RLS; grants.
-- Own ids only ("Test School M6"). Pass = no error. Rolled back.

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
  ('f8000000-0000-0000-0000-000000000001', 'owner@m6.test'),
  ('f8000000-0000-0000-0000-000000000002', 'manager@m6.test'),
  ('f8000000-0000-0000-0000-000000000003', 'acct@m6.test'),
  ('f8000000-0000-0000-0000-000000000004', 'teacher@m6.test'),
  ('f8000000-0000-0000-0000-000000000005', 'warden1@m6.test'),
  ('f8000000-0000-0000-0000-000000000006', 'warden2@m6.test'),
  ('f8000000-0000-0000-0000-000000000007', 'owner@z6.test');
insert into public.schools (id, name) values
  ('f8111111-0000-0000-0000-000000000000', 'Test School M6'),
  ('f8222222-0000-0000-0000-000000000000', 'Test School Z6');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f8000000-0000-0000-0000-000000000001', 'f8111111-0000-0000-0000-000000000000', 'M6 Owner', 'm6owner'),
  ('f8000000-0000-0000-0000-000000000002', 'f8111111-0000-0000-0000-000000000000', 'M6 Manager', 'm6manager'),
  ('f8000000-0000-0000-0000-000000000003', 'f8111111-0000-0000-0000-000000000000', 'M6 Acct', 'm6acct'),
  ('f8000000-0000-0000-0000-000000000004', 'f8111111-0000-0000-0000-000000000000', 'M6 Teacher', 'm6teacher'),
  ('f8000000-0000-0000-0000-000000000005', 'f8111111-0000-0000-0000-000000000000', 'M6 Warden One', 'm6warden1'),
  ('f8000000-0000-0000-0000-000000000006', 'f8111111-0000-0000-0000-000000000000', 'M6 Warden Two', 'm6warden2'),
  ('f8000000-0000-0000-0000-000000000007', 'f8222222-0000-0000-0000-000000000000', 'Z6 Owner', 'z6owner');
insert into public.user_roles (school_id, user_id, role) values
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000001', 'owner'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000002', 'manager'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000003', 'accountant'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000004', 'teacher'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000005', 'teacher'),
  ('f8111111-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000006', 'teacher'),
  ('f8222222-0000-0000-0000-000000000000', 'f8000000-0000-0000-0000-000000000007', 'owner');

do $$
declare
  t_owner constant uuid := 'f8000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f8000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f8000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f8000000-0000-0000-0000-000000000004';
  t_w1 constant uuid := 'f8000000-0000-0000-0000-000000000005';
  t_w2 constant uuid := 'f8000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'f8000000-0000-0000-0000-000000000007';
  v_school constant uuid := 'f8111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_next record; v_after record;
  v_year uuid; v_class uuid; v_head uuid;
  v_full uuid; v_lunch uuid; v_unused uuid; v_xplan uuid;
  v_s1 uuid; v_s2 uuid; v_s3 uuid; v_leaver uuid; v_day uuid;
  v_h1 uuid; v_h2 uuid; v_r1 uuid; v_r2 uuid; v_bed uuid[]; v_bed2 uuid[];
  v_l1 uuid; v_l2 uuid; v_l3 uuid;
  v_j jsonb;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_next
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_bs.end_date + 1 between mb.start_date and mb.end_date;
  select b.bs_year, m.n::smallint as month, mb.start_date into v_after
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_next.end_date + 1 between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"M6 Class 7","display_order":7}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"M6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Mess One","gender":"male"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"M6-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Mess Two","gender":"male"}', v_class)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"M6-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Mess Three","gender":"female"}', v_class)::jsonb);
  v_leaver := public.student_save(t_owner, null, format('{"student_no":"M6-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Mess Leaver","gender":"male"}', v_class)::jsonb);
  v_day := public.student_save(t_owner, null, format('{"student_no":"M6-5","joined_on":"2025-04-14","class_id":"%s","full_name":"Mess Day Scholar"}', v_class)::jsonb);

  -- 1. Plans: Owner / Manager write; Accountant, Teacher, warden refused.
  v_full := public.mess_plan_save(t_manager, null, '{"name":"Full board","monthly_fee_paisa":600000}');
  v_lunch := public.mess_plan_save(t_owner, null, '{"name":"Lunch only","monthly_fee_paisa":200000,"note":"Day scholars"}');
  v_unused := public.mess_plan_save(t_owner, null, '{"name":"Never used","monthly_fee_paisa":0}');
  v_xplan := public.mess_plan_save(t_other, null, '{"name":"Other school plan","monthly_fee_paisa":1}');
  perform pg_temp.ok('accountant, teacher cannot save a plan',
    pg_temp.state_of(format('select public.mess_plan_save(%L, null, ''{"name":"A","monthly_fee_paisa":1}'')', t_acct)) = '42501'
    and pg_temp.state_of(format('select public.mess_plan_save(%L, null, ''{"name":"B","monthly_fee_paisa":1}'')', t_teacher)) = '42501');
  perform pg_temp.ok('duplicate name and missing fee refused',
    pg_temp.state_of(format('select public.mess_plan_save(%L, null, ''{"name":" full BOARD ","monthly_fee_paisa":1}'')', t_owner)) = '23505'
    and pg_temp.state_of(format('select public.mess_plan_save(%L, null, ''{"name":"C"}'')', t_owner)) = '22023');
  perform pg_temp.ok('plan save audited',
    (select count(*) from public.audit_logs where table_name = 'mess_plans' and record_id = v_full::text) = 1);

  -- 2. Assign: fee line on the Mess head from the start month; the dues run bills it.
  perform pg_temp.ok('accountant, warden, teacher cannot assign',
    pg_temp.state_of(format('select public.mess_assign(%L, %L, %L, %s::smallint, %s::smallint)', t_acct, v_s1, v_full, v_bs.bs_year, v_bs.month)) = '42501'
    and pg_temp.state_of(format('select public.mess_assign(%L, %L, %L, %s::smallint, %s::smallint)', t_teacher, v_s1, v_full, v_bs.bs_year, v_bs.month)) = '42501');
  perform pg_temp.ok('another school cannot use this plan or student',
    pg_temp.state_of(format('select public.mess_assign(%L, %L, %L, %s::smallint, %s::smallint)', t_other, v_s1, v_xplan, v_bs.bs_year, v_bs.month)) = 'P0002'
    and pg_temp.state_of(format('select public.mess_assign(%L, %L, %L, %s::smallint, %s::smallint)', t_owner, v_s1, v_xplan, v_bs.bs_year, v_bs.month)) = 'P0002');
  v_j := public.mess_assign(t_manager, v_s1, v_full, v_bs.bs_year::smallint, v_bs.month);
  v_head := (select id from public.fee_heads where school_id = v_school and category = 'mess');
  perform pg_temp.ok('a Mess Fee head (category mess) was made',
    (select name = 'Mess Fee' from public.fee_heads where id = v_head));
  perform pg_temp.ok('fee line: plan fee from the start month',
    (select amount_paisa = 600000 and valid_from = v_bs.start_date and valid_to is null and reason = 'Mess: Full board'
     from public.student_fee_plan_lines where student_id = v_s1 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('the same plan again is unchanged',
    (public.mess_assign(t_owner, v_s1, v_full, v_bs.bs_year::smallint, v_bs.month) ->> 'unchanged')::boolean);
  perform public.mess_assign(t_owner, v_day, v_lunch, v_bs.bs_year::smallint, v_bs.month);
  perform public.mess_assign(t_owner, v_s2, v_lunch, v_next.bs_year::smallint, v_next.month);
  perform public.mess_assign(t_owner, v_leaver, v_full, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('a day scholar can take a plan (lunch)',
    exists (select 1 from public.student_mess where student_id = v_day and status = 'active'));
  v_j := public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-m6-dues-1');
  perform pg_temp.ok('the dues run bills the mess fee this month',
    (select amount_paisa = 600000 from public.dues where student_id = v_s1 and fee_head_id = v_head
       and bs_month = v_bs.month and status <> 'void'), v_j::text);
  -- Change with a start two months on: moved to next month (the first unbilled), no gap.
  v_j := public.mess_assign(t_manager, v_s1, v_lunch, v_after.bs_year::smallint, v_after.month);
  perform pg_temp.ok('change: start moved to the first unbilled month',
    (v_j ->> 'start_moved')::boolean and (v_j ->> 'start_bs_month')::int = v_next.month
    and (select amount_paisa = 200000 and valid_from = v_next.start_date from public.student_fee_plan_lines
         where student_id = v_s1 and fee_head_id = v_head and deleted_at is null), v_j::text);
  perform pg_temp.ok('change: history kept and the posted due unchanged',
    (select count(*) from public.student_mess where student_id = v_s1) = 2
    and (select status = 'ended' and end_reason = 'changed' from public.student_mess where student_id = v_s1 and plan_id = v_full)
    and (select amount_paisa = 600000 from public.dues where student_id = v_s1 and fee_head_id = v_head and bs_month = v_bs.month and status <> 'void'));
  perform pg_temp.ok('an archived plan cannot be given',
    pg_temp.state_of(format('select public.mess_plan_set_active(%L, %L, false)', t_owner, v_unused)) = 'ok'
    and pg_temp.state_of(format('select public.mess_assign(%L, %L, %L, %s::smallint, %s::smallint)', t_owner, v_s3, v_unused, v_bs.bs_year, v_bs.month)) = '22023');

  -- 3. Stop: never before the last month billed; never billed = removed.
  v_j := public.mess_stop(t_owner, v_day, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('stop this month (billed): the line ends with this month',
    (select valid_to = v_bs.end_date from public.student_fee_plan_lines where student_id = v_day and fee_head_id = v_head and deleted_at is null)
    and (select status = 'ended' and end_reason = 'stopped' from public.student_mess where student_id = v_day));
  v_j := public.mess_stop(t_owner, v_s2, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('stop before the start, never billed: the line is removed',
    (v_j ->> 'fee_line_removed')::boolean
    and not exists (select 1 from public.student_fee_plan_lines where student_id = v_s2 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('stop twice: not found; accountant cannot stop',
    pg_temp.state_of(format('select public.mess_stop(%L, %L, %s::smallint, %s::smallint)', t_owner, v_s2, v_bs.bs_year, v_bs.month)) = 'P0002'
    and pg_temp.state_of(format('select public.mess_stop(%L, %L, %s::smallint, %s::smallint)', t_acct, v_s1, v_bs.bs_year, v_bs.month)) = '42501');

  -- 4. Leave: stopped after the last month billed.
  perform public.student_deactivate(t_manager, v_leaver, 'left', v_today, 'Moved city');
  perform pg_temp.ok('left: plan ended, line ends with the last billed month, audited',
    (select status = 'ended' and end_reason = 'left' from public.student_mess where student_id = v_leaver)
    and (select valid_to = v_bs.end_date from public.student_fee_plan_lines where student_id = v_leaver and fee_head_id = v_head and deleted_at is null)
    and exists (select 1 from public.audit_logs where table_name = 'student_mess' and record_id = v_leaver::text and action = 'end_on_leave'));

  -- 5. Delete: used → IN_USE; unused → soft-deleted.
  perform pg_temp.ok('a used plan cannot be deleted', pg_temp.state_of(format('select public.mess_plan_delete(%L, %L)', t_owner, v_full)) = 'P0001:IN_USE');
  perform public.mess_plan_delete(t_owner, v_unused);
  perform pg_temp.ok('an unused plan is deleted', (select deleted_at is not null from public.mess_plans where id = v_unused));

  -- 6. Reads: office (Accountant too) sees plans and students; Teacher, warden, another school not.
  v_j := pg_temp.as_user(t_acct, 'select public.list_mess_plans()::text')::jsonb;
  perform pg_temp.ok('accountant lists the plans with students', (v_j ->> 'total')::int = 2, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.mess_students()::text')::jsonb;
  perform pg_temp.ok('students on plans with the fee total of the filter',
    (v_j ->> 'total')::int = 1 and (v_j ->> 'fee_total_paisa')::bigint = 200000, v_j::text);
  perform pg_temp.ok('teacher refused plans, students and detail',
    pg_temp.as_user(t_teacher, 'select public.list_mess_plans()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.mess_students()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.student_mess_detail(%L)::text', v_s1)) = 'ERROR:42501');
  perform pg_temp.ok('another school sees only its own plan; this school''s student is null',
    (pg_temp.as_user(t_other, 'select public.list_mess_plans()::text')::jsonb ->> 'total')::int = 1
    and pg_temp.as_user(t_other, format('select public.student_mess_detail(%L)::text', v_s1)) is null);
  perform pg_temp.ok('detail: the student''s plan history',
    jsonb_array_length(pg_temp.as_user(t_owner, format('select public.student_mess_detail(%L)::text', v_s1))::jsonb -> 'history') = 2);

  -- Hostels and wardens for the menu and laundry.
  v_h1 := public.hostel_save(t_owner, null, '{"name":"M6 Boys","hostel_type":"boys","monthly_fee_paisa":1}');
  v_h2 := public.hostel_save(t_owner, null, '{"name":"M6 Girls","hostel_type":"girls","monthly_fee_paisa":1}');
  v_r1 := public.hostel_room_save(t_owner, null, v_h1, '{"room_no":"B1","capacity":2}');
  v_r2 := public.hostel_room_save(t_owner, null, v_h2, '{"room_no":"G1","capacity":2}');
  select array_agg(id order by bed_no) into v_bed from public.hostel_beds where room_id = v_r1;
  select array_agg(id order by bed_no) into v_bed2 from public.hostel_beds where room_id = v_r2;
  perform public.hostel_allocate(t_owner, v_s1, v_bed[1], v_today - 10, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_s2, v_bed[2], v_today - 10, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_s3, v_bed2[1], v_today - 10, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_warden_add(t_owner, v_h1, null, t_w1);
  perform public.hostel_warden_add(t_owner, v_h2, null, t_w2);
  perform pg_temp.ok('a warden does not see mess plans or students (fee part)',
    pg_temp.as_user(t_w1, 'select public.list_mess_plans()::text') = 'ERROR:42501');

  -- 7. Weekly menu.
  perform public.mess_menu_save(t_manager, '[{"weekday":0,"meal":"breakfast","items":"Tea, bread, egg"},{"weekday":0,"meal":"dinner","items":"Rice, dal, vegetables"},{"weekday":3,"meal":"lunch","items":"Noodles"}]');
  perform pg_temp.ok('menu saved (3 cells), audited',
    (select count(*) from public.mess_menu where school_id = v_school) = 3
    and exists (select 1 from public.audit_logs where table_name = 'mess_menu' and user_id = t_manager));
  perform public.mess_menu_save(t_owner, '[{"weekday":3,"meal":"lunch","items":""},{"weekday":0,"meal":"dinner","items":"Rice, chicken"}]');
  perform pg_temp.ok('empty items remove a cell; a cell is replaced',
    (select count(*) from public.mess_menu where school_id = v_school) = 2
    and (select items = 'Rice, chicken' from public.mess_menu where school_id = v_school and weekday = 0 and meal = 'dinner'));
  perform pg_temp.ok('bad meal or day refused; warden / accountant cannot write the menu',
    pg_temp.state_of(format('select public.mess_menu_save(%L, ''[{"weekday":7,"meal":"lunch","items":"x"}]'')', t_owner)) = '22023'
    and pg_temp.state_of(format('select public.mess_menu_save(%L, ''[{"weekday":1,"meal":"brunch","items":"x"}]'')', t_owner)) = '22023'
    and pg_temp.state_of(format('select public.mess_menu_save(%L, ''[{"weekday":1,"meal":"lunch","items":"x"}]'')', t_w1)) = '42501'
    and pg_temp.state_of(format('select public.mess_menu_save(%L, ''[{"weekday":1,"meal":"lunch","items":"x"}]'')', t_acct)) = '42501');
  perform pg_temp.ok('menu read by the warden and the accountant; teacher refused; other school its own (empty)',
    jsonb_array_length(pg_temp.as_user(t_w1, 'select public.mess_menu_get()::text')::jsonb -> 'rows') = 2
    and jsonb_array_length(pg_temp.as_user(t_acct, 'select public.mess_menu_get()::text')::jsonb -> 'rows') = 2
    and pg_temp.as_user(t_teacher, 'select public.mess_menu_get()::text') = 'ERROR:42501'
    and jsonb_array_length(pg_temp.as_user(t_other, 'select public.mess_menu_get()::text')::jsonb -> 'rows') = 0);

  -- 8. Laundry.
  v_l1 := public.laundry_add(t_w1, v_h1, v_s1, v_today - 2, 8, 'School uniform');
  v_l2 := public.laundry_add(t_w1, v_h1, v_s2, v_today, 5);
  v_l3 := public.laundry_add(t_manager, v_h2, v_s3, v_today, 4);
  perform pg_temp.ok('warden 2 cannot log the boys hostel; accountant and teacher refused',
    pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 3)', t_w2, v_h1, v_s1, v_today)) = '42501'
    and pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 3)', t_acct, v_h1, v_s1, v_today)) = '42501'
    and pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 3)', t_teacher, v_h1, v_s1, v_today)) = '42501');
  perform pg_temp.ok('a student of another hostel, a future date, 0 items refused',
    pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 3)', t_w1, v_h1, v_s3, v_today)) = '22023'
    and pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 3)', t_w1, v_h1, v_s1, v_today + 1)) = '22023'
    and pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 0)', t_w1, v_h1, v_s1, v_today)) = '22023');
  perform pg_temp.ok('another school cannot log here',
    pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 3)', t_other, v_h1, v_s1, v_today)) = 'P0002');
  perform pg_temp.ok('return with fewer items needs a note',
    pg_temp.state_of(format('select public.laundry_close(%L, %L, ''return'', %L, 7, null)', t_w1, v_l1, v_today)) = '22023');
  perform public.laundry_close(t_w1, v_l1, 'return', v_today, 7, 'One shirt missing');
  perform pg_temp.ok('returned with the missing note; returning again refused',
    (select status = 'returned' and returned_count = 7 and issue = 'One shirt missing' from public.laundry_logs where id = v_l1)
    and pg_temp.state_of(format('select public.laundry_close(%L, %L, ''return'', %L, 8, null)', t_w1, v_l1, v_today)) = '22023');
  perform pg_temp.ok('warden 2 cannot return a boys entry; cancel needs a reason',
    pg_temp.state_of(format('select public.laundry_close(%L, %L, ''return'', %L, 5, null)', t_w2, v_l2, v_today)) = '42501'
    and pg_temp.state_of(format('select public.laundry_close(%L, %L, ''cancel'', null, null, ''x'')', t_w1, v_l2)) = '22023');
  perform public.laundry_close(t_w1, v_l2, 'cancel', null, null, 'Wrong student');
  perform pg_temp.ok('cancelled with the reason, audited',
    (select status = 'cancelled' and cancel_reason = 'Wrong student' from public.laundry_logs where id = v_l2)
    and exists (select 1 from public.audit_logs where table_name = 'laundry_logs' and record_id = v_l2::text and action = 'cancel'));
  v_j := pg_temp.as_user(t_owner, format('select public.laundry_list(%L, %L)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('owner list: every hostel, totals of the filter',
    (v_j ->> 'total')::int = 3 and (v_j -> 'totals' ->> 'given')::int = 1 and (v_j -> 'totals' ->> 'returned')::int = 1
    and (v_j -> 'totals' ->> 'items_out')::int = 4 and (v_j -> 'totals' ->> 'with_issue')::int = 1, v_j::text);
  v_j := pg_temp.as_user(t_w2, format('select public.laundry_list(%L, %L)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('warden 2 list: only the girls hostel', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'hostel_name' = 'M6 Girls', v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.laundry_list(%L, %L, ''{"status":"given"}'', 1, 0)::text', v_today - 7, v_today))::jsonb;
  perform pg_temp.ok('status filter and paging', (v_j ->> 'total')::int = 1 and jsonb_array_length(v_j -> 'rows') = 1);
  perform pg_temp.ok('accountant and teacher refused the laundry list',
    pg_temp.as_user(t_acct, format('select public.laundry_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.laundry_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501');
  v_j := pg_temp.as_user(t_w1, format('select public.laundry_student_options(%L, ''mess'')::text', v_h1))::jsonb;
  perform pg_temp.ok('picker: warden 1 gets the boys roster, nothing of the girls hostel',
    jsonb_array_length(v_j -> 'rows') = 2
    and jsonb_array_length(pg_temp.as_user(t_w1, format('select public.laundry_student_options(%L)::text', v_h2))::jsonb -> 'rows') = 0, v_j::text);
  perform pg_temp.ok('RLS: warden 1 sees only boys laundry; accountant no laundry rows but the plans',
    pg_temp.as_user(t_w1, format('select count(*)::text from public.laundry_logs where hostel_id <> %L', v_h1)) = '0'
    and pg_temp.as_user(t_acct, 'select count(*)::text from public.laundry_logs') = '0'
    and pg_temp.as_user(t_acct, format('select count(*)::text from public.mess_plans where school_id = %L and deleted_at is null', v_school))::int = 2
    and pg_temp.as_user(t_w1, 'select count(*)::text from public.mess_plans') = '0'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.mess_menu') = '0'
    and pg_temp.as_user(t_owner, format('update public.mess_plans set name = ''x'' where id = %L returning id::text', v_full)) = 'ERROR:42501');

  -- 9. Grants.
  perform pg_temp.ok('writes service role only, reads authenticated only, helpers closed',
    not has_function_privilege('authenticated', 'public.mess_assign(uuid, uuid, uuid, smallint, smallint, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.laundry_add(uuid, uuid, uuid, date, integer, text, text, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.mess_menu_save(uuid, jsonb, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.laundry_close(uuid, uuid, text, date, integer, text, text)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.laundry_list(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.mess_menu_get()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.mess_end_core(uuid, uuid, uuid, date, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.mess_fee_head(uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.laundry_actor_check(uuid, uuid)', 'EXECUTE'));
  perform pg_temp.ok('tables: RLS on, school_id, select-only for authenticated, nothing for anon',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relname in ('mess_plans', 'student_mess', 'mess_menu', 'laundry_logs') and c.relnamespace = 'public'::regnamespace)
    and (select count(*) from information_schema.columns where table_schema = 'public' and column_name = 'school_id'
         and table_name in ('mess_plans', 'student_mess', 'mess_menu', 'laundry_logs')) = 4
    and not exists (select 1 from information_schema.role_table_grants where table_name in ('mess_plans', 'student_mess', 'mess_menu', 'laundry_logs')
         and ((grantee = 'authenticated' and privilege_type <> 'SELECT') or grantee = 'anon')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
