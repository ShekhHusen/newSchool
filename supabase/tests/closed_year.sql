-- T3.9c checks: closed fiscal year protection (no posting, change or reversal in place, by any
-- path), Owner-only correction in the open year linked to the original, other adjustments of
-- closed-year entries Owner only, back-dating into the open previous year, trial balance,
-- year-end reminder, number series restart change. Own ids only. Rolled back.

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
  ('e3c00000-0000-0000-0000-000000000001', 'owner@g3c.test'),
  ('e3c00000-0000-0000-0000-000000000002', 'manager@g3c.test'),
  ('e3c00000-0000-0000-0000-000000000003', 'acct@g3c.test'),
  ('e3c00000-0000-0000-0000-000000000004', 'teacher@g3c.test'),
  ('e3c00000-0000-0000-0000-000000000009', 'owner@g3cs.test');
insert into public.schools (id, name) values
  ('e3c11111-0000-0000-0000-000000000000', 'Closed Year Test School R'),
  ('e3c22222-0000-0000-0000-000000000000', 'Closed Year Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3c00000-0000-0000-0000-000000000001', 'e3c11111-0000-0000-0000-000000000000', 'X Owner', 'cyowner'),
  ('e3c00000-0000-0000-0000-000000000002', 'e3c11111-0000-0000-0000-000000000000', 'X Manager', 'cymanager'),
  ('e3c00000-0000-0000-0000-000000000003', 'e3c11111-0000-0000-0000-000000000000', 'X Acct', 'cyacct'),
  ('e3c00000-0000-0000-0000-000000000004', 'e3c11111-0000-0000-0000-000000000000', 'X Teacher', 'cyteacher'),
  ('e3c00000-0000-0000-0000-000000000009', 'e3c22222-0000-0000-0000-000000000000', 'XS Owner', 'cysowner');
insert into public.user_roles (school_id, user_id, role) values
  ('e3c11111-0000-0000-0000-000000000000', 'e3c00000-0000-0000-0000-000000000001', 'owner'),
  ('e3c11111-0000-0000-0000-000000000000', 'e3c00000-0000-0000-0000-000000000002', 'manager'),
  ('e3c11111-0000-0000-0000-000000000000', 'e3c00000-0000-0000-0000-000000000003', 'accountant'),
  ('e3c11111-0000-0000-0000-000000000000', 'e3c00000-0000-0000-0000-000000000004', 'teacher'),
  ('e3c22222-0000-0000-0000-000000000000', 'e3c00000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3c11111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3c00000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3c00000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3c00000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3c00000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3c00000-0000-0000-0000-000000000009';
  v_prev uuid;
  p public.fiscal_years;
  v_cur uuid;
  v_a1 uuid;
  v_a2 uuid;
  v_old uuid;
  v_j jsonb;
  v_series uuid;
  v_no text;
  v_lines jsonb;
begin
  v_cur := public.fiscal_year_for(r_school, public.kathmandu_today());
  v_prev := public.fiscal_year_for(r_school, public.kathmandu_today() - 400);
  select * into p from public.fiscal_years where id = v_prev;
  select id into v_a1 from public.accounts a where a.school_id = r_school and public.is_plain_account(r_school, a.id)
    and not public.is_cash_bank_account(a.id) order by code limit 1;
  select id into v_a2 from public.accounts a where a.school_id = r_school and public.is_plain_account(r_school, a.id)
    and not public.is_cash_bank_account(a.id) and a.id <> v_a1 order by code limit 1;
  v_lines := jsonb_build_array(jsonb_build_object('account_id', v_a1, 'debit_paisa', 7000),
                               jsonb_build_object('account_id', v_a2, 'credit_paisa', 7000));

  -- 1. Previous year still open: back-dating follows the settings (reason required).
  perform pg_temp.ok('back-dated into the open previous year needs a reason',
    pg_temp.state_of(format('select public.post_journal(%L, %L, %L, ''Fake'', ''manual'', null, %L)',
      r_school, r_owner, p.end_date - 5, v_lines)) = 'P0001');
  v_old := public.post_journal(r_school, r_owner, p.end_date - 5, 'Fake old-year entry', 'manual', null, v_lines,
    null, 'Late paper bill');
  perform pg_temp.ok('posted into the open previous year with a reason',
    (select fiscal_year_id from public.journal_entries where id = v_old) = v_prev);

  -- 2. Year-end reminder while the old year is open after its end (O/M/A, not Teacher).
  v_j := pg_temp.as_user(r_acct, 'select public.year_end_reminder()::text')::jsonb;
  perform pg_temp.ok('reminder for the accountant: old year still open after its end',
    v_j ->> 'fiscal_year_id' = v_prev::text and (v_j ->> 'after_end')::boolean, v_j::text);
  perform pg_temp.ok('no reminder for the teacher',
    pg_temp.as_user(r_teacher, 'select coalesce(public.year_end_reminder()::text, ''null'')') = 'null');

  -- Close the previous year.
  update public.fiscal_years set status = 'closed' where id = v_prev;

  -- 3. Nothing goes into, or changes in, the closed year, by any path.
  perform pg_temp.ok('posting dated in the closed year refused for the Owner too',
    pg_temp.state_of(format('select public.post_journal(%L, %L, %L, ''Fake'', ''manual'', null, %L, null, ''late'')',
      r_school, r_owner, p.end_date - 3, v_lines)) = 'P0001');
  perform pg_temp.ok('direct insert into the closed year refused (trigger)',
    pg_temp.state_of(format('insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type)
      values (%L, %L, %L, ''x'', ''test'')', r_school, p.end_date - 3, v_prev)) = 'P0001');
  perform pg_temp.ok('a line cannot be added to a closed-year entry',
    pg_temp.state_of(format('insert into public.journal_lines (school_id, entry_id, entry_date, account_id, debit_paisa)
      values (%L, %L, %L, %L, 1)', r_school, v_old, p.end_date - 5, v_a1)) = 'P0001');
  perform pg_temp.ok('reversal of a closed-year entry refused (function and in place)',
    pg_temp.state_of(format('select public.reverse_entry(%L, %L, ''Wrong account'')', r_owner, v_old)) = 'P0001'
    and pg_temp.state_of(format('update public.journal_entries set status = ''reversed'', reversed_by = %L where id = %L',
      v_old, v_old)) = 'P0001');
  perform pg_temp.ok('an entry dated today cannot claim the closed year; in its own open year it is fine',
    pg_temp.state_of(format('insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type)
      values (%L, %L, %L, ''x'', ''test'')', r_school, public.kathmandu_today(), v_prev)) = 'P0001'
    and pg_temp.state_of(format('insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type)
      values (%L, %L, %L, ''x'', ''test'')', r_school, p.end_date - 5, v_cur)) = '23514'
    and pg_temp.state_of(format('insert into public.journal_entries (school_id, entry_date, fiscal_year_id, narration, source_type)
      values (%L, %L, %L, ''x'', ''test'')', r_school, public.kathmandu_today(), v_cur)) = 'none');

  -- 4. Correction in the open year: Owner only, reason, linked, balanced, once.
  perform pg_temp.ok('manager and accountant cannot correct a closed-year entry',
    pg_temp.state_of(format('select public.correct_closed_entry(%L, %L, ''Wrong account'', null, ''key-m-0001'')', r_manager, v_old)) = '42501'
    and pg_temp.state_of(format('select public.correct_closed_entry(%L, %L, ''Wrong account'', null, ''key-a-0001'')', r_acct, v_old)) = '42501');
  perform pg_temp.ok('accountant ledger adjustment of a closed-year entry refused (trigger)',
    pg_temp.state_of(format('select public.post_ledger_adjustment(%L, %L, %L, %L, 100, null, ''Small fix'', ''key-a-0002'')',
      r_acct, v_old, v_a2, v_a1)) = '42501');
  perform pg_temp.ok('reason required', pg_temp.state_of(format(
    'select public.correct_closed_entry(%L, %L, '''', null, ''key-o-0000'')', r_owner, v_old)) = '22023');
  v_j := public.correct_closed_entry(r_owner, v_old, 'Wrong account in the old year', null, 'key-o-0001', '198.51.100.97');
  perform pg_temp.ok('correction posted today in the open year, linked, opposite lines',
    (select fiscal_year_id = v_cur and adjustment_of = v_old and entry_date = public.kathmandu_today()
     from public.journal_entries where id = (v_j ->> 'journal_entry_id')::uuid)
    and (select credit_paisa from public.journal_lines where entry_id = (v_j ->> 'journal_entry_id')::uuid and account_id = v_a1) = 7000
    and exists (select 1 from public.entry_adjustments where original_entry_id = v_old and kind = 'closed_year_reversal'), v_j::text);
  perform pg_temp.ok('the original stays posted and unchanged',
    (select status from public.journal_entries where id = v_old) = 'posted');
  perform pg_temp.ok('audited with the reason',
    exists (select 1 from public.audit_logs where action = 'correct_closed' and record_id = v_old::text
            and after ->> 'reason' = 'Wrong account in the old year' and ip = '198.51.100.97'));
  perform pg_temp.ok('same key repeats safely; a second correction refused',
    (public.correct_closed_entry(r_owner, v_old, 'Wrong account in the old year', null, 'key-o-0001') ->> 'repeated')::boolean
    and pg_temp.state_of(format('select public.correct_closed_entry(%L, %L, ''Again'', null, ''key-o-0002'')', r_owner, v_old)) = '23514');
  perform pg_temp.ok('the correction cannot be dated in the closed year',
    pg_temp.state_of(format('select public.post_ledger_adjustment(%L, %L, %L, %L, 100, %L, ''Fix'', ''key-o-0003'')',
      r_owner, v_old, v_a2, v_a1, p.end_date - 1)) = 'P0001');
  perform pg_temp.ok('owner ledger adjustment of the closed-year entry in the open year works',
    pg_temp.state_of(format('select public.post_ledger_adjustment(%L, %L, %L, %L, 100, null, ''Fix'', ''key-o-0004'')',
      r_owner, v_old, v_a2, v_a1)) = 'none');
  perform pg_temp.ok('trial balance still balances',
    (select sum(debit_paisa) = sum(credit_paisa) from public.journal_lines where school_id = r_school));
  perform pg_temp.ok('other school: not found',
    pg_temp.state_of(format('select public.correct_closed_entry(%L, %L, ''Wrong'', null, ''key-s-0001'')', s_owner, v_old)) = 'P0002');

  -- 5. Number series: a restart change on a series used this year waits for the next year;
  --    switching to continuous never reuses a number.
  insert into public.number_series (school_id, document_type, kind, prefix, body_length, start_no, restart_each_year)
  values (r_school, 'journal_receipt', 'auto', 'JX-', 4, 1, true) returning id into v_series;
  v_no := public.next_document_no(r_school, 'journal_receipt', public.kathmandu_today());
  perform pg_temp.ok('first number of the year', v_no = 'JX-0001', v_no);
  update public.number_series set restart_each_year = false where id = v_series;
  perform pg_temp.ok('change waits for the next fiscal year',
    (select restart_each_year and restart_each_year_next = false from public.number_series where id = v_series));
  v_no := public.next_document_no(r_school, 'journal_receipt', public.kathmandu_today());
  perform pg_temp.ok('numbering goes on in the year (no reuse, no skip)', v_no = 'JX-0002', v_no);
  update public.number_series set restart_each_year = true, restart_each_year_next = null where id = v_series;
  delete from public.number_series_counters where series_id = v_series;
  insert into public.number_series_counters (school_id, series_id, fiscal_year_id, last_no) values (r_school, v_series, v_prev, 40);
  update public.number_series set restart_each_year = false where id = v_series;
  perform pg_temp.ok('a series not used this year changes at once',
    (select not restart_each_year and restart_each_year_next is null from public.number_series where id = v_series));
  v_no := public.next_document_no(r_school, 'journal_receipt', public.kathmandu_today());
  perform pg_temp.ok('continuous counter starts after the highest number used (41)', v_no = 'JX-0041', v_no);

  -- 6. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('correction closed to app users; reminder not for anon',
    pg_temp.error_as('authenticated', format('select public.correct_closed_entry(%L, %L, ''x y z'', null, ''key-g-0001'')', r_owner, v_old)) = '42501'
    and pg_temp.error_as('anon', 'select public.year_end_reminder()') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.9c closed-year checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
