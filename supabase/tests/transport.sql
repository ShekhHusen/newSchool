-- T4.2 checks (D-123): routes, stops, rights; assigning a stop writes the Transport fee
-- plan line and the next dues run bills it; changing the stop replaces the amount;
-- ending stops it; capacity warns (never blocks); route list and student detail; grants.
-- Own ids only ("Test School T"). Pass = no error. Rolled back.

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
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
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
  ('f5000000-0000-0000-0000-000000000001', 'owner@t.test'),
  ('f5000000-0000-0000-0000-000000000002', 'manager@t.test'),
  ('f5000000-0000-0000-0000-000000000003', 'acct@t.test'),
  ('f5000000-0000-0000-0000-000000000004', 'teacher@t.test'),
  ('f5000000-0000-0000-0000-000000000005', 'owner@u.test');
insert into public.schools (id, name) values
  ('f5111111-0000-0000-0000-000000000000', 'Test School T'),
  ('f5222222-0000-0000-0000-000000000000', 'Test School U');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f5000000-0000-0000-0000-000000000001', 'f5111111-0000-0000-0000-000000000000', 'T Owner', 'towner'),
  ('f5000000-0000-0000-0000-000000000002', 'f5111111-0000-0000-0000-000000000000', 'T Manager', 'tmanager'),
  ('f5000000-0000-0000-0000-000000000003', 'f5111111-0000-0000-0000-000000000000', 'T Acct', 'tacct'),
  ('f5000000-0000-0000-0000-000000000004', 'f5111111-0000-0000-0000-000000000000', 'T Teacher', 'tteacher'),
  ('f5000000-0000-0000-0000-000000000005', 'f5222222-0000-0000-0000-000000000000', 'U Owner', 'uowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000001', 'owner'),
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000002', 'manager'),
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000003', 'accountant'),
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000004', 'teacher'),
  ('f5222222-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'f5000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f5000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f5000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f5000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'f5000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'f5111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_next record;
  v_year uuid; v_class uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid; v_tuition uuid; v_head uuid;
  v_r1 uuid; v_r2 uuid; v_unused uuid; v_a uuid; v_b uuid; v_c uuid; v_far uuid;
  v_j jsonb; v_line uuid;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  select b.bs_year, m.n::smallint as month, mb.start_date into v_next
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_bs.end_date + 1 between mb.start_date and mb.end_date;

  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"T Class 3","display_order":3}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"T-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Bus One"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"T-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Bus Two"}', v_class)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"T-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Bus Three"}', v_class)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));

  -- 1. Routes and stops: Owner and Manager write; Accountant and Teacher refused.
  v_r1 := public.transport_route_save(t_manager, null, '{"name":"Route A","vehicle_no":"Ba 2 Kha 1234","driver_name":"Hari","driver_phone":"9800000021","capacity":2}');
  v_r2 := public.transport_route_save(t_owner, null, '{"name":"Route B"}');
  v_unused := public.transport_route_save(t_owner, null, '{"name":"Never Used"}');
  perform pg_temp.ok('accountant cannot save a route',
    pg_temp.state_of(format('select public.transport_route_save(%L, null, ''{"name":"X"}'')', t_acct)) = '42501');
  perform pg_temp.ok('teacher cannot save a route',
    pg_temp.state_of(format('select public.transport_route_save(%L, null, ''{"name":"Y"}'')', t_teacher)) = '42501');
  perform pg_temp.ok('duplicate route name refused',
    pg_temp.state_of(format('select public.transport_route_save(%L, null, ''{"name":" route a "}'')', t_owner)) = '23505');
  perform pg_temp.ok('seats above 500 refused',
    pg_temp.state_of(format('select public.transport_route_save(%L, null, ''{"name":"Z","capacity":501}'')', t_owner)) = '22023');
  perform public.transport_route_save(t_owner, v_r1, '{"driver_phone":"9800000022"}');
  perform pg_temp.ok('route edit keeps other fields',
    (select name = 'Route A' and driver_name = 'Hari' and driver_phone = '9800000022' and capacity = 2
     from public.transport_routes where id = v_r1));
  v_a := public.route_stop_save(t_manager, null, v_r1, '{"name":"Lakeside","ward":"6","municipality":"Pokhara","fee_paisa":150000}');
  v_b := public.route_stop_save(t_manager, null, v_r1, '{"name":"Chipledhunga","fee_paisa":200000}');
  v_c := public.route_stop_save(t_owner, null, v_r2, '{"name":"Bagar","fee_paisa":100000}');
  v_far := public.route_stop_save(t_owner, null, v_r2, '{"name":"Far stop","fee_paisa":300000}');
  perform pg_temp.ok('stops ordered as added',
    (select sort_no from public.route_stops where id = v_b) > (select sort_no from public.route_stops where id = v_a));
  perform pg_temp.ok('stop without a fee refused',
    pg_temp.state_of(format('select public.route_stop_save(%L, null, %L, ''{"name":"No fee"}'')', t_owner, v_r1)) = '22023');
  perform pg_temp.ok('duplicate stop name on a route refused',
    pg_temp.state_of(format('select public.route_stop_save(%L, null, %L, ''{"name":"lakeside","fee_paisa":1}'')', t_owner, v_r1)) = '23505');
  perform pg_temp.ok('accountant cannot save a stop',
    pg_temp.state_of(format('select public.route_stop_save(%L, null, %L, ''{"name":"Q","fee_paisa":1}'')', t_acct, v_r1)) = '42501');
  perform pg_temp.ok('another school cannot add a stop to this route',
    pg_temp.state_of(format('select public.route_stop_save(%L, null, %L, ''{"name":"Q","fee_paisa":1}'')', t_other, v_r1)) = 'P0002');
  perform pg_temp.ok('route save is audited',
    (select count(*) from public.audit_logs where table_name = 'transport_routes' and record_id = v_r1::text) = 2);

  -- 2. Assign a stop from this month: fee plan line on the Transport head.
  perform pg_temp.ok('teacher cannot assign transport',
    pg_temp.state_of(format('select public.transport_assign(%L, %L, %L, %s::smallint, %s::smallint)',
      t_teacher, v_s1, v_a, v_bs.bs_year, v_bs.month)) = '42501');
  v_j := public.transport_assign(t_manager, v_s1, v_a, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('assignment answers fee and seats',
    (v_j ->> 'fee_paisa')::bigint = 150000 and (v_j ->> 'route_students')::int = 1
    and not (v_j ->> 'over_capacity')::boolean, v_j::text);
  v_head := (select id from public.fee_heads where school_id = v_school and category = 'transport');
  perform pg_temp.ok('a Transport fee head with its income account was created',
    v_head is not null and (select a.type = 'income' from public.fee_heads h join public.accounts a on a.id = h.income_account_id where h.id = v_head));
  perform pg_temp.ok('fee plan line = stop fee from the start month',
    (select amount_paisa = 150000 and bs_month is null and valid_from = v_bs.start_date and valid_to is null
       and reason like 'Transport: Route A · Lakeside'
     from public.student_fee_plan_lines where student_id = v_s1 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('the fee plan shows transport next to tuition',
    (select count(*) = 2 and sum(amount_paisa) = 650000 from public.fee_plan_for(v_s1, v_year, v_bs.month)));
  perform pg_temp.ok('same stop and month again changes nothing',
    (public.transport_assign(t_acct, v_s1, v_a, v_bs.bs_year::smallint, v_bs.month) ->> 'unchanged')::boolean
    and (select count(*) from public.student_transport where student_id = v_s1) = 1);

  -- 3. Next dues run bills the stop fee (Done when).
  v_j := public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_class], v_bs.start_date + 9, '{}', null, 'idem-t-dues-1');
  perform pg_temp.ok('dues run bills transport for the assigned student',
    (select count(*) = 1 and sum(amount_paisa) = 150000 from public.dues
     where student_id = v_s1 and fee_head_id = v_head and bs_month = v_bs.month and status <> 'void'), v_j::text);
  perform pg_temp.ok('students without transport get no transport due',
    not exists (select 1 from public.dues where student_id = v_s2 and fee_head_id = v_head));
  perform pg_temp.ok('transport income posted to its account',
    public.account_balance_on((select income_account_id from public.fee_heads where id = v_head), v_today) = -150000);

  -- 4. Capacity: warning only.
  perform public.transport_assign(t_manager, v_s2, v_b, v_bs.bs_year::smallint, v_bs.month);
  v_j := public.transport_assign(t_manager, v_s3, v_a, v_next.bs_year::smallint, v_next.month);
  perform pg_temp.ok('over capacity warns but saves',
    (v_j ->> 'over_capacity')::boolean and (v_j ->> 'route_students')::int = 3 and (v_j ->> 'capacity')::int = 2, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.list_transport_routes(null, false, 50, 0)::text')::jsonb;
  perform pg_temp.ok('route list flags the full route and counts',
    (select (r ->> 'over_capacity')::boolean and (r ->> 'students_count')::int = 3 and (r ->> 'stops_count')::int = 2
     from jsonb_array_elements(v_j -> 'rows') r where r ->> 'id' = v_r1::text)
    and (v_j ->> 'total')::int = 3 and (v_j ->> 'students_total')::int = 3, v_j::text);
  perform pg_temp.ok('a start month in the future is billed from then',
    (select valid_from = v_next.start_date from public.student_fee_plan_lines where student_id = v_s3 and fee_head_id = v_head and deleted_at is null)
    and not exists (select 1 from public.fee_plan_for(v_s3, v_year, v_bs.month) f where f.fee_head_id = v_head));

  -- 5. Change stop: old assignment ends with the month before, line gets the new fee.
  v_line := (select plan_line_id from public.student_transport where student_id = v_s1 and status = 'active');
  v_j := public.transport_assign(t_acct, v_s1, v_far, v_next.bs_year::smallint, v_next.month);
  perform pg_temp.ok('changed stop: one line, new fee and start',
    (select count(*) = 1 from public.student_fee_plan_lines where student_id = v_s1 and fee_head_id = v_head and deleted_at is null)
    and (select amount_paisa = 300000 and valid_from = v_next.start_date and id = v_line
         from public.student_fee_plan_lines where student_id = v_s1 and fee_head_id = v_head and deleted_at is null));
  perform pg_temp.ok('old assignment ended with this month',
    (select status = 'ended' and end_bs_year = v_bs.bs_year and end_bs_month = v_bs.month
     from public.student_transport where student_id = v_s1 and stop_id = v_a));
  perform pg_temp.ok('one active assignment per student',
    (select count(*) from public.student_transport where student_id = v_s1 and status = 'active') = 1);
  perform public.money_master_save(t_acct, 'student_fee_plan_lines', v_line, '{"amount_paisa":250000}');
  perform pg_temp.ok('the Fee Plans screen amount can still be changed',
    (select amount_paisa from public.student_fee_plan_lines where id = v_line) = 250000);

  -- 6. End transport: line stops after the last month; ended before the start = removed.
  perform public.transport_end(t_manager, v_s2, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('ended transport: line valid to the end of the last month',
    (select valid_to = v_bs.end_date from public.student_fee_plan_lines p
     join public.student_transport t on t.plan_line_id = p.id where t.student_id = v_s2)
    and not exists (select 1 from public.student_transport where student_id = v_s2 and status = 'active'));
  perform public.transport_end(t_manager, v_s3, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('ended before it started: line removed',
    (select p.deleted_at is not null from public.student_fee_plan_lines p
     join public.student_transport t on t.plan_line_id = p.id where t.student_id = v_s3));
  perform pg_temp.ok('ending twice refused',
    pg_temp.state_of(format('select public.transport_end(%L, %L, %s::smallint, %s::smallint)', t_manager, v_s3, v_bs.bs_year, v_bs.month)) = 'P0002');

  -- 7. Archive and delete.
  perform pg_temp.ok('a used route cannot be deleted',
    pg_temp.state_of(format('select public.transport_delete(%L, ''route'', %L)', t_owner, v_r1)) = 'P0001:IN_USE');
  perform public.transport_delete(t_owner, 'route', v_unused);
  perform pg_temp.ok('unused route soft-deleted',
    (select deleted_at is not null from public.transport_routes where id = v_unused));
  perform public.transport_set_active(t_manager, 'stop', v_c, false);
  perform pg_temp.ok('archived stop takes no new student',
    pg_temp.state_of(format('select public.transport_assign(%L, %L, %L, %s::smallint, %s::smallint)',
      t_manager, v_s2, v_c, v_next.bs_year, v_next.month)) = '22023');
  perform pg_temp.ok('accountant cannot archive a route',
    pg_temp.state_of(format('select public.transport_set_active(%L, ''route'', %L, false)', t_acct, v_r1)) = '42501');

  -- 8. Reads: route students, stops, options, student detail; rights.
  v_j := pg_temp.as_user(t_manager, format('select public.route_students(%L, null, 50, 0)::text', v_r2))::jsonb;
  perform pg_temp.ok('route list: students on the route with stop and fee',
    (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'stop_name' = 'Far stop'
    and (v_j -> 'rows' -> 0 ->> 'fee_paisa')::bigint = 300000 and v_j -> 'route' ->> 'name' = 'Route B', v_j::text);
  v_j := pg_temp.as_user(t_manager, format('select public.route_stops_list(%L)::text', v_r1))::jsonb;
  perform pg_temp.ok('stops list in order with students',
    jsonb_array_length(v_j) = 2 and v_j -> 0 ->> 'name' = 'Lakeside' and (v_j -> 1 ->> 'used')::boolean, v_j::text);
  v_j := pg_temp.as_user(t_manager, 'select public.transport_options()::text')::jsonb;
  perform pg_temp.ok('options list active routes with active stops',
    jsonb_array_length(v_j) = 2
    and (select jsonb_array_length(r -> 'stops') from jsonb_array_elements(v_j) r where r ->> 'name' = 'Route B') = 1, v_j::text);
  v_j := pg_temp.as_user(t_acct, format('select public.student_transport_detail(%L)::text', v_s1))::jsonb;
  perform pg_temp.ok('student detail: current stop and history',
    v_j -> 'current' ->> 'stop_name' = 'Far stop' and (v_j -> 'current' ->> 'plan_amount_paisa')::bigint = 250000
    and jsonb_array_length(v_j -> 'history') = 2, v_j::text);
  perform pg_temp.ok('teacher and another school read nothing',
    pg_temp.as_user(t_teacher, 'select coalesce(public.list_transport_routes()::text, ''null'')') = 'null'
    and pg_temp.as_user(t_teacher, format('select count(*)::text from public.transport_routes where school_id = %L', v_school)) = '0'
    and (pg_temp.as_user(t_other, 'select public.list_transport_routes()::text')::jsonb ->> 'total')::int = 0
    and pg_temp.as_user(t_other, format('select coalesce(public.route_students(%L)::text, ''null'')', v_r1)) = 'null');
  perform pg_temp.ok('assignment is audited',
    (select count(*) from public.audit_logs where table_name = 'student_transport' and record_id = v_s1::text) = 2);
  perform pg_temp.ok('app roles cannot call the write functions',
    not has_function_privilege('authenticated', 'public.transport_assign(uuid, uuid, uuid, smallint, smallint, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.transport_route_save(uuid, uuid, jsonb, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.list_transport_routes(text, boolean, integer, integer)', 'EXECUTE'));
  perform pg_temp.ok('owner cannot write the tables directly',
    pg_temp.as_user(t_owner, format('update public.route_stops set fee_paisa = 1 where id = %L returning 1', v_a)) = 'ERROR:42501');
end;
$$;

select count(*) || ' transport checks passed' as result from t_results;

rollback;
