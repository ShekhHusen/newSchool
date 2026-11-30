-- T6.5 checks (D-137): health room records are restricted. Only the Owner, the Manager and
-- the users the Owner names as health room staff read or write them; Teacher, Accountant,
-- warden and another school are refused; a removed staff member loses access at once;
-- every read writes a 'view' audit row; audit rows never hold the complaint or treatment
-- text; app users cannot select the tables directly; void with a reason (no delete); the
-- night roll call gets only "resting in the health room" (no medical detail); grants.
-- Own ids only ("Test School R6"). Fake data only. Pass = no error. Rolled back.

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
  return 'ok';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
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
  ('fa000000-0000-0000-0000-000000000001', 'owner@r6.test'),
  ('fa000000-0000-0000-0000-000000000002', 'manager@r6.test'),
  ('fa000000-0000-0000-0000-000000000003', 'acct@r6.test'),
  ('fa000000-0000-0000-0000-000000000004', 'teacher@r6.test'),
  ('fa000000-0000-0000-0000-000000000005', 'nurse@r6.test'),
  ('fa000000-0000-0000-0000-000000000006', 'warden@r6.test'),
  ('fa000000-0000-0000-0000-000000000007', 'owner@s6.test');
insert into public.schools (id, name) values
  ('fa111111-0000-0000-0000-000000000000', 'Test School R6'),
  ('fa222222-0000-0000-0000-000000000000', 'Test School S6');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fa000000-0000-0000-0000-000000000001', 'fa111111-0000-0000-0000-000000000000', 'R6 Owner', 'r6owner'),
  ('fa000000-0000-0000-0000-000000000002', 'fa111111-0000-0000-0000-000000000000', 'R6 Manager', 'r6manager'),
  ('fa000000-0000-0000-0000-000000000003', 'fa111111-0000-0000-0000-000000000000', 'R6 Acct', 'r6acct'),
  ('fa000000-0000-0000-0000-000000000004', 'fa111111-0000-0000-0000-000000000000', 'R6 Teacher', 'r6teacher'),
  ('fa000000-0000-0000-0000-000000000005', 'fa111111-0000-0000-0000-000000000000', 'R6 Nurse', 'r6nurse'),
  ('fa000000-0000-0000-0000-000000000006', 'fa111111-0000-0000-0000-000000000000', 'R6 Warden', 'r6warden'),
  ('fa000000-0000-0000-0000-000000000007', 'fa222222-0000-0000-0000-000000000000', 'S6 Owner', 's6owner');
insert into public.user_roles (school_id, user_id, role) values
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000001', 'owner'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000002', 'manager'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000003', 'accountant'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000004', 'teacher'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000005', 'teacher'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000006', 'teacher'),
  ('fa222222-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000007', 'owner');

do $$
declare
  t_owner constant uuid := 'fa000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fa000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fa000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fa000000-0000-0000-0000-000000000004';
  t_nurse constant uuid := 'fa000000-0000-0000-0000-000000000005';
  t_warden constant uuid := 'fa000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'fa000000-0000-0000-0000-000000000007';
  v_school constant uuid := 'fa111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_class uuid; v_h uuid; v_r uuid; v_bed uuid[];
  v_a uuid; v_b uuid; v_x uuid; v_staff uuid; v_v1 uuid; v_v2 uuid; v_v3 uuid;
  v_j jsonb; v_n int;
begin
  select b.bs_year, m.n::smallint as month into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"R6 Class 4","display_order":4}');
  v_a := public.student_save(t_owner, null, format('{"student_no":"R6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Health Asha","gender":"female","blood_group":"B+","medical_notes":"Fake note: mild asthma"}', v_class)::jsonb);
  v_b := public.student_save(t_owner, null, format('{"student_no":"R6-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Health Bina","gender":"female"}', v_class)::jsonb);
  v_x := public.student_save(t_other, null, format('{"student_no":"S6-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Other Kid"}',
    public.academic_save(t_other, 'classes', null, '{"name":"S6 Class","display_order":1}'))::jsonb);
  v_h := public.hostel_save(t_owner, null, '{"name":"R6 Girls","hostel_type":"girls","monthly_fee_paisa":1}');
  v_r := public.hostel_room_save(t_owner, null, v_h, '{"room_no":"R1","capacity":2}');
  select array_agg(id order by bed_no) into v_bed from public.hostel_beds where room_id = v_r;
  perform public.hostel_allocate(t_owner, v_a, v_bed[1], v_today - 10, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_b, v_bed[2], v_today - 10, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_warden_add(t_owner, v_h, null, t_warden);

  -- 1. Health room staff: the Owner names them; the Manager cannot.
  perform pg_temp.ok('manager and accountant cannot name health staff',
    pg_temp.state_of(format('select public.health_staff_add(%L, %L)', t_manager, t_nurse)) = '42501'
    and pg_temp.state_of(format('select public.health_staff_add(%L, %L)', t_acct, t_nurse)) = '42501');
  v_staff := public.health_staff_add(t_owner, t_nurse);
  perform pg_temp.ok('owner names the nurse; twice refused; another school''s user not found',
    v_staff is not null
    and pg_temp.state_of(format('select public.health_staff_add(%L, %L)', t_owner, t_nurse)) = '23505'
    and pg_temp.state_of(format('select public.health_staff_add(%L, %L)', t_owner, t_other)) = 'P0002');
  perform pg_temp.ok('staff list: owner only',
    jsonb_array_length(pg_temp.as_user(t_owner, 'select public.health_staff_list()::text')::jsonb -> 'rows') = 1
    and pg_temp.as_user(t_manager, 'select public.health_staff_list()::text') = 'ERROR:42501');
  perform pg_temp.ok('get_me: isHealthStaff for the nurse only',
    (pg_temp.as_user(t_nurse, 'select public.get_me()::text')::jsonb ->> 'isHealthStaff')::boolean
    and not (pg_temp.as_user(t_teacher, 'select public.get_me()::text')::jsonb ->> 'isHealthStaff')::boolean
    and not (pg_temp.as_user(t_owner, 'select public.get_me()::text')::jsonb ->> 'isHealthStaff')::boolean);

  -- 2. Visits: nurse, Owner, Manager write; Teacher, Accountant, warden refused.
  v_v1 := public.health_visit_save(t_nurse, null, v_a, '{"complaint":"Fake fever and headache","temperature_c":38.6,"treatment":"Fake paracetamol 500 mg","outcome":"rest","follow_up":"Check at 4 PM"}');
  v_v2 := public.health_visit_save(t_manager, null, v_b, '{"complaint":"Fake knee scrape","outcome":"back_to_class","treatment":"Fake dressing"}');
  perform pg_temp.ok('teacher, accountant, warden cannot write a visit',
    pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"rest"}'')', t_teacher, v_a)) = '42501'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"rest"}'')', t_acct, v_a)) = '42501'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"rest"}'')', t_warden, v_a)) = '42501');
  perform pg_temp.ok('another school''s student is not found; another school cannot write here',
    pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"rest"}'')', t_nurse, v_x)) = 'P0002'
    and pg_temp.state_of(format('select public.health_visit_save(%L, %L, null, ''{"outcome":"hospital"}'')', t_other, v_v1)) = 'P0002');
  perform pg_temp.ok('checks: complaint, outcome, temperature 30-45, no future time',
    pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"x","outcome":"rest"}'')', t_nurse, v_a)) = '22023'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"school"}'')', t_nurse, v_a)) = '22023'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"rest","temperature_c":50}'')', t_nurse, v_a)) = '22023'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, %L)', t_nurse, v_a,
      jsonb_build_object('complaint', 'Cough', 'outcome', 'rest', 'visit_at', now() + interval '1 day'))) = '22023');
  perform public.health_visit_save(t_nurse, v_v1, null, '{"follow_up":"Fake: better in the evening","outcome":"rest"}');
  perform pg_temp.ok('edit: saved; the audit row names the fields only',
    (select follow_up = 'Fake: better in the evening' from public.health_visits where id = v_v1)
    and (select after -> 'fields' = '["follow_up", "outcome"]'::jsonb from public.audit_logs
         where table_name = 'health_visits' and record_id = v_v1::text and action = 'update'));

  -- 3. Void with a reason; never deleted.
  v_v3 := public.health_visit_save(t_owner, null, v_b, '{"complaint":"Fake wrong entry","outcome":"sent_home"}');
  perform pg_temp.ok('void needs a reason',
    pg_temp.state_of(format('select public.health_visit_void(%L, %L, ''x'')', t_nurse, v_v3)) = '22023');
  perform public.health_visit_void(t_nurse, v_v3, 'Wrong student');
  perform pg_temp.ok('voided (kept, not deleted) and cannot be changed',
    (select status = 'voided' and void_reason = 'Wrong student' from public.health_visits where id = v_v3)
    and pg_temp.state_of(format('select public.health_visit_save(%L, %L, null, ''{"outcome":"rest"}'')', t_nurse, v_v3)) = '22023');

  -- 4. Logged reads.
  v_n := (select count(*) from public.audit_logs where school_id = v_school and table_name = 'health_visits' and action = 'view');
  v_j := pg_temp.as_user(t_nurse, format('select public.health_visit_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('nurse list: 2 recorded today (void hidden), counts, with the medical text',
    (v_j ->> 'total')::int = 2 and (v_j -> 'totals' ->> 'rest')::int = 1
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'complaint' = 'Fake fever and headache'), v_j::text);
  perform pg_temp.ok('the list read wrote a view audit row by the nurse',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'health_visits' and action = 'view') = v_n + 1
    and exists (select 1 from public.audit_logs where table_name = 'health_visits' and action = 'view' and user_id = t_nurse and record_id = 'list'));
  perform pg_temp.ok('voided shown when asked',
    (pg_temp.as_user(t_owner, format('select public.health_visit_list(%L, %L, ''{"voided":true}'')::text', v_today, v_today))::jsonb ->> 'total')::int = 3);
  v_j := pg_temp.as_user(t_manager, format('select public.student_health(%L)::text', v_a))::jsonb;
  perform pg_temp.ok('student page: restricted fields and visits; the view names the student',
    v_j -> 'student' ->> 'blood_group' = 'B+' and v_j -> 'student' ->> 'medical_notes' = 'Fake note: mild asthma'
    and jsonb_array_length(v_j -> 'visits') = 1
    and exists (select 1 from public.audit_logs where table_name = 'health_visits' and action = 'view'
                and user_id = t_manager and record_id = v_a::text), v_j::text);
  perform pg_temp.ok('teacher, accountant, warden refused every health read',
    pg_temp.as_user(t_teacher, format('select public.health_visit_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_acct, format('select public.student_health(%L)::text', v_a)) = 'ERROR:42501'
    and pg_temp.as_user(t_warden, format('select public.student_health(%L)::text', v_a)) = 'ERROR:42501'
    and pg_temp.as_user(t_warden, 'select public.health_student_options()::text') = 'ERROR:42501');
  perform pg_temp.ok('another school: this school''s student is null and its list is empty',
    pg_temp.as_user(t_other, format('select public.student_health(%L)::text', v_a)) is null
    and (pg_temp.as_user(t_other, format('select public.health_visit_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('no app user selects the tables directly (no grant)',
    pg_temp.as_user(t_owner, 'select count(*)::text from public.health_visits') = 'ERROR:42501'
    and pg_temp.as_user(t_nurse, 'select count(*)::text from public.health_visits') = 'ERROR:42501'
    and pg_temp.as_user(t_owner, 'select count(*)::text from public.health_staff') = 'ERROR:42501');
  perform pg_temp.ok('no audit row holds the complaint, treatment or follow-up text',
    not exists (select 1 from public.audit_logs where school_id = v_school
      and (coalesce(after::text, '') || coalesce(before::text, '')) ~* '(fever|paracetamol|scrape|dressing|better in the evening|wrong entry)'));

  -- 5. Night roll call: only "resting in the health room", no detail.
  v_j := pg_temp.as_user(t_warden, format('select public.night_roll_sheet(%L, %L)::text', v_h, v_today))::jsonb;
  perform pg_temp.ok('warden sheet: health_rest for Asha (rest today), not for Bina (back to class)',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_a and (r ->> 'health_rest')::boolean)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'student_id')::uuid = v_b and not (r ->> 'health_rest')::boolean), v_j::text);
  perform pg_temp.ok('the warden sheet holds no medical text',
    v_j::text !~* '(fever|paracetamol|scrape|asthma|headache)', v_j::text);
  perform public.health_visit_void(t_owner, v_v1, 'Fake test void');
  perform pg_temp.ok('a voided rest visit no longer marks the night',
    not exists (select 1 from jsonb_array_elements(pg_temp.as_user(t_warden, format('select public.night_roll_sheet(%L, %L)::text', v_h, v_today))::jsonb -> 'rows') r
                where (r ->> 'health_rest')::boolean));

  -- 6. Removed staff loses access at once.
  perform pg_temp.ok('manager cannot remove health staff', pg_temp.state_of(format('select public.health_staff_remove(%L, %L)', t_manager, v_staff)) = '42501');
  perform public.health_staff_remove(t_owner, v_staff);
  perform pg_temp.ok('removed nurse: reads and writes refused, menu flag off',
    pg_temp.as_user(t_nurse, format('select public.health_visit_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, ''{"complaint":"Cough","outcome":"rest"}'')', t_nurse, v_a)) = '42501'
    and not (pg_temp.as_user(t_nurse, 'select public.get_me()::text')::jsonb ->> 'isHealthStaff')::boolean);
  perform pg_temp.ok('staff changes are audited',
    (select count(*) from public.audit_logs where table_name = 'health_staff' and school_id = v_school) = 2);

  -- 7. Grants.
  perform pg_temp.ok('writes service role only; reads authenticated; helpers closed; no table grant',
    not has_function_privilege('authenticated', 'public.health_visit_save(uuid, uuid, uuid, jsonb, text, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.health_staff_add(uuid, uuid, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.health_visit_void(uuid, uuid, text, text)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.health_visit_list(date, date, jsonb, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.student_health(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.health_actor_school(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.health_resting_on(uuid, date)', 'EXECUTE')
    and not exists (select 1 from information_schema.role_table_grants where table_name in ('health_visits', 'health_staff')
         and grantee in ('authenticated', 'anon'))
    and (select bool_and(c.relrowsecurity) from pg_class c where c.relname in ('health_visits', 'health_staff') and c.relnamespace = 'public'::regnamespace));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
