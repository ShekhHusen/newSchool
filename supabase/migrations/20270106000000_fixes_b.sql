-- Fixes B (D-149, owner's Later-fix list 2026-11-28). Small fixes, no new feature.
-- B2 Cut-over: the demo-login check counts only real demo signals (an @demo.school email on
--    the profile or the login, or the seeded demo school), never a username such as "owner";
--    "at least two active Owners" is now a Problem (blocks go-live), not a warning.
-- B2 Parallel run: each day also shows the receipts of that day that were reversed (count
--    and total, not counted in the compared figures); the Owner marks a day Reviewed
--    (Owner only, audited); the list shows which days and how many are reviewed.
-- B3 Day Book: a founder's name is shown to the Owner and the Accountant only; the Manager
--    sees "Founder transaction".
-- Writes: service role with the actor checked inside; reads: authenticated, checked inside;
-- RLS on the new table; school_id; every change audited (D-072).

-- ===========================================================================
-- B2. Cut-over readiness (same as T7.3 except the demo and Owner checks)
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
-- B2. Parallel run: reviewed days (Owner) and reversed receipts (info)
-- ===========================================================================
create table public.parallel_run_reviews (
  school_id uuid not null references public.schools (id),
  day date not null,
  reviewed_by uuid references auth.users (id),
  reviewed_at timestamptz not null default now(),
  primary key (school_id, day)
);
create index parallel_run_reviews_reviewed_by_idx on public.parallel_run_reviews (reviewed_by);

alter table public.parallel_run_reviews enable row level security;
revoke all on public.parallel_run_reviews from public, anon, authenticated;
grant select, insert, delete on public.parallel_run_reviews to service_role;
-- No direct reads: parallel_run_day() / parallel_run_days() check the role inside.

-- The Owner marks a day reviewed (p_reviewed true) or takes the mark back (false). Audited.
create or replace function public.parallel_run_review(p_actor uuid, p_day date, p_reviewed boolean, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_was boolean;
begin
  if p_day is null or p_day > public.kathmandu_today() then
    raise exception 'choose a day that is not in the future' using errcode = '22023';
  end if;
  if p_reviewed is null then
    raise exception 'say reviewed or not' using errcode = '22023';
  end if;
  v_was := exists (select 1 from public.parallel_run_reviews where school_id = v_school and day = p_day);
  if p_reviewed and not v_was then
    insert into public.parallel_run_reviews (school_id, day, reviewed_by) values (v_school, p_day, p_actor);
  elsif not p_reviewed and v_was then
    delete from public.parallel_run_reviews where school_id = v_school and day = p_day;
  end if;
  if p_reviewed is distinct from v_was then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_reviewed then 'review' else 'unreview' end, 'parallel_run_reviews',
            p_day::text, jsonb_build_object('reviewed', v_was), jsonb_build_object('reviewed', p_reviewed), p_ip);
  end if;
  return jsonb_build_object('day', p_day, 'reviewed', p_reviewed, 'changed', p_reviewed is distinct from v_was);
end;
$$;

-- One day (T7.6) plus: reversed receipts of the day (info, not in the compared figures) and
-- the Owner's review mark.
create or replace function public.parallel_run_day(p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_rows jsonb;
begin
  if v_school is null or not public.is_office() then
    raise exception 'only the Owner, Manager or Accountant sees the parallel run' using errcode = '42501';
  end if;
  if p_day is null then
    raise exception 'choose a day' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'key', a.key, 'label', a.label, 'kind', a.kind,
      'old', f.amount, 'new', a.amount,
      'difference', case when f.amount is null then null else a.amount - f.amount end,
      'note', f.note,
      'status', case when f.amount is null and a.key = 'student_receivable' then 'optional'
                     when f.amount is null then 'missing'
                     when f.amount = a.amount then 'match' else 'differs' end)
    order by a.sort, a.label), '[]'::jsonb)
  into v_rows
  from public.parallel_run_actuals(v_school, p_day) a
  left join public.parallel_run_figures f on f.school_id = v_school and f.day = p_day and f.key = a.key;

  return jsonb_build_object(
    'day', p_day,
    'rows', v_rows,
    'differs', (select count(*) from jsonb_array_elements(v_rows) r where r ->> 'status' = 'differs'),
    'missing', (select count(*) from jsonb_array_elements(v_rows) r where r ->> 'status' = 'missing'),
    'status', case
      when exists (select 1 from jsonb_array_elements(v_rows) r where r ->> 'status' = 'differs') then 'differs'
      when not exists (select 1 from public.parallel_run_figures f where f.school_id = v_school and f.day = p_day) then 'not_entered'
      when exists (select 1 from jsonb_array_elements(v_rows) r where r ->> 'status' = 'missing') then 'incomplete'
      else 'match' end,
    -- D-149: receipts dated this day and reversed since; not counted in the figures above.
    'reversed', jsonb_build_object(
      'student_count', (select count(*) from public.payments p where p.school_id = v_school and p.paid_on = p_day
                        and p.status = 'reversed' and p.receipt_no not like 'OPENING-%'),
      'student_total', (select coalesce(sum(p.amount_paisa), 0) from public.payments p where p.school_id = v_school
                        and p.paid_on = p_day and p.status = 'reversed' and p.receipt_no not like 'OPENING-%'),
      'journal_count', (select count(*) from public.journal_receipts r where r.school_id = v_school and r.received_on = p_day
                        and r.status = 'reversed'),
      'journal_total', (select coalesce(sum(r.amount_paisa), 0) from public.journal_receipts r where r.school_id = v_school
                        and r.received_on = p_day and r.status = 'reversed')),
    'reviewed', (select jsonb_build_object('by', pr.full_name, 'at', v.reviewed_at)
                 from public.parallel_run_reviews v left join public.profiles pr on pr.user_id = v.reviewed_by
                 where v.school_id = v_school and v.day = p_day));
end;
$$;

-- The days of a range (T7.6) plus each day's review mark and the reviewed count.
create or replace function public.parallel_run_days(
  p_from date, p_to date, p_limit integer default 31, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_days jsonb := '[]'::jsonb;
  v_day date;
  v_one jsonb;
  v_total integer;
  v_counts jsonb := jsonb_build_object('match', 0, 'differs', 0, 'incomplete', 0, 'not_entered', 0);
begin
  if v_school is null or not public.is_office() then
    raise exception 'only the Owner, Manager or Accountant sees the parallel run' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 92 then
    raise exception 'choose a range of at most 93 days' using errcode = '22023';
  end if;
  v_total := p_to - p_from + 1;
  -- Every day of the range counts (at most 93 days, so this stays small).
  for v_day in select d::date from generate_series(p_to, p_from, interval '-1 day') d loop
    v_one := public.parallel_run_day(v_day);
    v_counts := jsonb_set(v_counts, array[v_one ->> 'status'], to_jsonb((v_counts ->> (v_one ->> 'status'))::int + 1));
    if (p_to - v_day) >= greatest(p_offset, 0) and (p_to - v_day) < greatest(p_offset, 0) + least(greatest(p_limit, 1), 100) then
      v_days := v_days || jsonb_build_object('day', v_day, 'status', v_one ->> 'status',
        'differs', v_one -> 'differs', 'missing', v_one -> 'missing', 'reviewed', v_one -> 'reviewed' <> 'null'::jsonb);
    end if;
  end loop;
  return jsonb_build_object('total', v_total,
    'counts', v_counts || jsonb_build_object('reviewed',
      (select count(*) from public.parallel_run_reviews v where v.school_id = v_school and v.day between p_from and p_to)),
    'rows', v_days);
end;
$$;

-- ===========================================================================
-- B3. Day Book: founder names for the Owner and the Accountant only
-- ===========================================================================
-- Same as T4.1 (D-121); the Manager (and any office user who is neither Owner nor
-- Accountant) sees "Founder transaction" instead of the founder's name.
create or replace function public.day_book(p_date date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with base as (select public.day_book_t2(p_date) as b),
  fe as (
    select f.entry_no, f.status, f.kind, f.method, bk.name as bank_name, f.amount_paisa,
           case when public.has_role('owner') or public.has_role('accountant') then o.name
                else 'Founder transaction' end as founder_name,
           f.narration
    from public.founder_entries f join public.founders o on o.id = f.founder_id
    left join public.bank_accounts bk on bk.id = f.bank_account_id
    where f.school_id = public.auth_school_id() and f.entry_date = p_date),
  cin as (select entry_no as receipt_no, status, method, bank_name, amount_paisa, founder_name as received_from,
                 'Founder capital' as head_name, narration from fe where kind = 'capital_in'),
  cout as (select entry_no as voucher_no, status, 'withdrawal' as kind, method, bank_name, amount_paisa,
                  founder_name as paid_to, 'Founder withdrawal' as head_name, narration from fe where kind = 'withdrawal')
  select case when (select b from base) is null then null else
    jsonb_set(jsonb_set((select b from base), '{journal_receipts}', jsonb_build_object(
      'total_paisa', ((select b from base) -> 'journal_receipts' ->> 'total_paisa')::bigint
                     + (select coalesce(sum(amount_paisa), 0) from cin where status = 'posted'),
      'rows', ((select b from base) -> 'journal_receipts' -> 'rows')
              || coalesce((select jsonb_agg(to_jsonb(x) order by x.receipt_no) from cin x), '[]'::jsonb))),
    '{vouchers}', jsonb_build_object(
      'total_paisa', ((select b from base) -> 'vouchers' ->> 'total_paisa')::bigint
                     + (select coalesce(sum(amount_paisa), 0) from cout where status = 'posted'),
      'rows', ((select b from base) -> 'vouchers' -> 'rows')
              || coalesce((select jsonb_agg(to_jsonb(x) order by x.voucher_no) from cout x), '[]'::jsonb))) end;
$$;

-- ===========================================================================
-- Grants (D-072): revoke first.
-- ===========================================================================
revoke execute on function public.cutover_readiness() from public, anon;
revoke execute on function public.parallel_run_review(uuid, date, boolean, text) from public, anon, authenticated;
revoke execute on function public.parallel_run_day(date) from public, anon;
revoke execute on function public.parallel_run_days(date, date, integer, integer) from public, anon;
revoke execute on function public.day_book(date) from public, anon;
grant execute on function public.cutover_readiness() to authenticated;
grant execute on function public.parallel_run_review(uuid, date, boolean, text) to service_role;
grant execute on function public.parallel_run_day(date) to authenticated;
grant execute on function public.parallel_run_days(date, date, integer, integer) to authenticated;
grant execute on function public.day_book(date) to authenticated;
