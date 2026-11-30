-- T3.9 checks: year-end readiness (Day Book, salary runs, yearly results, trial balance)
-- blocks the close; promotion plan and overrides with a reason; Owner-only close with the
-- typed year and a reason; promoted / held back / passed out; years closed and the next
-- opened; snapshot and audit; nothing deleted; refusals and grants. Own ids only.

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
  ('e3900000-0000-0000-0000-000000000001', 'owner@g39.test'),
  ('e3900000-0000-0000-0000-000000000002', 'manager@g39.test'),
  ('e3900000-0000-0000-0000-000000000003', 'acct@g39.test'),
  ('e3900000-0000-0000-0000-000000000004', 'teacher@g39.test'),
  ('e3900000-0000-0000-0000-000000000009', 'owner@g39s.test');
insert into public.schools (id, name) values
  ('e3911111-0000-0000-0000-000000000000', 'Year End Test School R'),
  ('e3922222-0000-0000-0000-000000000000', 'Year End Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3900000-0000-0000-0000-000000000001', 'e3911111-0000-0000-0000-000000000000', 'X Owner', 'yowner39'),
  ('e3900000-0000-0000-0000-000000000002', 'e3911111-0000-0000-0000-000000000000', 'X Manager', 'ymanager39'),
  ('e3900000-0000-0000-0000-000000000003', 'e3911111-0000-0000-0000-000000000000', 'X Acct', 'yacct39'),
  ('e3900000-0000-0000-0000-000000000004', 'e3911111-0000-0000-0000-000000000000', 'X Teacher', 'yteacher39'),
  ('e3900000-0000-0000-0000-000000000009', 'e3922222-0000-0000-0000-000000000000', 'XS Owner', 'ysowner39');
insert into public.user_roles (school_id, user_id, role) values
  ('e3911111-0000-0000-0000-000000000000', 'e3900000-0000-0000-0000-000000000001', 'owner'),
  ('e3911111-0000-0000-0000-000000000000', 'e3900000-0000-0000-0000-000000000002', 'manager'),
  ('e3911111-0000-0000-0000-000000000000', 'e3900000-0000-0000-0000-000000000003', 'accountant'),
  ('e3911111-0000-0000-0000-000000000000', 'e3900000-0000-0000-0000-000000000004', 'teacher'),
  ('e3922222-0000-0000-0000-000000000000', 'e3900000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3911111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3900000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3900000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3900000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3900000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3900000-0000-0000-0000-000000000009';
  v_fy uuid;
  v_fyr public.fiscal_years;
  v_ay uuid;
  v_c1 uuid;
  v_c2 uuid;
  v_c3 uuid;
  v_a1 uuid;
  v_a2 uuid;
  v_s uuid[] := '{}';
  v_id uuid;
  v_pub1 uuid;
  v_pub3 uuid;
  v_entry uuid;
  v_acc1 uuid;
  v_acc2 uuid;
  v_run uuid;
  v_j jsonb;
  v_n integer;
  k integer;
begin
  v_fy := public.fiscal_year_for(r_school, public.kathmandu_today() - 400);
  select * into v_fyr from public.fiscal_years where id = v_fy;
  v_ay := public.academic_year_for(r_school, v_fyr.start_date + 1);
  v_c1 := public.academic_save(r_owner, 'classes', null, '{"name":"G39 Class 1","display_order":1}');
  v_c2 := public.academic_save(r_owner, 'classes', null, '{"name":"G39 Class 2","display_order":2}');
  v_c3 := public.academic_save(r_owner, 'classes', null, '{"name":"G39 Class 10","display_order":10}');
  v_a1 := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_c1, 'name', 'A'));
  v_a2 := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_c2, 'name', 'A'));
  -- S1 pass, S2 fail, S3 no result (Class 1, A); S4 pass in the last class.
  for k in 1..4 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name, roll_no)
    values (r_school, 'G39-' || k, v_fyr.start_date, case when k = 4 then v_c3 else v_c1 end,
            case when k = 4 then null else v_a1 end, (array['Asha Pass', 'Bimal Fail', 'Chandra None', 'Dipa Final'])[k], k)
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;

  -- 1. Readiness blocks: results missing, a draft salary run, an open day, an unbalanced ledger.
  select id into v_acc1 from public.accounts where school_id = r_school order by code limit 1;
  select id into v_acc2 from public.accounts where school_id = r_school order by code desc limit 1;
  insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type)
  values (r_school, v_fyr.start_date + 10, v_fy, 'Fake test entry', 'test') returning id into v_entry;
  insert into public.journal_lines (school_id, entry_id, entry_date, account_id, debit_paisa)
  values (r_school, v_entry, v_fyr.start_date + 10, v_acc1, 5000);
  insert into public.salary_runs (school_id, bs_year, bs_month, period_start, period_end, basis, calculated_at)
  values (r_school, 2082, 1, v_fyr.start_date, v_fyr.start_date + 30, 'bs_month_days', now());
  v_j := public.year_end_readiness(r_school, v_fy);
  perform pg_temp.ok('four blocking checks fail: day book 1, salary 1, results 2 classes, trial balance 5000',
    not (v_j ->> 'ready')::boolean
    and (select string_agg(c ->> 'key' || '=' || (c ->> 'count'), ',' order by c ->> 'key') from jsonb_array_elements(v_j -> 'checks') c
         where not (c ->> 'ok')::boolean) = 'day_book=1,results=2,salary=1,trial_balance=5000', v_j::text);
  perform pg_temp.ok('close refused while not ready (Owner, right confirmation)',
    pg_temp.state_of(format('select public.year_end_close(%L, %L, %L, ''Year done'')', r_owner, v_fy, v_fyr.label_bs)) = '23514'
    and (select status from public.fiscal_years where id = v_fy) <> 'closed');

  -- Fix each: balance the entry, close the day, verify the run, publish yearly results (fake).
  insert into public.journal_lines (school_id, entry_id, entry_date, account_id, credit_paisa)
  values (r_school, v_entry, v_fyr.start_date + 10, v_acc2, 5000);
  insert into public.day_closes (school_id, close_date, cash_system_paisa, cash_counted_paisa, difference_paisa)
  values (r_school, v_fyr.start_date + 10, 0, 0, 0);
  update public.salary_runs set status = 'verified' where school_id = r_school;
  insert into public.result_publications (school_id, kind, academic_year_id, class_id, mode, summary)
  values (r_school, 'year', v_ay, v_c1, 'weighted', '{}') returning id into v_pub1;
  insert into public.result_publications (school_id, kind, academic_year_id, class_id, mode, summary)
  values (r_school, 'year', v_ay, v_c3, 'weighted', '{}') returning id into v_pub3;
  insert into public.student_results (school_id, publication_id, student_id, result, data) values
    (r_school, v_pub1, v_s[1], 'PASS', '{}'), (r_school, v_pub1, v_s[2], 'FAIL', '{}'),
    (r_school, v_pub3, v_s[4], 'PASS', '{}');
  perform pg_temp.ok('ready once every check passes', (public.year_end_readiness(r_school, v_fy) ->> 'ready')::boolean);

  -- 2. Plan: pass -> next class; fail and no result -> stay; last class pass -> passed out.
  v_j := pg_temp.as_user(r_manager, format('select public.year_end_preview(%L, 0, 50)::text', v_fy))::jsonb;
  perform pg_temp.ok('preview: 1 promote, 2 stay, 1 passed out',
    v_j #> '{counts}' @> '{"promote":1,"stay":2,"passed_out":1}'::jsonb
    and (select x ->> 'to_class_name' from jsonb_array_elements(v_j -> 'rows') x where x ->> 'student_id' = v_s[1]::text) = 'G39 Class 2', v_j::text);

  -- 3. Override with a reason (Manager); reason required; teacher refused.
  perform pg_temp.ok('override needs a reason; teacher cannot override',
    pg_temp.state_of(format('select public.promotion_override_set(%L, %L, %L, ''promote'', null, '''')', r_manager, v_ay, v_s[3])) = '22023'
    and pg_temp.state_of(format('select public.promotion_override_set(%L, %L, %L, ''promote'', null, ''Exam missed, illness'')', r_teacher, v_ay, v_s[3])) = '42501');
  perform public.promotion_override_set(r_manager, v_ay, v_s[3], 'promote', null, 'Sat a special exam');
  v_j := pg_temp.as_user(r_owner, format('select public.year_end_preview(%L)::text', v_fy))::jsonb;
  perform pg_temp.ok('override promotes Chandra; audited',
    (select x ->> 'action' from jsonb_array_elements(v_j -> 'rows') x where x ->> 'student_id' = v_s[3]::text) = 'promote'
    and (v_j #>> '{counts,overridden}')::int = 1
    and exists (select 1 from public.audit_logs where table_name = 'promotion_overrides' and record_id = v_s[3]::text));

  -- 4. Close: Owner only; typed year; reason.
  perform pg_temp.ok('manager cannot close',
    pg_temp.state_of(format('select public.year_end_close(%L, %L, %L, ''Year done'')', r_manager, v_fy, v_fyr.label_bs)) = '42501');
  perform pg_temp.ok('wrong typed year and empty reason refused',
    pg_temp.state_of(format('select public.year_end_close(%L, %L, ''2000/01'', ''Year done'')', r_owner, v_fy)) = '22023'
    and pg_temp.state_of(format('select public.year_end_close(%L, %L, %L, '''')', r_owner, v_fy, v_fyr.label_bs)) = '22023');
  select count(*) into v_n from public.students where school_id = r_school;
  v_run := public.year_end_close(r_owner, v_fy, v_fyr.label_bs, 'Year finished', '198.51.100.99');
  perform pg_temp.ok('promoted to the next class and section A, roll cleared; history row',
    (select class_id = v_c2 and section_id = v_a2 and roll_no is null from public.students where id = v_s[1])
    and (select class_id = v_c2 from public.students where id = v_s[3])
    and exists (select 1 from public.student_status_history where student_id = v_s[1] and event = 'promoted'));
  perform pg_temp.ok('failed student held back with history',
    (select class_id = v_c1 and status = 'active' from public.students where id = v_s[2])
    and exists (select 1 from public.student_status_history where student_id = v_s[2] and event = 'held_back'));
  perform pg_temp.ok('last class passes out (inactive, passed_out)',
    (select status = 'inactive' and status_reason = 'passed_out' from public.students where id = v_s[4]));
  perform pg_temp.ok('years closed, next years exist, nothing deleted',
    (select status from public.fiscal_years where id = v_fy) = 'closed'
    and (select status from public.academic_years where id = v_ay) = 'closed'
    and exists (select 1 from public.fiscal_years where school_id = r_school and start_date = v_fyr.end_date + 1)
    and exists (select 1 from public.academic_years where school_id = r_school and start_date = v_fyr.end_date + 1)
    and (select count(*) from public.students where school_id = r_school) = v_n);
  perform pg_temp.ok('snapshot stored with the plan and the result; close audited with the reason',
    (select jsonb_array_length(plan) = 4 and (result ->> 'promoted')::int = 2 and (readiness ->> 'ready')::boolean
     from public.year_end_runs where id = v_run)
    and exists (select 1 from public.audit_logs where action = 'year_end_close' and record_id = v_fy::text
                and after ->> 'reason' = 'Year finished' and ip = '198.51.100.99'));
  perform pg_temp.ok('a second close refused; overrides on the closed year refused',
    pg_temp.state_of(format('select public.year_end_close(%L, %L, %L, ''Again'')', r_owner, v_fy, v_fyr.label_bs)) = '23514'
    and pg_temp.state_of(format('select public.promotion_override_set(%L, %L, %L, ''stay'', null, ''Late change'')', r_owner, v_ay, v_s[2])) = 'P0002');

  -- 5. A current year cannot be closed early.
  perform pg_temp.ok('the current year cannot be closed before its last 15 days',
    pg_temp.state_of(format('select public.year_end_close(%L, %L, %L, ''Early'')', r_owner,
      public.fiscal_year_for(r_school, public.kathmandu_today()),
      (select label_bs from public.fiscal_years where id = public.fiscal_year_for(r_school, public.kathmandu_today())))) = '23514');

  -- 6. Refusals and grants.
  perform pg_temp.ok('teacher, accountant and the other school see no preview',
    pg_temp.as_user(r_teacher, format('select coalesce(public.year_end_preview(%L)::text, ''null'')', v_fy)) = 'null'
    and pg_temp.as_user(r_acct, format('select coalesce(public.year_end_preview(%L)::text, ''null'')', v_fy)) = 'null'
    and pg_temp.as_user(s_owner, format('select coalesce(public.year_end_preview(%L)::text, ''null'')', v_fy)) = 'null'
    and pg_temp.state_of(format('select public.year_end_close(%L, %L, ''x'', ''x y z'')', s_owner, v_fy)) = 'P0002');
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('close and override closed to app users; no direct writes',
    pg_temp.error_as('authenticated', format('select public.year_end_close(%L, %L, ''x'', ''x y z'')', r_owner, v_fy)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.promotion_override_set(%L, %L, %L, null, null, null)', r_owner, v_ay, v_s[1])) = '42501'
    and pg_temp.error_as('authenticated', 'delete from public.year_end_runs') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.9 year-end checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
