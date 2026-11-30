-- T1.21 performance check (PRD §7: lists under 2 seconds; 2,000 students). Builds its
-- own school inside a transaction that is rolled back: 13 classes, 2,000 students,
-- this month's dues for everyone and 2,000 receipts dated today, then times the paged
-- lists, the Day Book and the other money reads as a signed-in Accountant. Fails when
-- any read takes 2,000 ms or more. Not part of `pnpm db:test` (it takes a while):
-- run `pnpm db:perf` or paste it into the SQL Editor. Own ids only (school "Perf School").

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

create function pg_temp.msg_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlerrm;
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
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

create temp table t_timings (label text, ms numeric) on commit drop;

-- Runs p_sql as the user p_times times and records the slowest run.
create function pg_temp.timed(p_uid uuid, p_label text, p_sql text, p_times integer default 3) returns void
language plpgsql as $$
declare
  v_start timestamptz;
  v_ms numeric := 0;
  v_out text;
begin
  for i in 1..p_times loop
    v_start := clock_timestamp();
    v_out := pg_temp.as_user(p_uid, p_sql);
    if v_out like 'ERROR:%' then
      raise exception 'FAIL: % errored (%)', p_label, v_out;
    end if;
    v_ms := greatest(v_ms, extract(epoch from clock_timestamp() - v_start) * 1000);
  end loop;
  insert into t_timings values (p_label, round(v_ms, 1));
  perform pg_temp.ok(p_label || ' under 2 s', v_ms < 2000, round(v_ms, 1) || ' ms');
end;
$$;

insert into auth.users (id, email) values
  ('ef000000-0000-0000-0000-000000000001', 'owner@perf.test'),
  ('ef000000-0000-0000-0000-000000000003', 'acct@perf.test');
insert into public.schools (id, name) values ('ef111111-0000-0000-0000-000000000000', 'Perf School');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('ef000000-0000-0000-0000-000000000001', 'ef111111-0000-0000-0000-000000000000', 'P Owner', 'perfowner'),
  ('ef000000-0000-0000-0000-000000000003', 'ef111111-0000-0000-0000-000000000000', 'P Acct', 'perfacct');
insert into public.user_roles (school_id, user_id, role) values
  ('ef111111-0000-0000-0000-000000000000', 'ef000000-0000-0000-0000-000000000001', 'owner'),
  ('ef111111-0000-0000-0000-000000000000', 'ef000000-0000-0000-0000-000000000003', 'accountant');

do $$
declare
  t_owner constant uuid := 'ef000000-0000-0000-0000-000000000001';
  t_acct constant uuid := 'ef000000-0000-0000-0000-000000000003';
  v_school constant uuid := 'ef111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record; v_year uuid; v_tuition uuid; v_classes uuid[] := '{}'; v_c uuid; v_i integer; v_s uuid;
  v_start timestamptz := clock_timestamp();
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Perf Tuition"}');
  for v_i in 1..13 loop
    v_c := public.academic_save(t_owner, 'classes', null, format('{"name":"Perf %s","display_order":%s}', v_i, v_i)::jsonb);
    v_classes := v_classes || v_c;
    perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
      'academic_year_id', v_year, 'class_id', v_c, 'fee_head_id', v_tuition, 'amount_paisa', 300000 + v_i * 10000));
  end loop;
  for v_i in 1..2000 loop
    v_s := public.student_save(t_owner, null, format('{"student_no":"PF-%s","joined_on":"2025-04-14","class_id":"%s","full_name":"Perf Student %s"}',
      lpad(v_i::text, 4, '0'), v_classes[1 + (v_i % 13)], v_i)::jsonb);
  end loop;
  perform public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, v_classes, v_bs.start_date + 9, '{}', null, 'idem-perf-dues');
  for v_s in select id from public.students where school_id = v_school loop
    perform public.collect_payment(t_acct, v_s, v_today, 'cash', null, 150000, 0, null, null, null, null, null, null, null,
      'idem-perf-' || v_s::text);
  end loop;
  raise notice 'Perf data built in % s (2,000 students, dues, 2,000 receipts)',
    round(extract(epoch from clock_timestamp() - v_start)::numeric, 1);
  perform pg_temp.ok('2,000 students and 2,000 receipts', (select count(*) from public.payments where school_id = v_school) = 2000);

  perform pg_temp.timed(t_acct, 'students list page 1', 'select public.list_students(null, null, null, ''active'', 50, 0)::text');
  perform pg_temp.timed(t_acct, 'students list page 40', 'select public.list_students(null, null, null, ''active'', 50, 1950)::text');
  perform pg_temp.timed(t_acct, 'students search', 'select public.list_students(''Student 19'', null, null, ''active'', 50, 0)::text');
  perform pg_temp.timed(t_acct, 'receipt register page 1', format('select public.list_payments(%L, %L, null, 50, 0)::text', v_today, v_today));
  perform pg_temp.timed(t_acct, 'receipt register page 40', format('select public.list_payments(%L, %L, null, 50, 1950)::text', v_today, v_today));
  perform pg_temp.timed(t_acct, 'Day Book with 2,000 receipts', format('select public.day_book(%L)::text', v_today));
  perform pg_temp.timed(t_acct, 'one student''s dues', format('select public.student_dues(%L)::text', v_s));
  perform pg_temp.timed(t_acct, 'student ledger', format('select public.ledger_lines(null, ''student'', %L, %L, %L, 50, 0)::text', v_s, v_bs.start_date, v_today));
  perform pg_temp.timed(t_acct, 'trial balance', 'select public.trial_balance()::text');
  perform pg_temp.timed(t_acct, 'dashboard', format('select public.dashboard(%L, %L)::text', v_bs.start_date, v_bs.end_date));
  perform pg_temp.timed(t_acct, 'reconciliation (2,000 students)', 'select public.reconciliation()::text');
  perform pg_temp.timed(t_acct, 'entries search', format('select public.list_entries(%L, %L, ''PF-1999'', 50, 0)::text', v_bs.start_date, v_today));
  perform pg_temp.ok('reconciliation OK at scale',
    (pg_temp.as_user(t_acct, 'select public.reconciliation()::text')::jsonb ->> 'ok')::boolean);
end;
$$;

do $$
declare
  r record;
begin
  for r in select * from t_timings loop
    raise notice '% ms  %', lpad(r.ms::text, 8), r.label;
  end loop;
  raise notice 'Performance check: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
