-- T7.3 Opening balances and cut-over (D-141, owner's choices 2026-11-28). The fiscal and
-- academic year run Baisakh 1 to Chaitra end (PRD FR-1), so the target go-live is Baisakh 1,
-- 2084 with openings as of Chaitra end, 2083 (date not final). Openings themselves are
-- posted with the existing openings import (T1.11, D-090); this adds the cut-over control:
-- - cutover_settings: cut-off date and go-live date (Owner, Accountant).
-- - cutover_control_totals: the old system's figures the accountant reconciles against:
--   student_receivable, cash, bank:<bank account id>, supplier_payable, employee_advances,
--   inventory (rupees as paisa, as of the cut-off), and series:<document type> (the last
--   number the old software used for that series).
-- - cutover_readiness(): every go-live check with ok / warn / fail and the figures.
-- Writes: service role, Owner or Accountant checked inside. Reads: authenticated, same roles.

create table public.cutover_settings (
  school_id uuid primary key references public.schools (id),
  cutoff_date date not null,
  go_live_date date not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint cutover_settings_dates check (go_live_date > cutoff_date)
);
create index cutover_settings_updated_by_idx on public.cutover_settings (updated_by);

create table public.cutover_control_totals (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  key text not null check (key ~ '^(student_receivable|cash|supplier_payable|employee_advances|inventory|bank:[0-9a-f-]{36}|series:[a-z_]{1,40})$'),
  amount bigint not null check (amount between -100000000000 and 999999999999),
  note text check (note is null or length(note) <= 200),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index cutover_control_totals_key on public.cutover_control_totals (school_id, key);
create index cutover_control_totals_updated_by_idx on public.cutover_control_totals (updated_by);

alter table public.cutover_settings enable row level security;
alter table public.cutover_control_totals enable row level security;
revoke all on public.cutover_settings, public.cutover_control_totals from public, anon, authenticated;
grant select on public.cutover_settings, public.cutover_control_totals to authenticated;
grant select, insert, update, delete on public.cutover_settings, public.cutover_control_totals to service_role;
create policy cutover_settings_select on public.cutover_settings for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_owner_or_accountant()));
create policy cutover_control_totals_select on public.cutover_control_totals for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_owner_or_accountant()));

-- ---------------------------------------------------------------------------
-- Writes (Owner, Accountant), audited
-- ---------------------------------------------------------------------------
create or replace function public.cutover_save(p_actor uuid, p_cutoff date, p_go_live date, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_before public.cutover_settings;
begin
  if p_cutoff is null or p_go_live is null or p_go_live <= p_cutoff then
    raise exception 'the go-live date is after the cut-off date' using errcode = '22023';
  end if;
  select * into v_before from public.cutover_settings where school_id = v_school;
  insert into public.cutover_settings as c (school_id, cutoff_date, go_live_date, updated_by, updated_at)
  values (v_school, p_cutoff, p_go_live, p_actor, now())
  on conflict (school_id) do update set cutoff_date = excluded.cutoff_date, go_live_date = excluded.go_live_date,
    updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'cutover_settings', v_school::text,
          case when v_before.school_id is null then null
               else jsonb_build_object('cutoff_date', v_before.cutoff_date, 'go_live_date', v_before.go_live_date) end,
          jsonb_build_object('cutoff_date', p_cutoff, 'go_live_date', p_go_live), p_ip);
end;
$$;

-- p_amount null removes the figure. Money keys are paisa; series keys are the old last number.
create or replace function public.cutover_control_set(
  p_actor uuid, p_key text, p_amount bigint, p_note text default null, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_before bigint;
begin
  if p_key is null or p_key !~ '^(student_receivable|cash|supplier_payable|employee_advances|inventory|bank:[0-9a-f-]{36}|series:[a-z_]{1,40})$' then
    raise exception 'unknown control figure %', p_key using errcode = '22023';
  end if;
  if p_key like 'bank:%' and not exists (select 1 from public.bank_accounts
       where school_id = v_school and id = substring(p_key from 6)::uuid) then
    raise exception 'bank account not found' using errcode = 'P0002';
  end if;
  if p_key like 'series:%' and (p_amount is not null and p_amount < 0) then
    raise exception 'the last number used is zero or more' using errcode = '22023';
  end if;
  if length(coalesce(p_note, '')) > 200 then
    raise exception 'the note is at most 200 characters' using errcode = '22023';
  end if;
  select amount into v_before from public.cutover_control_totals where school_id = v_school and key = p_key;
  if p_amount is null then
    delete from public.cutover_control_totals where school_id = v_school and key = p_key;
  else
    insert into public.cutover_control_totals as c (school_id, key, amount, note, updated_by, updated_at)
    values (v_school, p_key, p_amount, nullif(btrim(coalesce(p_note, '')), ''), p_actor, now())
    on conflict (school_id, key) do update set amount = excluded.amount, note = excluded.note,
      updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_amount is null then 'delete' else 'update' end, 'cutover_control_totals', p_key,
          case when v_before is null then null else jsonb_build_object('amount', v_before) end,
          case when p_amount is null then null else jsonb_build_object('amount', p_amount) end, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Readiness (Owner, Accountant)
-- ---------------------------------------------------------------------------
create or replace function public.cutover_check(p_key text, p_label text, p_status text, p_detail text,
  p_expected bigint default null, p_actual bigint default null)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select jsonb_build_object('key', p_key, 'label', p_label, 'status', p_status, 'detail', p_detail,
    'expected', p_expected, 'actual', p_actual);
$$;

create or replace function public.cutover_readiness()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_set public.cutover_settings;
  v_checks jsonb := '[]'::jsonb;
  v_cut date;
  v_live date;
  v_n bigint;
  v_m bigint;
  v_row record;
  v_expected bigint;
  v_actual bigint;
  v_rec jsonb;
begin
  if v_school is null or not public.is_owner_or_accountant() then
    raise exception 'only the Owner or the Accountant runs the cut-over' using errcode = '42501';
  end if;
  select * into v_set from public.cutover_settings where school_id = v_school;
  if v_set.school_id is null then
    return jsonb_build_object('configured', false, 'ok', false, 'checks', jsonb_build_array(
      public.cutover_check('dates', 'Cut-off and go-live dates', 'fail', 'Enter the cut-off date and the go-live date.')));
  end if;
  v_cut := v_set.cutoff_date;
  v_live := v_set.go_live_date;

  -- 1. Calendar and years.
  if not exists (select 1 from public.bs_years where v_live between start_date and end_date and month_days is not null) then
    v_checks := v_checks || public.cutover_check('calendar', 'BS calendar covers the go-live year', 'fail',
      'The BS calendar in SchoolFlow ends at ' || (select max(bs_year) from public.bs_years where month_days is not null)
      || ' Chaitra. Add the go-live year''s month lengths from the official calendar before go-live.');
  else
    v_checks := v_checks || public.cutover_check('calendar', 'BS calendar covers the go-live year', 'ok',
      'The go-live year is in the calendar.');
  end if;
  if exists (select 1 from public.bs_years where start_date = v_live) and v_cut = v_live - 1 then
    v_checks := v_checks || public.cutover_check('dates', 'Cut-off and go-live dates', 'ok',
      'Go-live on Baisakh 1 (a new fiscal and academic year); openings as of the day before.');
  elsif v_cut = v_live - 1 then
    v_checks := v_checks || public.cutover_check('dates', 'Cut-off and go-live dates', 'warn',
      'Go-live is not Baisakh 1: a mid-year start needs the marks of terminals already held (T3.4b) and the dues already billed this year.');
  else
    v_checks := v_checks || public.cutover_check('dates', 'Cut-off and go-live dates', 'fail',
      'The cut-off date must be the day before go-live.');
  end if;

  -- 2. Openings: posted, all as of the cut-off, nothing else dated between.
  select count(*) filter (where as_of = v_cut), count(*) filter (where as_of <> v_cut) into v_n, v_m
  from public.opening_balances where school_id = v_school and status = 'posted';
  v_checks := v_checks || public.cutover_check('openings', 'Opening balances posted as of the cut-off',
    case when v_m > 0 then 'fail' when v_n = 0 then 'warn' else 'ok' end,
    case when v_m > 0 then v_m || ' opening(s) carry another date than the cut-off; reverse and import them again.'
         when v_n = 0 then 'No opening balance yet: import the old system''s balances (Setup > Opening Balances).'
         else v_n || ' opening balance(s) as of the cut-off.' end, null, v_n);
  select count(*) into v_n from public.journal_entries e
  where e.school_id = v_school and e.entry_date > v_cut and e.entry_date < v_live and e.status = 'posted';
  v_checks := v_checks || public.cutover_check('between', 'No entries between the cut-off and go-live',
    case when v_n > 0 then 'fail' else 'ok' end,
    case when v_n > 0 then v_n || ' entr(ies) dated after the cut-off and before go-live.' else 'None.' end, 0, v_n);

  -- 3. Trial balance at the cut-off.
  select coalesce(sum(debit_paisa), 0), coalesce(sum(credit_paisa), 0) into v_n, v_m
  from public.journal_lines where school_id = v_school and entry_date <= v_cut;
  v_checks := v_checks || public.cutover_check('trial_balance', 'Trial balance at the cut-off', case when v_n = v_m then 'ok' else 'fail' end,
    case when v_n = v_m then 'Debits equal credits.' else 'Debits and credits differ.' end, v_n, v_m);

  -- 4. Control totals of the old system against the ledger at the cut-off.
  for v_row in
    select k.key, k.label, k.sign, a.id as account_id
    from (values ('student_receivable', 'Student dues (Student Receivable)', 1),
                 ('cash', 'Cash in hand', 1),
                 ('supplier_payable', 'Owed to suppliers (Supplier Payable)', -1),
                 ('employee_advances', 'Employee advances', 1),
                 ('inventory', 'Stock value (Inventory)', 1)) as k(key, label, sign)
    left join public.accounts a on a.school_id = v_school and a.system_key = k.key
    union all
    select 'bank:' || b.id, 'Bank: ' || b.name, 1, b.ledger_account_id
    from public.bank_accounts b where b.school_id = v_school and b.is_active
  loop
    v_actual := v_row.sign * coalesce(public.account_balance_on(v_row.account_id, v_cut), 0);
    select amount into v_expected from public.cutover_control_totals where school_id = v_school and key = v_row.key;
    if v_expected is null then
      v_checks := v_checks || public.cutover_check(v_row.key, v_row.label,
        case when v_actual = 0 then 'ok' else 'warn' end,
        case when v_actual = 0 then 'Nothing here, and no old-system figure entered.'
             else 'Enter the old system''s figure to reconcile.' end, null, v_actual);
    else
      v_checks := v_checks || public.cutover_check(v_row.key, v_row.label,
        case when v_actual = v_expected then 'ok' else 'fail' end,
        case when v_actual = v_expected then 'Matches the old system.'
             else 'Differs from the old system by ' || (v_actual - v_expected) || ' paisa.' end, v_expected, v_actual);
    end if;
  end loop;

  -- 5. Number series continue after the old software's last number.
  for v_row in
    select s.document_type, max(greatest(s.start_no, public.series_last_used(s.id) + 1)) as next_no
    from public.number_series s
    where s.school_id = v_school and s.is_active
      and (s.valid_to is null or s.valid_to >= v_live) and (s.valid_from is null or s.valid_from <= v_live)
    group by s.document_type
    order by s.document_type
  loop
    select amount into v_expected from public.cutover_control_totals where school_id = v_school and key = 'series:' || v_row.document_type;
    v_checks := v_checks || public.cutover_check('series:' || v_row.document_type, 'Number series: ' || replace(v_row.document_type, '_', ' '),
      case when v_expected is null then 'warn' when v_row.next_no > v_expected then 'ok' else 'fail' end,
      case when v_expected is null then 'Enter the last number the old software used (0 if none).'
           when v_row.next_no > v_expected then 'The next number (' || v_row.next_no || ') comes after the old last number.'
           else 'The next number (' || v_row.next_no || ') would repeat an old number; raise the series start.' end,
      v_expected, v_row.next_no);
  end loop;

  -- 6. No demo data, two Owners, the books reconcile.
  select count(*) into v_n from public.profiles p where p.school_id = v_school
    and (p.email ilike '%@demo.school' or p.username in ('owner', 'manager', 'accountant', 'teacher'));
  v_checks := v_checks || public.cutover_check('demo_users', 'No demo logins', case when v_n > 0 then 'fail' else 'ok' end,
    case when v_n > 0 then v_n || ' demo login(s) found; remove them before go-live.' else 'None.' end, 0, v_n);
  v_checks := v_checks || public.cutover_check('demo_school', 'Not the demo school',
    case when v_school = 'd0000000-0000-4000-8000-000000000001'::uuid then 'fail' else 'ok' end,
    case when v_school = 'd0000000-0000-4000-8000-000000000001'::uuid then 'This is the fake demo school of the seed.' else 'Real school record.' end);
  select count(*) into v_n from public.user_roles r join public.profiles p on p.user_id = r.user_id and p.school_id = r.school_id
  where r.school_id = v_school and r.role = 'owner' and p.status = 'active';
  v_checks := v_checks || public.cutover_check('owners', 'At least two active Owners', case when v_n >= 2 then 'ok' else 'warn' end,
    case when v_n >= 2 then v_n || ' active Owners.' else 'Only ' || v_n || ' active Owner; add a second Owner (SECURITY §2).' end, 2, v_n);
  v_rec := public.reconciliation(v_cut);
  v_checks := v_checks || public.cutover_check('reconciliation', 'Reconciliation checks at the cut-off',
    case when (v_rec ->> 'ok')::boolean then 'ok' else 'fail' end,
    case when (v_rec ->> 'ok')::boolean then 'Every ledger account agrees with its documents.'
         else 'A ledger account does not agree with its documents; open Reports > Reconciliation checks.' end);

  return jsonb_build_object('configured', true, 'cutoff_date', v_cut, 'go_live_date', v_live,
    'ok', not exists (select 1 from jsonb_array_elements(v_checks) c where c ->> 'status' = 'fail'),
    'counts', jsonb_build_object(
      'ok', (select count(*) from jsonb_array_elements(v_checks) c where c ->> 'status' = 'ok'),
      'warn', (select count(*) from jsonb_array_elements(v_checks) c where c ->> 'status' = 'warn'),
      'fail', (select count(*) from jsonb_array_elements(v_checks) c where c ->> 'status' = 'fail')),
    'checks', v_checks);
end;
$$;

revoke execute on function public.cutover_save(uuid, date, date, text) from public, anon, authenticated;
revoke execute on function public.cutover_control_set(uuid, text, bigint, text, text) from public, anon, authenticated;
revoke execute on function public.cutover_check(text, text, text, text, bigint, bigint) from public, anon, authenticated;
revoke execute on function public.cutover_readiness() from public, anon;
grant execute on function public.cutover_save(uuid, date, date, text) to service_role;
grant execute on function public.cutover_control_set(uuid, text, bigint, text, text) to service_role;
grant execute on function public.cutover_readiness() to authenticated;
