-- T3.10 / D-113: in the yearly result an absent paper counts 0 and fails that subject (year
-- FAIL); the year is ABSENT only when absent in every exam; terminal rule 9 unchanged;
-- stored (published) results do not change. Own ids only. Rolled back.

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
  ('e3d00000-0000-0000-0000-000000000001', 'owner@g3d.test'),
  ('e3d00000-0000-0000-0000-000000000002', 'manager@g3d.test'),
  ('e3d00000-0000-0000-0000-000000000003', 'acct@g3d.test'),
  ('e3d00000-0000-0000-0000-000000000004', 'teacher@g3d.test'),
  ('e3d00000-0000-0000-0000-000000000009', 'owner@g3ds.test');
insert into public.schools (id, name) values
  ('e3d11111-0000-0000-0000-000000000000', 'Yearly Absent Test School R'),
  ('e3d22222-0000-0000-0000-000000000000', 'Yearly Absent Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3d00000-0000-0000-0000-000000000001', 'e3d11111-0000-0000-0000-000000000000', 'X Owner', 'oe3d'),
  ('e3d00000-0000-0000-0000-000000000002', 'e3d11111-0000-0000-0000-000000000000', 'X Manager', 'me3d'),
  ('e3d00000-0000-0000-0000-000000000003', 'e3d11111-0000-0000-0000-000000000000', 'X Acct', 'ae3d'),
  ('e3d00000-0000-0000-0000-000000000004', 'e3d11111-0000-0000-0000-000000000000', 'X Teacher', 'te3d'),
  ('e3d00000-0000-0000-0000-000000000009', 'e3d22222-0000-0000-0000-000000000000', 'XS Owner', 'se3d');
insert into public.user_roles (school_id, user_id, role) values
  ('e3d11111-0000-0000-0000-000000000000', 'e3d00000-0000-0000-0000-000000000001', 'owner'),
  ('e3d11111-0000-0000-0000-000000000000', 'e3d00000-0000-0000-0000-000000000002', 'manager'),
  ('e3d11111-0000-0000-0000-000000000000', 'e3d00000-0000-0000-0000-000000000003', 'accountant'),
  ('e3d11111-0000-0000-0000-000000000000', 'e3d00000-0000-0000-0000-000000000004', 'teacher'),
  ('e3d22222-0000-0000-0000-000000000000', 'e3d00000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3d11111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3d00000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3d00000-0000-0000-0000-000000000002';
  v_year uuid;
  v_start date;
  v_class uuid;
  v_sub uuid;
  v_s uuid[] := '{}';
  v_id uuid;
  v_t uuid[] := '{}';
  v_es uuid;
  v_pub1 uuid;
  v_r jsonb;
  k integer;
  v_vals numeric[] := '{{NULL,70},{NULL,NULL},{80,60}}'; -- null = absent
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G3D Class 4","display_order":4}');
  v_sub := public.academic_save(r_owner, 'subjects', null, '{"name":"G3D English","code":"G3DENG",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":1}');
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_sub));
  for k in 1..3 loop
    insert into public.students (school_id, student_no, joined_on, class_id, full_name)
    values (r_school, 'G3D-' || k, v_start, v_class, (array['Asha One Absent', 'Bimal All Absent', 'Chandra Present'])[k])
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;
  for k in 1..2 loop
    v_id := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
      'kind', 'terminal', 'terminal_no', k, 'name', 'Terminal ' || k, 'start_date', v_start + 30 * k,
      'end_date', v_start + 30 * k + 2, 'weightage', 50));
    v_t := v_t || v_id;
    perform public.exam_set_status(r_owner, v_id, 'open');
    select id into v_es from public.exam_subjects where exam_id = v_id;
    perform public.marks_save(r_owner, gen_random_uuid(), v_es, null, (
      select jsonb_agg(jsonb_build_object('student_id', v_s[i], 'component', 'theory',
               'marks', v_vals[i][k], 'absent', v_vals[i][k] is null)) from generate_series(1, 3) i));
    perform public.marks_submit(r_owner, v_es, null);
    perform public.marks_verify(r_manager, v_es, null);
    v_pub1 := coalesce(v_pub1, public.results_publish_exam(r_owner, v_id));
    if k = 2 then perform public.results_publish_exam(r_owner, v_id); end if;
  end loop;

  -- Terminal rule 9 unchanged: absent in the paper = ABSENT for that terminal.
  perform pg_temp.ok('terminal 1: absent student is ABSENT (rule 9 unchanged)',
    (select result from public.student_results where publication_id = v_pub1 and student_id = v_s[1]) = 'ABSENT');

  v_r := public.results_compute(r_school, null, v_year, v_class);
  perform pg_temp.ok('yearly: absent in one paper of one terminal = subject 0 and FAIL, not ABSENT',
    (select x ->> 'result' from jsonb_array_elements(v_r -> 'students') x where x ->> 'student_id' = v_s[1]::text) = 'FAIL'
    and (select (x ->> 'percentage')::numeric from jsonb_array_elements(v_r -> 'students') x where x ->> 'student_id' = v_s[1]::text) = 35
    and (select x ->> 'division' from jsonb_array_elements(v_r -> 'students') x where x ->> 'student_id' = v_s[1]::text) = 'Fail', v_r::text);
  perform pg_temp.ok('yearly: absent in every exam = ABSENT',
    (select x ->> 'result' from jsonb_array_elements(v_r -> 'students') x where x ->> 'student_id' = v_s[2]::text) = 'ABSENT');
  perform pg_temp.ok('yearly: present everywhere unchanged (70%, PASS)',
    (select x ->> 'result' || '|' || (x ->> 'percentage') from jsonb_array_elements(v_r -> 'students') x
     where x ->> 'student_id' = v_s[3]::text) = 'PASS|70.00');
  perform pg_temp.ok('ranks: pass first, then fail, then absent',
    (select string_agg(x ->> 'rank', ',' order by x ->> 'full_name') from jsonb_array_elements(v_r -> 'students') x) = '2,3,1');
  perform pg_temp.ok('stored terminal result unchanged by the yearly compute',
    (select result from public.student_results where publication_id = v_pub1 and student_id = v_s[1]) = 'ABSENT'
    and (select data ->> 'result' from public.student_results where publication_id = v_pub1 and student_id = v_s[1]) = 'ABSENT');
end;
$$;

do $$
begin
  raise notice 'T3.10 yearly absent checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
