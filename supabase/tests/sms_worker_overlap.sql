-- D-158: the SMS worker every minute plus the GitHub fallback must send each SMS once.
-- sms_worker_claim(): a claimed row is leased (2 minutes) and skipped by every other claim;
-- sms_worker_release() gives unsent rows back (only queued rows under a live lease);
-- a second result for a row is ignored; grants (D-072). One transaction, rolled back.
-- (True parallel sessions with FOR UPDATE SKIP LOCKED: see D-158, checked with two psql
-- sessions on a local Postgres.) Run: `pnpm db:test`. Pass = no error.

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

insert into public.schools (id, name) values
  ('cdcdcdcd-0000-0000-0000-00000000000a', 'Overlap A'),
  ('cdcdcdcd-0000-0000-0000-00000000000b', 'Overlap B');
insert into public.sms_settings (school_id, provider) values
  ('cdcdcdcd-0000-0000-0000-00000000000a', 'mock'),
  ('cdcdcdcd-0000-0000-0000-00000000000b', 'mock')
on conflict (school_id) do update set provider = excluded.provider;
insert into public.outbound_messages (school_id, recipient, body, purpose, idempotency_key)
select s, '9805555' || lpad(i::text, 3, '0'), 'Overlap test ' || i, 'test', 'overlap:' || s || ':' || i
from (values ('cdcdcdcd-0000-0000-0000-00000000000a'::uuid), ('cdcdcdcd-0000-0000-0000-00000000000b'::uuid)) v(s)
cross join generate_series(1, 6) i;

do $$
declare
  a constant uuid := 'cdcdcdcd-0000-0000-0000-00000000000a';
  b constant uuid := 'cdcdcdcd-0000-0000-0000-00000000000b';
  v1 jsonb;
  v2 jsonb;
  v_ids uuid[];
  v_first uuid;
  v_n integer;
begin
  -- 1. Two claims in a row: the second gets nothing of what the first holds.
  v1 := public.sms_worker_claim(a, 100);
  v2 := public.sms_worker_claim(a, 100);
  perform pg_temp.ok('first claim takes the 6 due messages of school A', jsonb_array_length(v1 -> 'messages') = 6, v1::text);
  perform pg_temp.ok('second claim (overlapping run) gets none of them', jsonb_array_length(v2 -> 'messages') = 0, v2::text);
  perform pg_temp.ok('the claim leases each row for 2 minutes',
    (select bool_and(locked_until = now() + interval '2 minutes' and attempts = 1)
     from public.outbound_messages where school_id = a));

  -- 2. The time limit: the run sent 2, gives back 4.
  select array_agg((m ->> 'id')::uuid order by m ->> 'id') into v_ids from jsonb_array_elements(v1 -> 'messages') m;
  v_first := v_ids[1];
  perform public.sms_worker_result(v_ids[1], true, 'p1');
  perform public.sms_worker_result(v_ids[2], true, 'p2');
  v_n := public.sms_worker_release(v_ids[3:6] || v_ids[1:2]);
  perform pg_temp.ok('release gives back only the 4 unsent rows (sent rows untouched)', v_n = 4, v_n::text);
  perform pg_temp.ok('released rows: no lease, the attempt not counted',
    (select bool_and(locked_until is null and attempts = 0) from public.outbound_messages where id = any(v_ids[3:6])));
  perform pg_temp.ok('sent rows stay sent',
    (select count(*) from public.outbound_messages where id = any(v_ids[1:2]) and status = 'sent') = 2);
  v2 := public.sms_worker_claim(a, 100);
  perform pg_temp.ok('the next run claims exactly the 4 given back',
    jsonb_array_length(v2 -> 'messages') = 4
    and (select array_agg((m ->> 'id')::uuid order by m ->> 'id') from jsonb_array_elements(v2 -> 'messages') m) = v_ids[3:6]);

  -- 3. A late second result for a sent row is ignored (never sent twice in the records).
  perform pg_temp.ok('a second result for a sent row is ignored',
    public.sms_worker_result(v_first, true, 'p1-again') = 'ignored'
    and (select provider_message_id from public.outbound_messages where id = v_first) = 'p1');

  -- 4. Release never frees a row held by nobody's live lease, nor another school's.
  perform pg_temp.ok('release of a row with no lease does nothing',
    public.sms_worker_release(array[v_first]) = 0);
  perform pg_temp.ok('school B untouched by school A claims',
    (select count(*) from public.outbound_messages where school_id = b and attempts = 0 and locked_until is null) = 6);
  perform pg_temp.ok('release of null / empty is 0',
    public.sms_worker_release(null) = 0 and public.sms_worker_release('{}') = 0);

  -- 5. Grants (D-072).
  perform pg_temp.ok('authenticated cannot release', pg_temp.error_as('authenticated',
    'select public.sms_worker_release(''{}'')') = '42501');
  perform pg_temp.ok('anon cannot claim', pg_temp.error_as('anon', 'select public.sms_worker_claim()') = '42501');
  perform pg_temp.ok('service_role can release',
    has_function_privilege('service_role', 'public.sms_worker_release(uuid[])', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'D-158 SMS worker overlap checks: all % passed', (select count(*) from t_results);
end;
$$;
