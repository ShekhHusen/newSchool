-- T1.4 checks: years by entry date (Baisakh vs Chaitra on the same day), just-in-time
-- creation, next-year draft, editable labels, effective-dated settings, school profile,
-- grants. Run: `pnpm db:test` or paste into the SQL Editor. Pass = no error. Rolled back.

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
  ('a1000000-0000-0000-0000-000000000001', 'owner@k.test'),
  ('a1000000-0000-0000-0000-000000000002', 'acct@k.test'),
  ('a1000000-0000-0000-0000-000000000003', 'teacher@k.test'),
  ('a1000000-0000-0000-0000-000000000004', 'manager@k.test'),
  ('a1000000-0000-0000-0000-000000000009', 'owner@l.test');
insert into public.schools (id, name) values
  ('a1111111-0000-0000-0000-000000000000', 'Test School K'),
  ('a2222222-0000-0000-0000-000000000000', 'Test School L');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('a1000000-0000-0000-0000-000000000001', 'a1111111-0000-0000-0000-000000000000', 'K Owner', 'kowner'),
  ('a1000000-0000-0000-0000-000000000002', 'a1111111-0000-0000-0000-000000000000', 'K Acct', 'kacct'),
  ('a1000000-0000-0000-0000-000000000003', 'a1111111-0000-0000-0000-000000000000', 'K Teacher', 'kteacher'),
  ('a1000000-0000-0000-0000-000000000004', 'a1111111-0000-0000-0000-000000000000', 'K Manager', 'kmanager'),
  ('a1000000-0000-0000-0000-000000000009', 'a2222222-0000-0000-0000-000000000000', 'L Owner', 'lowner');
insert into public.user_roles (school_id, user_id, role) values
  ('a1111111-0000-0000-0000-000000000000', 'a1000000-0000-0000-0000-000000000001', 'owner'),
  ('a1111111-0000-0000-0000-000000000000', 'a1000000-0000-0000-0000-000000000002', 'accountant'),
  ('a1111111-0000-0000-0000-000000000000', 'a1000000-0000-0000-0000-000000000003', 'teacher'),
  ('a1111111-0000-0000-0000-000000000000', 'a1000000-0000-0000-0000-000000000004', 'manager'),
  ('a2222222-0000-0000-0000-000000000000', 'a1000000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  k constant uuid := 'a1111111-0000-0000-0000-000000000000';
  k_owner constant uuid := 'a1000000-0000-0000-0000-000000000001';
  k_acct constant uuid := 'a1000000-0000-0000-0000-000000000002';
  k_teacher constant uuid := 'a1000000-0000-0000-0000-000000000003';
  k_manager constant uuid := 'a1000000-0000-0000-0000-000000000004';
  l_owner constant uuid := 'a1000000-0000-0000-0000-000000000009';
  v_old uuid;
  v_new uuid;
  v_j jsonb;
  v_n integer;
begin
  -- 1. BS calendar table: 2000 Baisakh 1 = 1943-04-14, 2083 Chaitra end = 2027-04-13.
  perform pg_temp.ok('bs_years covers 2000-2083',
    (select count(*) from public.bs_years where bs_year between 2000 and 2083) = 84
    and (select start_date from public.bs_years where bs_year = 2000) = '1943-04-14'
    and (select end_date from public.bs_years where bs_year = 2083) = '2027-04-13');

  -- 2. Year follows the entry date: on the same day, a Chaitra date goes to 2082/83 and a
  --    Baisakh date to 2083/84 (both created just in time, no failure).
  v_old := public.fiscal_year_for(k, '2026-04-13');  -- 2082 Chaitra 31
  v_new := public.fiscal_year_for(k, '2026-04-14');  -- 2083 Baisakh 1
  perform pg_temp.ok('Chaitra date -> 2082/83',
    (select label_bs from public.fiscal_years where id = v_old) = '2082/83');
  perform pg_temp.ok('Baisakh date -> 2083/84',
    (select label_bs || ' ' || start_date || ' ' || end_date from public.fiscal_years where id = v_new)
      = '2083/84 2026-04-14 2027-04-13');
  perform pg_temp.ok('same year returned again, no duplicate',
    public.fiscal_year_for(k, '2026-11-25') = v_new
    and (select count(*) from public.fiscal_years where school_id = k) = 2);
  perform public.academic_year_for(k, '2026-05-01');
  perform pg_temp.ok('academic year label is the BS year',
    (select label_bs from public.academic_years where school_id = k and '2026-05-01' between start_date and end_date) = '2083');
  perform pg_temp.ok('a year that has started is open',
    (select status from public.fiscal_years where id = v_old) = 'open');
  select count(*) into v_n from public.audit_logs where school_id = k and table_name = 'fiscal_years' and action = 'create';
  perform pg_temp.ok('year creation is audited', v_n = 2);
  perform pg_temp.ok('outside the BS calendar: clear error, nothing made',
    pg_temp.state_of(format('select public.fiscal_year_for(%L, ''2180-05-01'')', k)) = '22008'
    and not exists (select 1 from public.fiscal_years where school_id = k and start_date > '2150-01-01'));

  -- 3. ensure_years_today: Owner and Accountant only; creates today's years; with a
  --    large window it reaches the next year, which is outside the calendar -> flagged.
  perform pg_temp.ok('teacher: ensure does nothing',
    pg_temp.as_user(k_teacher, 'select coalesce(public.ensure_years_today(15)::text, ''null'')') = 'null');
  v_j := pg_temp.as_user(k_acct, 'select public.ensure_years_today(15)::text')::jsonb;
  perform pg_temp.ok('accountant: today''s year exists', v_j -> 'calendarMissing' = 'false'::jsonb
    and public.fiscal_year_for(k, public.kathmandu_today()) is not null, v_j::text);
  v_j := pg_temp.as_user(k_owner, 'select public.ensure_years_today(60)::text')::jsonb;
  -- Inside the 60-day window the next year needs BS 2084: flagged while the calendar
  -- table lacks it, created once a later migration adds it (D-060).
  perform pg_temp.ok('next year: calendarMissing exactly when BS 2084 is not in the table',
    (public.kathmandu_today() < '2027-02-12')
    or (v_j -> 'calendarMissing' = to_jsonb(not exists (select 1 from public.bs_years where bs_year = 2084))),
    v_j::text);

  perform pg_temp.ok('window outside 1-60 refused',
    (select pg_temp.as_user(k_owner, 'select 1::text')) = '1'
    and pg_temp.state_of(format(
      'select set_config(''request.jwt.claims'', %L, true); select public.ensure_years_today(0)',
      json_build_object('sub', k_owner, 'aal', 'aal2')::text)) = '22023');
  perform set_config('request.jwt.claims', '', true);

  -- 4. Next year as draft (simulated with a short year ending soon).
  insert into public.bs_years values (2190, '2190-01-01', '2190-12-31'), (2191, '2191-01-01', '2191-12-31');
  perform public.fiscal_year_for(k, '2191-06-01');
  perform pg_temp.ok('future year is created as draft',
    (select status from public.fiscal_years where school_id = k and start_date = '2191-01-01') = 'draft');
  delete from public.fiscal_years where school_id = k and start_date >= '2190-01-01';
  delete from public.bs_years where bs_year >= 2190;

  -- 5. Labels are editable (Owner), unique, audited; free text.
  perform public.rename_year(k_owner, 'fiscal', v_new, 'FY 2083-84', '198.51.100.30');
  perform pg_temp.ok('label edited',
    (select label_bs from public.fiscal_years where id = v_new) = 'FY 2083-84');
  perform pg_temp.ok('duplicate label refused',
    pg_temp.state_of(format('select public.rename_year(%L, ''fiscal'', %L, ''2082/83'')', k_owner, v_new)) = '23505');
  perform pg_temp.ok('manager cannot rename',
    pg_temp.state_of(format('select public.rename_year(%L, ''fiscal'', %L, ''X'')', k_manager, v_new)) = '42501');
  perform pg_temp.ok('other school''s year is not found',
    pg_temp.state_of(format('select public.rename_year(%L, ''fiscal'', %L, ''X'')', l_owner, v_new)) = 'P0002');
  select count(*) into v_n from public.audit_logs
  where school_id = k and table_name = 'fiscal_years' and action = 'update'
    and record_id = v_new::text and before ->> 'label_bs' = '2083/84';
  perform pg_temp.ok('rename audited with before/after', v_n = 1);

  -- 6. Settings: effective-dated. A row from an earlier day keeps applying to that day;
  --    today's save applies from today. Defaults (no row) are left to the app.
  insert into public.school_settings (school_id, key, value, effective_from)
  values (k, 'receipt_copies_per_page', '1', public.kathmandu_today() - 30);
  perform pg_temp.ok('save_settings returns the number changed',
    public.save_settings(k_owner, '[{"key":"receipt_copies_per_page","value":2},{"key":"login_max_failures","value":7}]', '198.51.100.31') = 2);
  perform pg_temp.ok('today: new value',
    public.effective_settings(k, public.kathmandu_today()) -> 'receipt_copies_per_page' = '2'::jsonb);
  perform pg_temp.ok('a date before the change keeps the old value',
    public.effective_settings(k, public.kathmandu_today() - 1) -> 'receipt_copies_per_page' = '1'::jsonb);
  perform pg_temp.ok('saving the same value again changes nothing',
    public.save_settings(k_owner, '[{"key":"login_max_failures","value":7}]') = 0);
  select count(*) into v_n from public.audit_logs
  where school_id = k and table_name = 'school_settings' and record_id = 'receipt_copies_per_page'
    and before = '{"value": 1}'::jsonb and after ->> 'value' = '2';
  perform pg_temp.ok('setting change audited with before/after', v_n = 1);
  perform pg_temp.ok('manager cannot save settings',
    pg_temp.state_of(format('select public.save_settings(%L, ''[]'')', k_manager)) = '42501');
  perform pg_temp.ok('teacher reads own school settings',
    (pg_temp.as_user(k_teacher, 'select public.my_settings()::text')::jsonb ->> 'login_max_failures') = '7');
  perform pg_temp.ok('other school sees none of them',
    pg_temp.as_user(l_owner, 'select public.my_settings()::text') = '{}');
  perform pg_temp.ok('get_me carries the settings',
    (pg_temp.as_user(k_teacher, 'select public.get_me()::text')::jsonb #>> '{settings,login_max_failures}') = '7');
  perform pg_temp.ok('login_settings for the first school', public.login_settings() is not null);

  -- 7. School profile: Owner only, own folder for images, audited with changed fields.
  perform public.save_school_profile(k_owner,
    jsonb_build_object('address', 'Ward 4, Test', 'website', 'https://k.test',
                       'logo_path', k::text || '/logo-1.png'), '198.51.100.32');
  perform pg_temp.ok('profile saved',
    (select address || ' ' || website || ' ' || logo_path from public.schools where id = k)
      = 'Ward 4, Test https://k.test ' || k::text || '/logo-1.png');
  select count(*) into v_n from public.audit_logs
  where school_id = k and table_name = 'schools' and record_id = k::text
    and before ? 'address' and not (before ? 'name');
  perform pg_temp.ok('profile change audited with only the changed fields', v_n = 1);
  perform pg_temp.ok('image of another school''s folder refused',
    pg_temp.state_of(format('select public.save_school_profile(%L, %L)', k_owner,
      jsonb_build_object('logo_path', 'a2222222-0000-0000-0000-000000000000/x.png'))) = '22023');
  perform pg_temp.ok('unknown field refused',
    pg_temp.state_of(format('select public.save_school_profile(%L, ''{"id":"x"}'')', k_owner)) = '22023');
  perform pg_temp.ok('empty name refused',
    pg_temp.state_of(format('select public.save_school_profile(%L, ''{"name":" "}'')', k_owner)) = '22023');
  perform pg_temp.ok('accountant cannot edit the profile',
    pg_temp.state_of(format('select public.save_school_profile(%L, ''{"address":"x"}'')', k_acct)) = '42501');

  -- 8. Grants (D-072).
  perform set_config('request.jwt.claims', json_build_object('sub', k_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('owner session cannot call save_settings directly',
    pg_temp.error_as('authenticated', format('select public.save_settings(%L, ''[]'')', k_owner)) = '42501');
  perform pg_temp.ok('owner session cannot create years directly',
    pg_temp.error_as('authenticated', format('select public.fiscal_year_for(%L, ''2026-05-01'')', k)) = '42501');
  perform pg_temp.ok('no direct writes to settings',
    pg_temp.error_as('authenticated', 'delete from public.school_settings') = '42501');
  perform pg_temp.ok('effective_settings is internal',
    pg_temp.error_as('service_role', format('select public.effective_settings(%L, current_date)', k)) = '42501');
  perform pg_temp.ok('anon cannot read the calendar table',
    pg_temp.error_as('anon', 'select count(*) from public.bs_years') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T1.4 organization checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
