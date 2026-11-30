-- T4.5 Phase 4 hardening (D-127): transport start-month gap and automatic end on leave;
-- founder data and the employee ledger only for Owner and Accountant; founder reversal
-- Owner-only; Phase 4 read matrix and grants audit. Own ids only ("Test School H"). Rolled back.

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
  ('f9000000-0000-0000-0000-000000000001', 'owner@h.test'),
  ('f9000000-0000-0000-0000-000000000002', 'manager@h.test'),
  ('f9000000-0000-0000-0000-000000000003', 'acct@h.test'),
  ('f9000000-0000-0000-0000-000000000004', 'teacher@h.test'),
  ('f9000000-0000-0000-0000-000000000005', 'owner@g.test');
insert into public.schools (id, name) values
  ('f9111111-0000-0000-0000-000000000000', 'Test School H'),
  ('f9222222-0000-0000-0000-000000000000', 'Test School G');
insert into public.employees (id, school_id, code, full_name, employment_type, designation, joined_on) values
  ('f9333333-0000-0000-0000-000000000001', 'f9111111-0000-0000-0000-000000000000', 'H-E1', 'Hard Teacher', 'permanent', 'Teacher', '2020-01-01');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f9000000-0000-0000-0000-000000000001', 'f9111111-0000-0000-0000-000000000000', 'H Owner', 'howner'),
  ('f9000000-0000-0000-0000-000000000002', 'f9111111-0000-0000-0000-000000000000', 'H Manager', 'hmanager'),
  ('f9000000-0000-0000-0000-000000000003', 'f9111111-0000-0000-0000-000000000000', 'H Acct', 'hacct'),
  ('f9000000-0000-0000-0000-000000000004', 'f9111111-0000-0000-0000-000000000000', 'H Teacher', 'hteacher'),
  ('f9000000-0000-0000-0000-000000000005', 'f9222222-0000-0000-0000-000000000000', 'G Owner', 'gowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000001', 'owner'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000002', 'manager'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000003', 'accountant'),
  ('f9111111-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000004', 'teacher'),
  ('f9222222-0000-0000-0000-000000000000', 'f9000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'f9000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f9000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f9000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f9000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'f9000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'f9111111-0000-0000-0000-000000000000';
  v_emp constant uuid := 'f9333333-0000-0000-0000-000000000001';
  v_today date := public.kathmandu_today();
  v_now record; v_prev record; v_next record;
  v_year uuid; v_class uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid; v_s4 uuid; v_tuition uuid; v_head uuid;
  v_route uuid; v_a uuid; v_b uuid; v_j jsonb; v_line uuid; v_founder uuid; v_fe jsonb; v_sql text; v_args text;
begin
  select m.bs_year, m.bs_month as month, m.start_date, m.end_date into v_now from public.bs_month_of(v_today) m;
  select m.bs_year, m.bs_month as month, m.start_date, m.end_date into v_prev from public.bs_month_of(v_now.start_date - 1) m;
  select m.bs_year, m.bs_month as month, m.start_date, m.end_date into v_next from public.bs_month_of(v_now.end_date + 1) m;
  v_args := format('%L::date, %L::date', v_now.start_date, v_today);

  v_year := public.academic_year_for(v_school, v_prev.start_date);
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"H Class 1","display_order":1}');
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"H-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Gap One"}', v_class)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"H-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Gap Two"}', v_class)::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"H-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Leave Three"}', v_class)::jsonb);
  v_s4 := public.student_save(t_owner, null, format('{"student_no":"H-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Leave Four"}', v_class)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"H Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_class, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  if public.academic_year_for(v_school, v_now.start_date) <> v_year then
    perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
      'academic_year_id', public.academic_year_for(v_school, v_now.start_date), 'class_id', v_class,
      'fee_head_id', v_tuition, 'amount_paisa', 500000));
  end if;
  v_route := public.transport_route_save(t_owner, null, '{"name":"H Route"}');
  v_a := public.route_stop_save(t_owner, null, v_route, '{"name":"Stop A","fee_paisa":100000}');
  v_b := public.route_stop_save(t_owner, null, v_route, '{"name":"Stop B","fee_paisa":200000}');

  -- 1. Start-month gap (T4.5 note 1): stop A from last month, billed; this month not billed;
  --    stop B asked from next month → starts this month, so this month keeps a transport fee.
  perform public.transport_assign(t_manager, v_s1, v_a, v_prev.bs_year::smallint, v_prev.month);
  perform public.transport_assign(t_manager, v_s2, v_a, v_prev.bs_year::smallint, v_prev.month);
  perform public.transport_assign(t_manager, v_s3, v_a, v_prev.bs_year::smallint, v_prev.month);
  perform public.transport_assign(t_manager, v_s4, v_a, v_next.bs_year::smallint, v_next.month);
  perform public.generate_dues(t_acct, v_prev.bs_year::smallint, v_prev.month, array[v_class], v_prev.start_date + 9, '{}', null, 'idem-h-dues-prev');
  v_head := (select id from public.fee_heads where school_id = v_school and category = 'transport');
  v_line := (select plan_line_id from public.student_transport where student_id = v_s1 and status = 'active');
  v_j := public.transport_assign(t_acct, v_s1, v_b, v_next.bs_year::smallint, v_next.month);
  perform pg_temp.ok('a later start on a new stop moves to the first unbilled month',
    (v_j ->> 'start_moved')::boolean and (v_j ->> 'start_bs_year')::int = v_now.bs_year
    and (v_j ->> 'start_bs_month')::int = v_now.month, v_j::text);
  perform pg_temp.ok('old stop ended with the last billed month',
    (select end_bs_year = v_prev.bs_year and end_bs_month = v_prev.month from public.student_transport
     where student_id = v_s1 and stop_id = v_a));
  perform pg_temp.ok('fee line: new fee from this month (one line)',
    (select amount_paisa = 200000 and valid_from = v_now.start_date and id = v_line
     from public.student_fee_plan_lines where student_id = v_s1 and fee_head_id = v_head and deleted_at is null));
  perform public.generate_dues(t_acct, v_now.bs_year::smallint, v_now.month, array[v_class], v_now.start_date + 9, '{}', null, 'idem-h-dues-now');
  perform pg_temp.ok('no month lost: last month and this month both billed for transport',
    (select count(*) = 2 from public.dues where student_id = v_s1 and fee_head_id = v_head and status <> 'void')
    and (select amount_paisa = 200000 from public.dues where student_id = v_s1 and fee_head_id = v_head and bs_month = v_now.month));
  v_j := public.transport_assign(t_acct, v_s2, v_b, v_now.bs_year::smallint, v_now.month);
  perform pg_temp.ok('a start on the first unbilled month is kept as asked',
    not (v_j ->> 'start_moved')::boolean and (v_j ->> 'start_bs_month')::int = v_now.month, v_j::text);
  v_j := public.transport_assign(t_acct, v_s4, v_a, (v_next.bs_year + case when v_next.month = 12 then 1 else 0 end)::smallint,
    (case when v_next.month = 12 then 1 else v_next.month + 1 end)::smallint);
  perform pg_temp.ok('same stop, later start (postponed) is not moved',
    not (v_j ->> 'start_moved')::boolean, v_j::text);
  perform pg_temp.ok('the moved start is audited',
    (select count(*) from public.audit_logs where table_name = 'student_transport' and record_id = v_s1::text
       and after ->> 'start' = v_now.bs_year || '-' || v_now.month) = 1);

  -- 2. A student who leaves has transport ended automatically (T4.5 note 3).
  perform public.student_deactivate(t_manager, v_s3, 'left', v_today, 'Moved city');
  perform pg_temp.ok('leaving ends transport after the last billed month (this month)',
    not exists (select 1 from public.student_transport where student_id = v_s3 and status = 'active')
    and (select end_bs_year = v_now.bs_year and end_bs_month = v_now.month from public.student_transport where student_id = v_s3)
    and (select valid_to = v_now.end_date from public.student_fee_plan_lines p join public.student_transport t
         on t.plan_line_id = p.id where t.student_id = v_s3 and p.deleted_at is null));
  perform pg_temp.ok('the automatic end is audited',
    exists (select 1 from public.audit_logs where table_name = 'student_transport' and record_id = v_s3::text
            and action = 'end_on_leave' and user_id = t_manager));
  perform public.student_deactivate(t_owner, v_s4, 'tc_issued', v_today, 'TC', 'TC-H-1');
  perform pg_temp.ok('never billed: the transport fee line is removed on leaving',
    not exists (select 1 from public.student_transport where student_id = v_s4 and status = 'active')
    and not exists (select 1 from public.student_fee_plan_lines where student_id = v_s4 and fee_head_id = v_head and deleted_at is null));
  perform public.student_readmit(t_owner, v_s3, v_today, v_class, null, null::smallint, 'Came back');
  perform pg_temp.ok('re-admission does not restart transport',
    not exists (select 1 from public.student_transport where student_id = v_s3 and status = 'active'));

  -- 3. Founder data and employee ledger: Owner and Accountant only (D-127).
  v_founder := public.founder_save(t_owner, null, '{"name":"H Founder"}');
  perform public.post_opening_balance(t_acct, 'cash', null, v_now.start_date, 1000000, null, null, 'idem-h-open-cash');
  v_fe := public.post_founder_entry(t_owner, v_founder, v_today, 'capital_in', 500000, 'cash', null, null, null, 'idem-h-fe-1');
  perform public.post_opening_balance(t_acct, 'employee', v_emp, v_now.start_date, 300000, null, null, 'idem-h-open-emp');
  foreach v_sql in array array[
    'select public.list_founders()::text',
    format('select public.list_founder_entries(%L, %L)::text', v_today, v_today),
    format('select public.founder_statement(%L)::text', v_founder),
    format('select public.ledger_lines(null, ''employee'', %L)::text', v_emp),
    format('select public.ledger_lines(null, ''founder'', %L)::text', v_founder),
    format('select public.ledger_lines(%L)::text', public.system_account(v_school, 'employee_advances'))] loop
    perform pg_temp.ok('Owner and Accountant read, Manager and Teacher do not: ' || left(v_sql, 50),
      pg_temp.as_user(t_owner, v_sql) is not null and pg_temp.as_user(t_acct, v_sql) is not null
      and pg_temp.as_user(t_manager, v_sql) is null and pg_temp.as_user(t_teacher, v_sql) is null);
  end loop;
  perform pg_temp.ok('the Manager still reads a student ledger and the cash ledger',
    pg_temp.as_user(t_manager, format('select public.ledger_lines(null, ''student'', %L)::text', v_s1)) is not null
    and pg_temp.as_user(t_manager, format('select public.ledger_lines(%L)::text', public.system_account(v_school, 'cash'))) is not null);
  perform pg_temp.ok('employee ledger report: Owner and Accountant only',
    (pg_temp.as_user(t_acct, format('select public.report_employee_ledger(%s, %L)::text', v_args,
      jsonb_build_object('employeeId', v_emp)))::jsonb #>> '{totals,closing_paisa}')::bigint = 300000
    and pg_temp.as_user(t_manager, format('select public.report_employee_ledger(%s, %L)::text', v_args,
      jsonb_build_object('employeeId', v_emp))) = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.report_employee_ledger(%s, %L)::text', v_args,
      jsonb_build_object('employeeId', v_emp))) = 'ERROR:42501');
  perform pg_temp.ok('employee ledger export: Manager refused, Accountant audited',
    pg_temp.state_of(format('select public.report_export_log(%L, ''employee-ledger'', ''{}'', 1, 0)', t_manager)) = '42501'
    and pg_temp.state_of(format('select public.report_export_log(%L, ''employee-ledger'', ''{}'', 1, 0)', t_acct)) = 'none'
    and public.report_roles('employee-ledger') = array['owner', 'accountant']::public.app_role[]);
  perform pg_temp.ok('founder tables: Manager reads no rows',
    pg_temp.as_user(t_manager, 'select count(*)::text from public.founders') = '0'
    and pg_temp.as_user(t_manager, 'select count(*)::text from public.founder_entries') = '0'
    and pg_temp.as_user(t_acct, 'select count(*)::text from public.founder_entries') = '1');

  -- 4. Founder reversal is Owner-only (D-127).
  perform pg_temp.ok('Accountant cannot reverse a founder entry; nothing changes',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''wrong amount'')', t_acct,
      (select journal_entry_id from public.founder_entries where id = (v_fe ->> 'id')::uuid))) = '42501'
    and (select status = 'posted' from public.founder_entries where id = (v_fe ->> 'id')::uuid)
    and not exists (select 1 from public.journal_entries where school_id = v_school and source_type = 'reversal'));
  perform pg_temp.ok('Accountant still reverses other entries',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''wrong opening'')', t_acct,
      (select journal_entry_id from public.opening_balances where school_id = v_school and party_type = 'employee'))) = 'none');
  perform public.reverse_entry(t_owner, (select journal_entry_id from public.founder_entries where id = (v_fe ->> 'id')::uuid), 'wrong amount');
  perform pg_temp.ok('Owner reverses the founder entry',
    (select status = 'reversed' from public.founder_entries where id = (v_fe ->> 'id')::uuid));

  -- 5. Phase 4 read matrix (T4.1-T4.4): who gets data.
  perform pg_temp.ok('transport and reminders: O/M/A read, Teacher refused, other school sees nothing',
    pg_temp.as_user(t_manager, 'select public.list_transport_routes()::text') is not null
    and pg_temp.as_user(t_teacher, 'select coalesce(public.list_transport_routes()::text, ''null'')') = 'null'
    and pg_temp.as_user(t_manager, 'select public.outstanding_list()::text') is not null
    and pg_temp.as_user(t_teacher, 'select public.outstanding_list()::text') = 'ERROR:42501'
    and (pg_temp.as_user(t_other, 'select public.outstanding_list()::text')::jsonb ->> 'total')::int = 0
    and (pg_temp.as_user(t_other, 'select public.list_founders()::text')::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('money reports: O/M/A, Teacher refused',
    pg_temp.as_user(t_manager, format('select public.report_day_book(%s)::text', v_args)) is not null
    and pg_temp.as_user(t_manager, format('select public.report_trial_balance(%s)::text', v_args)) is not null
    and pg_temp.as_user(t_teacher, format('select public.report_trial_balance(%s)::text', v_args)) = 'ERROR:42501');

  -- 6. Grants audit of the Phase 4 tables and functions.
  perform pg_temp.ok('Phase 4 tables: RLS on, school_id present, no anon rights, SELECT only for authenticated',
    (select bool_and(c.relrowsecurity) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in
      ('founders', 'founder_entries', 'transport_routes', 'route_stops', 'student_transport', 'reminder_templates', 'collection_reminders'))
    and (select count(*) = 7 from information_schema.columns where table_schema = 'public' and column_name = 'school_id'
         and table_name in ('founders', 'founder_entries', 'transport_routes', 'route_stops', 'student_transport',
                            'reminder_templates', 'collection_reminders'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public'
         and grantee = 'anon' and table_name in ('founders', 'founder_entries', 'transport_routes', 'route_stops',
           'student_transport', 'reminder_templates', 'collection_reminders'))
    and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public'
         and grantee = 'authenticated' and privilege_type <> 'SELECT' and table_name in ('founders', 'founder_entries',
           'transport_routes', 'route_stops', 'student_transport', 'reminder_templates', 'collection_reminders')));
  perform pg_temp.ok('T4.5 internals are closed to app users',
    not has_function_privilege('authenticated', 'public.transport_end_core(uuid, uuid, uuid, smallint, smallint, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.transport_next_unbilled(uuid, uuid, public.student_transport)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.ledger_lines_t4(uuid, text, uuid, date, date, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.report_employee_ledger_t4(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.transport_assign(uuid, uuid, uuid, smallint, smallint, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.ledger_lines(uuid, text, uuid, date, date, integer, integer)', 'EXECUTE'));
end;
$$;

select count(*) || ' phase 4 hardening checks passed' as result from t_results;

rollback;
