-- T1.20 checks: the dashboard gives Owner, Accountant and Manager the money widgets
-- from real data (today, month, cash and banks, dues, payables, stock), gives a
-- Teacher only own classes and subjects (no money), and nothing to anon.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (school "Test School D").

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
  ('ec000000-0000-0000-0000-000000000001', 'owner@d.test'),
  ('ec000000-0000-0000-0000-000000000002', 'manager@d.test'),
  ('ec000000-0000-0000-0000-000000000003', 'acct@d.test'),
  ('ec000000-0000-0000-0000-000000000004', 'teacher@d.test');
insert into public.schools (id, name) values ('ec111111-0000-0000-0000-000000000000', 'Test School D');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ec000000-0000-0000-0000-000000000001', 'ec111111-0000-0000-0000-000000000000', 'D Owner', 'downer'),
  ('ec000000-0000-0000-0000-000000000002', 'ec111111-0000-0000-0000-000000000000', 'D Manager', 'dmanager'),
  ('ec000000-0000-0000-0000-000000000003', 'ec111111-0000-0000-0000-000000000000', 'D Acct', 'dacct'),
  ('ec000000-0000-0000-0000-000000000004', 'ec111111-0000-0000-0000-000000000000', 'D Teacher', 'dteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('ec111111-0000-0000-0000-000000000000', 'ec000000-0000-0000-0000-000000000001', 'owner'),
  ('ec111111-0000-0000-0000-000000000000', 'ec000000-0000-0000-0000-000000000002', 'manager'),
  ('ec111111-0000-0000-0000-000000000000', 'ec000000-0000-0000-0000-000000000003', 'accountant'),
  ('ec111111-0000-0000-0000-000000000000', 'ec000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'ec000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'ec000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'ec000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'ec000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'ec111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_c5 uuid; v_c6 uuid; v_5a uuid; v_5b uuid; v_emp uuid; v_math uuid; v_s1 uuid; v_head uuid; v_sup uuid;
  v_d jsonb; v_sql text;
begin
  v_c5 := public.academic_save(t_owner, 'classes', null, '{"name":"D Class 5","display_order":5}');
  v_c6 := public.academic_save(t_owner, 'classes', null, '{"name":"D Class 6","display_order":6}');
  v_5a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c5)::jsonb);
  v_5b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c5)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"D-T1","full_name":"Class Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_5a, v_emp);
  v_math := public.academic_save(t_owner, 'subjects', null, '{"name":"D Maths","code":"DMATH","subject_type":"compulsory"}');
  perform public.academic_save(t_manager, 'class_subjects', null, jsonb_build_object(
    'class_id', v_c6, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"D-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Kid One"}', v_c5, v_5a)::jsonb);
  perform public.student_save(t_owner, null, format('{"student_no":"D-2","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Kid Two"}', v_c5, v_5a)::jsonb);
  perform public.student_save(t_owner, null, format('{"student_no":"D-3","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Kid Three"}', v_c5, v_5b)::jsonb);

  -- Money: cash opening, a student due, a receipt today, an expense, a credit purchase.
  perform public.post_opening_balance(t_acct, 'cash', null, v_today - 20, 1000000, null, null, 'idem-d-open-cash');
  perform public.post_opening_balance(t_acct, 'student', v_s1, v_today - 20, 500000, null, null, 'idem-d-open-s1');
  perform public.collect_payment(t_acct, v_s1, v_today, 'cash', null, 300000, 0, null, null, null, null, null, null, null, 'idem-d-pay-0001');
  v_head := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"D Power","kind":"expense"}');
  perform public.post_voucher(t_acct, v_today, 'expense', 'NEA', v_head, 50000, 'cash', null, null, null, null, null, 'idem-d-pv-0001');
  v_sup := public.supplier_save(t_acct, null, '{"name":"D Books"}');
  perform public.post_purchase(t_acct, v_sup, v_today, null, jsonb_build_array(
    jsonb_build_object('quantity', 1, 'rate_paisa', 70000, 'head_id', v_head)), 0, 0, null, 'idem-d-pu-0001');

  v_sql := format('select public.dashboard(%L, %L)::text', v_today - 10, v_today + 20);
  v_d := pg_temp.as_user(t_acct, v_sql)::jsonb;
  perform pg_temp.ok('accountant: today collection and money out',
    v_d ->> 'role' = 'office' and (v_d #>> '{today,collected_paisa}')::bigint = 300000
    and (v_d #>> '{today,student_receipts}')::int = 1 and (v_d #>> '{today,paid_out_paisa}')::bigint = 50000, v_d::text);
  perform pg_temp.ok('accountant: cash, dues and payable balances',
    (v_d #>> '{balances,cash_closing_paisa}')::bigint = 1000000 + 300000 - 50000
    and (v_d #>> '{balances,student_receivable_paisa}')::bigint = 200000
    and (v_d #>> '{balances,students_owing}')::int = 1
    and (v_d #>> '{balances,supplier_payable_paisa}')::bigint = 70000, v_d::text);
  perform pg_temp.ok('accountant: month collection and counts',
    (v_d #>> '{month,collected_paisa}')::bigint = 300000 and (v_d #>> '{counts,students}')::int = 3
    and (v_d #>> '{counts,employees}')::int = 1);
  perform pg_temp.ok('owner and manager see the same money widgets',
    pg_temp.as_user(t_owner, v_sql)::jsonb -> 'balances' = v_d -> 'balances'
    and pg_temp.as_user(t_manager, v_sql)::jsonb -> 'today' = v_d -> 'today');
  v_d := pg_temp.as_user(t_teacher, v_sql)::jsonb;
  perform pg_temp.ok('teacher: own section with its students, subjects taught',
    v_d ->> 'role' = 'teacher' and jsonb_array_length(v_d -> 'classes') = 1
    and (v_d #>> '{classes,0,students}')::int = 2 and v_d #>> '{classes,0,section}' = 'A'
    and jsonb_array_length(v_d -> 'subjects') = 1 and v_d #>> '{subjects,0,subject}' = 'D Maths', v_d::text);
  perform pg_temp.ok('teacher: no money in the dashboard',
    not (v_d ? 'balances') and not (v_d ? 'today') and v_d::text not like '%paisa%');
  perform pg_temp.ok('anon cannot call the dashboard',
    not has_function_privilege('anon', 'public.dashboard(date, date)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'Dashboard checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
