-- T4.5 Phase 4 hardening (owner review notes, D-127).
-- 1. Founder reads (list, entries, statement, tables) and the employee ledger are for the
--    Owner and the Accountant only, not the Manager: database checks, not only the menu.
--    ledger_lines() refuses employee and founder parties (and the four party-controlled
--    accounts they live on) to anyone else; report_roles() follows.
-- 2. Reversing a founder entry is Owner-only in the database, whatever path calls
--    reverse_entry() (the reversal hook refuses any other actor).
-- 3. Transport: a changed stop whose new start is after the first unbilled month starts
--    from that month instead, so no month loses its transport fee; and a student who
--    leaves (inactive, TC) has transport ended automatically after the last billed month.

create or replace function public.is_owner_or_accountant()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.has_role('owner') or public.has_role('accountant');
$$;

-- ---------------------------------------------------------------------------
-- 1. Founder reads: Owner and Accountant
-- ---------------------------------------------------------------------------
drop policy founders_select on public.founders;
drop policy founder_entries_select on public.founder_entries;
create policy founders_select on public.founders for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_owner_or_accountant()));
create policy founder_entries_select on public.founder_entries for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_owner_or_accountant()));

create or replace function public.list_founders(
  p_q text default null, p_include_archived boolean default false, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select o.* from public.founders o
    where o.school_id = public.auth_school_id() and o.deleted_at is null and (p_include_archived or o.is_active)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(o.name) like '%' || lower(btrim(p_q)) || '%'
           or coalesce(o.phone, '') like '%' || btrim(p_q) || '%'))
  select case when public.is_owner_or_accountant() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_balance_paisa', (select coalesce(sum(l.credit_paisa - l.debit_paisa), 0) from public.journal_lines l
       join public.accounts a on a.id = l.account_id and a.system_key in ('founder_capital', 'founder_drawings')
       where l.school_id = public.auth_school_id() and l.party_type = 'founder'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' order by lower(x.name))
      from (select f.*,
              (select coalesce(sum(e.amount_paisa), 0) from public.founder_entries e
               where e.founder_id = f.id and e.kind = 'capital_in' and e.status = 'posted') as capital_in_paisa,
              (select coalesce(sum(e.amount_paisa), 0) from public.founder_entries e
               where e.founder_id = f.id and e.kind = 'withdrawal' and e.status = 'posted') as withdrawn_paisa,
              public.founder_balance(f.id) as balance_paisa,
              exists (select 1 from public.founder_entries e where e.founder_id = f.id) as used
            from f order by lower(f.name) offset greatest(coalesce(p_offset, 0), 0)
            limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_founder_entries(
  p_from date, p_to date, p_q text default null, p_founder uuid default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select e.*, o.name as founder_name, b.name as bank_name from public.founder_entries e
    join public.founders o on o.id = e.founder_id
    left join public.bank_accounts b on b.id = e.bank_account_id
    where e.school_id = public.auth_school_id() and e.entry_date between p_from and p_to
      and (p_founder is null or e.founder_id = p_founder)
      and (nullif(btrim(coalesce(p_q, '')), '') is null or lower(e.entry_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(o.name) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_owner_or_accountant() then jsonb_build_object(
    'total', (select count(*) from f),
    -- Net money from founders in the range: capital in − withdrawals (posted only).
    'total_paisa', (select coalesce(sum(case when kind = 'capital_in' then amount_paisa else -amount_paisa end), 0)
                    from f where status = 'posted'),
    'capital_in_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted' and kind = 'capital_in'),
    'withdrawn_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted' and kind = 'withdrawal'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' order by x.entry_date desc, x.entry_no desc)
      from (select * from f order by entry_date desc, entry_no desc
            offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.founder_statement(
  p_founder uuid, p_from date default null, p_to date default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_owner_or_accountant() and exists (
      select 1 from public.founders where id = p_founder and school_id = public.auth_school_id()) then
    public.ledger_lines(null, 'founder', p_founder, p_from, p_to, p_limit, p_offset)
    || jsonb_build_object(
      'founder', (select jsonb_build_object('id', o.id, 'name', o.name, 'phone', o.phone, 'address', o.address,
                    'share_percent', o.share_percent, 'is_active', o.is_active)
                  from public.founders o where o.id = p_founder),
      'school', (select jsonb_build_object('name', s.name, 'address', s.address)
                 from public.schools s where s.id = public.auth_school_id()),
      'balance_paisa', public.founder_balance(p_founder)) end;
$$;

-- Ledger lines: employee and founder parties (and the accounts that hold them) need the
-- Owner or the Accountant; everything else unchanged (T1.10 rules).
alter function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) rename to ledger_lines_t4;

create or replace function public.ledger_lines(
  p_account uuid default null, p_party_type text default null, p_party_id uuid default null,
  p_from date default null, p_to date default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when (p_party_id is not null and p_party_type in ('employee', 'founder'))
         or exists (select 1 from public.accounts a where a.id = p_account
                    and a.system_key in ('founder_capital', 'founder_drawings', 'salary_payable', 'employee_advances'))
      then case when public.is_owner_or_accountant()
                then public.ledger_lines_t4(p_account, p_party_type, p_party_id, p_from, p_to, p_limit, p_offset) end
    else public.ledger_lines_t4(p_account, p_party_type, p_party_id, p_from, p_to, p_limit, p_offset) end;
$$;

-- Employee ledger report: Owner and Accountant.
alter function public.report_employee_ledger(date, date, jsonb, integer, integer) rename to report_employee_ledger_t4;

create or replace function public.report_employee_ledger(
  p_from date, p_to date, p_filter jsonb default '{}', p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if public.auth_school_id() is null or not public.is_owner_or_accountant() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return public.report_employee_ledger_t4(p_from, p_to, p_filter, p_limit, p_offset);
end;
$$;

create or replace function public.report_roles(p_report text)
returns public.app_role[]
language sql
immutable
set search_path = ''
as $$
  select case when p_report in ('attendance', 'class-attendance')
              then array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]
              when p_report = 'employee-ledger'
              then array['owner', 'accountant']::public.app_role[]
              when p_report in ('student-ledger', 'day-book', 'outstanding', 'monthly-report',
                                'receipt-register', 'payment-register', 'sales-register', 'purchase-register',
                                'trial-balance', 'income-expense', 'stock-ledger')
              then array['owner', 'manager', 'accountant']::public.app_role[]
         end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Founder entry reversal: Owner only, whatever the path (reverse_entry, approval).
-- ---------------------------------------------------------------------------
alter function public.on_entry_reversed(public.journal_entries, uuid) rename to on_entry_reversed_t4;

create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_entry.source_type = 'founder_entry' and not exists (
       select 1 from public.user_roles r
       where r.user_id = p_actor and r.school_id = p_entry.school_id and r.role = 'owner') then
    raise exception 'only the Owner can reverse a founder entry' using errcode = '42501';
  end if;
  perform public.on_entry_reversed_t4(p_entry, p_actor);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3a. Transport: first month of the active assignment not yet billed on its fee line.
-- ---------------------------------------------------------------------------
create or replace function public.transport_next_unbilled(
  p_school uuid, p_student uuid, p_old public.student_transport
)
returns date
language sql
stable
security definer
set search_path = ''
as $$
  with s as (select start_date from public.bs_month_bounds(p_old.start_bs_year, p_old.start_bs_month)),
  head as (select fee_head_id from public.student_fee_plan_lines where id = p_old.plan_line_id),
  last as (
    select max(d.period_start) as p from public.dues d
    where d.school_id = p_school and d.student_id = p_student and d.kind = 'fee' and d.status <> 'void'
      and d.fee_head_id = (select fee_head_id from head) and d.period_start >= (select start_date from s))
  select coalesce((select m.end_date + 1 from public.bs_month_of((select p from last)) m),
                  (select start_date from s));
$$;

create or replace function public.transport_assign(
  p_actor uuid, p_student uuid, p_stop uuid, p_start_bs_year smallint, p_start_bs_month smallint,
  p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_student public.students;
  v_stop public.route_stops;
  v_route public.transport_routes;
  v_old public.student_transport;
  v_start date;
  v_head uuid;
  v_line uuid;
  v_id uuid;
  v_reason text;
  v_count integer;
  v_prev record;
  v_next date;
  v_start_y smallint := p_start_bs_year;
  v_start_m smallint := p_start_bs_month;
  v_moved boolean := false;
begin
  select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null for update;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_student.status <> 'active' then
    raise exception 'only an active student can be given transport' using errcode = '22023';
  end if;
  select * into v_stop from public.route_stops where id = p_stop and school_id = v_school and deleted_at is null;
  if v_stop.id is null then
    raise exception 'stop not found' using errcode = 'P0002';
  end if;
  select * into v_route from public.transport_routes where id = v_stop.route_id;
  if not v_stop.is_active or not v_route.is_active or v_route.deleted_at is not null then
    raise exception 'this route or stop is archived; choose an active stop' using errcode = '22023';
  end if;
  select start_date into v_start from public.bs_month_bounds(p_start_bs_year, p_start_bs_month);
  if v_start is null then
    raise exception 'choose the fee start month (BS)' using errcode = '22023';
  end if;
  select * into v_old from public.student_transport where student_id = p_student and status = 'active' for update;
  -- T4.5 (1): a changed stop never leaves unbilled months without a transport fee. When the
  -- new start is after the first month not yet billed on the old stop, the new stop starts
  -- from that month instead (the answer says so).
  if v_old.id is not null and v_old.stop_id <> p_stop then
    v_next := public.transport_next_unbilled(v_school, p_student, v_old);
    if v_start > v_next then
      v_start := v_next;
      select m.bs_year::smallint, m.bs_month into v_start_y, v_start_m from public.bs_month_of(v_next) m;
      v_moved := true;
    end if;
  end if;
  if v_old.id is not null and v_old.stop_id = p_stop
     and v_old.start_bs_year = v_start_y and v_old.start_bs_month = v_start_m then
    v_count := public.route_student_count(v_route.id);
    return jsonb_build_object('id', v_old.id, 'fee_paisa', v_old.fee_paisa, 'unchanged', true,
      'route_students', v_count, 'capacity', v_route.capacity,
      'over_capacity', v_route.capacity is not null and v_count > v_route.capacity);
  end if;
  if v_old.id is not null then
    -- The old stop ends with the month before the new start (or the start itself).
    select b.bs_year, m.n as month into v_prev from public.bs_years b cross join generate_series(1, 12) m(n)
    cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
    where v_start - 1 between mb.start_date and mb.end_date;
    update public.student_transport set status = 'ended',
      end_bs_year = coalesce(v_prev.bs_year, v_start_y), end_bs_month = coalesce(v_prev.month, v_start_m),
      ended_at = now(), ended_by = p_actor
    where id = v_old.id;
  end if;

  v_head := public.transport_fee_head(v_school, p_actor);
  v_reason := 'Transport: ' || v_route.name || ' · ' || v_stop.name;
  select id into v_line from public.student_fee_plan_lines
  where student_id = p_student and fee_head_id = v_head and bs_month is null and deleted_at is null for update;
  if v_line is null then
    insert into public.student_fee_plan_lines (school_id, student_id, fee_head_id, bs_month, amount_paisa, reason,
      valid_from, valid_to, created_by, updated_by)
    values (v_school, p_student, v_head, null, v_stop.fee_paisa, v_reason, v_start, null, p_actor, p_actor)
    returning id into v_line;
  else
    update public.student_fee_plan_lines set amount_paisa = v_stop.fee_paisa, reason = v_reason,
      valid_from = v_start, valid_to = null, updated_by = p_actor
    where id = v_line;
  end if;
  insert into public.student_transport (school_id, student_id, route_id, stop_id, start_bs_year, start_bs_month,
    fee_paisa, plan_line_id, created_by)
  values (v_school, p_student, v_route.id, v_stop.id, v_start_y, v_start_m, v_stop.fee_paisa, v_line, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'assign', 'student_transport', p_student::text,
          case when v_old.id is null then null else jsonb_build_object('stop_id', v_old.stop_id,
            'start', v_old.start_bs_year || '-' || v_old.start_bs_month, 'fee_paisa', v_old.fee_paisa) end,
          jsonb_build_object('route', v_route.name, 'stop', v_stop.name, 'stop_id', v_stop.id,
            'start', v_start_y || '-' || v_start_m, 'fee_paisa', v_stop.fee_paisa, 'plan_line_id', v_line), p_ip);
  v_count := public.route_student_count(v_route.id);
  return jsonb_build_object('id', v_id, 'fee_paisa', v_stop.fee_paisa, 'unchanged', false,
    'start_bs_year', v_start_y, 'start_bs_month', v_start_m, 'start_moved', v_moved,
    'route_students', v_count, 'capacity', v_route.capacity,
    'over_capacity', v_route.capacity is not null and v_count > v_route.capacity);
end;
$$;

-- ---------------------------------------------------------------------------
-- 3b. Ending transport: one core used by the screen and by a student leaving.
-- ---------------------------------------------------------------------------
create or replace function public.transport_end_core(
  p_school uuid, p_actor uuid, p_student uuid, p_end_bs_year smallint, p_end_bs_month smallint,
  p_action text, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := p_school;
  v_old public.student_transport;
  v_end date;
  v_start date;
begin
  select t.* into v_old from public.student_transport t
  where t.student_id = p_student and t.school_id = v_school and t.status = 'active' for update;
  if v_old.id is null then
    raise exception 'this student has no transport' using errcode = 'P0002';
  end if;
  select end_date into v_end from public.bs_month_bounds(p_end_bs_year, p_end_bs_month);
  if v_end is null then
    raise exception 'choose the last month of transport (BS)' using errcode = '22023';
  end if;
  select start_date into v_start from public.bs_month_bounds(v_old.start_bs_year, v_old.start_bs_month);
  update public.student_transport set status = 'ended', end_bs_year = p_end_bs_year, end_bs_month = p_end_bs_month,
    ended_at = now(), ended_by = p_actor
  where id = v_old.id;
  if v_end < v_start then
    update public.student_fee_plan_lines set deleted_at = now(), updated_by = p_actor
    where id = v_old.plan_line_id and deleted_at is null;
  else
    update public.student_fee_plan_lines set valid_to = v_end, updated_by = p_actor
    where id = v_old.plan_line_id and deleted_at is null;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, p_action, 'student_transport', p_student::text,
          jsonb_build_object('stop_id', v_old.stop_id, 'start', v_old.start_bs_year || '-' || v_old.start_bs_month),
          jsonb_build_object('last_month', p_end_bs_year || '-' || p_end_bs_month), p_ip);
end;
$$;


create or replace function public.transport_end(
  p_actor uuid, p_student uuid, p_end_bs_year smallint, p_end_bs_month smallint, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.transport_end_core(
    public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]),
    p_actor, p_student, p_end_bs_year, p_end_bs_month, 'end', p_ip);
end;
$$;

-- A student who leaves (active → inactive: left, TC, passed out) has transport ended after
-- the last month billed on it; never billed, the fee line is removed. Audited as
-- 'end_on_leave'. Re-admission does not restart transport (give the stop again).
create or replace function public.students_end_transport_on_leave()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_t public.student_transport;
  v_next date;
  v_end record;
begin
  select * into v_t from public.student_transport where student_id = new.id and status = 'active';
  if v_t.id is null then
    return new;
  end if;
  v_next := public.transport_next_unbilled(new.school_id, new.id, v_t);
  select m.bs_year, m.bs_month into v_end from public.bs_month_of(v_next - 1) m;
  perform public.transport_end_core(new.school_id, coalesce(new.updated_by, auth.uid()), new.id,
    v_end.bs_year::smallint, v_end.bs_month, 'end_on_leave', null);
  return new;
end;
$$;

create trigger students_end_transport_on_leave after update of status on public.students
  for each row when (old.status = 'active' and new.status <> 'active')
  execute function public.students_end_transport_on_leave();

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first.
-- ---------------------------------------------------------------------------
revoke execute on function public.is_owner_or_accountant() from public, anon;
grant execute on function public.is_owner_or_accountant() to authenticated;
revoke execute on function public.list_founders(text, boolean, integer, integer) from public, anon, authenticated;
revoke execute on function public.list_founder_entries(date, date, text, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.founder_statement(uuid, date, date, integer, integer) from public, anon, authenticated;
grant execute on function public.list_founders(text, boolean, integer, integer) to authenticated;
grant execute on function public.list_founder_entries(date, date, text, uuid, integer, integer) to authenticated;
grant execute on function public.founder_statement(uuid, date, date, integer, integer) to authenticated;
revoke execute on function public.ledger_lines_t4(uuid, text, uuid, date, date, integer, integer) from public, anon, authenticated;
revoke execute on function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) from public, anon, authenticated;
grant execute on function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) to authenticated;
revoke execute on function public.report_employee_ledger_t4(date, date, jsonb, integer, integer) from public, anon, authenticated;
revoke execute on function public.report_employee_ledger(date, date, jsonb, integer, integer) from public, anon, authenticated;
grant execute on function public.report_employee_ledger(date, date, jsonb, integer, integer) to authenticated;
revoke execute on function public.report_roles(text) from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.on_entry_reversed_t4(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.transport_next_unbilled(uuid, uuid, public.student_transport) from public, anon, authenticated;
revoke execute on function public.transport_end_core(uuid, uuid, uuid, smallint, smallint, text, text) from public, anon, authenticated;
revoke execute on function public.students_end_transport_on_leave() from public, anon, authenticated;
revoke execute on function public.transport_assign(uuid, uuid, uuid, smallint, smallint, text) from public, anon, authenticated;
revoke execute on function public.transport_end(uuid, uuid, smallint, smallint, text) from public, anon, authenticated;
grant execute on function public.transport_assign(uuid, uuid, uuid, smallint, smallint, text) to service_role;
grant execute on function public.transport_end(uuid, uuid, smallint, smallint, text) to service_role;
