-- T7.7 production bootstrap (D-145): bootstrap_school() makes the school and its first Owner in an
-- EMPTY project only. On a database that already has a school (the development project,
-- local runs with the seed) it must refuse; on an empty one (checked locally on a fresh
-- database with the migrations only) it makes the school with its accounts and attendance
-- types, the Owner with a temporary password, the two-factor requirement and an audit
-- entry, and refuses a second run. Fake data only. Rolled back.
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
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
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

insert into auth.users (id, email) values ('fe000000-0000-0000-0000-000000000001', 'first.owner@school-fake.test');

do $$
declare
  t_owner constant uuid := 'fe000000-0000-0000-0000-000000000001';
  v jsonb;
  v_school uuid;
  call text := format('select public.bootstrap_school(%L, ''firstowner'', ''First Owner'', ''first.owner@school-fake.test'', ''Fake Hills Boarding School'')', t_owner);
begin
  perform pg_temp.ok('app users cannot call it',
    pg_temp.as_user(t_owner, call || '::text') = 'ERROR:42501'
    and not has_function_privilege('authenticated', 'public.bootstrap_school(uuid, text, text, text, text, text, text, text)', 'execute')
    and has_function_privilege('service_role', 'public.bootstrap_school(uuid, text, text, text, text, text, text, text)', 'execute'));

  if exists (select 1 from public.schools) then
    -- Development project / seeded database: refused, nothing made.
    perform pg_temp.ok('a project with a school refuses the bootstrap', pg_temp.state_of(call) = '23514');
    perform pg_temp.ok('nothing was made', not exists (select 1 from public.profiles where user_id = t_owner));
  else
    perform pg_temp.ok('a demo email or name is refused',
      pg_temp.state_of(format('select public.bootstrap_school(%L, ''x1'', ''X'', ''owner@demo.school'', ''Fake Hills'')', t_owner)) = '22023'
      and pg_temp.state_of(format('select public.bootstrap_school(%L, ''x1'', ''X'', ''a@b.test'', ''Demo School'')', t_owner)) = '22023'
      and pg_temp.state_of(format('select public.bootstrap_school(%L, ''x1'', ''X'', ''a@b.test'', ''Fake Hills'')', gen_random_uuid())) = 'P0002');
    execute call into v;
    v_school := (v ->> 'schoolId')::uuid;
    perform pg_temp.ok('the school is made with its system accounts and attendance types',
      exists (select 1 from public.schools where id = v_school and name = 'Fake Hills Boarding School')
      and exists (select 1 from public.accounts where school_id = v_school and system_key = 'cash')
      and exists (select 1 from public.accounts where school_id = v_school and system_key = 'student_receivable')
      and exists (select 1 from public.attendance_types where school_id = v_school));
    perform pg_temp.ok('the Owner: temporary password, two-factor required, Owner role',
      exists (select 1 from public.profiles where user_id = t_owner and school_id = v_school and username = 'firstowner'
              and must_change_password and two_factor_required)
      and exists (select 1 from public.user_roles where user_id = t_owner and role = 'owner'));
    -- A password-only session (aal1), as at the first sign-in.
    perform set_config('request.jwt.claims', json_build_object('sub', t_owner, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    perform pg_temp.ok('first sign-in: change the password, then enrol; no school yet',
      (public.get_me() ->> 'mustChangePassword') || '/' || (public.get_me() ->> 'twoFactor') = 'true/enroll'
      and public.auth_school_id() is null);
    perform set_config('request.jwt.claims', '', true);
    perform pg_temp.ok('audited as bootstrap by the maintainer',
      exists (select 1 from public.audit_logs where school_id = v_school and action = 'bootstrap' and user_id is null and ip = 'maintainer'));
    perform pg_temp.ok('a second run is refused', pg_temp.state_of(call) = '23514');
  end if;
end;
$$;

select 'bootstrap_school: all ' || count(*) || ' checks passed' as result from t_results;

rollback;
