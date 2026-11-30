-- D-162 (D-039) checks: until the new-year setup is done, class teachers (B1) and class
-- fees (B2) continue from the previous academic year; the banner says so.
-- The years are relative to kathmandu_today() (current, previous, the one before), so the
-- file means the same on any day, Baisakh 1 included (scripts/db-test-at.sh "2027-04-14 00:10").
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (schools "Test School D9" and "Other School D9").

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

-- Runs p_sql as a signed-in user with the given aal; errors come back as 'ERROR:<state>'.
create function pg_temp.as_user(p_uid uuid, p_sql text, p_aal text default 'aal2') returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, true);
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
  ('d9000000-0000-0000-0000-000000000001', 'owner@d9.test'),
  ('d9000000-0000-0000-0000-000000000002', 'manager@d9.test'),
  ('d9000000-0000-0000-0000-000000000003', 'acct@d9.test'),
  ('d9000000-0000-0000-0000-000000000004', 'teacher1@d9.test'),
  ('d9000000-0000-0000-0000-000000000005', 'teacher2@d9.test'),
  ('d9000000-0000-0000-0000-000000000006', 'teacher3@d9.test'),
  ('d9000000-0000-0000-0000-000000000007', 'owner@other-d9.test'),
  ('d9000000-0000-0000-0000-000000000008', 'teacher@other-d9.test');
insert into public.schools (id, name) values
  ('d9111111-0000-0000-0000-000000000000', 'Test School D9'),
  ('d9222222-0000-0000-0000-000000000000', 'Other School D9');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('d9000000-0000-0000-0000-000000000001', 'd9111111-0000-0000-0000-000000000000', 'D9 Owner', 'd9owner'),
  ('d9000000-0000-0000-0000-000000000002', 'd9111111-0000-0000-0000-000000000000', 'D9 Manager', 'd9manager'),
  ('d9000000-0000-0000-0000-000000000003', 'd9111111-0000-0000-0000-000000000000', 'D9 Acct', 'd9acct'),
  ('d9000000-0000-0000-0000-000000000004', 'd9111111-0000-0000-0000-000000000000', 'D9 Teacher One', 'd9t1'),
  ('d9000000-0000-0000-0000-000000000005', 'd9111111-0000-0000-0000-000000000000', 'D9 Teacher Two', 'd9t2'),
  ('d9000000-0000-0000-0000-000000000006', 'd9111111-0000-0000-0000-000000000000', 'D9 Teacher Three', 'd9t3'),
  ('d9000000-0000-0000-0000-000000000007', 'd9222222-0000-0000-0000-000000000000', 'D9 Other Owner', 'd9oowner'),
  ('d9000000-0000-0000-0000-000000000008', 'd9222222-0000-0000-0000-000000000000', 'D9 Other Teacher', 'd9oteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('d9111111-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000001', 'owner'),
  ('d9111111-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000002', 'manager'),
  ('d9111111-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000003', 'accountant'),
  ('d9111111-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000004', 'teacher'),
  ('d9111111-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000005', 'teacher'),
  ('d9111111-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000006', 'teacher'),
  ('d9222222-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000007', 'owner'),
  ('d9222222-0000-0000-0000-000000000000', 'd9000000-0000-0000-0000-000000000008', 'teacher');

do $$
declare
  t_owner constant uuid := 'd9000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'd9000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'd9000000-0000-0000-0000-000000000003';
  t_t1 constant uuid := 'd9000000-0000-0000-0000-000000000004';
  t_t2 constant uuid := 'd9000000-0000-0000-0000-000000000005';
  t_t3 constant uuid := 'd9000000-0000-0000-0000-000000000006';
  t_oowner constant uuid := 'd9000000-0000-0000-0000-000000000007';
  t_oteacher constant uuid := 'd9000000-0000-0000-0000-000000000008';
  v_school constant uuid := 'd9111111-0000-0000-0000-000000000000';
  v_other constant uuid := 'd9222222-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_cur public.academic_years; v_prev public.academic_years; v_prev2 public.academic_years;
  v_next uuid; v_m record;
  v_c uuid; v_a uuid; v_b uuid; v_oc uuid; v_oa uuid;
  v_e1 uuid; v_e2 uuid; v_e3 uuid; v_oe uuid;
  v_s1 uuid; v_s2 uuid; v_p uuid; v_rows jsonb; v_r jsonb; v_t text;
  v_h uuid; v_h2 uuid; v_f1 uuid; v_f2 uuid; v_f3 uuid; v_f4 uuid;
  v_fs1 uuid; v_fs2 uuid; v_fs3 uuid; v_fs4 uuid; v_classes uuid[]; v_run uuid;
begin
  -- Each year is made in its own statement first (a statement does not see a row it inserts
  -- through academic_year_for() while it scans).
  v_next := public.academic_year_for(v_school, v_today);
  select * into v_cur from public.academic_years where id = v_next;
  v_next := public.academic_year_for(v_school, v_cur.start_date - 1);
  select * into v_prev from public.academic_years where id = v_next;
  v_next := public.academic_year_for(v_school, v_prev.start_date - 1);
  select * into v_prev2 from public.academic_years where id = v_next;
  select * into v_m from public.bs_month_of(v_today);
  v_next := public.academic_year_for(v_school, v_cur.end_date + 1);  -- next year (draft or open)
  v_p := public.attendance_type_id(v_school, 'P');

  -- ===================================================================
  -- B1 class teachers: set only last year (as on Baisakh 1 before the setup).
  -- ===================================================================
  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"D9 Class 5","display_order":5}');
  v_a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c)::jsonb);
  v_b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c)::jsonb);
  v_e1 := public.employee_save(t_owner, null, '{"code":"D9-T1","full_name":"D9 Teacher One","employment_type":"permanent","designation":"Teacher","joined_on":"2020-04-13"}');
  v_e2 := public.employee_save(t_owner, null, '{"code":"D9-T2","full_name":"D9 Teacher Two","employment_type":"permanent","designation":"Teacher","joined_on":"2020-04-13"}');
  v_e3 := public.employee_save(t_owner, null, '{"code":"D9-T3","full_name":"D9 Teacher Three","employment_type":"permanent","designation":"Teacher","joined_on":"2020-04-13"}');
  update public.profiles set employee_id = v_e1 where user_id = t_t1;
  update public.profiles set employee_id = v_e2 where user_id = t_t2;
  update public.profiles set employee_id = v_e3 where user_id = t_t3;
  insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id) values
    (v_school, v_prev.id, v_c, v_a, v_e1),
    (v_school, v_prev.id, v_c, v_b, v_e2);
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"D9-1","joined_on":"2020-04-13","roll_no":1,"class_id":"%s","section_id":"%s","full_name":"D9 Kid One"}', v_c, v_a)::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"D9-2","joined_on":"2020-04-13","roll_no":1,"class_id":"%s","section_id":"%s","full_name":"D9 Kid Two"}', v_c, v_b)::jsonb);
  v_rows := jsonb_build_array(jsonb_build_object('student_id', v_s1, 'type_id', v_p));

  -- The other school: its teacher was class teacher last year of its own section.
  insert into public.academic_years (school_id, label_bs, start_date, end_date, status)
  values (v_other, v_prev.label_bs, v_prev.start_date, v_prev.end_date, 'open'),
         (v_other, v_cur.label_bs, v_cur.start_date, v_cur.end_date, 'open');
  insert into public.classes (school_id, name, display_order) values (v_other, 'D9 Other Class', 1) returning id into v_oc;
  insert into public.sections (school_id, class_id, name) values (v_other, v_oc, 'A') returning id into v_oa;
  insert into public.employees (school_id, code, full_name, employment_type, designation, joined_on)
  values (v_other, 'D9-O1', 'D9 Other Teacher', 'permanent', 'Teacher', '2020-04-13') returning id into v_oe;
  update public.profiles set employee_id = v_oe where user_id = t_oteacher;
  insert into public.class_teachers (school_id, academic_year_id, class_id, section_id, teacher_employee_id)
  values (v_other, (select id from public.academic_years where school_id = v_other and start_date = v_prev.start_date),
          v_oc, v_oa, v_oe);

  perform pg_temp.ok('B1 last year''s class teacher marks today (no class teacher set this year)',
    (public.student_attendance_save(t_t1, v_a, v_today, v_rows) ->> 'saved')::int = 1);
  perform pg_temp.ok('B1 negative: last year''s teacher of section B cannot mark section A',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_t2, v_a, v_today, v_rows)) = '42501');
  perform pg_temp.ok('B1 negative: teacher one cannot mark section B',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_t1, v_b, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s2, 'type_id', v_p)))) = '42501');
  perform pg_temp.ok('B1 negative: a teacher with no class gets nothing',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_t3, v_a, v_today, v_rows)) = '42501'
    and pg_temp.as_user(t_t3, 'select coalesce(string_agg(section_name, '',''), '''') from public.attendance_sections()') = '');
  perform pg_temp.ok('B1 picker: teacher one sees A, teacher two sees B',
    pg_temp.as_user(t_t1, 'select string_agg(section_name, '','') from public.attendance_sections()') = 'A'
    and pg_temp.as_user(t_t2, 'select string_agg(section_name, '','') from public.attendance_sections()') = 'B');
  perform pg_temp.ok('B1 sheet opens for teacher one and is editable',
    (pg_temp.as_user(t_t1, format('select public.student_attendance_sheet(%L, %L)::text', v_a, v_today))::jsonb ->> 'can_edit')::boolean);
  v_r := pg_temp.as_user(t_t1, 'select public.my_offline_pack()::text')::jsonb;
  perform pg_temp.ok('B1 offline pack: teacher one gets section A only',
    jsonb_array_length(v_r -> 'sections') = 1 and (v_r #>> '{sections,0,section_id}')::uuid = v_a, v_r::text);
  perform pg_temp.ok('B1 leave: teacher one applies for an own student today',
    pg_temp.state_of(format('select public.leave_apply(%L, %L)', t_t1, jsonb_build_object('applicant_kind', 'student',
      'student_id', v_s1, 'from_date', v_today, 'reason', 'Fake family function'))) = 'none');
  perform pg_temp.ok('B1 last year''s own days stay with last year''s teacher',
    public.actor_class_teacher_on(t_t1, v_a, v_prev.end_date) and not public.actor_class_teacher_on(t_t2, v_a, v_prev.end_date));
  perform pg_temp.ok('B1 one year back only: next year does not reach back two years to last year''s teacher',
    not public.actor_class_teacher_on(t_t1, v_a, v_cur.end_date + 1));
  perform pg_temp.ok('B1 other school: its teacher cannot mark ours and sees only its own section',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_oteacher, v_a, v_today, v_rows)) in ('42501', 'P0002')
    and pg_temp.as_user(t_oteacher, 'select string_agg(section_name, '','') from public.attendance_sections()') = 'A'
    and pg_temp.as_user(t_oteacher, format('select public.student_attendance_sheet(%L, %L)::text', v_a, v_today)) like 'ERROR:%');

  -- ===================================================================
  -- B2 class fees.
  --   F1: last year only (falls back)      F2: last year and this year (this year wins)
  --   F3: two years back only (no fallback) F4: this year only
  -- ===================================================================
  v_h := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"D9 Tuition"}');
  v_h2 := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"D9 Van"}');
  v_f1 := public.academic_save(t_owner, 'classes', null, '{"name":"D9 Fee One","display_order":11}');
  v_f2 := public.academic_save(t_owner, 'classes', null, '{"name":"D9 Fee Two","display_order":12}');
  v_f3 := public.academic_save(t_owner, 'classes', null, '{"name":"D9 Fee Three","display_order":13}');
  v_f4 := public.academic_save(t_owner, 'classes', null, '{"name":"D9 Fee Four","display_order":14}');
  insert into public.fee_structure_lines (school_id, academic_year_id, class_id, fee_head_id, amount_paisa) values
    (v_school, v_prev.id, v_f1, v_h, 400000),
    (v_school, v_prev.id, v_f2, v_h, 300000),
    (v_school, v_prev2.id, v_f3, v_h, 200000);
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_cur.id, 'class_id', v_f2, 'fee_head_id', v_h, 'amount_paisa', 350000));
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_cur.id, 'class_id', v_f4, 'fee_head_id', v_h, 'amount_paisa', 100000));
  v_fs1 := public.student_save(t_owner, null, format('{"student_no":"D9-F1","joined_on":"2020-04-13","class_id":"%s","full_name":"D9 Fee Kid One"}', v_f1)::jsonb);
  v_fs2 := public.student_save(t_owner, null, format('{"student_no":"D9-F2","joined_on":"2020-04-13","class_id":"%s","full_name":"D9 Fee Kid Two"}', v_f2)::jsonb);
  v_fs3 := public.student_save(t_owner, null, format('{"student_no":"D9-F3","joined_on":"2020-04-13","class_id":"%s","full_name":"D9 Fee Kid Three"}', v_f3)::jsonb);
  v_fs4 := public.student_save(t_owner, null, format('{"student_no":"D9-F4","joined_on":"2020-04-13","class_id":"%s","full_name":"D9 Fee Kid Four"}', v_f4)::jsonb);
  -- A student's own plan line (like transport) is billed as before, not as a fallback.
  insert into public.student_fee_plan_lines (school_id, student_id, fee_head_id, amount_paisa, reason, valid_from)
  values (v_school, v_fs1, v_h2, 150000, 'Fake van route', v_prev.start_date);
  v_classes := array[v_f1, v_f2, v_f3, v_f4];

  -- Preview for the confirmation popup.
  v_r := pg_temp.as_user(t_acct, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
    v_m.bs_year, v_m.bs_month, v_classes))::jsonb;
  perform pg_temp.ok('B2 preview: only the class with no lines this year falls back, from last year',
    jsonb_array_length(v_r -> 'classes') = 1 and (v_r #>> '{classes,0,id}')::uuid = v_f1
    and v_r ->> 'from_year' = v_prev.label_bs, v_r::text);
  perform pg_temp.ok('B2 preview: Owner too; Manager, Teacher and an aal1 Owner get nothing',
    jsonb_array_length((pg_temp.as_user(t_owner, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
      v_m.bs_year, v_m.bs_month, v_classes))::jsonb) -> 'classes') = 1
    and pg_temp.as_user(t_manager, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
      v_m.bs_year, v_m.bs_month, v_classes)) is null
    and pg_temp.as_user(t_t1, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
      v_m.bs_year, v_m.bs_month, v_classes)) is null
    and pg_temp.as_user(t_owner, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
      v_m.bs_year, v_m.bs_month, v_classes), 'aal1') is null);
  perform pg_temp.ok('B2 preview: the other school sees none of our classes',
    jsonb_array_length((pg_temp.as_user(t_oowner, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
      v_m.bs_year, v_m.bs_month, v_classes))::jsonb) -> 'classes') = 0);
  perform pg_temp.ok('B2 the year before last never falls back; next year (not started) neither',
    not exists (select 1 from public.fee_plan_for(v_fs3, v_cur.id, v_m.bs_month::smallint))
    and not exists (select 1 from public.fee_plan_for(v_fs4,
      public.academic_year_for(v_school, v_cur.end_date + 1), 1::smallint)));
  perform pg_temp.ok('B2 a year that has not ended is not a fallback source (next year reads nothing of this year)',
    public.fee_fallback_year(v_school, (select start_date from public.academic_years where id = v_next), v_f4) is null);

  -- Banner (before anything is set for this year).
  v_r := pg_temp.as_user(t_acct, 'select public.new_year_fallback_status()::text')::jsonb;
  perform pg_temp.ok('banner: 1 class on last year''s fees, 2 sections on last year''s class teachers',
    (v_r ->> 'fee_classes')::int = 1 and v_r -> 'fee_class_names' = '["D9 Fee One"]'::jsonb
    and (v_r ->> 'class_teacher_sections')::int = 2 and v_r ->> 'from_year' = v_prev.label_bs
    and v_r ->> 'year' = v_cur.label_bs, v_r::text);
  perform pg_temp.ok('banner: Manager and Owner see it; Teacher, aal1 Owner and the other school do not',
    pg_temp.as_user(t_manager, 'select public.new_year_fallback_status()::text') is not null
    and pg_temp.as_user(t_owner, 'select public.new_year_fallback_status()::text') is not null
    and pg_temp.as_user(t_t1, 'select public.new_year_fallback_status()::text') is null
    and pg_temp.as_user(t_owner, 'select public.new_year_fallback_status()::text', 'aal1') is null
    and (pg_temp.as_user(t_oowner, 'select public.new_year_fallback_status()::text')::jsonb ->> 'fee_classes')::int = 0);

  -- The run.
  perform pg_temp.ok('B2 Manager and Teacher cannot run dues',
    pg_temp.state_of(format('select public.generate_dues(%L, %s::smallint, %s::smallint, %L, %L)',
      t_manager, v_m.bs_year, v_m.bs_month, v_classes, v_today)) = '42501'
    and pg_temp.state_of(format('select public.generate_dues(%L, %s::smallint, %s::smallint, %L, %L)',
      t_t1, v_m.bs_year, v_m.bs_month, v_classes, v_today)) = '42501');
  v_r := public.generate_dues(t_acct, v_m.bs_year::smallint, v_m.bs_month::smallint, v_classes, v_today,
    '{}', null, 'idem-d9-dues-1');
  v_run := (v_r ->> 'run_id')::uuid;
  perform pg_temp.ok('B2 run result names the fallback class and last year',
    v_r -> 'fallback_classes' = jsonb_build_array(jsonb_build_object('id', v_f1, 'name', 'D9 Fee One'))
    and v_r ->> 'fallback_from_year' = v_prev.label_bs and not (v_r ->> 'repeated')::boolean, v_r::text);
  perform pg_temp.ok('B2 amounts: F1 last year''s Rs. 4,000 (+ own van line), F2 this year''s Rs. 3,500, F3 none, F4 Rs. 1,000',
    (select sum(amount_paisa) from public.dues where student_id = v_fs1 and dues_run_id = v_run and fee_head_id = v_h) = 400000
    and (select sum(amount_paisa) from public.dues where student_id = v_fs1 and dues_run_id = v_run and fee_head_id = v_h2) = 150000
    and (select sum(amount_paisa) from public.dues where student_id = v_fs2 and dues_run_id = v_run) = 350000
    and not exists (select 1 from public.dues where student_id = v_fs3)
    and (select sum(amount_paisa) from public.dues where student_id = v_fs4 and dues_run_id = v_run) = 100000);
  perform pg_temp.ok('B2 the run keeps the fallback classes (runs list)',
    (select fallback_class_ids from public.dues_runs where id = v_run) = array[v_f1]
    and (pg_temp.as_user(t_acct, 'select public.list_dues_runs()::text')::jsonb #>> '{rows,0,fallback_class_ids,0}')::uuid = v_f1);
  perform pg_temp.ok('B2 audit: exactly the due billed from last year''s line says "fallback: previous-year fees"',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'dues'
       and after ->> 'fallback' = 'previous-year fees') = 1
    and (select record_id::uuid from public.audit_logs where school_id = v_school and table_name = 'dues'
           and after ->> 'fallback' = 'previous-year fees')
        = (select id from public.dues where student_id = v_fs1 and fee_head_id = v_h)
    and (select (after ->> 'fallback_classes')::int from public.audit_logs
         where table_name = 'dues_runs' and record_id = v_run::text) = 1);
  v_r := public.generate_dues(t_acct, v_m.bs_year::smallint, v_m.bs_month::smallint, v_classes, v_today,
    '{}', null, 'idem-d9-dues-1');
  perform pg_temp.ok('B2 the same key again: repeated, same answer with the fallback class',
    (v_r ->> 'repeated')::boolean and (v_r ->> 'run_id')::uuid = v_run
    and v_r #>> '{fallback_classes,0,name}' = 'D9 Fee One', v_r::text);
  v_r := public.generate_dues(t_acct, v_m.bs_year::smallint, v_m.bs_month::smallint, v_classes, v_today,
    '{}', null, 'idem-d9-dues-2');
  perform pg_temp.ok('B2 a second run (new key) makes no double dues and no second fallback audit',
    (v_r ->> 'dues')::int = 0
    and (select count(*) from public.dues where student_id in (v_fs1, v_fs2, v_fs4) and status <> 'void') = 4
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'dues'
           and after ->> 'fallback' = 'previous-year fees') = 1, v_r::text);
  perform pg_temp.ok('B2 the books stay balanced', (pg_temp.as_user(t_acct, 'select public.reconciliation()::text')::jsonb ->> 'ok')::boolean);

  -- ===================================================================
  -- Setting this year's class teacher / fees ends the fallback.
  -- ===================================================================
  perform public.class_teacher_set(t_owner, v_a, v_e3);
  perform pg_temp.ok('B1 once this year''s class teacher is set, only that one marks section A',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_t1, v_a, v_today, v_rows)) = '42501'
    and pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_t3, v_a, v_today, v_rows)) = 'none'
    and pg_temp.as_user(t_t1, 'select coalesce(string_agg(section_name, '',''), '''') from public.attendance_sections()') = ''
    and pg_temp.as_user(t_t3, 'select string_agg(section_name, '','') from public.attendance_sections()') = 'A');
  perform pg_temp.ok('B1 section B (nothing set this year) still falls back to teacher two',
    pg_temp.state_of(format('select public.student_attendance_save(%L, %L, %L, %L)', t_t2, v_b, v_today,
      jsonb_build_array(jsonb_build_object('student_id', v_s2, 'type_id', v_p)))) = 'none');
  perform public.new_year_copy(t_acct, v_prev.id, v_cur.id, array['fee_structures']);
  v_r := pg_temp.as_user(t_acct, 'select public.new_year_fallback_status()::text')::jsonb;
  perform pg_temp.ok('after New-Year Setup (fees): no class on last year''s fees; 1 section still on last year''s teacher',
    (v_r ->> 'fee_classes')::int = 0 and (v_r ->> 'class_teacher_sections')::int = 1, v_r::text);
  perform pg_temp.ok('after New-Year Setup (fees): the preview is empty',
    jsonb_array_length((pg_temp.as_user(t_acct, format('select public.dues_run_fallback(%s::smallint, %s::smallint, %L)::text',
      v_m.bs_year, v_m.bs_month, v_classes))::jsonb) -> 'classes') = 0);
  perform public.class_teacher_set(t_owner, v_b, v_e2);
  perform pg_temp.ok('everything set for this year: the banner is gone',
    pg_temp.as_user(t_acct, 'select public.new_year_fallback_status()::text') is null);

  -- Grants (D-072).
  perform pg_temp.ok('internal helpers closed; the two reads authenticated only; the run service_role only',
    not has_function_privilege('authenticated', 'public.class_teacher_year(uuid, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.fee_fallback_year(uuid, date, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.dues_fallback_classes(uuid, smallint, smallint, uuid[])', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.dues_run_fallback(smallint, smallint, uuid[])', 'EXECUTE')
    and not has_function_privilege('anon', 'public.dues_run_fallback(smallint, smallint, uuid[])', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.new_year_fallback_status()', 'EXECUTE')
    and not has_function_privilege('anon', 'public.new_year_fallback_status()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.generate_dues(uuid, smallint, smallint, uuid[], date, uuid[], text, text, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.generate_dues(uuid, smallint, smallint, uuid[], date, uuid[], text, text, text)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'D-162 year fallback checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
