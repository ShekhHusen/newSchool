-- BS calendar to 2090 (D-150, owner's approval 2026-11-28).
-- - bs_years gets 2084-2090 from src/lib/bs-calendar.json (the one data file; a Vitest keeps
--   every migration equal to it). 2000-2083 are not touched.
-- - 2084-2090 are provisional: no official calendar is published yet (Nepal Panchang
--   Nirnayak Samiti); three libraries agree (nepali-date-converter, @sbmdkl/nepali-date-converter,
--   bikram-sambat; 2084-2089 also on englishtonepali.com). Two other libraries disagree and
--   repeat earlier years; they were not used.
-- - A school's Owner confirms a provisional year against the official calendar (audited, with
--   the 12 month lengths as confirmed). The confirmation counts only while the stored month
--   lengths are still the confirmed ones; for that school the year is then no longer provisional.
-- - Cut-over readiness: a provisional go-live year is a Problem until confirmed.
-- Writes: service role with the actor checked inside; reads: authenticated, checked inside;
-- RLS on the new table; school_id; audited (D-072).

-- ===========================================================================
-- Calendar rows 2084-2090 (provisional)
-- ===========================================================================
alter table public.bs_years add column provisional boolean not null default false;

insert into public.bs_years (bs_year, start_date, end_date, month_days) values
  (2084, '2027-04-14', '2028-04-12', '{31,31,32,31,31,30,30,30,29,30,30,30}'),
  (2085, '2028-04-13', '2029-04-13', '{31,32,31,32,30,31,30,30,29,30,30,30}'),
  (2086, '2029-04-14', '2030-04-13', '{30,32,31,32,31,30,30,30,29,30,30,30}'),
  (2087, '2030-04-14', '2031-04-14', '{31,31,32,31,31,31,30,30,29,30,30,30}'),
  (2088, '2031-04-15', '2032-04-13', '{30,31,32,32,30,31,30,30,29,30,30,30}'),
  (2089, '2032-04-14', '2033-04-13', '{30,32,31,32,31,30,30,30,29,30,30,30}'),
  (2090, '2033-04-14', '2034-04-13', '{30,32,31,32,31,30,30,30,29,30,30,30}');

update public.bs_years set provisional = true where bs_year between 2084 and 2090;

-- ===========================================================================
-- The Owner's confirmation of a provisional year (per school)
-- ===========================================================================
create table public.bs_year_confirmations (
  school_id uuid not null references public.schools (id),
  bs_year integer not null references public.bs_years (bs_year),
  month_days smallint[] not null check (array_length(month_days, 1) = 12),
  confirmed_by uuid references auth.users (id),
  confirmed_by_name text,
  confirmed_at timestamptz not null default now(),
  primary key (school_id, bs_year)
);
create index bs_year_confirmations_confirmed_by_idx on public.bs_year_confirmations (confirmed_by);
create index bs_year_confirmations_year_idx on public.bs_year_confirmations (bs_year);

alter table public.bs_year_confirmations enable row level security;
revoke all on public.bs_year_confirmations from public, anon, authenticated;
grant select, insert, update on public.bs_year_confirmations to service_role;
-- No direct reads: calendar_status() and cutover_readiness() read it for the school.

-- Is this year still provisional for this school? True for a provisional year with no
-- confirmation, or a confirmation of other month lengths than the stored ones.
create or replace function public.bs_year_is_provisional(p_school uuid, p_year integer)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select b.provisional and not exists (
      select 1 from public.bs_year_confirmations c
      where c.school_id = p_school and c.bs_year = b.bs_year and c.month_days = b.month_days)
    from public.bs_years b where b.bs_year = p_year), false);
$$;

-- The Owner confirms a provisional year: "I checked BS <year> month lengths against the
-- official calendar". Saves who, when and the 12 lengths; audited with the same snapshot.
create or replace function public.bs_year_confirm(p_actor uuid, p_year integer, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_year public.bs_years;
  v_name text := (select full_name from public.profiles where user_id = p_actor);
  v_at timestamptz := now();
begin
  select * into v_year from public.bs_years where bs_year = p_year;
  if v_year.bs_year is null or v_year.month_days is null then
    raise exception 'BS % is not in the calendar', p_year using errcode = 'P0002';
  end if;
  if not v_year.provisional then
    raise exception 'BS % is not provisional; it needs no confirmation', p_year using errcode = '22023';
  end if;
  if not public.bs_year_is_provisional(v_school, p_year) then
    return jsonb_build_object('bs_year', p_year, 'changed', false);
  end if;
  insert into public.bs_year_confirmations as c (school_id, bs_year, month_days, confirmed_by, confirmed_by_name, confirmed_at)
  values (v_school, p_year, v_year.month_days, p_actor, v_name, v_at)
  on conflict (school_id, bs_year) do update set month_days = excluded.month_days, confirmed_by = excluded.confirmed_by,
    confirmed_by_name = excluded.confirmed_by_name, confirmed_at = excluded.confirmed_at;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'confirm', 'bs_year_confirmations', p_year::text,
          jsonb_build_object('bs_year', p_year, 'month_days', to_jsonb(v_year.month_days),
            'statement', 'I checked BS ' || p_year || ' month lengths against the official calendar',
            'confirmed_by_name', v_name, 'confirmed_at', v_at), p_ip);
  return jsonb_build_object('bs_year', p_year, 'changed', true, 'month_days', to_jsonb(v_year.month_days),
    'confirmed_by_name', v_name, 'confirmed_at', v_at);
end;
$$;

-- For the signed-in user's school: the provisional years still to confirm, the confirmed
-- ones (who, when) and each provisional year's month lengths (for the confirm popup).
create or replace function public.calendar_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'provisional_years', coalesce((select jsonb_agg(b.bs_year order by b.bs_year) from public.bs_years b
                                   where b.provisional and public.bs_year_is_provisional(v_school, b.bs_year)), '[]'::jsonb),
    'years', coalesce((select jsonb_agg(jsonb_build_object('bs_year', b.bs_year, 'start_date', b.start_date,
        'month_days', to_jsonb(b.month_days), 'provisional', public.bs_year_is_provisional(v_school, b.bs_year),
        'confirmed_by_name', c.confirmed_by_name, 'confirmed_at', c.confirmed_at) order by b.bs_year)
      from public.bs_years b
      left join public.bs_year_confirmations c on c.school_id = v_school and c.bs_year = b.bs_year and c.month_days = b.month_days
      where b.provisional), '[]'::jsonb));
end;
$$;

-- ===========================================================================
-- Cut-over readiness (same as D-149 except the calendar check)
-- ===========================================================================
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

  -- 1. Calendar and years. D-150: a provisional year (no official calendar yet) is a Problem
  -- until this school's Owner confirms its month lengths against the official calendar.
  if not exists (select 1 from public.bs_years where v_live between start_date and end_date and month_days is not null) then
    v_checks := v_checks || public.cutover_check('calendar', 'BS calendar covers the go-live year', 'fail',
      'The BS calendar in SchoolFlow ends at ' || (select max(bs_year) from public.bs_years where month_days is not null)
      || ' Chaitra. Add the go-live year''s month lengths from the official calendar before go-live.');
  elsif public.bs_year_is_provisional(v_school, (select bs_year from public.bs_years where v_live between start_date and end_date)) then
    v_checks := v_checks || public.cutover_check('calendar', 'BS calendar covers the go-live year', 'fail',
      'BS ' || (select bs_year from public.bs_years where v_live between start_date and end_date)
      || ' is provisional (no official calendar published yet). The Owner checks its 12 month lengths against the official calendar and confirms them on this page.');
  else
    v_checks := v_checks || public.cutover_check('calendar', 'BS calendar covers the go-live year', 'ok',
      coalesce((select 'Confirmed against the official calendar by ' || coalesce(c.confirmed_by_name, 'the Owner') || ' on '
                       || to_char(c.confirmed_at at time zone 'Asia/Kathmandu', 'YYYY-MM-DD') || '.'
                from public.bs_years b join public.bs_year_confirmations c on c.bs_year = b.bs_year and c.school_id = v_school
                where v_live between b.start_date and b.end_date and b.provisional),
               'The go-live year is in the calendar.'));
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
  -- D-149 (B2): only real demo signals: an @demo.school email (on the profile or the login)
  -- or a login of the seeded demo school. A plain username such as "owner" is not demo.
  select count(*) into v_n from public.profiles p
  left join auth.users u on u.id = p.user_id
  where p.school_id = v_school
    and (p.email ilike '%@demo.school' or u.email ilike '%@demo.school'
         or p.school_id = 'd0000000-0000-4000-8000-000000000001'::uuid);
  v_checks := v_checks || public.cutover_check('demo_users', 'No demo logins', case when v_n > 0 then 'fail' else 'ok' end,
    case when v_n > 0 then v_n || ' demo login(s) found; remove them before go-live.' else 'None.' end, 0, v_n);
  v_checks := v_checks || public.cutover_check('demo_school', 'Not the demo school',
    case when v_school = 'd0000000-0000-4000-8000-000000000001'::uuid then 'fail' else 'ok' end,
    case when v_school = 'd0000000-0000-4000-8000-000000000001'::uuid then 'This is the fake demo school of the seed.' else 'Real school record.' end);
  select count(*) into v_n from public.user_roles r join public.profiles p on p.user_id = r.user_id and p.school_id = r.school_id
  where r.school_id = v_school and r.role = 'owner' and p.status = 'active';
  v_checks := v_checks || public.cutover_check('owners', 'At least two active Owners', case when v_n >= 2 then 'ok' else 'fail' end,
    case when v_n >= 2 then v_n || ' active Owners.' else 'Only ' || v_n || ' active Owner; add a second Owner before go-live (SECURITY §2).' end, 2, v_n);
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

-- ===========================================================================
-- Grants (D-072): revoke first.
-- ===========================================================================
revoke execute on function public.bs_year_is_provisional(uuid, integer) from public, anon, authenticated;
revoke execute on function public.bs_year_confirm(uuid, integer, text) from public, anon, authenticated;
revoke execute on function public.calendar_status() from public, anon;
revoke execute on function public.cutover_readiness() from public, anon;
grant execute on function public.bs_year_confirm(uuid, integer, text) to service_role;
grant execute on function public.calendar_status() to authenticated;
grant execute on function public.cutover_readiness() to authenticated;
