-- D-159 (P2): a founder's name reaches the Owner and the Accountant only. Role matrix (Owner,
-- Manager, Accountant, Teacher; tokens with aal2) over every path that can carry it: the
-- Founders functions, Day Book (one day and the range report), Receipt / Payment Register,
-- the account ledger (Cash, Bank), the Corrections entry search (also searching by the name)
-- and correction requests. The Manager sees "Founder" / "Founder transaction" and the
-- amounts; nothing returned to the Manager contains the name. Rolled back. Pass = no error.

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

insert into auth.users (id, email) values
  ('f5000000-0000-0000-0000-000000000001', 'owner@fn.test'),
  ('f5000000-0000-0000-0000-000000000002', 'manager@fn.test'),
  ('f5000000-0000-0000-0000-000000000003', 'acct@fn.test'),
  ('f5000000-0000-0000-0000-000000000004', 'teacher@fn.test');
insert into public.schools (id, name) values ('f5111111-0000-0000-0000-000000000000', 'Founder Names School');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f5000000-0000-0000-0000-000000000001', 'f5111111-0000-0000-0000-000000000000', 'FN Owner', 'fnowner'),
  ('f5000000-0000-0000-0000-000000000002', 'f5111111-0000-0000-0000-000000000000', 'FN Manager', 'fnmanager'),
  ('f5000000-0000-0000-0000-000000000003', 'f5111111-0000-0000-0000-000000000000', 'FN Acct', 'fnacct'),
  ('f5000000-0000-0000-0000-000000000004', 'f5111111-0000-0000-0000-000000000000', 'FN Teacher', 'fnteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000001', 'owner'),
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000002', 'manager'),
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000003', 'accountant'),
  ('f5111111-0000-0000-0000-000000000000', 'f5000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'f5000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f5000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f5000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f5000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'f5111111-0000-0000-0000-000000000000';
  c_name constant text := 'Zarina Founderkhan';
  v_today date := public.kathmandu_today();
  v_founder uuid;
  v_in jsonb;
  v_out jsonb;
  v_cash uuid;
  v_entry uuid;
  v_role record;
  v_sql text;
  v_text text;
  v_calls text[] := array[
    format('select public.day_book(%L)::text', v_today),
    format('select public.report_day_book(%L, %L)::text', v_today, v_today),
    format('select public.report_receipt_register(%L, %L)::text', v_today, v_today),
    format('select public.report_payment_register(%L, %L)::text', v_today, v_today),
    format('select public.report_monthly_report(%L, %L)::text', v_today, v_today),
    'select public.ledger_lines(' || quote_literal('{cash}') || ')::text',
    format('select public.list_entries(%L, %L)::text', v_today, v_today),
    format('select public.list_entries(%L, %L, %L)::text', v_today, v_today, 'Zarina'),
    'select public.list_correction_requests(null)::text',
    'select public.list_founders()::text',
    format('select public.list_founder_entries(%L, %L)::text', v_today, v_today),
    'select string_agg(name, '','') from public.founders',
    'select count(*)::text from public.founder_entries'];
begin
  v_founder := public.founder_save(t_owner, null, jsonb_build_object('name', c_name));
  v_in := public.post_founder_entry(t_owner, v_founder, v_today, 'capital_in', 5000000, 'cash', null, null,
    'Paid by Zarina herself', 'idem-fn-0001');
  v_out := public.post_founder_entry(t_owner, v_founder, v_today, 'withdrawal', 100000, 'cash', null, null, null, 'idem-fn-0002');
  v_cash := public.system_account(v_school, 'cash');
  v_entry := (select journal_entry_id from public.founder_entries where id = (v_in ->> 'id')::uuid);
  perform pg_temp.ok('the founder entry narration carries the name (what must be hidden)',
    (select narration like '%' || c_name || '%' from public.journal_entries where id = v_entry));
  insert into public.correction_requests (school_id, entry_id, kind, reason, payload, requested_by, idempotency_key)
  values (v_school, v_entry, 'reverse', 'Typed twice', '{}', t_acct, 'idem-fn-req-1');

  -- The account-ledger call needs the real cash account id.
  v_calls[6] := format('select public.ledger_lines(%L)::text', v_cash);

  -- 1. Owner and Accountant see the name on the money screens.
  for v_role in select * from (values ('owner', t_owner), ('accountant', t_acct)) r(label, uid) loop
    perform pg_temp.ok(v_role.label || ': Day Book (one day) shows the name',
      position(c_name in pg_temp.as_user(v_role.uid, v_calls[1])) > 0);
    perform pg_temp.ok(v_role.label || ': Day Book range report shows the name',
      position(c_name in pg_temp.as_user(v_role.uid, v_calls[2])) > 0);
    perform pg_temp.ok(v_role.label || ': Payment Register shows the name',
      position(c_name in pg_temp.as_user(v_role.uid, v_calls[4])) > 0);
    perform pg_temp.ok(v_role.label || ': Cash ledger narration shows the name',
      position(c_name in pg_temp.as_user(v_role.uid, v_calls[6])) > 0);
    perform pg_temp.ok(v_role.label || ': entry search by the name finds the entry',
      (pg_temp.as_user(v_role.uid, v_calls[8])::jsonb ->> 'total')::int >= 1);
    perform pg_temp.ok(v_role.label || ': Founders list shows the name',
      position(c_name in pg_temp.as_user(v_role.uid, v_calls[10])) > 0);
  end loop;

  -- 2. Manager: the name appears nowhere; "Founder" and the amounts do.
  foreach v_sql in array v_calls loop
    v_text := pg_temp.as_user(t_manager, v_sql);
    perform pg_temp.ok('manager: no founder name in ' || left(v_sql, 60),
      v_text is null or position(lower(c_name) in lower(v_text)) = 0
      and position('zarina' in lower(v_text)) = 0, left(v_text, 300));
  end loop;
  perform pg_temp.ok('manager: Day Book says "Founder transaction" with the amount',
    position('Founder transaction' in pg_temp.as_user(t_manager, v_calls[1])) > 0
    and position('5000000' in pg_temp.as_user(t_manager, v_calls[1])) > 0);
  perform pg_temp.ok('manager: Payment Register row says "Founder" with the amount',
    exists (select 1 from jsonb_array_elements(pg_temp.as_user(t_manager, v_calls[4])::jsonb -> 'rows') r
            where r ->> 'party' = 'Founder' and (r ->> 'amount_paisa')::bigint = 100000 and r ->> 'narration' is null));
  perform pg_temp.ok('manager: Day Book range report says "Founder"',
    position('"Founder"' in pg_temp.as_user(t_manager, v_calls[2])) > 0);
  perform pg_temp.ok('manager: Cash ledger keeps the row and the amount, narration without the name',
    exists (select 1 from jsonb_array_elements(pg_temp.as_user(t_manager, v_calls[6])::jsonb -> 'rows') r
            where r ->> 'narration' like 'Founder capital in %' and (r ->> 'debit_paisa')::bigint = 5000000));
  perform pg_temp.ok('manager: search by the name finds nothing',
    (pg_temp.as_user(t_manager, v_calls[8])::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('manager: the same totals as the Owner',
    pg_temp.as_user(t_manager, v_calls[4])::jsonb -> 'totals' = pg_temp.as_user(t_owner, v_calls[4])::jsonb -> 'totals'
    and pg_temp.as_user(t_manager, v_calls[2])::jsonb -> 'totals' = pg_temp.as_user(t_owner, v_calls[2])::jsonb -> 'totals'
    and pg_temp.as_user(t_manager, v_calls[7])::jsonb ->> 'total' = pg_temp.as_user(t_owner, v_calls[7])::jsonb ->> 'total');
  perform pg_temp.ok('manager: Founders functions answer nothing',
    pg_temp.as_user(t_manager, v_calls[10]) is null and pg_temp.as_user(t_manager, v_calls[11]) is null
    and pg_temp.as_user(t_manager, format('select public.founder_statement(%L)::text', v_founder)) is null);
  perform pg_temp.ok('manager: founder tables show no rows',
    pg_temp.as_user(t_manager, v_calls[12]) is null and pg_temp.as_user(t_manager, v_calls[13]) = '0');

  -- 3. Teacher: no money reports at all.
  perform pg_temp.ok('teacher: registers and the Day Book report refused',
    pg_temp.as_user(t_teacher, v_calls[3]) = 'ERROR:42501' and pg_temp.as_user(t_teacher, v_calls[2]) = 'ERROR:42501');
  perform pg_temp.ok('teacher: ledger and entry search answer nothing',
    pg_temp.as_user(t_teacher, v_calls[6]) is null and pg_temp.as_user(t_teacher, v_calls[7]) is null);

  -- 4. Grants (D-072): the helpers and the renamed bodies have no app grant.
  perform pg_temp.ok('helpers and old bodies are closed',
    not has_function_privilege('authenticated', 'public.founder_names_visible()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.entry_narration_for_viewer(text, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.ledger_lines_t6(uuid, text, uuid, date, date, integer, integer)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.report_documents_t6(uuid, date, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.report_documents(uuid, date, date)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.ledger_lines(uuid, text, uuid, date, date, integer, integer)', 'EXECUTE'));
end;
$$;

do $$
begin
  raise notice 'D-159 founder names checks: all % passed', (select count(*) from t_results);
end;
$$;
