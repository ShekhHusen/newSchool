-- T1.1 role x table matrix for the platform tables (SECURITY §3 "Test requirement").
-- Two fake schools; school A has Owner, Manager (+Teacher), Accountant, Teacher and an
-- inactive user; school B has an Owner. Each check signs in as one user the way
-- Supabase does (role authenticated + JWT sub claim) and asserts allowed and denied cases.
--
-- Run: `pnpm db:test` (linked dev project), or paste the whole file into the Supabase
-- SQL Editor and press Run. Pass = no error. A failure stops with "FAIL: <check>".
-- Everything happens inside one transaction that is rolled back: nothing is kept.

begin;

create temp table t_results (label text not null) on commit drop;

-- Runs p_sql as the given user (null = anon). Returns its single bigint result
-- when p_returns is true; otherwise runs it as a plain command and returns null.
create function pg_temp.as_user(p_uid uuid, p_sql text, p_returns boolean default true)
returns bigint
language plpgsql as $$
declare
  v_n bigint;
begin
  perform set_config(
    'request.jwt.claims',
    case when p_uid is null then '{"role":"anon"}'
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end,
    true);
  if p_uid is null then set local role anon; else set local role authenticated; end if;
  if p_returns then
    execute p_sql into v_n;
  else
    execute p_sql;
  end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return v_n;
end;
$$;

create function pg_temp.expect_count(p_label text, p_uid uuid, p_sql text, p_expected bigint)
returns void
language plpgsql as $$
declare
  v_n bigint := pg_temp.as_user(p_uid, p_sql);
begin
  if v_n is distinct from p_expected then
    raise exception 'FAIL: % (expected %, got %)', p_label, p_expected, v_n;
  end if;
  insert into t_results values (p_label);
end;
$$;

-- p_uid = 'postgres' sentinel (all zeros) runs as the current admin role.
create function pg_temp.expect_error(p_label text, p_uid uuid, p_sql text, p_state text)
returns void
language plpgsql as $$
declare
  v_state text;
begin
  begin
    if p_uid = '00000000-0000-0000-0000-000000000000' then
      execute p_sql;
    else
      perform pg_temp.as_user(p_uid, p_sql, false);
    end if;
  exception when others then
    v_state := sqlstate;
  end;
  if v_state is null then
    raise exception 'FAIL: % (expected error %, it succeeded)', p_label, p_state;
  elsif v_state <> p_state then
    raise exception 'FAIL: % (expected error %, got %)', p_label, p_state, v_state;
  end if;
  insert into t_results values (p_label);
end;
$$;

-- ---------------------------------------------------------------------------
-- Fixtures (fake data, ids are fixed so failures are easy to read)
-- ---------------------------------------------------------------------------
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-000000000001', 'owner@a.test'),
  ('a0000000-0000-0000-0000-000000000002', 'manager@a.test'),
  ('a0000000-0000-0000-0000-000000000003', 'accountant@a.test'),
  ('a0000000-0000-0000-0000-000000000004', 'teacher@a.test'),
  ('a0000000-0000-0000-0000-000000000005', 'gone@a.test'),
  ('b0000000-0000-0000-0000-000000000001', 'owner@b.test');

insert into public.schools (id, name) values
  ('aaaaaaaa-0000-0000-0000-000000000000', 'Test School A'),
  ('bbbbbbbb-0000-0000-0000-000000000000', 'Test School B');

insert into public.profiles (user_id, school_id, full_name, username, email, status) values
  ('a0000000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000000', 'A Owner', 'owner', 'owner@a.test', 'active'),
  ('a0000000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000000', 'A Manager', 'manager', null, 'active'),
  ('a0000000-0000-0000-0000-000000000003', 'aaaaaaaa-0000-0000-0000-000000000000', 'A Accountant', 'accountant', null, 'active'),
  ('a0000000-0000-0000-0000-000000000004', 'aaaaaaaa-0000-0000-0000-000000000000', 'A Teacher', 'teacher', null, 'active'),
  ('a0000000-0000-0000-0000-000000000005', 'aaaaaaaa-0000-0000-0000-000000000000', 'A Former', 'former', null, 'inactive'),
  -- Same username as school A's owner: allowed, usernames are unique per school.
  ('b0000000-0000-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000000', 'B Owner', 'owner', 'owner@b.test', 'active');

insert into public.user_roles (school_id, user_id, role) values
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', 'owner'),
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000002', 'manager'),
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000002', 'teacher'),
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000003', 'accountant'),
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000004', 'teacher'),
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000005', 'owner'),
  ('bbbbbbbb-0000-0000-0000-000000000000', 'b0000000-0000-0000-0000-000000000001', 'owner');

insert into public.fiscal_years (school_id, label_bs, start_date, end_date, status) values
  ('aaaaaaaa-0000-0000-0000-000000000000', '2082/83', '2025-04-14', '2026-04-13', 'closed'),
  ('aaaaaaaa-0000-0000-0000-000000000000', '2083/84', '2026-04-14', '2027-04-13', 'open'),
  ('bbbbbbbb-0000-0000-0000-000000000000', '2083/84', '2026-04-14', '2027-04-13', 'open');

insert into public.academic_years (school_id, label_bs, start_date, end_date, status) values
  ('aaaaaaaa-0000-0000-0000-000000000000', '2083', '2026-04-14', '2027-04-13', 'open'),
  ('bbbbbbbb-0000-0000-0000-000000000000', '2083', '2026-04-14', '2027-04-13', 'open');

insert into public.audit_logs (school_id, user_id, action, table_name, record_id) values
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000001', 'create', 'schools', 'A1'),
  ('aaaaaaaa-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000003', 'update', 'fiscal_years', 'A2'),
  ('bbbbbbbb-0000-0000-0000-000000000000', 'b0000000-0000-0000-0000-000000000001', 'create', 'schools', 'B1');

-- ---------------------------------------------------------------------------
-- Checks
-- ---------------------------------------------------------------------------
do $$
declare
  a_owner constant uuid := 'a0000000-0000-0000-0000-000000000001';
  a_manager constant uuid := 'a0000000-0000-0000-0000-000000000002';
  a_accountant constant uuid := 'a0000000-0000-0000-0000-000000000003';
  a_teacher constant uuid := 'a0000000-0000-0000-0000-000000000004';
  a_inactive constant uuid := 'a0000000-0000-0000-0000-000000000005';
  b_owner constant uuid := 'b0000000-0000-0000-0000-000000000001';
  admin constant uuid := '00000000-0000-0000-0000-000000000000';
  school_a constant text := '''aaaaaaaa-0000-0000-0000-000000000000''';
  school_b constant text := '''bbbbbbbb-0000-0000-0000-000000000000''';
  tbl text;
  u record;
begin
  -- 1. Every school-A role sees school A only, never school B.
  for u in
    select * from (values
      ('owner', a_owner, 5::bigint, 6::bigint, 2::bigint),
      ('manager', a_manager, 1, 2, 0),
      ('accountant', a_accountant, 1, 1, 0),
      ('teacher', a_teacher, 1, 1, 0)
    ) as v(role, uid, profiles, roles, audits)
  loop
    perform pg_temp.expect_count(u.role || ': auth_school_id is school A', u.uid,
      'select count(*) from (select 1 where public.auth_school_id() = ' || school_a || ') x', 1);
    perform pg_temp.expect_count(u.role || ': sees 1 school', u.uid,
      'select count(*) from public.schools', 1);
    perform pg_temp.expect_count(u.role || ': sees own profiles', u.uid,
      'select count(*) from public.profiles', u.profiles);
    perform pg_temp.expect_count(u.role || ': sees own roles', u.uid,
      'select count(*) from public.user_roles', u.roles);
    perform pg_temp.expect_count(u.role || ': sees school A fiscal years', u.uid,
      'select count(*) from public.fiscal_years', 2);
    perform pg_temp.expect_count(u.role || ': sees school A academic years', u.uid,
      'select count(*) from public.academic_years', 1);
    perform pg_temp.expect_count(u.role || ': audit rows visible', u.uid,
      'select count(*) from public.audit_logs', u.audits);

    foreach tbl in array array['schools', 'profiles', 'user_roles', 'fiscal_years',
                               'academic_years', 'audit_logs']
    loop
      perform pg_temp.expect_count(u.role || ': cannot read school B ' || tbl, u.uid,
        format('select count(*) from public.%I where %I = %s', tbl,
               case when tbl = 'schools' then 'id' else 'school_id' end, school_b), 0);
    end loop;
  end loop;

  -- 2. School B's owner sees only school B.
  perform pg_temp.expect_count('B owner: sees 1 school (B)', b_owner,
    'select count(*) from public.schools where id = ' || school_b, 1);
  perform pg_temp.expect_count('B owner: sees no school A profiles', b_owner,
    'select count(*) from public.profiles where school_id = ' || school_a, 0);
  perform pg_temp.expect_count('B owner: sees only school B audit', b_owner,
    'select count(*) from public.audit_logs', 1);

  -- 3. has_role: right roles, multiple roles, no cross-school role.
  perform pg_temp.expect_count('teacher has teacher', a_teacher,
    'select count(*) from (select 1 where public.has_role(''teacher'')) x', 1);
  perform pg_temp.expect_count('teacher is not owner', a_teacher,
    'select count(*) from (select 1 where public.has_role(''owner'')) x', 0);
  perform pg_temp.expect_count('manager also has teacher', a_manager,
    'select count(*) from (select 1 where public.has_role(''manager'') and public.has_role(''teacher'')) x', 1);
  perform pg_temp.expect_count('accountant is not manager', a_accountant,
    'select count(*) from (select 1 where public.has_role(''manager'')) x', 0);

  -- 4. Inactive user: no school, no roles, no rows.
  perform pg_temp.expect_count('inactive: auth_school_id is null', a_inactive,
    'select count(*) from (select 1 where public.auth_school_id() is null) x', 1);
  perform pg_temp.expect_count('inactive: owner role does not count', a_inactive,
    'select count(*) from (select 1 where public.has_role(''owner'')) x', 0);
  foreach tbl in array array['schools', 'profiles', 'user_roles', 'fiscal_years',
                             'academic_years', 'audit_logs']
  loop
    perform pg_temp.expect_count('inactive: sees no ' || tbl, a_inactive,
      format('select count(*) from public.%I', tbl), 0);
  end loop;

  -- 5. Anonymous visitors read nothing and cannot call the helpers.
  foreach tbl in array array['schools', 'profiles', 'user_roles', 'fiscal_years',
                             'academic_years', 'audit_logs']
  loop
    perform pg_temp.expect_error('anon: no access to ' || tbl, null,
      format('select count(*) from public.%I', tbl), '42501');
  end loop;
  perform pg_temp.expect_error('anon: cannot call auth_school_id', null,
    'select (public.auth_school_id() is null)::int::bigint', '42501');

  -- 6. Signed-in users (even the Owner) cannot write directly; writes go through functions.
  perform pg_temp.expect_error('owner: no direct insert into schools', a_owner,
    'insert into public.schools (name) values (''X'')', '42501');
  perform pg_temp.expect_error('owner: no direct update of profiles', a_owner,
    'update public.profiles set full_name = ''X''', '42501');
  perform pg_temp.expect_error('owner: no direct insert into user_roles', a_owner,
    format('insert into public.user_roles (school_id, user_id, role) values (%s, %L, ''owner'')',
           school_a, a_teacher), '42501');
  perform pg_temp.expect_error('accountant: no direct insert into fiscal_years', a_accountant,
    format('insert into public.fiscal_years (school_id, label_bs, start_date, end_date) values (%s, ''2084/85'', ''2027-04-14'', ''2028-04-12'')',
           school_a), '42501');
  perform pg_temp.expect_error('manager: no direct delete of academic_years', a_manager,
    'delete from public.academic_years', '42501');
  perform pg_temp.expect_error('owner: no direct insert into audit_logs', a_owner,
    format('insert into public.audit_logs (school_id, action, table_name) values (%s, ''x'', ''y'')',
           school_a), '42501');
  perform pg_temp.expect_error('teacher: cannot call log_audit', a_teacher,
    'select public.log_audit(''x'', ''y'')', '42501');

  -- 7. audit_logs is insert-only for everyone, including the database admin.
  perform pg_temp.expect_error('owner: cannot update audit_logs', a_owner,
    'update public.audit_logs set action = ''x''', '42501');
  perform pg_temp.expect_error('owner: cannot delete audit_logs', a_owner,
    'delete from public.audit_logs', '42501');
  perform pg_temp.expect_error('admin: UPDATE audit_logs rejected', admin,
    'update public.audit_logs set action = ''x''', '42501');
  perform pg_temp.expect_error('admin: DELETE audit_logs rejected', admin,
    'delete from public.audit_logs', '42501');
  perform pg_temp.expect_error('admin: TRUNCATE audit_logs rejected', admin,
    'truncate public.audit_logs', '42501');

  -- 8. Data rules.
  perform pg_temp.expect_error('role for a user of another school is refused', admin,
    format('insert into public.user_roles (school_id, user_id, role) values (%s, %L, ''manager'')',
           school_b, a_teacher), '23503');
  perform pg_temp.expect_error('duplicate username in one school is refused', admin,
    format('insert into public.profiles (user_id, school_id, full_name, username) values (%L, %s, ''Dup'', ''teacher'')',
           b_owner, school_a), '23505');
  perform pg_temp.expect_error('uppercase username is refused', admin,
    format('update public.profiles set username = ''Teacher'' where user_id = %L', a_teacher),
    '23514');
  perform pg_temp.expect_error('year ending before it starts is refused', admin,
    format('insert into public.fiscal_years (school_id, label_bs, start_date, end_date) values (%s, ''2090/91'', ''2033-04-14'', ''2033-01-01'')',
           school_a), '23514');
end;
$$;

-- 9. log_audit takes user and school from the session, not from the caller, and the IP
--    only from p_ip (D-152): a spoofed X-Forwarded-For header is never stored.
do $$
declare
  v_id bigint;
  v_row public.audit_logs;
begin
  perform set_config('request.jwt.claims',
    '{"sub":"a0000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-forwarded-for":"203.0.113.7, 10.0.0.1"}', true);
  v_id := public.log_audit('update', 'fiscal_years', 'A9', '{"v":1}', '{"v":2}');
  select * into v_row from public.audit_logs where id = v_id;
  if v_row.ip is not null then
    raise exception 'FAIL: log_audit took the IP from the request header: %', v_row.ip;
  end if;
  v_id := public.log_audit('update', 'fiscal_years', 'A9', '{"v":1}', '{"v":2}', '198.51.100.9');
  select * into v_row from public.audit_logs where id = v_id;
  if v_row.school_id <> 'aaaaaaaa-0000-0000-0000-000000000000'
     or v_row.user_id <> 'a0000000-0000-0000-0000-000000000003'
     or v_row.ip is distinct from '198.51.100.9'
     or v_row.after <> '{"v":2}'::jsonb then
    raise exception 'FAIL: log_audit wrote %', row_to_json(v_row);
  end if;
  insert into t_results values ('log_audit records session user, school and IP');
  insert into t_results values ('log_audit ignores a spoofed X-Forwarded-For header');
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.headers', '', true);
end;
$$;

-- 10. RLS is enabled on every table in public (no exceptions).
do $$
declare
  v_missing text;
begin
  select string_agg(c.relname, ', ') into v_missing
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity;
  if v_missing is not null then
    raise exception 'FAIL: RLS disabled on %', v_missing;
  end if;
  insert into t_results values ('RLS enabled on every public table');
end;
$$;

-- 10b. D-147 receipt_print_log (new table): insert-only for every role like audit_logs,
--      school-scoped reads for the office, no direct write by an app user.
do $$
declare
  admin constant uuid := '00000000-0000-0000-0000-000000000000';
  school_a constant text := quote_literal('aaaaaaaa-0000-0000-0000-000000000000');
  a_owner constant uuid := 'a0000000-0000-0000-0000-000000000001';
  a_teacher constant uuid := 'a0000000-0000-0000-0000-000000000004';
  b_owner constant uuid := 'b0000000-0000-0000-0000-000000000001';
begin
  insert into public.receipt_print_log (school_id, receipt_kind, receipt_id)
  values ('aaaaaaaa-0000-0000-0000-000000000000', 'student', gen_random_uuid());
  insert into t_results values ('admin inserts a receipt print row');
  perform pg_temp.expect_error('admin: UPDATE receipt_print_log rejected', admin,
    'update public.receipt_print_log set printed_at = now()', '42501');
  perform pg_temp.expect_error('admin: DELETE receipt_print_log rejected', admin,
    'delete from public.receipt_print_log', '42501');
  perform pg_temp.expect_error('admin: TRUNCATE receipt_print_log rejected', admin,
    'truncate public.receipt_print_log', '42501');
  perform pg_temp.expect_error('owner: no direct insert into receipt_print_log', a_owner,
    format('insert into public.receipt_print_log (school_id, receipt_kind, receipt_id) values (%s, ''student'', gen_random_uuid())', school_a),
    '42501');
  perform pg_temp.expect_count('owner reads the school''s receipt prints', a_owner,
    'select count(*) from public.receipt_print_log', 1);
  perform pg_temp.expect_count('teacher reads no receipt prints', a_teacher,
    'select count(*) from public.receipt_print_log', 0);
  perform pg_temp.expect_count('another school reads no receipt prints', b_owner,
    'select count(*) from public.receipt_print_log', 0);
  perform pg_temp.expect_error('anon: no read of receipt_print_log', null,
    'select count(*) from public.receipt_print_log', '42501');
end;
$$;

-- 11. Function EXECUTE grants (D-072). Only the allow-list below may be called by
--     anon or authenticated; everything else in public is closed. Extension functions
--     are skipped. Add a function here only when its migration grants it on purpose.
do $$
declare
  v_bad text;
begin
  select string_agg(format('%s -> %s', p.oid::regprocedure, r.rolname), '; ') into v_bad
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  cross join (values ('anon'), ('authenticated')) as r(rolname)
  where n.nspname = 'public'
    and not exists (select 1 from pg_depend d
                    where d.objid = p.oid and d.deptype = 'e')
    and has_function_privilege(r.rolname, p.oid, 'EXECUTE')
    and (r.rolname, p.proname) not in (
      ('anon', 'health_check'),
      ('authenticated', 'health_check'),
      ('authenticated', 'auth_school_id'),
      ('authenticated', 'has_role'),
      ('authenticated', 'get_me'),
      ('authenticated', 'list_accounts'),
      ('authenticated', 'active_owner_count'),
      ('authenticated', 'my_settings'),
      ('authenticated', 'ensure_years_today'),
      ('authenticated', 'list_audit_logs'),
      ('authenticated', 'audit_filter_options'),
      ('authenticated', 'list_employees'),
      ('authenticated', 'employee_next_code'),
      ('authenticated', 'is_class_teacher'),
      ('authenticated', 'teaches_subject'),
      ('authenticated', 'class_detail'),
      ('authenticated', 'subjects_taught'),
      ('authenticated', 'employee_lookup'),
      ('authenticated', 'employee_private_fields'),
      -- T1.8 students
      ('authenticated', 'teacher_sees_class'),
      ('authenticated', 'student_private_fields'),
      ('authenticated', 'list_students'),
      ('authenticated', 'get_student'),
      ('authenticated', 'sibling_suggestions'),
      ('authenticated', 'student_lookup'),
      ('authenticated', 'student_next_no'),
      -- T1.9 import
      ('authenticated', 'import_existing_keys'),
      -- T1.11/T1.12 money setup
      ('authenticated', 'is_office'),
      ('authenticated', 'student_fee_plan'),
      ('authenticated', 'bs_month_bounds'),
      -- T1.11b number series
      ('authenticated', 'preview_document_no'),
      ('authenticated', 'preview_series_no'),
      ('authenticated', 'list_number_series'),
      -- T1.10 ledger
      ('authenticated', 'trial_balance'),
      ('authenticated', 'ledger_lines'),
      -- T1.11 / T1.13 / T1.14
      ('authenticated', 'student_dues'),
      ('authenticated', 'receipt_print'),
      ('authenticated', 'journal_receipt_print'),
      ('authenticated', 'list_payments'),
      ('authenticated', 'list_dues_runs'),
      ('authenticated', 'list_openings'),
      -- T1.15 / T1.19
      ('authenticated', 'list_journal_receipts'),
      ('authenticated', 'list_vouchers'),
      ('authenticated', 'day_book'),
      ('authenticated', 'fee_bills_print'),
      -- T1.17 suppliers and purchases
      ('authenticated', 'list_suppliers'),
      ('authenticated', 'list_purchases'),
      ('authenticated', 'get_purchase'),
      ('authenticated', 'list_supplier_payments'),
      ('authenticated', 'supplier_open_items'),
      -- T1.18 inventory and sales
      ('authenticated', 'list_items'),
      ('authenticated', 'list_variants'),
      ('authenticated', 'variant_lookup'),
      ('authenticated', 'list_stock'),
      ('authenticated', 'stock_ledger'),
      ('authenticated', 'list_sales'),
      -- T1.11 / T1.16 left-overs
      ('authenticated', 'list_entries'),
      ('authenticated', 'list_adjustments'),
      ('authenticated', 'list_correction_requests'),
      ('authenticated', 'adjustable_accounts'),
      -- T1.20 dashboard
      ('authenticated', 'dashboard'),
      -- T1.21 reconciliation
      ('authenticated', 'reconciliation'),
      -- T2.1 attendance
      ('authenticated', 'list_attendance_types'),
      -- T2.2 student attendance
      ('authenticated', 'attendance_sections'),
      ('authenticated', 'student_attendance_sheet'),
      -- T2.4 employee attendance and holidays
      ('authenticated', 'employee_attendance_sheet'),
      ('authenticated', 'list_calendar_events'),
      -- T2.5 my attendance
      ('authenticated', 'my_attendance'),
      -- T2.6 leave
      ('authenticated', 'leave_student_lookup'),
      ('authenticated', 'list_leave_applications'),
      -- T2.3 registers and reports
      ('authenticated', 'attendance_register'),
      ('authenticated', 'attendance_summary'),
      ('authenticated', 'class_attendance_report'),
      -- T2.7-T2.11 salary
      ('authenticated', 'list_salary_structures'),
      ('authenticated', 'salary_structure_history'),
      ('authenticated', 'list_advances'),
      ('authenticated', 'salary_employee_lookup'),
      ('authenticated', 'list_salary_adjustments'),
      ('authenticated', 'list_salary_runs'),
      ('authenticated', 'salary_run_detail'),
      ('authenticated', 'salary_slip_detail'),
      ('authenticated', 'list_salary_payments'),
      ('authenticated', 'my_salary_account'),
      ('authenticated', 'my_ledger'),
      -- T2.2b offline pack
      ('authenticated', 'my_offline_pack'),
      -- T3.1 grading
      ('authenticated', 'grading_config'),
      -- T3.2 exams and marks setup
      ('authenticated', 'list_exams'),
      ('authenticated', 'exam_detail'),
      ('authenticated', 'exam_subjects_page'),
      -- C5 exams visibility (used by the table policies)
      ('authenticated', 'exam_visible'),
      ('authenticated', 'exam_subject_visible'),
      -- T3.3 rolls, symbols, admit cards
      ('authenticated', 'roll_list'),
      ('authenticated', 'symbol_list'),
      ('authenticated', 'admit_cards_print'),
      -- T3.4 marks entry
      ('authenticated', 'my_marks_assignments'),
      ('authenticated', 'marks_sheet'),
      -- T3.5 results
      ('authenticated', 'exam_results_view'),
      ('authenticated', 'year_results_view'),
      ('authenticated', 'exam_sheets_list'),
      -- T3.6 marksheets
      ('authenticated', 'result_attendance_list'),
      ('authenticated', 'result_attendance_sheet'),
      ('authenticated', 'marksheet_print'),
      ('authenticated', 'published_results_list'),
      -- T3.7 certificates
      ('authenticated', 'certificates_register'),
      ('authenticated', 'certificate_print'),
      -- T3.8 class routine
      ('authenticated', 'routine_check'),
      ('authenticated', 'routine_grid'),
      -- C2 routine teacher week and bells
      ('authenticated', 'routine_teacher_week'),
      ('authenticated', 'routine_bells'),
      -- T3.9 year end
      ('authenticated', 'year_end_preview'),
      -- T3.9b new-year setup copy
      ('authenticated', 'new_year_preview'),
      ('authenticated', 'new_year_holiday_drafts'),
      -- T3.9c closed-year protection
      ('authenticated', 'year_end_reminder'),
      -- T3.10
      ('authenticated', 'tc_dues'),
      -- T4.1 founders
      ('authenticated', 'list_founders'),
      ('authenticated', 'list_founder_entries'),
      ('authenticated', 'founder_statement'),
      -- T4.2 transport
      ('authenticated', 'list_transport_routes'),
      ('authenticated', 'route_stops_list'),
      ('authenticated', 'transport_options'),
      ('authenticated', 'route_students'),
      ('authenticated', 'student_transport_detail'),
      -- T4.3 collection reminders
      ('authenticated', 'outstanding_list'),
      ('authenticated', 'reminder_context'),
      ('authenticated', 'reminder_log_list'),
      -- T4.4a reports part 1
      ('authenticated', 'report_receipt_register'),
      ('authenticated', 'report_payment_register'),
      ('authenticated', 'report_sales_register'),
      ('authenticated', 'report_purchase_register'),
      ('authenticated', 'report_day_book'),
      ('authenticated', 'report_student_ledger'),
      ('authenticated', 'report_employee_ledger'),
      ('authenticated', 'report_outstanding'),
      ('authenticated', 'report_monthly_report'),
      ('authenticated', 'report_attendance'),
      ('authenticated', 'report_class_attendance'),
      -- T4.4b reports part 2
      ('authenticated', 'report_trial_balance'),
      ('authenticated', 'report_income_expense'),
      ('authenticated', 'report_stock_ledger'),
      -- T4.5
      ('authenticated', 'is_owner_or_accountant'),
      -- T5.2 SMS (reads check the role inside)
      ('authenticated', 'sms_settings_get'),
      ('authenticated', 'sms_status'),
      ('authenticated', 'sms_announcement_preview'),
      ('authenticated', 'sms_opt_out_list'),
      ('authenticated', 'sms_message_list'),
      -- T5.3 portal (Owner reads; portal functions are service role only)
      ('authenticated', 'portal_settings_get'),
      ('authenticated', 'sms_mock_outbox_list'),
      -- T6.1 hostel (RLS helpers and reads; office or warden checked inside)
      ('authenticated', 'my_warden_hostels'),
      ('authenticated', 'hostel_readable'),
      ('authenticated', 'list_hostels'),
      ('authenticated', 'hostel_rooms_list'),
      ('authenticated', 'hostel_beds_list'),
      ('authenticated', 'hostel_occupancy'),
      ('authenticated', 'student_hostel_detail'),
      ('authenticated', 'my_hostels'),
      -- T6.2 night attendance (Owner, Manager or the hostel's warden checked inside)
      ('authenticated', 'night_readable'),
      ('authenticated', 'night_roll_sheet'),
      ('authenticated', 'night_roll_calls'),
      ('authenticated', 'night_absent_list'),
      ('authenticated', 'night_summary'),
      ('authenticated', 'report_night_attendance'),
      -- T6.3 mess and laundry (office / warden checked inside)
      ('authenticated', 'list_mess_plans'),
      ('authenticated', 'mess_students'),
      ('authenticated', 'student_mess_detail'),
      ('authenticated', 'mess_menu_get'),
      ('authenticated', 'laundry_list'),
      ('authenticated', 'laundry_student_options'),
      -- T6.4 outpass and guardian visits (Owner, Manager or the hostel's warden inside)
      ('authenticated', 'outpass_list'),
      ('authenticated', 'outpass_get'),
      ('authenticated', 'guardian_visit_list'),
      -- T6.5 health room (Owner, Manager or named health staff checked inside; reads logged)
      ('authenticated', 'health_staff_list'),
      ('authenticated', 'health_visit_list'),
      ('authenticated', 'student_health'),
      ('authenticated', 'health_student_options'),
      -- T7.3 cut-over (Owner, Accountant checked inside)
      ('authenticated', 'cutover_readiness'),
      -- D-150 BS calendar status of the school (any signed-in staff)
      ('authenticated', 'calendar_status'),
      -- T7.6 parallel run (Owner, Manager, Accountant checked inside)
      ('authenticated', 'parallel_run_day'),
      ('authenticated', 'parallel_run_days'),
      -- T7.7 support requests (Owner all, others their own; checked inside)
      ('authenticated', 'support_request_list'),
      -- D-162 year fallback (D-039): dues preview (Owner, Accountant) and the banner (office)
      ('authenticated', 'dues_run_fallback'),
      ('authenticated', 'new_year_fallback_status')
    );
  if v_bad is not null then
    raise exception 'FAIL: callable by app roles but not allowed: %', v_bad;
  end if;
  insert into t_results values ('only allow-listed functions are callable by anon/authenticated');

  if not has_function_privilege('authenticated', 'public.auth_school_id()', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.has_role(public.app_role)', 'EXECUTE')
     or has_function_privilege('anon', 'public.has_role(public.app_role)', 'EXECUTE') then
    raise exception 'FAIL: auth_school_id/has_role must be callable by authenticated only';
  end if;
  insert into t_results values ('RLS helpers callable by authenticated, not anon');

  if not has_function_privilege('service_role', 'public.log_audit(text, text, text, jsonb, jsonb, text)', 'EXECUTE') then
    raise exception 'FAIL: service_role must keep EXECUTE on log_audit';
  end if;
  insert into t_results values ('service_role keeps log_audit');
end;
$$;

-- 12. Default privileges: a new function is closed to anon and authenticated until a
--     migration grants it (the probe is rolled back with everything else).
create function public.t_probe_new_function() returns integer language sql as 'select 1';
do $$
begin
  if has_function_privilege('anon', 'public.t_probe_new_function()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.t_probe_new_function()', 'EXECUTE') then
    raise exception 'FAIL: new functions are executable by anon/authenticated by default';
  end if;
  insert into t_results values ('new functions are closed by default');
end;
$$;

-- 13. Triggers still fire after their functions were closed to app roles
--     (the seed script updates profiles as the service role).
do $$
declare
  v_after timestamptz;
begin
  -- The trigger must replace the old value written here with now().
  set local role service_role;
  update public.profiles set full_name = 'A Teacher 2', updated_at = '2000-01-01'
  where user_id = 'a0000000-0000-0000-0000-000000000004';
  reset role;
  select updated_at into v_after from public.profiles
  where user_id = 'a0000000-0000-0000-0000-000000000004';
  if v_after is distinct from now() then
    raise exception 'FAIL: set_updated_at did not fire for service_role (got %)', v_after;
  end if;
  insert into t_results values ('service_role update fires set_updated_at');
end;
$$;

do $$
begin
  raise notice 'T1.1 RLS matrix: all % checks passed', (select count(*) from t_results);
end;
$$;

rollback;
