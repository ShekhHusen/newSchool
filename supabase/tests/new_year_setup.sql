-- T3.9b checks: new-year setup copy: preview counts, copy of fee structures, year-end
-- plan lines and concessions, class teachers, routine, holidays as drafts on the same BS day;
-- never overwrites, idempotent second run, old year untouched, sections by role, report and
-- audit, refusals and grants. Own ids only. Rolled back.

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
  set local role authenticated;
  execute p_sql into v;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;

create function pg_temp.error_as(p_role text, p_sql text) returns text
language plpgsql as $$
begin
  begin
    execute format('set local role %I', p_role);
    execute p_sql;
    reset role;
  exception when others then
    reset role;
    return sqlstate;
  end;
  return 'none';
end;
$$;

insert into auth.users (id, email) values
  ('e3a00000-0000-0000-0000-000000000001', 'owner@g3a.test'),
  ('e3a00000-0000-0000-0000-000000000002', 'manager@g3a.test'),
  ('e3a00000-0000-0000-0000-000000000003', 'acct@g3a.test'),
  ('e3a00000-0000-0000-0000-000000000004', 'teacher@g3a.test'),
  ('e3a00000-0000-0000-0000-000000000009', 'owner@g3as.test');
insert into public.schools (id, name) values
  ('e3a11111-0000-0000-0000-000000000000', 'New Year Test School R'),
  ('e3a22222-0000-0000-0000-000000000000', 'New Year Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3a00000-0000-0000-0000-000000000001', 'e3a11111-0000-0000-0000-000000000000', 'X Owner', 'nowner3a'),
  ('e3a00000-0000-0000-0000-000000000002', 'e3a11111-0000-0000-0000-000000000000', 'X Manager', 'nmanager3a'),
  ('e3a00000-0000-0000-0000-000000000003', 'e3a11111-0000-0000-0000-000000000000', 'X Acct', 'nacct3a'),
  ('e3a00000-0000-0000-0000-000000000004', 'e3a11111-0000-0000-0000-000000000000', 'X Teacher', 'nteacher3a'),
  ('e3a00000-0000-0000-0000-000000000009', 'e3a22222-0000-0000-0000-000000000000', 'XS Owner', 'nsowner3a');
insert into public.user_roles (school_id, user_id, role) values
  ('e3a11111-0000-0000-0000-000000000000', 'e3a00000-0000-0000-0000-000000000001', 'owner'),
  ('e3a11111-0000-0000-0000-000000000000', 'e3a00000-0000-0000-0000-000000000002', 'manager'),
  ('e3a11111-0000-0000-0000-000000000000', 'e3a00000-0000-0000-0000-000000000003', 'accountant'),
  ('e3a11111-0000-0000-0000-000000000000', 'e3a00000-0000-0000-0000-000000000004', 'teacher'),
  ('e3a22222-0000-0000-0000-000000000000', 'e3a00000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3a11111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3a00000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3a00000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3a00000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3a00000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3a00000-0000-0000-0000-000000000009';
  v_from uuid;
  v_to uuid;
  f public.academic_years;
  t public.academic_years;
  v_class uuid;
  v_sec uuid;
  v_emp uuid;
  v_sub uuid;
  v_cs uuid;
  v_head uuid;
  v_st uuid;
  v_hol uuid;
  v_all text[] := array['fee_structures', 'fee_plans', 'concessions', 'class_teachers', 'routine', 'holidays'];
  v_j jsonb;
  v_draft uuid;
begin
  v_to := public.academic_year_for(r_school, public.kathmandu_today());
  select * into t from public.academic_years where id = v_to;
  v_from := public.academic_year_for(r_school, t.start_date - 1);
  select * into f from public.academic_years where id = v_from;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G3A Class 3","display_order":3}');
  v_sec := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_emp := public.employee_save(r_manager, null, '{"code":"G3A-T","full_name":"Fake Copy Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_sub := public.academic_save(r_owner, 'subjects', null, '{"name":"G3A Science","code":"G3ASCI"}');
  v_cs := public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_sub));
  insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id)
  values (r_school, v_from, v_class, v_sec, v_emp);
  perform public.routine_save(r_manager, null, jsonb_build_object('academic_year_id', v_from, 'class_id', v_class,
    'section_id', v_sec, 'weekday', 1, 'period_no', 1, 'start_time', '10:00', 'end_time', '10:40', 'class_subject_id', v_cs));
  insert into public.fee_heads (school_id, name, income_account_id)
  values (r_school, 'G3A Tuition', (select id from public.accounts where school_id = r_school order by code limit 1))
  returning id into v_head;
  insert into public.fee_structure_lines (school_id, academic_year_id, class_id, fee_head_id, amount_paisa)
  values (r_school, v_from, v_class, v_head, 150000);
  insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
  values (r_school, 'G3A-1', f.start_date, v_class, v_sec, 'Asha Copy') returning id into v_st;
  insert into public.student_fee_plan_lines (school_id, student_id, fee_head_id, bs_month, amount_paisa, reason, valid_from, valid_to) values
    (r_school, v_st, v_head, null, 120000, 'Agreed fee for this year', f.start_date, f.end_date),
    (r_school, v_st, v_head, 1, 999, 'Open-ended line', f.start_date, null);
  insert into public.concessions (school_id, student_id, concession_type, value_kind, percent_bp, valid_from, valid_to, reason)
  values (r_school, v_st, 'scholarship', 'percent', 2500, f.start_date, f.end_date, 'Merit scholarship');
  insert into public.calendar_events (school_id, title, start_date, end_date, is_holiday)
  values (r_school, 'G3A Festival', f.start_date + 40, f.start_date + 42, true) returning id into v_hol;

  -- 1. Preview counts; sections by role.
  v_j := pg_temp.as_user(r_owner, format('select public.new_year_preview(%L, %L, %L)::text', v_from, v_to, v_all))::jsonb;
  perform pg_temp.ok('preview: 1 of each (open-ended plan line carries by itself)',
    v_j = '{"fee_structures":1,"fee_plans":1,"concessions":1,"class_teachers":1,"routine":1,"holidays":1}'::jsonb, v_j::text);
  perform pg_temp.ok('preview changed nothing',
    (select count(*) from public.fee_structure_lines where academic_year_id = v_to) = 0);
  perform pg_temp.ok('manager may not copy fees; accountant may not copy academic setup',
    pg_temp.as_user(r_manager, format('select coalesce(public.new_year_preview(%L, %L, %L)::text, ''null'')', v_from, v_to, array['fee_structures'])) = 'null'
    and pg_temp.state_of(format('select public.new_year_copy(%L, %L, %L, %L)', r_manager, v_from, v_to, array['fee_plans'])) = '42501'
    and pg_temp.state_of(format('select public.new_year_copy(%L, %L, %L, %L)', r_acct, v_from, v_to, array['routine'])) = '42501'
    and pg_temp.state_of(format('select public.new_year_copy(%L, %L, %L, %L)', r_teacher, v_from, v_to, array['routine'])) = '42501');

  -- 2. Accountant copies fees, Manager copies academic setup.
  v_j := public.new_year_copy(r_acct, v_from, v_to, array['fee_structures', 'fee_plans', 'concessions'], '198.51.100.98');
  perform pg_temp.ok('fees copied: structure for the new year, plan line extended to its end, concession copied',
    (select amount_paisa from public.fee_structure_lines where academic_year_id = v_to and class_id = v_class) = 150000
    and (select valid_from = f.start_date and valid_to = t.end_date and amount_paisa = 120000
         from public.student_fee_plan_lines where student_id = v_st and bs_month is null)
    and (select percent_bp = 2500 and valid_to = t.end_date from public.concessions
         where student_id = v_st and valid_from = t.start_date), v_j::text);
  v_j := public.new_year_copy(r_manager, v_from, v_to, array['class_teachers', 'routine', 'holidays']);
  perform pg_temp.ok('class teacher and routine copied into the new year',
    (select teacher_employee_id from public.class_teachers where academic_year_id = v_to and section_id = v_sec) = v_emp
    and (select count(*) from public.class_routines where academic_year_id = v_to and class_id = v_class) = 1);
  select id into v_draft from public.calendar_events where copied_from = v_hol;
  perform pg_temp.ok('holiday copied as an inactive draft on the same BS day next year',
    (select archived_at is not null and start_date = public.bs_next_year_date(f.start_date + 40)
            and start_date between t.start_date and t.end_date from public.calendar_events where id = v_draft));
  perform pg_temp.ok('report stored and audited',
    (select count(*) from public.new_year_setups where school_id = r_school) = 2
    and exists (select 1 from public.audit_logs where table_name = 'new_year_setups' and user_id = r_acct and ip = '198.51.100.98'));

  -- 3. Idempotent; old year untouched; edits to the copy stay in the copy.
  v_j := public.new_year_copy(r_owner, v_from, v_to, v_all);
  perform pg_temp.ok('second run copies nothing',
    v_j - 'run_id' = '{"fee_structures":0,"fee_plans":0,"concessions":0,"class_teachers":0,"routine":0,"holidays":0}'::jsonb, v_j::text);
  update public.fee_structure_lines set amount_paisa = 160000 where academic_year_id = v_to and class_id = v_class;
  perform pg_temp.ok('old year unchanged after editing the copy',
    (select amount_paisa from public.fee_structure_lines where academic_year_id = v_from and class_id = v_class) = 150000
    and (select count(*) from public.fee_structure_lines where class_id = v_class) = 2);

  -- 4. Draft holidays: listed, confirmed by O/M.
  v_j := pg_temp.as_user(r_manager, format('select public.new_year_holiday_drafts(%L)::text', v_to))::jsonb;
  perform pg_temp.ok('draft listed', (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,title}' = 'G3A Festival');
  perform pg_temp.ok('teacher cannot confirm',
    pg_temp.state_of(format('select public.new_year_holiday_confirm(%L, %L)', r_teacher, v_draft)) = '42501');
  perform public.new_year_holiday_confirm(r_manager, v_draft);
  perform pg_temp.ok('confirmed draft is an active holiday',
    (select archived_at is null from public.calendar_events where id = v_draft));

  -- 5. Refusals and grants.
  perform pg_temp.ok('wrong direction and other school refused',
    pg_temp.state_of(format('select public.new_year_copy(%L, %L, %L, %L)', r_owner, v_to, v_from, array['routine'])) = '22023'
    and pg_temp.state_of(format('select public.new_year_copy(%L, %L, %L, %L)', s_owner, v_from, v_to, array['routine'])) = 'P0002'
    and pg_temp.as_user(s_owner, format('select coalesce(public.new_year_holiday_drafts(%L)::text, ''null'')', v_to))::jsonb ->> 'total' = '0');
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('copy closed to app users',
    pg_temp.error_as('authenticated', format('select public.new_year_copy(%L, %L, %L, %L)', r_owner, v_from, v_to, array['routine'])) = '42501'
    and pg_temp.error_as('anon', format('select public.new_year_preview(%L, %L, %L)', v_from, v_to, array['routine'])) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.9b new-year setup checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
