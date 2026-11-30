-- T0.8b checks: form_field_settings and the demo table (RLS, grants, audit).
-- Run: `pnpm db:test`, or paste into the Supabase SQL Editor. Pass = no error.
-- One transaction, rolled back: nothing is kept.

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
  ('f0000000-0000-0000-0000-000000000001', 'owner@f.test'),
  ('f0000000-0000-0000-0000-000000000002', 'teacher@f.test'),
  ('f0000000-0000-0000-0000-000000000003', 'owner@g.test');
insert into public.schools (id, name) values
  ('ffffffff-0000-0000-0000-000000000000', 'Test School F'),
  ('99999999-0000-0000-0000-000000000000', 'Test School G');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f0000000-0000-0000-0000-000000000001', 'ffffffff-0000-0000-0000-000000000000', 'F Owner', 'fowner'),
  ('f0000000-0000-0000-0000-000000000002', 'ffffffff-0000-0000-0000-000000000000', 'F Teacher', 'fteacher'),
  ('f0000000-0000-0000-0000-000000000003', '99999999-0000-0000-0000-000000000000', 'G Owner', 'gowner');
insert into public.user_roles (school_id, user_id, role) values
  ('ffffffff-0000-0000-0000-000000000000', 'f0000000-0000-0000-0000-000000000001', 'owner'),
  ('ffffffff-0000-0000-0000-000000000000', 'f0000000-0000-0000-0000-000000000002', 'teacher'),
  ('99999999-0000-0000-0000-000000000000', 'f0000000-0000-0000-0000-000000000003', 'owner');

insert into public.dev_demo_contacts (school_id, name, phone) values
  ('ffffffff-0000-0000-0000-000000000000', 'F contact', '9800000001'),
  ('99999999-0000-0000-0000-000000000000', 'G contact', '9800000002');

do $$
declare
  f_owner constant uuid := 'f0000000-0000-0000-0000-000000000001';
  f_teacher constant uuid := 'f0000000-0000-0000-0000-000000000002';
  g_owner constant uuid := 'f0000000-0000-0000-0000-000000000003';
  v_n integer;
  v_row record;
begin
  -- 1. Saving: owner of F hides phone and makes email required; audited with before/after.
  perform public.save_form_field_settings(f_owner, 'dev_demo_contact',
    '[{"key":"phone","enabled":false,"required":true},{"key":"email","enabled":true,"required":true}]',
    '198.51.100.9');
  select * into v_row from public.form_field_settings
  where school_id = 'ffffffff-0000-0000-0000-000000000000'
    and screen = 'dev_demo_contact' and field_key = 'phone';
  perform pg_temp.ok('hidden field saved, required forced off',
    not v_row.enabled and not v_row.required and v_row.school_id = 'ffffffff-0000-0000-0000-000000000000');
  select count(*) into v_n from public.audit_logs
  where school_id = 'ffffffff-0000-0000-0000-000000000000'
    and table_name = 'form_field_settings' and record_id = 'dev_demo_contact'
    and user_id = f_owner and before = '{}'::jsonb
    and after -> 'phone' = '{"enabled": false, "required": false}'::jsonb;
  perform pg_temp.ok('change is audited with before/after', v_n = 1);

  -- 2. Saving again updates the same rows (no duplicates) and audits the old values.
  perform public.save_form_field_settings(f_owner, 'dev_demo_contact',
    '[{"key":"phone","enabled":true,"required":false}]');
  select count(*) into v_n from public.form_field_settings
  where school_id = 'ffffffff-0000-0000-0000-000000000000' and screen = 'dev_demo_contact';
  perform pg_temp.ok('second save updates in place', v_n = 2);
  select count(*) into v_n from public.audit_logs
  where school_id = 'ffffffff-0000-0000-0000-000000000000' and user_id = f_owner
    and table_name = 'form_field_settings' and record_id = 'dev_demo_contact'
    and before -> 'phone' ->> 'enabled' = 'false';
  perform pg_temp.ok('second audit has the old value as before', v_n = 1);

  -- 3. A teacher (or an unknown user) cannot save, even through the function.
  begin
    perform public.save_form_field_settings(f_teacher, 'dev_demo_contact',
      '[{"key":"phone","enabled":false,"required":false}]');
    perform pg_temp.ok('teacher refused by save function', false);
  exception when insufficient_privilege then
    perform pg_temp.ok('teacher refused by save function', true);
  end;

  -- 4. Reading: every user of F sees F's settings; G sees none of them.
  perform pg_temp.ok('teacher of F reads F settings',
    pg_temp.as_user(f_teacher, 'select count(*)::text from public.form_field_settings') = '2');
  perform pg_temp.ok('owner of G reads no F settings',
    pg_temp.as_user(g_owner, 'select count(*)::text from public.form_field_settings') = '0');

  -- 5. No direct writes and no direct call of the save function by app roles.
  perform set_config('request.jwt.claims', json_build_object('sub', f_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('owner cannot update settings directly',
    pg_temp.error_as('authenticated',
      'update public.form_field_settings set enabled = false') = '42501');
  perform pg_temp.ok('owner cannot insert settings directly',
    pg_temp.error_as('authenticated', 'insert into public.form_field_settings (school_id, screen, field_key) values (''ffffffff-0000-0000-0000-000000000000'', ''x'', ''y'')') = '42501');
  perform pg_temp.ok('owner cannot call the save function',
    pg_temp.error_as('authenticated', format(
      'select public.save_form_field_settings(%L, ''dev_demo_contact'', ''[]'')', f_owner)) = '42501');
  perform pg_temp.ok('anon cannot read settings',
    pg_temp.error_as('anon', 'select count(*) from public.form_field_settings') = '42501');
  perform set_config('request.jwt.claims', '', true);

  -- 6. A hidden field cannot be required at table level either.
  begin
    insert into public.form_field_settings (school_id, screen, field_key, enabled, required)
    values ('ffffffff-0000-0000-0000-000000000000', 'dev_demo_contact', 'note', false, true);
    perform pg_temp.ok('hidden + required refused by the table', false);
  exception when check_violation then
    perform pg_temp.ok('hidden + required refused by the table', true);
  end;

  -- 7. Demo table: closed to app users (D-156: the dev screen reads with the service role,
  --    scoped to the caller's school).
  perform set_config('request.jwt.claims', json_build_object('sub', f_teacher, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('app users cannot read the demo table',
    pg_temp.error_as('authenticated', 'select count(*) from public.dev_demo_contacts') = '42501');
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', f_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('no direct writes to the demo table',
    pg_temp.error_as('authenticated', 'update public.dev_demo_contacts set phone = null') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T0.8b form config checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
