-- D-149 Fixes B checks. B2 cut-over: a username such as "owner" or "teacher" is not a demo
-- login; an @demo.school email on the profile or only on the login is; one active Owner is
-- a Problem (fail), two are OK. B2 parallel run: reversed receipts of the day are reported
-- on their own and not counted in the figures; only the Owner marks a day reviewed
-- (audited, undo audited, repeat no change); the days list shows the mark and the count;
-- no direct table access. B3 Day Book role matrix: the founder's name for the Owner and the
-- Accountant, "Founder transaction" for the Manager; a Teacher gets no Day Book. Own ids only
-- ("Test School FB"). Pass = no error. Rolled back.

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
  return sqlstate;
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

create function pg_temp.check_of(p_ready jsonb, p_key text) returns text
language sql as $$
  select c ->> 'status' from jsonb_array_elements(p_ready -> 'checks') c where c ->> 'key' = p_key;
$$;

insert into auth.users (id, email) values
  ('fb000000-0000-0000-0000-000000000001', 'owner@fb.test'),
  ('fb000000-0000-0000-0000-000000000002', 'manager@fb.test'),
  ('fb000000-0000-0000-0000-000000000003', 'acct@fb.test'),
  ('fb000000-0000-0000-0000-000000000004', 'teacher@fb.test'),
  ('fb000000-0000-0000-0000-000000000005', 'owner2@fb.test'),
  ('fb000000-0000-0000-0000-000000000006', 'fb.fake.login@demo.school');
insert into public.schools (id, name) values ('fb111111-0000-0000-0000-000000000000', 'Test School FB');
-- Usernames like the demo ones, with real-looking emails: not demo logins (B2).
insert into public.profiles (user_id, school_id, full_name, username, email) values
  ('fb000000-0000-0000-0000-000000000001', 'fb111111-0000-0000-0000-000000000000', 'FB Owner', 'owner', 'owner@fb.test'),
  ('fb000000-0000-0000-0000-000000000002', 'fb111111-0000-0000-0000-000000000000', 'FB Manager', 'manager', null),
  ('fb000000-0000-0000-0000-000000000003', 'fb111111-0000-0000-0000-000000000000', 'FB Acct', 'accountant', null),
  ('fb000000-0000-0000-0000-000000000004', 'fb111111-0000-0000-0000-000000000000', 'FB Teacher', 'teacher', null);
insert into public.user_roles (school_id, user_id, role) values
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000001', 'owner'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000002', 'manager'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000003', 'accountant'),
  ('fb111111-0000-0000-0000-000000000000', 'fb000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'fb000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fb000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fb000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fb000000-0000-0000-0000-000000000004';
  t_owner2 constant uuid := 'fb000000-0000-0000-0000-000000000005';
  t_demo constant uuid := 'fb000000-0000-0000-0000-000000000006';
  v_school constant uuid := 'fb111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_ready jsonb; v_j jsonb; v_n integer;
  v_class uuid; v_student uuid; v_head uuid; v_founder uuid; v_pay jsonb; v_jr jsonb;
begin
  -- =========================================================================
  -- B2. Cut-over: demo logins and Owners
  -- =========================================================================
  perform public.cutover_save(t_acct, v_today - 1, v_today);
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('usernames owner / manager / accountant / teacher alone are not demo logins',
    pg_temp.check_of(v_ready, 'demo_users') = 'ok', v_ready::text);
  perform pg_temp.ok('one active Owner is a Problem (fail), and the school is not ready',
    pg_temp.check_of(v_ready, 'owners') = 'fail' and not (v_ready ->> 'ok')::boolean, v_ready::text);
  -- A login whose email is @demo.school only on auth.users (the profile has none).
  insert into public.profiles (user_id, school_id, full_name, username) values (t_demo, v_school, 'Fake Demo', 'fbdemo');
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('an @demo.school login (email on the login only) is caught',
    pg_temp.check_of(v_ready, 'demo_users') = 'fail'
    and exists (select 1 from jsonb_array_elements(v_ready -> 'checks') c where c ->> 'key' = 'demo_users' and (c ->> 'actual')::int = 1), v_ready::text);
  delete from public.profiles where user_id = t_demo;
  update public.profiles set email = 'second.owner@demo.school' where user_id = t_manager;
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('an @demo.school email on the profile is caught',
    pg_temp.check_of(v_ready, 'demo_users') = 'fail', v_ready::text);
  update public.profiles set email = null where user_id = t_manager;
  insert into public.profiles (user_id, school_id, full_name, username) values (t_owner2, v_school, 'FB Owner Two', 'fbowner2');
  insert into public.user_roles (school_id, user_id, role) values (v_school, t_owner2, 'owner');
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('two active Owners: OK; no demo login',
    pg_temp.check_of(v_ready, 'owners') = 'ok' and pg_temp.check_of(v_ready, 'demo_users') = 'ok', v_ready::text);
  update public.profiles set status = 'inactive' where user_id = t_owner2;
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('an inactive second Owner does not count: fail again',
    pg_temp.check_of(v_ready, 'owners') = 'fail', v_ready::text);
  update public.profiles set status = 'active' where user_id = t_owner2;

  -- =========================================================================
  -- B2. Parallel run: reversed receipts (info) and the Owner's review
  -- =========================================================================
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"FB Class","display_order":1}');
  v_student := public.student_save(t_owner, null, format('{"student_no":"FB-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Fake Bina"}', v_class)::jsonb);
  v_head := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"FB Donation","kind":"income"}');
  perform public.collect_payment(t_acct, v_student, v_today, 'cash', null, 150000, 0, null, null, null, null, null, null, null, 'idem-fb-pay-1');
  v_pay := public.collect_payment(t_acct, v_student, v_today, 'cash', null, 40000, 0, null, null, null, null, null, null, null, 'idem-fb-pay-2');
  v_jr := public.post_journal_receipt(t_acct, v_today, 'Fake Donor', null, null, v_head, 70000, 'cash', null, null, null, 'idem-fb-jr-1');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.payments where id = (v_pay ->> 'payment_id')::uuid), 'Fake: wrong student');
  perform public.reverse_entry(t_acct, (select journal_entry_id from public.journal_receipts where id = (v_jr ->> 'id')::uuid), 'Fake: entered twice');
  v_j := pg_temp.as_user(t_manager, format('select public.parallel_run_day(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('the figures count posted receipts only (1 student receipt, Rs. 1,500; no journal receipt)',
    (select (r ->> 'new')::bigint from jsonb_array_elements(v_j -> 'rows') r where r ->> 'key' = 'student_receipts_count') = 1
    and (select (r ->> 'new')::bigint from jsonb_array_elements(v_j -> 'rows') r where r ->> 'key' = 'student_receipts_total') = 150000
    and (select (r ->> 'new')::bigint from jsonb_array_elements(v_j -> 'rows') r where r ->> 'key' = 'journal_receipts_count') = 0, v_j::text);
  perform pg_temp.ok('reversed receipts of the day are reported on their own (1 · Rs. 400; 1 · Rs. 700)',
    (v_j -> 'reversed' ->> 'student_count')::int = 1 and (v_j -> 'reversed' ->> 'student_total')::bigint = 40000
    and (v_j -> 'reversed' ->> 'journal_count')::int = 1 and (v_j -> 'reversed' ->> 'journal_total')::bigint = 70000
    and v_j -> 'reviewed' = 'null'::jsonb, v_j::text);

  perform pg_temp.ok('only the Owner marks a day reviewed (Manager, Accountant, Teacher refused); not a future day',
    pg_temp.state_of(format('select public.parallel_run_review(%L, %L, true)', t_manager, v_today)) = '42501'
    and pg_temp.state_of(format('select public.parallel_run_review(%L, %L, true)', t_acct, v_today)) = '42501'
    and pg_temp.state_of(format('select public.parallel_run_review(%L, %L, true)', t_teacher, v_today)) = '42501'
    and pg_temp.state_of(format('select public.parallel_run_review(%L, %L, true)', t_owner, v_today + 1)) = '22023');
  v_j := public.parallel_run_review(t_owner, v_today, true);
  perform pg_temp.ok('the Owner marks today reviewed; audited once; a repeat changes nothing',
    (v_j ->> 'changed')::boolean
    and not (public.parallel_run_review(t_owner, v_today, true) ->> 'changed')::boolean
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'parallel_run_reviews' and action = 'review') = 1);
  perform public.parallel_run_review(t_owner, v_today - 1, true);
  v_j := pg_temp.as_user(t_acct, format('select public.parallel_run_day(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('the day shows who reviewed it', v_j -> 'reviewed' ->> 'by' = 'FB Owner', v_j::text);
  v_j := pg_temp.as_user(t_manager, format('select public.parallel_run_days(%L, %L)::text', v_today - 30, v_today))::jsonb;
  perform pg_temp.ok('the days list marks reviewed days and counts them (2)',
    (v_j -> 'counts' ->> 'reviewed')::int = 2
    and (select (r ->> 'reviewed')::boolean from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'day')::date = v_today)
    and not (select (r ->> 'reviewed')::boolean from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'day')::date = v_today - 2), v_j::text);
  perform public.parallel_run_review(t_owner, v_today - 1, false);
  perform pg_temp.ok('undo: the mark goes, audited as unreview',
    not exists (select 1 from public.parallel_run_reviews where school_id = v_school and day = v_today - 1)
    and exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'parallel_run_reviews'
                and action = 'unreview' and record_id = (v_today - 1)::text));
  perform pg_temp.ok('a Teacher cannot read the parallel run; no app user reads or writes the review table',
    pg_temp.as_user(t_teacher, format('select public.parallel_run_day(%L)::text', v_today)) = 'ERROR:42501'
    and pg_temp.as_user(t_owner, 'select count(*)::text from public.parallel_run_reviews') = 'ERROR:42501'
    and pg_temp.as_user(t_owner, format('insert into public.parallel_run_reviews (school_id, day) values (%L, %L) returning day::text', v_school, v_today - 5)) = 'ERROR:42501');
  perform pg_temp.ok('grants and RLS: review write for the service role only; RLS on; school_id',
    has_function_privilege('service_role', 'public.parallel_run_review(uuid, date, boolean, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.parallel_run_review(uuid, date, boolean, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.parallel_run_day(date)', 'EXECUTE')
    and (select c.relrowsecurity from pg_class c where c.relname = 'parallel_run_reviews' and c.relnamespace = 'public'::regnamespace)
    and not exists (select 1 from information_schema.role_table_grants where table_name = 'parallel_run_reviews'
                    and grantee in ('anon', 'authenticated')));

  -- =========================================================================
  -- B3. Day Book: the founder's name by role
  -- =========================================================================
  v_founder := public.founder_save(t_owner, null, '{"name":"Fake Ram Founder","share_percent":"100"}');
  perform public.post_founder_entry(t_owner, v_founder, v_today, 'capital_in', 500000, 'cash', null, null, 'Fake start-up', 'idem-fb-fe-1');
  perform public.post_founder_entry(t_owner, v_founder, v_today, 'withdrawal', 100000, 'cash', null, null, null, 'idem-fb-fe-2');
  perform pg_temp.ok('Owner and Accountant see the founder''s name in the Day Book (capital in and withdrawal)',
    pg_temp.as_user(t_owner, format('select public.day_book(%L)::text', v_today)) like '%Fake Ram Founder%'
    and (select count(*) from jsonb_array_elements(pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb -> 'journal_receipts' -> 'rows') r
         where r ->> 'received_from' = 'Fake Ram Founder') = 1
    and (select count(*) from jsonb_array_elements(pg_temp.as_user(t_acct, format('select public.day_book(%L)::text', v_today))::jsonb -> 'vouchers' -> 'rows') r
         where r ->> 'paid_to' = 'Fake Ram Founder') = 1);
  v_j := pg_temp.as_user(t_manager, format('select public.day_book(%L)::text', v_today))::jsonb;
  perform pg_temp.ok('the Manager sees "Founder transaction", never the name; totals unchanged',
    v_j::text not like '%Fake Ram Founder%'
    and (select count(*) from jsonb_array_elements(v_j -> 'journal_receipts' -> 'rows') r where r ->> 'received_from' = 'Founder transaction') = 1
    and (select count(*) from jsonb_array_elements(v_j -> 'vouchers' -> 'rows') r where r ->> 'paid_to' = 'Founder transaction') = 1
    and (v_j -> 'journal_receipts' ->> 'total_paisa')::bigint
        = (pg_temp.as_user(t_owner, format('select public.day_book(%L)::text', v_today))::jsonb -> 'journal_receipts' ->> 'total_paisa')::bigint, v_j::text);
  perform pg_temp.ok('a Teacher gets no Day Book', coalesce(pg_temp.as_user(t_teacher, format('select public.day_book(%L)::text', v_today)), 'null') in ('null', 'ERROR:42501'));
  -- A user who is both Manager and Accountant keeps the Accountant's view.
  insert into public.user_roles (school_id, user_id, role) values (v_school, t_manager, 'accountant');
  perform pg_temp.ok('Manager + Accountant roles: the name is shown',
    pg_temp.as_user(t_manager, format('select public.day_book(%L)::text', v_today)) like '%Fake Ram Founder%');
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
