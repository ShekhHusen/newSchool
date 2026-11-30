-- T1.8 checks: students and admission. Roles (O/M write; A reads; T own class only),
-- restricted fields (birth certificate, IEMIS, blood group, medical notes, emergency
-- contact: Owner and Manager only, masked in audit), permanent student number,
-- deactivate and re-admission history, sibling link, other school isolated.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only.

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

-- Runs p_sql as a signed-in user; returns its text result, or 'ERROR:<sqlstate>'.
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
  ('e2000000-0000-0000-0000-000000000001', 'owner@s.test'),
  ('e2000000-0000-0000-0000-000000000002', 'manager@s.test'),
  ('e2000000-0000-0000-0000-000000000003', 'acct@s.test'),
  ('e2000000-0000-0000-0000-000000000004', 'teacher@s.test'),
  ('e2000000-0000-0000-0000-000000000005', 'teacher2@s.test'),
  ('e2000000-0000-0000-0000-000000000006', 'other@s.test');
insert into public.schools (id, name) values
  ('e2111111-0000-0000-0000-000000000000', 'Test School S'),
  ('e2222222-0000-0000-0000-000000000000', 'Other School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e2000000-0000-0000-0000-000000000001', 'e2111111-0000-0000-0000-000000000000', 'S Owner', 'sowner'),
  ('e2000000-0000-0000-0000-000000000002', 'e2111111-0000-0000-0000-000000000000', 'S Manager', 'smanager'),
  ('e2000000-0000-0000-0000-000000000003', 'e2111111-0000-0000-0000-000000000000', 'S Acct', 'sacct'),
  ('e2000000-0000-0000-0000-000000000004', 'e2111111-0000-0000-0000-000000000000', 'S Teacher', 'steacher'),
  ('e2000000-0000-0000-0000-000000000005', 'e2111111-0000-0000-0000-000000000000', 'S Teacher 2', 'steacher2'),
  ('e2000000-0000-0000-0000-000000000006', 'e2222222-0000-0000-0000-000000000000', 'Other Owner', 'sother');
insert into public.user_roles (school_id, user_id, role) values
  ('e2111111-0000-0000-0000-000000000000', 'e2000000-0000-0000-0000-000000000001', 'owner'),
  ('e2111111-0000-0000-0000-000000000000', 'e2000000-0000-0000-0000-000000000002', 'manager'),
  ('e2111111-0000-0000-0000-000000000000', 'e2000000-0000-0000-0000-000000000003', 'accountant'),
  ('e2111111-0000-0000-0000-000000000000', 'e2000000-0000-0000-0000-000000000004', 'teacher'),
  ('e2111111-0000-0000-0000-000000000000', 'e2000000-0000-0000-0000-000000000005', 'teacher'),
  ('e2222222-0000-0000-0000-000000000000', 'e2000000-0000-0000-0000-000000000006', 'owner');

do $$
declare
  t_owner constant uuid := 'e2000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e2000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e2000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e2000000-0000-0000-0000-000000000004';
  t_teacher2 constant uuid := 'e2000000-0000-0000-0000-000000000005';
  t_other constant uuid := 'e2000000-0000-0000-0000-000000000006';
  v_school constant uuid := 'e2111111-0000-0000-0000-000000000000';
  v_c5 uuid; v_c6 uuid; v_5a uuid; v_5b uuid; v_emp uuid;
  v_s1 uuid; v_s2 uuid; v_s3 uuid; v_fam uuid;
  v_j jsonb; v_text text; v_col text; v_audit text;
begin
  v_c5 := public.academic_save(t_owner, 'classes', null, '{"name":"S Class 5","display_order":5}');
  v_c6 := public.academic_save(t_owner, 'classes', null, '{"name":"S Class 6","display_order":6}');
  v_5a := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c5)::jsonb);
  v_5b := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"B"}', v_c5)::jsonb);
  v_emp := public.employee_save(t_owner, null, '{"code":"S-T1","full_name":"Class Teacher",
    "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
  update public.profiles set employee_id = v_emp where user_id = t_teacher;
  perform public.class_teacher_set(t_owner, v_5a, v_emp);

  -- 1. Admission: Owner and Manager; Accountant and Teacher refused.
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"S-1001","joined_on":"2025-04-14",
    "class_id":"%s","section_id":"%s","roll_no":1,"full_name":"Asha Gurung","gender":"female",
    "date_of_birth":"2015-01-02","birth_certificate_no":"BC-778899","iemis_code":"IEMIS-4455",
    "blood_group":"B+","medical_notes":"Asthma inhaler","emergency_contact_name":"Uncle Ram",
    "emergency_contact_phone":"9800000099","emergency_contact_relation":"Uncle",
    "province_id":3,"district_id":27,"ward_no":4,"tole":"Baneshwor",
    "old_ledger_name":"Asha G","opening_date":"2025-04-14","opening_balance_paisa":250000,
    "nationality":"Nepali","residence_type":"day_scholar","documents_received":"birth_certificate"}', v_c5, v_5a)::jsonb,
    '[{"relation":"father","full_name":"Hari Gurung","phone":"9801111111","is_primary":true},
      {"relation":"mother","full_name":"Sita Gurung","phone":"9802222222","occupation":"Nurse"}]'::jsonb,
    '198.51.100.70');
  v_s2 := public.student_save(t_manager, null, format('{"student_no":"S-1002","joined_on":"2025-04-14",
    "class_id":"%s","section_id":"%s","roll_no":2,"full_name":"Bikash Gurung"}', v_c5, v_5b)::jsonb,
    '[{"relation":"father","full_name":"Hari Gurung","phone":"980-1111111"}]'::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"S-1003","joined_on":"2025-04-14",
    "class_id":"%s","full_name":"Chandra Rai"}', v_c6)::jsonb);
  perform pg_temp.ok('accountant cannot admit',
    pg_temp.state_of(format('select public.student_save(%L, null, ''{"student_no":"S-9","joined_on":"2025-04-14","class_id":"%s","full_name":"X"}'')', t_acct, v_c5)) = '42501');
  perform pg_temp.ok('teacher cannot admit',
    pg_temp.state_of(format('select public.student_save(%L, null, ''{"student_no":"S-9","joined_on":"2025-04-14","class_id":"%s","full_name":"X"}'')', t_teacher, v_c5)) = '42501');
  perform pg_temp.ok('student functions are not callable by signed-in users',
    pg_temp.as_user(t_owner, format('select public.student_save(%L, null, ''{}'')::text', t_owner)) = 'ERROR:42501');
  perform pg_temp.ok('guardians saved, one primary',
    (select count(*) from public.student_guardians where student_id = v_s1 and deleted_at is null) = 2
    and (select count(*) from public.student_guardians where student_id = v_s1 and is_primary) = 1);
  perform pg_temp.ok('first guardian becomes primary when none chosen',
    (select is_primary from public.student_guardians where student_id = v_s2));

  -- 2. Student number: unique (ignoring case), never edited.
  perform pg_temp.ok('duplicate number refused',
    pg_temp.state_of(format('select public.student_save(%L, null, ''{"student_no":"s-1001","joined_on":"2025-04-14","class_id":"%s","full_name":"Dup"}'')', t_owner, v_c5)) = '23505');
  perform pg_temp.ok('number change refused by the function',
    pg_temp.state_of(format('select public.student_save(%L, %L, ''{"student_no":"S-2001"}'')', t_owner, v_s1)) = '23514');
  perform pg_temp.ok('number change refused by the table',
    pg_temp.state_of(format('update public.students set student_no = ''S-2001'' where id = %L', v_s1)) = '23514');
  perform pg_temp.ok('section of another class refused',
    pg_temp.state_of(format('select public.student_save(%L, %L, ''{"class_id":"%s","section_id":"%s"}'')', t_owner, v_s3, v_c6, v_5a)) = '22023');

  -- 3. Restricted columns: no direct read for any signed-in role.
  foreach v_col in array array['birth_certificate_no', 'iemis_code', 'blood_group', 'medical_notes',
                               'emergency_contact_name', 'emergency_contact_phone', 'emergency_contact_relation'] loop
    perform pg_temp.ok('manager cannot select ' || v_col,
      pg_temp.as_user(t_manager, format('select %I from public.students limit 1', v_col)) = 'ERROR:42501');
    perform pg_temp.ok('accountant cannot select ' || v_col,
      pg_temp.as_user(t_acct, format('select %I from public.students limit 1', v_col)) = 'ERROR:42501');
    perform pg_temp.ok('teacher cannot select ' || v_col,
      pg_temp.as_user(t_teacher, format('select %I from public.students limit 1', v_col)) = 'ERROR:42501');
  end loop;
  perform pg_temp.ok('select * refused',
    pg_temp.as_user(t_acct, 'select count(*)::text from (select * from public.students) x') = 'ERROR:42501');
  perform pg_temp.ok('owner reads restricted fields through the function',
    pg_temp.as_user(t_owner, format('select public.student_private_fields(%L) ->> ''birth_certificate_no''', v_s1)) = 'BC-778899');
  perform pg_temp.ok('manager reads restricted fields through the function',
    pg_temp.as_user(t_manager, format('select public.student_private_fields(%L) ->> ''medical_notes''', v_s1)) = 'Asthma inhaler');
  perform pg_temp.ok('accountant denied restricted fields',
    pg_temp.as_user(t_acct, format('select coalesce(public.student_private_fields(%L)::text, ''null'')', v_s1)) = 'null');
  perform pg_temp.ok('teacher denied restricted fields',
    pg_temp.as_user(t_teacher, format('select coalesce(public.student_private_fields(%L)::text, ''null'')', v_s1)) = 'null');
  v_j := pg_temp.as_user(t_acct, format('select public.get_student(%L)::text', v_s1))::jsonb;
  perform pg_temp.ok('accountant gets number and name, no restricted key',
    v_j ->> 'student_no' = 'S-1001' and v_j ->> 'full_name' = 'Asha Gurung'
    and not (v_j ?| public.student_private_keys()), v_j::text);

  -- 4. Who sees which students.
  v_j := pg_temp.as_user(t_acct, 'select public.list_students()::text')::jsonb;
  perform pg_temp.ok('accountant lists all three', (v_j ->> 'total')::int = 3, v_j::text);
  perform pg_temp.ok('list has the primary guardian', v_j::text like '%Hari Gurung%');
  v_j := pg_temp.as_user(t_teacher, 'select public.list_students()::text')::jsonb;
  perform pg_temp.ok('class teacher of 5 A sees only 5 A',
    (v_j ->> 'total')::int = 1 and v_j #>> '{rows,0,student_no}' = 'S-1001', v_j::text);
  perform pg_temp.ok('teacher cannot read a student of another section',
    pg_temp.as_user(t_teacher, format('select coalesce(public.get_student(%L)::text, ''none'')', v_s2)) = 'none');
  perform pg_temp.ok('teacher reads guardians of own class only',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.student_guardians') = '2');
  perform pg_temp.ok('teacher without a class sees no student',
    pg_temp.as_user(t_teacher2, 'select count(*)::text from public.students') = '0');
  perform pg_temp.ok('teacher sees no family',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.families') = '0');
  perform pg_temp.ok('other school sees nothing',
    pg_temp.as_user(t_other, 'select count(*)::text from public.students where school_id <> ''e2222222-0000-0000-0000-000000000000''') = '0');
  perform pg_temp.ok('lookup finds by number prefix',
    pg_temp.as_user(t_acct, 'select public.student_lookup(''S-100'')::text') like '%S-1003%');
  perform pg_temp.ok('teacher lookup is empty',
    pg_temp.as_user(t_teacher, 'select coalesce(public.student_lookup(''S'')::text, ''null'')') = 'null');

  -- 5. Deactivate (TC) then re-admit: same number, history of three events.
  perform public.student_deactivate(t_manager, v_s1, 'tc_issued', '2026-03-01', 'Moved city', 'TC-0007');
  perform pg_temp.ok('inactive with reason',
    (select status = 'inactive' and status_reason = 'tc_issued' and tc_no = 'TC-0007' from public.students where id = v_s1));
  perform pg_temp.ok('accountant cannot deactivate',
    pg_temp.state_of(format('select public.student_deactivate(%L, %L, ''left'', ''2026-03-01'')', t_acct, v_s2)) = '42501');
  perform public.student_readmit(t_owner, v_s1, '2026-04-20', v_c6, null, 5::smallint, 'Came back');
  perform pg_temp.ok('re-admitted keeps the number and moves class',
    (select status = 'active' and student_no = 'S-1001' and class_id = v_c6 and roll_no = 5 from public.students where id = v_s1));
  v_j := pg_temp.as_user(t_owner, format('select public.get_student(%L)::text', v_s1))::jsonb;
  perform pg_temp.ok('history shows admitted, deactivated, readmitted',
    jsonb_array_length(v_j -> 'history') = 3 and v_j #>> '{history,1,tc_no}' = 'TC-0007'
    and v_j #>> '{history,2,event}' = 'readmitted', v_j::text);

  -- 6. Siblings: suggested by the same guardian name and phone, then linked.
  v_j := pg_temp.as_user(t_manager, format('select public.sibling_suggestions(%L)::text', v_s2))::jsonb;
  perform pg_temp.ok('suggestion found by guardian name and phone',
    v_j::text like '%S-1001%', v_j::text);
  v_fam := public.student_link_sibling(t_manager, v_s2, v_s1);
  perform pg_temp.ok('both in one family',
    (select count(*) from public.students where family_id = v_fam) = 2);
  v_j := pg_temp.as_user(t_owner, format('select public.get_student(%L)::text', v_s2))::jsonb;
  perform pg_temp.ok('sibling shows on the student', v_j #>> '{siblings,0,student_no}' = 'S-1001', v_j::text);
  perform public.student_unlink_family(t_manager, v_s2);
  perform pg_temp.ok('unlinked', (select family_id is null from public.students where id = v_s2));

  -- 7. Audit: created and edited, restricted values masked.
  perform public.student_save(t_owner, v_s1, '{"blood_group":"O+","full_name":"Asha K Gurung"}');
  select string_agg(coalesce(before::text, '') || ' ' || coalesce(after::text, ''), ' | ') into v_audit
  from public.audit_logs where table_name = 'students' and record_id = v_s1::text;
  perform pg_temp.ok('audit never holds restricted values',
    v_audit not like '%BC-778899%' and v_audit not like '%IEMIS-4455%' and v_audit not like '%Asthma%'
    and v_audit not like '%Uncle Ram%' and v_audit not like '%9800000099%' and v_audit not like '%"B+"%'
    and v_audit not like '%"O+"%', v_audit);
  perform pg_temp.ok('audit shows the change',
    exists (select 1 from public.audit_logs where table_name = 'students' and record_id = v_s1::text
            and action = 'update' and after ->> 'blood_group' = '***' and after ->> 'full_name' = 'Asha K Gurung'));
  perform pg_temp.ok('audit for deactivate and readmit',
    (select count(*) from public.audit_logs where table_name = 'students' and record_id = v_s1::text
       and action in ('deactivate', 'readmit')) = 2);
  perform pg_temp.ok('guardian change audited',
    exists (select 1 from public.audit_logs where table_name = 'student_guardians' and record_id = v_s1::text));
  perform pg_temp.ok('no direct writes for signed-in users',
    pg_temp.as_user(t_owner, format('update public.students set full_name = ''X'' where id = %L', v_s3)) = 'ERROR:42501');
  perform pg_temp.ok('audit rows belong to the school',
    not exists (select 1 from public.audit_logs where table_name = 'students' and record_id = v_s1::text
                and school_id <> v_school));
end;
$$;

do $$
begin
  raise notice 'T1.8 student checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
