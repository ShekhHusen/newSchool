-- T3.7 checks: character certificate and TC numbered from Number Series, TC Owner only
-- with typed confirmation and reason, student made inactive with the TC number, void,
-- register paging and search, print and reprint history, Teacher / Accountant / other
-- school refusals and grants. Own ids only. Rolled back.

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
  ('e3700000-0000-0000-0000-000000000001', 'owner@g37.test'),
  ('e3700000-0000-0000-0000-000000000002', 'manager@g37.test'),
  ('e3700000-0000-0000-0000-000000000003', 'acct@g37.test'),
  ('e3700000-0000-0000-0000-000000000004', 'teacher@g37.test'),
  ('e3700000-0000-0000-0000-000000000009', 'owner@g37s.test');
insert into public.schools (id, name) values
  ('e3711111-0000-0000-0000-000000000000', 'Certificate Test School R'),
  ('e3722222-0000-0000-0000-000000000000', 'Certificate Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3700000-0000-0000-0000-000000000001', 'e3711111-0000-0000-0000-000000000000', 'X Owner', 'cowner37'),
  ('e3700000-0000-0000-0000-000000000002', 'e3711111-0000-0000-0000-000000000000', 'X Manager', 'cmanager37'),
  ('e3700000-0000-0000-0000-000000000003', 'e3711111-0000-0000-0000-000000000000', 'X Acct', 'cacct37'),
  ('e3700000-0000-0000-0000-000000000004', 'e3711111-0000-0000-0000-000000000000', 'X Teacher', 'cteacher37'),
  ('e3700000-0000-0000-0000-000000000009', 'e3722222-0000-0000-0000-000000000000', 'XS Owner', 'csowner37');
insert into public.user_roles (school_id, user_id, role) values
  ('e3711111-0000-0000-0000-000000000000', 'e3700000-0000-0000-0000-000000000001', 'owner'),
  ('e3711111-0000-0000-0000-000000000000', 'e3700000-0000-0000-0000-000000000002', 'manager'),
  ('e3711111-0000-0000-0000-000000000000', 'e3700000-0000-0000-0000-000000000003', 'accountant'),
  ('e3711111-0000-0000-0000-000000000000', 'e3700000-0000-0000-0000-000000000004', 'teacher'),
  ('e3722222-0000-0000-0000-000000000000', 'e3700000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3711111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3700000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3700000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3700000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3700000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3700000-0000-0000-0000-000000000009';
  v_today date := public.kathmandu_today();
  v_class uuid;
  v_s1 uuid;
  v_s2 uuid;
  v_c1 uuid;
  v_c2 uuid;
  v_tc uuid;
  v_j jsonb;
begin
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G37 Class 10","display_order":10}');
  insert into public.students (school_id, student_no, joined_on, class_id, full_name, date_of_birth)
  values (r_school, 'G37-1', v_today - 400, v_class, 'Asha Certificate', date '2012-05-01') returning id into v_s1;
  insert into public.students (school_id, student_no, joined_on, class_id, full_name)
  values (r_school, 'G37-2', v_today - 400, v_class, 'Bimal Leaving') returning id into v_s2;
  insert into public.student_guardians (school_id, student_id, relation, full_name, is_primary)
  values (r_school, v_s1, 'father', 'Fake Father', true);

  -- 1. Character certificates: Manager issues; numbers in sequence from the series.
  v_c1 := public.certificate_issue_character(r_manager, v_s1, v_today,
    '{"conduct_remark":"Good","purpose":"Further study"}', '198.51.100.90');
  v_c2 := public.certificate_issue_character(r_manager, v_s1, v_today);
  perform pg_temp.ok('sequential numbers from Number Series',
    (select string_agg(right(certificate_no, 1), ',' order by created_at, certificate_no) from public.certificates
     where school_id = r_school and kind = 'character') = '1,2'
    and exists (select 1 from public.number_series where school_id = r_school and document_type = 'character_certificate'));
  perform pg_temp.ok('snapshot: one full name, father, class, typed fields',
    (select snapshot ->> 'full_name' = 'Asha Certificate' and snapshot ->> 'father_name' = 'Fake Father'
            and snapshot ->> 'class_name' = 'G37 Class 10' and snapshot ->> 'conduct_remark' = 'Good'
     from public.certificates where id = v_c1));
  perform pg_temp.ok('issue audited',
    exists (select 1 from public.audit_logs where record_id = v_c1::text and action = 'issue' and ip = '198.51.100.90'));
  perform pg_temp.ok('unknown field and a future date refused',
    pg_temp.state_of(format('select public.certificate_issue_character(%L, %L, %L, ''{"salary":"x"}'')', r_owner, v_s1, v_today)) = '22023'
    and pg_temp.state_of(format('select public.certificate_issue_character(%L, %L, %L)', r_owner, v_s1, v_today + 1)) = '22023');

  -- 2. TC: Owner only, typed student number, reason; the student becomes inactive.
  perform pg_temp.ok('manager cannot issue a TC',
    pg_temp.state_of(format('select public.certificate_issue_tc(%L, %L, %L, %L, ''Family moved'', ''G37-2'')',
      r_manager, v_s2, v_today, v_today)) = '42501');
  perform pg_temp.ok('wrong typed confirmation refused',
    pg_temp.state_of(format('select public.certificate_issue_tc(%L, %L, %L, %L, ''Family moved'', ''G37-1'')',
      r_owner, v_s2, v_today, v_today)) = '22023');
  perform pg_temp.ok('reason required',
    pg_temp.state_of(format('select public.certificate_issue_tc(%L, %L, %L, %L, '''', ''G37-2'')',
      r_owner, v_s2, v_today, v_today)) = '22023');
  v_tc := public.certificate_issue_tc(r_owner, v_s2, v_today, v_today, 'Family moved', 'G37-2',
    '{"last_class_attended":"Class 10"}', false, '198.51.100.91');
  perform pg_temp.ok('TC makes the student inactive with reason tc_issued and the TC number',
    (select status = 'inactive' and status_reason = 'tc_issued' and tc_no = (select certificate_no from public.certificates where id = v_tc)
     from public.students where id = v_s2)
    and exists (select 1 from public.student_status_history where student_id = v_s2 and event = 'deactivated'));
  perform pg_temp.ok('TC audited with the reason',
    exists (select 1 from public.audit_logs where record_id = v_tc::text and action = 'issue'
            and after ->> 'reason' = 'Family moved' and user_id = r_owner));
  perform pg_temp.ok('second TC for an inactive student refused',
    pg_temp.state_of(format('select public.certificate_issue_tc(%L, %L, %L, %L, ''Again'', ''G37-2'')',
      r_owner, v_s2, v_today, v_today)) = '23514');

  -- 3. Void: Owner, reason; the student stays inactive.
  perform pg_temp.ok('manager cannot void',
    pg_temp.state_of(format('select public.certificate_void(%L, %L, ''Typo'')', r_manager, v_c2)) = '42501');
  perform public.certificate_void(r_owner, v_tc, 'Wrong date printed');
  perform pg_temp.ok('voided TC keeps its number used and the student inactive',
    (select status from public.certificates where id = v_tc) = 'void'
    and (select status from public.students where id = v_s2) = 'inactive');

  -- 4. Register and print history.
  v_j := pg_temp.as_user(r_manager, 'select public.certificates_register(null, null, 0, 2)::text')::jsonb;
  perform pg_temp.ok('register lists 3, paged by 2',
    (v_j ->> 'total')::int = 3 and jsonb_array_length(v_j -> 'rows') = 2, v_j::text);
  v_j := pg_temp.as_user(r_manager, 'select public.certificates_register(''transfer'', ''bimal'')::text')::jsonb;
  perform pg_temp.ok('register filters by kind and name; the TC is listed',
    (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,status}' = 'void');
  v_j := pg_temp.as_user(r_owner, format('select public.certificate_print(%L)::text', v_c1))::jsonb;
  perform pg_temp.ok('print returns the certificate and school', (v_j ->> 'print_no')::int = 1
    and v_j #>> '{snapshot,full_name}' = 'Asha Certificate' and v_j #>> '{school,name}' = 'Certificate Test School R');
  v_j := pg_temp.as_user(r_manager, format('select public.certificate_print(%L)::text', v_c1))::jsonb;
  perform pg_temp.ok('reprint counted and audited as reprint',
    (v_j ->> 'print_no')::int = 2
    and (select count(*) from public.certificate_prints where certificate_id = v_c1) = 2
    and exists (select 1 from public.audit_logs where record_id = v_c1::text and action = 'reprint' and user_id = r_manager));

  -- 5. Refusals.
  perform pg_temp.ok('teacher, accountant, other school: no register, no print',
    pg_temp.as_user(r_teacher, 'select coalesce(public.certificates_register()::text, ''null'')') = 'null'
    and pg_temp.as_user(r_acct, format('select coalesce(public.certificate_print(%L)::text, ''null'')', v_c1)) = 'null'
    and pg_temp.as_user(s_owner, format('select coalesce(public.certificate_print(%L)::text, ''null'')', v_c1)) = 'null'
    and pg_temp.as_user(r_teacher, 'select count(*)::text from public.certificates') = '0');
  perform pg_temp.ok('teacher cannot issue; other school student not found',
    pg_temp.state_of(format('select public.certificate_issue_character(%L, %L, %L)', r_teacher, v_s1, v_today)) = '42501'
    and pg_temp.state_of(format('select public.certificate_issue_character(%L, %L, %L)', s_owner, v_s1, v_today)) = 'P0002');

  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('writes closed to app users; no direct writes',
    pg_temp.error_as('authenticated', format('select public.certificate_void(%L, %L, ''x y z'')', r_owner, v_c1)) = '42501'
    and pg_temp.error_as('authenticated', 'update public.certificates set status = ''void''') = '42501'
    and pg_temp.error_as('anon', format('select public.certificate_print(%L)', v_c1)) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.7 certificate checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
