-- Security hardening S5, D-156: the production flag (set only by bootstrap_school, never
-- cleared), development tables refuse rows on production, authenticated cannot read
-- dev_demo_contacts, the cut-over check "Development tables are empty", the seed guard,
-- grants (D-072). Tokens carry aal2. Like bootstrap_school.sql: on a project that already
-- has a school (the development project) the bootstrap must refuse and the flag stay off;
-- on an empty one (a fresh local Postgres) the whole production path is checked. Rolled
-- back. Never on production (D-156: production runs only db:push). Pass = no error.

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

-- Owner + cut-over settings for a school, so cutover_readiness() answers.
create function pg_temp.ready_school(p_school uuid, p_owner uuid) returns void
language plpgsql as $$
begin
  insert into public.profiles (user_id, school_id, full_name, username, email, status, must_change_password)
  values (p_owner, p_school, 'PF Owner', 'zzpf-owner-' || left(p_owner::text, 4), 'pf' || left(p_owner::text, 4) || '@pf.test',
          'active', false)
  on conflict (user_id) do update set must_change_password = false;
  insert into public.user_roles (school_id, user_id, role) values (p_school, p_owner, 'owner') on conflict do nothing;
  insert into public.cutover_settings (school_id, cutoff_date, go_live_date)
  values (p_school, date '2027-04-13', date '2027-04-14');
end;
$$;

insert into auth.users (id, email) values
  ('fa000000-0000-0000-0000-000000000001', 'pf1@pf.test'),
  ('fa000000-0000-0000-0000-000000000002', 'first.owner@pf-real.test');

-- 1. Flag off (development): demo rows are allowed and the cut-over check fails.
--    Done in a sub-transaction that is undone, so the project is empty again for step 2.
do $$
declare
  v_school uuid;
  v_ins_contact text;
  v_ins_outbox text;
  v_check jsonb;
  v_guard jsonb;
  v_flag boolean;
  v_schools_before bigint := (select count(*) from public.schools);
  v_others_before bigint := (select count(*) from public.schools where id <> 'd0000000-0000-4000-8000-000000000001');
begin
  begin
    v_flag := public.platform_is_production();
    insert into public.schools (name) values ('PF Dev School') returning id into v_school;
    v_ins_contact := pg_temp.error_as('postgres',
      format('insert into public.dev_demo_contacts (school_id, name) values (%L, ''Demo'')', v_school));
    v_ins_outbox := pg_temp.error_as('postgres',
      format('select public.sms_mock_outbox_add(%L, ''9800000001'', ''hi'')', v_school));
    perform pg_temp.ready_school(v_school, 'fa000000-0000-0000-0000-000000000001');
    select c into v_check
    from jsonb_array_elements(pg_temp.as_user('fa000000-0000-0000-0000-000000000001',
      'select public.cutover_readiness()::text')::jsonb -> 'checks') c
    where c ->> 'key' = 'dev_tables';
    v_guard := public.dev_seed_guard('d0000000-0000-4000-8000-000000000001');
    raise exception 'undo' using errcode = 'P0001';
  exception when sqlstate 'P0001' then
    null;
  end;
  perform pg_temp.ok('dev: the flag is off', v_flag = false);
  perform pg_temp.ok('dev: a demo contact can be added', v_ins_contact = 'none', v_ins_contact);
  perform pg_temp.ok('dev: a mock SMS row can be added', v_ins_outbox = 'none', v_ins_outbox);
  perform pg_temp.ok('cut-over: rows in the development tables are a Problem',
    v_check ->> 'status' = 'fail' and (v_check ->> 'actual')::int = 2, coalesce(v_check::text, 'no check'));
  perform pg_temp.ok('seed guard: counts the schools that are not the demo school',
    (v_guard ->> 'otherSchools')::int = v_others_before + 1 and not (v_guard ->> 'isProduction')::boolean, v_guard::text);
  perform pg_temp.ok('the sub-transaction left no school behind',
    (select count(*) from public.schools) = v_schools_before);
end;
$$;

-- 2. Only bootstrap sets the flag; nobody clears it.
do $$
declare
  t_owner constant uuid := 'fa000000-0000-0000-0000-000000000002';
  v jsonb;
  v_school uuid;
  v_check jsonb;
begin
  perform pg_temp.ok('service_role cannot write the flag',
    pg_temp.error_as('service_role', 'update public.platform_flags set is_production = true') = '42501');
  perform pg_temp.ok('authenticated cannot read the flag',
    pg_temp.error_as('authenticated', 'select * from public.platform_flags') = '42501');

  if exists (select 1 from public.schools) then
    -- Development project: bootstrap refuses, so the flag can never be set here.
    perform pg_temp.ok('a project with a school: bootstrap refused', pg_temp.error_as('postgres',
      format('select public.bootstrap_school(%L, ''pfowner'', ''PF First Owner'', ''first.owner@pf-real.test'', ''Fake Ridge Boarding School'')',
        t_owner)) = '23514');
    perform pg_temp.ok('a project with a school: the flag stays off', not public.platform_is_production());
    return;
  end if;
  v := public.bootstrap_school(t_owner, 'pfowner', 'PF First Owner', 'first.owner@pf-real.test', 'Fake Ridge Boarding School');
  v_school := (v ->> 'schoolId')::uuid;
  perform pg_temp.ok('bootstrap still makes the school and answers production', v_school is not null
    and (v ->> 'production')::boolean, v::text);
  perform pg_temp.ok('bootstrap set the flag', public.platform_is_production()
    and (select production_since from public.platform_flags) is not null);
  perform pg_temp.ok('the flag cannot be cleared, even by postgres',
    pg_temp.error_as('postgres', 'update public.platform_flags set is_production = false') = '42501');
  perform pg_temp.ok('the flag row cannot be deleted, added or truncated',
    pg_temp.error_as('postgres', 'delete from public.platform_flags') = '42501'
    and pg_temp.error_as('postgres', 'insert into public.platform_flags (id) values (true)') in ('42501', '23505')
    and pg_temp.error_as('postgres', 'truncate public.platform_flags') = '42501');
  perform pg_temp.ok('a second bootstrap is still refused (one school per project)',
    pg_temp.error_as('postgres', format('select public.bootstrap_school(%L, ''x2'', ''X'', ''x@pf-real.test'', ''Second Real School'')',
      t_owner)) = '23514');

  -- 3. On production the development tables take no rows, for any role.
  perform pg_temp.ok('production: demo contact refused (postgres)', pg_temp.error_as('postgres',
    format('insert into public.dev_demo_contacts (school_id, name) values (%L, ''Demo'')', v_school)) = '42501');
  perform pg_temp.ok('production: demo contact refused (service_role)', pg_temp.error_as('service_role',
    format('insert into public.dev_demo_contacts (school_id, name) values (%L, ''Demo'')', v_school)) = '42501');
  perform pg_temp.ok('production: mock SMS refused', pg_temp.error_as('postgres',
    format('select public.sms_mock_outbox_add(%L, ''9800000001'', ''hi'')', v_school)) = '42501');
  perform pg_temp.ok('production: mock SMS refused (service_role insert)', pg_temp.error_as('service_role',
    format('insert into public.sms_mock_outbox (school_id, recipient, body) values (%L, ''9800000001'', ''hi'')', v_school)) = '42501');

  -- 4. Cut-over on production: empty development tables are OK.
  perform pg_temp.ready_school(v_school, t_owner);
  select c into v_check
  from jsonb_array_elements(pg_temp.as_user(t_owner, 'select public.cutover_readiness()::text')::jsonb -> 'checks') c
  where c ->> 'key' = 'dev_tables';
  perform pg_temp.ok('cut-over: empty development tables are OK',
    v_check ->> 'status' = 'ok' and v_check ->> 'label' = 'Development tables are empty', coalesce(v_check::text, 'no check'));
  perform pg_temp.ok('cut-over: the earlier checks are still there',
    (select count(*) from jsonb_array_elements(pg_temp.as_user(t_owner, 'select public.cutover_readiness()::text')::jsonb -> 'checks') c
     where c ->> 'key' in ('demo_users', 'demo_school', 'owners', 'reconciliation', 'trial_balance')) = 5);
  perform pg_temp.ok('seed guard: production answers isProduction',
    (public.dev_seed_guard('d0000000-0000-4000-8000-000000000001') ->> 'isProduction')::boolean);
end;
$$;

-- 5. Grants (D-072).
do $$
begin
  perform pg_temp.ok('authenticated cannot read dev_demo_contacts',
    not has_table_privilege('authenticated', 'public.dev_demo_contacts', 'SELECT'));
  perform pg_temp.ok('the body functions have no app grant',
    not has_function_privilege('service_role', 'public.bootstrap_school_body(uuid, text, text, text, text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.cutover_readiness_body()', 'EXECUTE'));
  perform pg_temp.ok('bootstrap: service role only',
    has_function_privilege('service_role', 'public.bootstrap_school(uuid, text, text, text, text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.bootstrap_school(uuid, text, text, text, text, text, text, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.bootstrap_school(uuid, text, text, text, text, text, text, text)', 'EXECUTE'));
  perform pg_temp.ok('cut-over readiness: authenticated (role checked inside), not anon',
    has_function_privilege('authenticated', 'public.cutover_readiness()', 'EXECUTE')
    and not has_function_privilege('anon', 'public.cutover_readiness()', 'EXECUTE'));
  perform pg_temp.ok('seed guard: service role only',
    has_function_privilege('service_role', 'public.dev_seed_guard(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.dev_seed_guard(uuid)', 'EXECUTE'));
  perform pg_temp.ok('flag helpers have no app grant',
    not has_function_privilege('service_role', 'public.platform_is_production()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.platform_is_production()', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'D-156 production flag checks: all % passed', (select count(*) from t_results);
end;
$$;
