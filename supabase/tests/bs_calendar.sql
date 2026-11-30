-- D-150 checks: the BS calendar 2000-2090 in bs_years (contiguous, 12 months, lengths add
-- up, 2084-2090 provisional, Baisakh 1 of 2084 = 2027-04-14); fiscal and academic year 2084
-- are created and the year-end readiness of 2083/84 sees the next year; cut-over readiness:
-- a provisional go-live year is a Problem until the Owner confirms it (Owner only, audited
-- with the 12 lengths, per school; a changed month length undoes it); calendar_status for
-- the school; grants and RLS. Own ids only ("Test School CA" / "Test School CZ").
-- Pass = no error. Rolled back.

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

create function pg_temp.check_of(p_ready jsonb, p_key text) returns jsonb
language sql as $$
  select c from jsonb_array_elements(p_ready -> 'checks') c where c ->> 'key' = p_key;
$$;

insert into auth.users (id, email) values
  ('ca000000-0000-0000-0000-000000000001', 'owner@ca.test'),
  ('ca000000-0000-0000-0000-000000000002', 'manager@ca.test'),
  ('ca000000-0000-0000-0000-000000000003', 'acct@ca.test'),
  ('ca000000-0000-0000-0000-000000000004', 'teacher@ca.test'),
  ('ca000000-0000-0000-0000-000000000005', 'owner@cz.test');
insert into public.schools (id, name) values
  ('ca111111-0000-0000-0000-000000000000', 'Test School CA'),
  ('ca222222-0000-0000-0000-000000000000', 'Test School CZ');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ca000000-0000-0000-0000-000000000001', 'ca111111-0000-0000-0000-000000000000', 'CA Owner', 'caowner'),
  ('ca000000-0000-0000-0000-000000000002', 'ca111111-0000-0000-0000-000000000000', 'CA Manager', 'camanager'),
  ('ca000000-0000-0000-0000-000000000003', 'ca111111-0000-0000-0000-000000000000', 'CA Acct', 'caacct'),
  ('ca000000-0000-0000-0000-000000000004', 'ca111111-0000-0000-0000-000000000000', 'CA Teacher', 'cateacher'),
  ('ca000000-0000-0000-0000-000000000005', 'ca222222-0000-0000-0000-000000000000', 'CZ Owner', 'czowner');
insert into public.user_roles (school_id, user_id, role) values
  ('ca111111-0000-0000-0000-000000000000', 'ca000000-0000-0000-0000-000000000001', 'owner'),
  ('ca111111-0000-0000-0000-000000000000', 'ca000000-0000-0000-0000-000000000002', 'manager'),
  ('ca111111-0000-0000-0000-000000000000', 'ca000000-0000-0000-0000-000000000003', 'accountant'),
  ('ca111111-0000-0000-0000-000000000000', 'ca000000-0000-0000-0000-000000000004', 'teacher'),
  ('ca222222-0000-0000-0000-000000000000', 'ca000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'ca000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'ca000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'ca000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'ca000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'ca000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'ca111111-0000-0000-0000-000000000000';
  v_zschool constant uuid := 'ca222222-0000-0000-0000-000000000000';
  v_fy uuid; v_ay uuid; v_fy83 uuid;
  v_j jsonb; v_ready jsonb; v_days smallint[];
begin
  -- 1. The table.
  perform pg_temp.ok('bs_years has every year 2000-2090 with 12 month lengths',
    (select count(*) from public.bs_years where bs_year between 2000 and 2090 and month_days is not null) = 91
    and (select min(bs_year) from public.bs_years) = 2000 and (select max(bs_year) from public.bs_years) = 2090);
  perform pg_temp.ok('years follow each other with no gap or overlap; lengths add up to each year; 29-32 days a month',
    not exists (select 1 from public.bs_years a join public.bs_years b on b.bs_year = a.bs_year + 1 where b.start_date <> a.end_date + 1)
    and not exists (select 1 from public.bs_years where (select sum(d) from unnest(month_days) d) <> end_date - start_date + 1)
    and not exists (select 1 from public.bs_years, unnest(month_days) d where d not between 29 and 32)
    and not exists (select 1 from public.bs_years where end_date - start_date + 1 not in (365, 366)));
  perform pg_temp.ok('2084-2090 provisional, 2000-2083 not; 2000-2083 unchanged at their ends',
    (select array_agg(bs_year order by bs_year) from public.bs_years where provisional) = array[2084, 2085, 2086, 2087, 2088, 2089, 2090]
    and (select start_date from public.bs_years where bs_year = 2000) = '1943-04-14'
    and (select end_date from public.bs_years where bs_year = 2083) = '2027-04-13');
  perform pg_temp.ok('anchors: Baisakh 1 of 2081-2084 as the websites show it',
    (select array_agg(start_date order by bs_year) from public.bs_years where bs_year in (2050, 2081, 2082, 2083, 2084))
      = array['1993-04-13', '2024-04-13', '2025-04-14', '2026-04-14', '2027-04-14']::date[]);
  perform pg_temp.ok('2084 Baisakh is 2027-04-14 to 2027-05-14; 2090 Chaitra ends 2034-04-13',
    (select start_date = '2027-04-14' and end_date = '2027-05-14' from public.bs_month_bounds(2084::smallint, 1::smallint))
    and (select end_date from public.bs_month_bounds(2090::smallint, 12::smallint)) = '2034-04-13'
    and exists (select 1 from public.bs_month_of('2027-04-14')));

  -- 2. Years 2084 and the year-end.
  v_fy := public.fiscal_year_for(v_school, '2027-04-14');
  v_ay := public.academic_year_for(v_school, '2027-04-14');
  perform pg_temp.ok('fiscal year 2084/85 is created from the calendar (2027-04-14 to 2028-04-12)',
    (select label_bs = '2084/85' and start_date = '2027-04-14' and end_date = '2028-04-12' from public.fiscal_years where id = v_fy));
  perform pg_temp.ok('academic year 2084 is created on the same dates',
    (select start_date = '2027-04-14' and end_date = '2028-04-12' from public.academic_years where id = v_ay));
  perform pg_temp.ok('a fiscal year in 2090 too', public.fiscal_year_for(v_school, '2033-04-14') is not null);
  v_fy83 := public.fiscal_year_for(v_school, '2026-04-14');
  v_j := public.year_end_readiness(v_school, v_fy83);
  perform pg_temp.ok('year-end of 2083/84: the calendar has the next year (no block from the calendar)',
    exists (select 1 from jsonb_array_elements(v_j -> 'checks') c where c ->> 'key' = 'calendar' and (c ->> 'ok')::boolean), v_j::text);

  -- 3. Cut-over readiness: provisional go-live year.
  perform public.cutover_save(t_acct, '2027-04-13', '2027-04-14');
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('go-live on BS 2084 Baisakh 1: calendar present but provisional = Problem (blocking), not "missing"',
    pg_temp.check_of(v_ready, 'calendar') ->> 'status' = 'fail'
    and pg_temp.check_of(v_ready, 'calendar') ->> 'detail' like 'BS 2084 is provisional%'
    and pg_temp.check_of(v_ready, 'calendar') ->> 'detail' not like '%ends at%'
    and pg_temp.check_of(v_ready, 'dates') ->> 'status' = 'ok' and not (v_ready ->> 'ok')::boolean, v_ready::text);
  perform pg_temp.ok('only the Owner confirms (Manager, Accountant, Teacher refused)',
    pg_temp.state_of(format('select public.bs_year_confirm(%L, 2084)', t_manager)) = '42501'
    and pg_temp.state_of(format('select public.bs_year_confirm(%L, 2084)', t_acct)) = '42501'
    and pg_temp.state_of(format('select public.bs_year_confirm(%L, 2084)', t_teacher)) = '42501');
  perform pg_temp.ok('a year that is not provisional or not in the calendar is refused',
    pg_temp.state_of(format('select public.bs_year_confirm(%L, 2083)', t_owner)) = '22023'
    and pg_temp.state_of(format('select public.bs_year_confirm(%L, 2095)', t_owner)) = 'P0002');
  v_j := public.bs_year_confirm(t_owner, 2084, '198.51.100.20');
  perform pg_temp.ok('the Owner confirms 2084: name, date and the 12 lengths saved and audited',
    (v_j ->> 'changed')::boolean and v_j ->> 'confirmed_by_name' = 'CA Owner'
    and (select month_days = (select month_days from public.bs_years where bs_year = 2084) and confirmed_by = t_owner
         from public.bs_year_confirmations where school_id = v_school and bs_year = 2084)
    and exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'bs_year_confirmations'
                and action = 'confirm' and record_id = '2084' and user_id = t_owner
                and after -> 'month_days' = '[31, 31, 32, 31, 31, 30, 30, 30, 29, 30, 30, 30]'::jsonb
                and after ->> 'confirmed_by_name' = 'CA Owner'
                and after ->> 'statement' = 'I checked BS 2084 month lengths against the official calendar'), v_j::text);
  perform pg_temp.ok('confirming again changes nothing and writes no second audit row',
    not (public.bs_year_confirm(t_owner, 2084) ->> 'changed')::boolean
    and (select count(*) from public.audit_logs where school_id = v_school and table_name = 'bs_year_confirmations') = 1);
  v_ready := pg_temp.as_user(t_acct, 'select public.cutover_readiness()::text')::jsonb;
  perform pg_temp.ok('after the confirmation the calendar check is OK and names the Owner',
    pg_temp.check_of(v_ready, 'calendar') ->> 'status' = 'ok'
    and pg_temp.check_of(v_ready, 'calendar') ->> 'detail' like 'Confirmed against the official calendar by CA Owner on %', v_ready::text);
  v_j := pg_temp.as_user(t_teacher, 'select public.calendar_status()::text')::jsonb;
  perform pg_temp.ok('calendar_status: 2084 no longer provisional for this school; 2085-2090 still are',
    v_j -> 'provisional_years' = '[2085, 2086, 2087, 2088, 2089, 2090]'::jsonb
    and exists (select 1 from jsonb_array_elements(v_j -> 'years') y where (y ->> 'bs_year')::int = 2084
                and not (y ->> 'provisional')::boolean and y ->> 'confirmed_by_name' = 'CA Owner'), v_j::text);
  perform pg_temp.ok('another school: 2084 is still provisional there',
    (pg_temp.as_user(t_other, 'select public.calendar_status()::text')::jsonb -> 'provisional_years') @> '[2084]'::jsonb
    and public.bs_year_is_provisional(v_zschool, 2084));

  -- 4. A changed month length (an official calendar that differs) undoes the confirmation.
  select month_days into v_days from public.bs_years where bs_year = 2084;
  update public.bs_years set month_days = array[31, 32, 31, 31, 31, 30, 30, 30, 29, 30, 30, 30]::smallint[] where bs_year = 2084;
  perform pg_temp.ok('stored lengths differ from the confirmed ones: provisional again for the school',
    public.bs_year_is_provisional(v_school, 2084));
  update public.bs_years set month_days = v_days where bs_year = 2084;
  perform pg_temp.ok('the confirmed lengths back: confirmed again', not public.bs_year_is_provisional(v_school, 2084));

  -- 5. Grants and RLS.
  perform pg_temp.ok('no app user reads or writes the confirmations table',
    pg_temp.as_user(t_owner, 'select count(*)::text from public.bs_year_confirmations') = 'ERROR:42501'
    and pg_temp.as_user(t_owner, format('insert into public.bs_year_confirmations (school_id, bs_year, month_days) values (%L, 2085, ''{30,30,30,30,30,30,30,30,30,30,30,30}'') returning bs_year::text', v_school)) = 'ERROR:42501');
  perform pg_temp.ok('grants: confirm for the service role only; helper closed; status for authenticated; RLS on',
    has_function_privilege('service_role', 'public.bs_year_confirm(uuid, integer, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.bs_year_confirm(uuid, integer, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.bs_year_is_provisional(uuid, integer)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.calendar_status()', 'EXECUTE')
    and not has_function_privilege('anon', 'public.calendar_status()', 'EXECUTE')
    and (select c.relrowsecurity from pg_class c where c.relname = 'bs_year_confirmations' and c.relnamespace = 'public'::regnamespace)
    and not exists (select 1 from information_schema.role_table_grants where table_name = 'bs_year_confirmations'
                    and grantee in ('anon', 'authenticated')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
