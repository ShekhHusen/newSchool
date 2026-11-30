-- D-163 (D-039 routine, B3) checks. The Routine page opens on last year's routine while this
-- year has none; the app decides that from the school's own class_routines (RLS) and the
-- banner counts the class sections (new_year_fallback_status().routine_sections).
-- Years are relative to kathmandu_today(), so this means the same on Baisakh 1
-- (scripts/db-test-at.sh "2027-04-14 00:10").
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only
-- (schools "Test School D7" and "Other School D7").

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
  ('d7000000-0000-0000-0000-000000000001', 'owner@d7.test'),
  ('d7000000-0000-0000-0000-000000000002', 'manager@d7.test'),
  ('d7000000-0000-0000-0000-000000000003', 'acct@d7.test'),
  ('d7000000-0000-0000-0000-000000000004', 'teacher@d7.test'),
  ('d7000000-0000-0000-0000-000000000005', 'owner@other-d7.test');
insert into public.schools (id, name) values
  ('d7111111-0000-0000-0000-000000000000', 'Test School D7'),
  ('d7222222-0000-0000-0000-000000000000', 'Other School D7');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('d7000000-0000-0000-0000-000000000001', 'd7111111-0000-0000-0000-000000000000', 'D7 Owner', 'd7owner'),
  ('d7000000-0000-0000-0000-000000000002', 'd7111111-0000-0000-0000-000000000000', 'D7 Manager', 'd7manager'),
  ('d7000000-0000-0000-0000-000000000003', 'd7111111-0000-0000-0000-000000000000', 'D7 Acct', 'd7acct'),
  ('d7000000-0000-0000-0000-000000000004', 'd7111111-0000-0000-0000-000000000000', 'D7 Teacher', 'd7teacher'),
  ('d7000000-0000-0000-0000-000000000005', 'd7222222-0000-0000-0000-000000000000', 'D7 Other Owner', 'd7oowner');
insert into public.user_roles (school_id, user_id, role) values
  ('d7111111-0000-0000-0000-000000000000', 'd7000000-0000-0000-0000-000000000001', 'owner'),
  ('d7111111-0000-0000-0000-000000000000', 'd7000000-0000-0000-0000-000000000002', 'manager'),
  ('d7111111-0000-0000-0000-000000000000', 'd7000000-0000-0000-0000-000000000003', 'accountant'),
  ('d7111111-0000-0000-0000-000000000000', 'd7000000-0000-0000-0000-000000000004', 'teacher'),
  ('d7222222-0000-0000-0000-000000000000', 'd7000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'd7000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'd7000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'd7000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'd7000000-0000-0000-0000-000000000004';
  t_oowner constant uuid := 'd7000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'd7111111-0000-0000-0000-000000000000';
  v_other constant uuid := 'd7222222-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_id uuid; v_cur public.academic_years; v_prev public.academic_years; v_prev2 public.academic_years;
  v_c uuid; v_a uuid; v_b uuid; v_c2 uuid; v_x uuid; v_emp uuid; v_sub uuid; v_cs uuid; v_cs2 uuid;
  v_r jsonb;
begin
  -- Each year in its own statement (a statement does not see a row it inserts while it scans).
  v_id := public.academic_year_for(v_school, v_today);
  select * into v_cur from public.academic_years where id = v_id;
  v_id := public.academic_year_for(v_school, v_cur.start_date - 1);
  select * into v_prev from public.academic_years where id = v_id;
  v_id := public.academic_year_for(v_school, v_prev.start_date - 1);
  select * into v_prev2 from public.academic_years where id = v_id;

  v_emp := public.employee_save(t_owner, null, '{"code":"D7-T","full_name":"D7 Teacher","employment_type":"permanent","designation":"Teacher","joined_on":"2020-04-13"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  v_c := public.academic_save(t_owner, 'classes', null, '{"name":"D7 Class 6","display_order":6}');
  v_a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c)::jsonb);
  v_b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c)::jsonb);
  v_c2 := public.academic_save(t_owner, 'classes', null, '{"name":"D7 Class 7","display_order":7}');
  v_x := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c2)::jsonb);
  v_sub := public.academic_save(t_owner, 'subjects', null, '{"name":"D7 Maths","code":"D7MATH",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":4}');
  v_cs := public.academic_save(t_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_c, 'subject_id', v_sub, 'teacher_employee_id', v_emp));
  v_cs2 := public.academic_save(t_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_c2, 'subject_id', v_sub, 'teacher_employee_id', v_emp));

  -- Last year's routine for 6A and 6B; 7A only two years back (never counted).
  insert into public.class_routines (school_id, academic_year_id, class_id, section_id, weekday, period_no,
                                     start_time, end_time, class_subject_id, teacher_employee_id) values
    (v_school, v_prev.id, v_c, v_a, 0, 1, '10:00', '10:45', v_cs, v_emp),
    (v_school, v_prev.id, v_c, v_a, 1, 1, '10:00', '10:45', v_cs, v_emp),
    (v_school, v_prev.id, v_c, v_b, 0, 2, '10:45', '11:30', v_cs, v_emp),
    (v_school, v_prev2.id, v_c2, v_x, 0, 1, '10:00', '10:45', v_cs2, v_emp);

  -- What the Routine page reads to choose the year (RLS, the user's own client).
  perform pg_temp.ok('the page read: a teacher sees last year''s routine of the own school; this year has none',
    pg_temp.as_user(t_teacher, format('select count(*)::text from public.class_routines where academic_year_id = %L', v_prev.id)) = '3'
    and pg_temp.as_user(t_teacher, format('select count(*)::text from public.class_routines where academic_year_id = %L', v_cur.id)) = '0');
  perform pg_temp.ok('the page read: the other school sees none of our routine',
    pg_temp.as_user(t_oowner, format('select count(*)::text from public.class_routines where academic_year_id in (%L, %L)', v_prev.id, v_cur.id)) = '0');
  perform pg_temp.ok('teacher''s own week: empty this year, last year''s 3 periods (the page then shows last year)',
    jsonb_array_length(pg_temp.as_user(t_teacher, format('select public.routine_teacher_week(%L)::text', v_cur.id))::jsonb -> 'slots') = 0
    and jsonb_array_length(pg_temp.as_user(t_teacher, format('select public.routine_teacher_week(%L)::text', v_prev.id))::jsonb -> 'slots') = 3);
  perform pg_temp.ok('class grid of last year opens for any signed-in user of the school',
    jsonb_array_length(pg_temp.as_user(t_teacher, format('select public.routine_grid(%L, %L, %L)::text', v_prev.id, v_c, v_a))::jsonb -> 'slots') = 2
    and pg_temp.as_user(t_oowner, format('select public.routine_grid(%L, %L, %L)::text', v_prev.id, v_c, v_a)) is null);

  -- Banner.
  v_r := pg_temp.as_user(t_acct, 'select public.new_year_fallback_status()::text')::jsonb;
  perform pg_temp.ok('banner: the routine of 2 class sections is last year''s (two years back not counted)',
    (v_r ->> 'routine_sections')::int = 2 and (v_r ->> 'fee_classes')::int = 0
    and (v_r ->> 'class_teacher_sections')::int = 0 and v_r ->> 'from_year' = v_prev.label_bs
    and v_r ->> 'year' = v_cur.label_bs, v_r::text);
  perform pg_temp.ok('banner: Owner and Manager see it; Teacher, aal1 Owner and the other school do not',
    (pg_temp.as_user(t_owner, 'select public.new_year_fallback_status()::text')::jsonb ->> 'routine_sections')::int = 2
    and (pg_temp.as_user(t_manager, 'select public.new_year_fallback_status()::text')::jsonb ->> 'routine_sections')::int = 2
    and pg_temp.as_user(t_teacher, 'select public.new_year_fallback_status()::text') is null
    and pg_temp.as_user(t_owner, 'select public.new_year_fallback_status()::text', 'aal1') is null
    and pg_temp.as_user(t_oowner, 'select public.new_year_fallback_status()::text') is null);

  -- One period saved this year (the real function): this year is used, the routine part ends.
  perform public.routine_save(t_manager, null, jsonb_build_object(
    'academic_year_id', v_cur.id, 'class_id', v_c, 'section_id', v_a, 'weekday', 2, 'period_no', 1,
    'start_time', '10:00', 'end_time', '10:45', 'class_subject_id', v_cs, 'teacher_employee_id', v_emp, 'room', null), false);
  perform pg_temp.ok('a routine entry this year ends the routine fallback: no banner left',
    pg_temp.as_user(t_acct, 'select public.new_year_fallback_status()::text') is null
    and pg_temp.as_user(t_teacher, format('select count(*)::text from public.class_routines where academic_year_id = %L', v_cur.id)) = '1');
  perform pg_temp.ok('nothing was copied: last year''s routine is unchanged',
    (select count(*) from public.class_routines where academic_year_id = v_prev.id) = 3);

  perform pg_temp.ok('the banner read stays authenticated only',
    has_function_privilege('authenticated', 'public.new_year_fallback_status()', 'EXECUTE')
    and not has_function_privilege('anon', 'public.new_year_fallback_status()', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'D-163 routine fallback checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
