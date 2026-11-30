-- T1.5 checks: only the Owner reads the audit trail, own school only, filters, keyset
-- paging and totals. Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back.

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

insert into auth.users (id, email) values
  ('b1000000-0000-0000-0000-000000000001', 'owner@m.test'),
  ('b1000000-0000-0000-0000-000000000002', 'manager@m.test'),
  ('b1000000-0000-0000-0000-000000000009', 'owner@n.test');
insert into public.schools (id, name) values
  ('b1111111-0000-0000-0000-000000000000', 'Test School M'),
  ('b2222222-0000-0000-0000-000000000000', 'Test School N');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('b1000000-0000-0000-0000-000000000001', 'b1111111-0000-0000-0000-000000000000', 'M Owner', 'mowner'),
  ('b1000000-0000-0000-0000-000000000002', 'b1111111-0000-0000-0000-000000000000', 'M Manager', 'mmanager'),
  ('b1000000-0000-0000-0000-000000000009', 'b2222222-0000-0000-0000-000000000000', 'N Owner', 'nowner');
insert into public.user_roles (school_id, user_id, role) values
  ('b1111111-0000-0000-0000-000000000000', 'b1000000-0000-0000-0000-000000000001', 'owner'),
  ('b1111111-0000-0000-0000-000000000000', 'b1000000-0000-0000-0000-000000000002', 'manager'),
  ('b2222222-0000-0000-0000-000000000000', 'b1000000-0000-0000-0000-000000000009', 'owner');

-- 120 entries in M on 2083 Mangsir 9 (2026-11-25, Nepal time), 1 the day before, 1 in N.
insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, at)
select 'b1111111-0000-0000-0000-000000000000',
       case when i % 2 = 0 then 'b1000000-0000-0000-0000-000000000001'::uuid
            else 'b1000000-0000-0000-0000-000000000002'::uuid end,
       case when i % 3 = 0 then 'update' else 'create' end,
       case when i % 4 = 0 then 'school_settings' else 'profiles' end,
       'rec-' || i,
       case when i % 4 = 0 then jsonb_build_object('value', 5) end,
       jsonb_build_object('value', i),
       timestamptz '2026-11-25 10:00:00+05:45' + make_interval(secs => i)
from generate_series(1, 120) as i;
insert into public.audit_logs (school_id, user_id, action, table_name, record_id, at) values
  ('b1111111-0000-0000-0000-000000000000', 'b1000000-0000-0000-0000-000000000001', 'login', 'profiles', 'yesterday', '2026-11-24 23:59:00+05:45'),
  ('b2222222-0000-0000-0000-000000000000', 'b1000000-0000-0000-0000-000000000009', 'login', 'profiles', 'other-school', '2026-11-25 11:00:00+05:45');

do $$
declare
  m_owner constant uuid := 'b1000000-0000-0000-0000-000000000001';
  m_manager constant uuid := 'b1000000-0000-0000-0000-000000000002';
  v_j jsonb;
  v_next jsonb;
  v_seen integer := 0;
  v_ids bigint[] := '{}';
  v_page integer := 0;
begin
  v_j := pg_temp.as_user(m_owner, $q$select public.list_audit_logs('2026-11-25', '2026-11-25')::text$q$)::jsonb;
  perform pg_temp.ok('owner sees the day''s 120 entries of own school only',
    (v_j ->> 'total')::int = 120 and jsonb_array_length(v_j -> 'rows') = 50 and (v_j ->> 'hasMore')::boolean, v_j ->> 'total');
  perform pg_temp.ok('newest first with user name, before and after',
    v_j #>> '{rows,0,recordId}' = 'rec-120' and v_j #>> '{rows,0,userName}' = 'M Owner (mowner)'
    and v_j #> '{rows,0,before}' = '{"value": 5}' and v_j #> '{rows,0,after}' = '{"value": 120}', v_j #>> '{rows,0}');

  -- Keyset pages cover every row exactly once.
  loop
    v_page := v_page + 1;
    v_seen := v_seen + jsonb_array_length(v_j -> 'rows');
    v_ids := v_ids || array(select (r ->> 'id')::bigint from jsonb_array_elements(v_j -> 'rows') r);
    exit when not (v_j ->> 'hasMore')::boolean or v_page > 5;
    v_next := v_j -> 'rows' -> (jsonb_array_length(v_j -> 'rows') - 1);
    v_j := pg_temp.as_user(m_owner, format(
      'select public.list_audit_logs(''2026-11-25'', ''2026-11-25'', p_after_at => %L, p_after_id => %s)::text',
      v_next ->> 'at', v_next ->> 'id'))::jsonb;
  end loop;
  perform pg_temp.ok('keyset paging: 3 pages, 120 distinct rows',
    v_page = 3 and v_seen = 120 and (select count(distinct x) from unnest(v_ids) x) = 120);

  v_j := pg_temp.as_user(m_owner, $q$select public.list_audit_logs('2026-11-24', '2026-11-25')::text$q$)::jsonb;
  perform pg_temp.ok('date range is in Nepal days (yesterday 23:59 included)', (v_j ->> 'total')::int = 121);
  v_j := pg_temp.as_user(m_owner, format(
    'select public.list_audit_logs(''2026-11-25'', ''2026-11-25'', %L)::text', m_manager))::jsonb;
  perform pg_temp.ok('user filter', (v_j ->> 'total')::int = 60);
  v_j := pg_temp.as_user(m_owner, $q$select public.list_audit_logs('2026-11-25', '2026-11-25', p_action => 'update', p_table => 'school_settings')::text$q$)::jsonb;
  perform pg_temp.ok('action and table filters', (v_j ->> 'total')::int = 10);
  v_j := pg_temp.as_user(m_owner, $q$select public.list_audit_logs('2026-11-25', '2026-11-25', p_q => 'rec-11')::text$q$)::jsonb;
  perform pg_temp.ok('text search on record and values', (v_j ->> 'total')::int = 11);

  v_j := pg_temp.as_user(m_owner, 'select public.audit_filter_options()::text')::jsonb;
  perform pg_temp.ok('filter options list the actions and tables of own school',
    v_j -> 'actions' = '["create", "login", "update"]' and v_j -> 'tables' = '["profiles", "school_settings"]', v_j::text);

  perform pg_temp.ok('manager gets nothing',
    pg_temp.as_user(m_manager, $q$select coalesce(public.list_audit_logs('2026-11-25', '2026-11-25')::text, 'null')$q$) = 'null'
    and pg_temp.as_user(m_manager, 'select coalesce(public.audit_filter_options()::text, ''null'')') = 'null');
  perform pg_temp.ok('the other school''s owner sees only its own entry',
    (pg_temp.as_user('b1000000-0000-0000-0000-000000000009', $q$select public.list_audit_logs('2026-11-25', '2026-11-25')::text$q$)::jsonb ->> 'total')::int = 1);
end;
$$;

do $$
begin
  raise notice 'T1.5 audit viewer checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
