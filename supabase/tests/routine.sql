-- T3.8 checks: class routine slots, one slot per class section, weekday and period,
-- clash warnings (same teacher, room or class section at an overlapping time) that need a
-- confirmation, the subject teacher as default, grid reads, audit, Teacher / Accountant /
-- other school refusals and grants. Own ids only. Rolled back.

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
  ('e3800000-0000-0000-0000-000000000001', 'owner@g38.test'),
  ('e3800000-0000-0000-0000-000000000002', 'manager@g38.test'),
  ('e3800000-0000-0000-0000-000000000003', 'acct@g38.test'),
  ('e3800000-0000-0000-0000-000000000004', 'teacher@g38.test'),
  ('e3800000-0000-0000-0000-000000000009', 'owner@g38s.test');
insert into public.schools (id, name) values
  ('e3811111-0000-0000-0000-000000000000', 'Routine Test School R'),
  ('e3822222-0000-0000-0000-000000000000', 'Routine Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3800000-0000-0000-0000-000000000001', 'e3811111-0000-0000-0000-000000000000', 'X Owner', 'towner38'),
  ('e3800000-0000-0000-0000-000000000002', 'e3811111-0000-0000-0000-000000000000', 'X Manager', 'tmanager38'),
  ('e3800000-0000-0000-0000-000000000003', 'e3811111-0000-0000-0000-000000000000', 'X Acct', 'tacct38'),
  ('e3800000-0000-0000-0000-000000000004', 'e3811111-0000-0000-0000-000000000000', 'X Teacher', 'tteacher38'),
  ('e3800000-0000-0000-0000-000000000009', 'e3822222-0000-0000-0000-000000000000', 'XS Owner', 'tsowner38');
insert into public.user_roles (school_id, user_id, role) values
  ('e3811111-0000-0000-0000-000000000000', 'e3800000-0000-0000-0000-000000000001', 'owner'),
  ('e3811111-0000-0000-0000-000000000000', 'e3800000-0000-0000-0000-000000000002', 'manager'),
  ('e3811111-0000-0000-0000-000000000000', 'e3800000-0000-0000-0000-000000000003', 'accountant'),
  ('e3811111-0000-0000-0000-000000000000', 'e3800000-0000-0000-0000-000000000004', 'teacher'),
  ('e3822222-0000-0000-0000-000000000000', 'e3800000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3811111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3800000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3800000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3800000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3800000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3800000-0000-0000-0000-000000000009';
  v_year uuid;
  v_emp uuid;
  v_c5 uuid;
  v_c6 uuid;
  v_a uuid;
  v_b uuid;
  v_math uuid;
  v_cs5 uuid;
  v_cs6 uuid;
  v_slot uuid;
  v_j jsonb;
  v_base jsonb;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  v_emp := public.employee_save(r_manager, null, '{"code":"G38-T","full_name":"Fake Routine Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  v_c5 := public.academic_save(r_owner, 'classes', null, '{"name":"G38 Class 5","display_order":5}');
  v_c6 := public.academic_save(r_owner, 'classes', null, '{"name":"G38 Class 6","display_order":6}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_c5, 'name', 'A'));
  v_b := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_c6, 'name', 'A'));
  v_math := public.academic_save(r_owner, 'subjects', null, '{"name":"G38 Mathematics","code":"G38MTH"}');
  v_cs5 := public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_c5, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  v_cs6 := public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_c6, 'subject_id', v_math, 'teacher_employee_id', v_emp));
  v_base := jsonb_build_object('academic_year_id', v_year, 'class_id', v_c5, 'section_id', v_a, 'weekday', 0,
    'period_no', 1, 'start_time', '10:00', 'end_time', '10:45', 'class_subject_id', v_cs5, 'room', 'R-1');

  -- 1. First slot: subject teacher by default; audited.
  v_slot := (public.routine_save(r_manager, null, v_base, false, '198.51.100.95') ->> 'id')::uuid;
  perform pg_temp.ok('slot saved with the subject teacher by default and audited',
    (select teacher_employee_id from public.class_routines where id = v_slot) = v_emp
    and exists (select 1 from public.audit_logs where record_id = v_slot::text and action = 'create' and ip = '198.51.100.95'));
  perform pg_temp.ok('the same class section, weekday and period twice refused',
    pg_temp.state_of(format('select public.routine_save(%L, null, %L, true)', r_owner,
      v_base || '{"start_time":"11:00","end_time":"11:30","room":"R-9"}')) = '23505');

  -- 2. Clashes: same teacher in Class 6 at an overlapping time; same room; same class.
  v_j := pg_temp.as_user(r_manager, format('select public.routine_check(null, %L)::text',
    v_base || jsonb_build_object('class_id', v_c6, 'section_id', v_b, 'class_subject_id', v_cs6,
      'start_time', '10:30', 'end_time', '11:15', 'room', 'R-2')))::jsonb;
  perform pg_temp.ok('teacher clash found (overlapping 10:30-11:15)',
    jsonb_array_length(v_j) = 1 and v_j #>> '{0,kind}' = 'teacher' and v_j #>> '{0,class_name}' = 'G38 Class 5', v_j::text);
  perform pg_temp.ok('a clash needs a confirmation (nothing saved without it)',
    pg_temp.state_of(format('select public.routine_save(%L, null, %L)', r_owner,
      v_base || jsonb_build_object('class_id', v_c6, 'section_id', v_b, 'class_subject_id', v_cs6,
        'start_time', '10:30', 'end_time', '11:15', 'room', 'R-2'))) = '23514'
    and (select count(*) from public.class_routines where class_id = v_c6) = 0);
  perform public.routine_save(r_owner, null, v_base || jsonb_build_object('class_id', v_c6, 'section_id', v_b,
    'class_subject_id', v_cs6, 'start_time', '10:30', 'end_time', '11:15', 'room', 'R-2'), true);
  perform pg_temp.ok('confirmed clash saved; audit says so',
    (select count(*) from public.class_routines where class_id = v_c6) = 1
    and exists (select 1 from public.audit_logs where table_name = 'class_routines' and (after ->> 'clashes_confirmed')::int = 1));
  v_j := pg_temp.as_user(r_owner, format('select public.routine_check(null, %L)::text',
    v_base || jsonb_build_object('class_id', v_c6, 'section_id', v_b, 'class_subject_id', v_cs6, 'period_no', 3,
      'teacher_employee_id', null, 'start_time', '12:00', 'end_time', '12:30', 'room', 'r-2')))::jsonb;
  perform pg_temp.ok('no clash at another time', jsonb_array_length(v_j) = 0, v_j::text);
  v_j := pg_temp.as_user(r_owner, format('select public.routine_check(null, %L)::text',
    v_base || jsonb_build_object('period_no', 2, 'start_time', '10:40', 'end_time', '11:20', 'room', 'R-2')))::jsonb;
  perform pg_temp.ok('room (any case), teacher and own class overlapping are all reported',
    (select string_agg(x ->> 'kind', ',' order by x ->> 'kind') from jsonb_array_elements(v_j) x) = 'class,room,teacher,teacher', v_j::text);
  perform pg_temp.ok('end before start refused',
    pg_temp.state_of(format('select public.routine_save(%L, null, %L, true)', r_owner,
      v_base || '{"period_no":4,"start_time":"12:00","end_time":"11:00"}')) = '22023');
  perform pg_temp.ok('a subject of another class refused',
    pg_temp.state_of(format('select public.routine_save(%L, null, %L, true)', r_owner,
      v_base || jsonb_build_object('period_no', 5, 'class_subject_id', v_cs6))) = 'P0002');

  -- 3. Grid: every user of the school reads it, with clash counts; edit and delete.
  v_j := pg_temp.as_user(r_teacher, format('select public.routine_grid(%L, %L, %L)::text', v_year, v_c5, v_a))::jsonb;
  perform pg_temp.ok('teacher reads the grid; the slot shows 1 clash, times as HH:MI',
    jsonb_array_length(v_j -> 'slots') = 1 and (v_j #>> '{slots,0,clashes}')::int = 1
    and v_j #>> '{slots,0,start_time}' = '10:00' and v_j #>> '{slots,0,teacher_name}' = 'Fake Routine Teacher', v_j::text);
  perform pg_temp.ok('other school reads nothing',
    pg_temp.as_user(s_owner, format('select coalesce(public.routine_grid(%L, %L, %L)::text, ''null'')', v_year, v_c5, v_a)) = 'null');
  perform public.routine_save(r_manager, v_slot, '{"start_time":"09:00","end_time":"09:45"}', false);
  perform pg_temp.ok('moved earlier: no clash left',
    (pg_temp.as_user(r_owner, format('select public.routine_grid(%L, %L, %L)::text', v_year, v_c5, v_a))::jsonb #>> '{slots,0,clashes}')::int = 0);
  perform public.routine_delete(r_manager, v_slot);
  perform pg_temp.ok('slot deleted and audited',
    not exists (select 1 from public.class_routines where id = v_slot)
    and exists (select 1 from public.audit_logs where record_id = v_slot::text and action = 'delete'));

  -- 4. Refusals and grants.
  perform pg_temp.ok('teacher and accountant cannot change the routine; other school not found',
    pg_temp.state_of(format('select public.routine_save(%L, null, %L, true)', r_teacher, v_base)) = '42501'
    and pg_temp.state_of(format('select public.routine_save(%L, null, %L, true)', r_acct, v_base)) = '42501'
    and pg_temp.state_of(format('select public.routine_save(%L, null, %L, true)', s_owner, v_base)) = 'P0002'
    and pg_temp.as_user(r_teacher, format('select coalesce(public.routine_check(null, %L)::text, ''null'')', v_base)) = 'null');
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('writes closed to app users; no direct writes',
    pg_temp.error_as('authenticated', format('select public.routine_save(%L, null, %L, true)', r_owner, v_base)) = '42501'
    and pg_temp.error_as('authenticated', 'delete from public.class_routines') = '42501'
    and pg_temp.error_as('anon', format('select public.routine_grid(%L, %L)', v_year, v_c5)) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.8 routine checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
