-- Phase 1 left-overs (T1.11, T1.16):
-- - T1.11 CSV import of opening balances: opening_import() posts every row through the
--   normal opening functions in one transaction (all or nothing); a dry run does the
--   same inside a sub-transaction that is rolled back, so the report shows exactly what
--   the real run would refuse. A party that already has a posted opening is skipped.
-- - T1.16 Adjust: a student adjustment reduces a due (Dr Fee Adjustments / Cr Student
--   Receivable; applied to that entry's dues first, then oldest first) or adds one (a
--   due of kind adjustment); a ledger adjustment moves an amount between two ordinary
--   accounts. Both are linked to the original entry, need a reason and are audited;
--   reversing an adjustment undoes its effect on the dues.
-- - T1.16 Owner approval (D-027 setting owner_approval_reversals_salary, default off):
--   when on, an Accountant's reversal or adjustment becomes a request the Owner approves
--   or rejects; reverse_entry() refuses APPROVAL_PENDING for anyone but the Owner.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.entry_adjustments (
  id uuid primary key,
  school_id uuid not null references public.schools (id),
  original_entry_id uuid not null references public.journal_entries (id),
  adjustment_entry_id uuid not null references public.journal_entries (id),
  kind text not null check (kind in ('student', 'ledger')),
  student_id uuid references public.students (id),
  direction text check (direction in ('reduce', 'increase')),
  debit_account_id uuid references public.accounts (id),
  credit_account_id uuid references public.accounts (id),
  amount_paisa bigint not null check (amount_paisa > 0),
  adjusted_on date not null,
  reason text not null check (length(btrim(reason)) between 3 and 300),
  applied jsonb not null default '[]'::jsonb,
  due_id uuid references public.dues (id),
  status public.entry_status not null default 'posted',
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint entry_adjustments_shape check (
    (kind = 'student' and student_id is not null and direction is not null)
    or (kind = 'ledger' and debit_account_id is not null and credit_account_id is not null
        and debit_account_id <> credit_account_id))
);
create unique index entry_adjustments_idem_key on public.entry_adjustments (school_id, idempotency_key);
create index entry_adjustments_school_date_idx on public.entry_adjustments (school_id, adjusted_on);
create index entry_adjustments_original_idx on public.entry_adjustments (original_entry_id);
create index entry_adjustments_entry_idx on public.entry_adjustments (adjustment_entry_id);
create index entry_adjustments_student_idx on public.entry_adjustments (student_id);
create index entry_adjustments_debit_idx on public.entry_adjustments (debit_account_id);
create index entry_adjustments_credit_idx on public.entry_adjustments (credit_account_id);
create index entry_adjustments_due_idx on public.entry_adjustments (due_id);
create index entry_adjustments_created_by_idx on public.entry_adjustments (created_by);

create table public.correction_requests (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  kind text not null check (kind in ('reverse', 'student_adjustment', 'ledger_adjustment')),
  entry_id uuid not null references public.journal_entries (id),
  payload jsonb not null default '{}'::jsonb,
  reason text not null check (length(btrim(reason)) between 3 and 300),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  requested_by uuid not null references auth.users (id),
  requested_at timestamptz not null default now(),
  decided_by uuid references auth.users (id),
  decided_at timestamptz,
  decision_note text check (decision_note is null or length(decision_note) <= 300),
  result_entry_id uuid references public.journal_entries (id),
  idempotency_key text check (idempotency_key is null or length(idempotency_key) between 8 and 100)
);
create unique index correction_requests_idem_key on public.correction_requests (school_id, idempotency_key)
  where idempotency_key is not null;
create unique index correction_requests_pending_key on public.correction_requests (entry_id, kind)
  where status = 'pending' and kind = 'reverse';
create index correction_requests_school_status_idx on public.correction_requests (school_id, status, requested_at);
create index correction_requests_entry_idx on public.correction_requests (entry_id);
create index correction_requests_requested_by_idx on public.correction_requests (requested_by);
create index correction_requests_decided_by_idx on public.correction_requests (decided_by);
create index correction_requests_result_idx on public.correction_requests (result_entry_id);

alter table public.entry_adjustments enable row level security;
alter table public.correction_requests enable row level security;
revoke all on public.entry_adjustments, public.correction_requests from public, anon, authenticated;
grant select on public.entry_adjustments, public.correction_requests to authenticated;
grant select, insert, update on public.entry_adjustments, public.correction_requests to service_role;
create policy entry_adjustments_select on public.entry_adjustments for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy correction_requests_select on public.correction_requests for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Owner approval
-- ---------------------------------------------------------------------------
create or replace function public.needs_owner_approval(p_school uuid, p_actor uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.setting_on(p_school, 'owner_approval_reversals_salary')
     and not exists (select 1 from public.user_roles r where r.user_id = p_actor and r.school_id = p_school
                     and r.role = 'owner');
$$;

-- Reverse (FR-19) with the Owner-approval guard; otherwise as in T1.10.
create or replace function public.reverse_entry(
  p_actor uuid, p_entry uuid, p_reason text, p_date date default null, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_old public.journal_entries;
  v_new uuid;
  v_date date := coalesce(p_date, public.kathmandu_today());
  v_closed boolean;
begin
  if public.needs_owner_approval(v_school, p_actor) then
    raise exception 'APPROVAL_PENDING: reversals wait for the Owner; send a request instead' using errcode = 'P0001';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  select * into v_old from public.journal_entries where id = p_entry and school_id = v_school for update;
  if v_old.id is null then
    raise exception 'entry not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'reversed' then
    raise exception 'this entry is already reversed' using errcode = '23514';
  end if;
  if v_old.reversal_of is not null then
    raise exception 'a reversal cannot be reversed; post a new entry instead' using errcode = '23514';
  end if;
  select status = 'closed' into v_closed from public.fiscal_years where id = v_old.fiscal_year_id;
  if v_closed then
    raise exception 'CLOSED_PERIOD: this entry is in a closed fiscal year; post an adjustment in the open year'
      using errcode = 'P0001';
  end if;
  v_new := public.post_journal(v_school, p_actor, v_date, 'Reversal of #' || v_old.entry_no || ': ' || btrim(p_reason),
    'reversal', v_old.source_id,
    (select jsonb_agg(jsonb_build_object('account_id', l.account_id, 'debit_paisa', l.credit_paisa,
       'credit_paisa', l.debit_paisa, 'party_type', l.party_type, 'party_id', l.party_id, 'memo', l.memo) order by l.id)
     from public.journal_lines l where l.entry_id = v_old.id),
    null, p_reason, v_old.document_no, v_old.id);
  update public.journal_entries set status = 'reversed', reversed_by = v_new where id = v_old.id;
  perform public.on_entry_reversed(v_old, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'reverse', 'journal_entries', v_old.id::text,
          jsonb_build_object('status', 'posted', 'entry_no', v_old.entry_no),
          jsonb_build_object('status', 'reversed', 'reversed_by', v_new, 'reason', btrim(p_reason)), p_ip);
  return v_new;
end;
$$;

-- Accounts a ledger adjustment may use: active, not a party-controlled account
-- (student, supplier, employee, salary, stock balances are adjusted by their own screens).
create or replace function public.is_plain_account(p_school uuid, p_account uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.accounts a where a.id = p_account and a.school_id = p_school and a.is_active
                 and coalesce(a.system_key, '') not in ('student_receivable', 'supplier_payable', 'employee_advances',
                   'salary_payable', 'inventory', 'bank', 'fee_income', 'opening_balance_equity', 'accumulated_surplus'));
$$;

-- ---------------------------------------------------------------------------
-- Adjustments (FR-19, FIELDS Entries §13)
-- ---------------------------------------------------------------------------
-- Student: 'reduce' lowers the student's open dues (that entry's dues first, then the
-- oldest); 'increase' adds a due of kind adjustment.
create or replace function public.post_student_adjustment(
  p_actor uuid, p_entry uuid, p_student uuid, p_direction text, p_amount bigint, p_date date,
  p_reason text, p_idempotency_key text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_old public.journal_entries;
  v_student public.students;
  v_existing public.entry_adjustments;
  v_id uuid := gen_random_uuid();
  v_entry uuid;
  v_left bigint;
  v_due record;
  v_take bigint;
  v_applied jsonb := '[]'::jsonb;
  v_new_due uuid;
  v_receivable uuid;
  v_adjust uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.entry_adjustments where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'journal_entry_id', v_existing.adjustment_entry_id, 'repeated', true);
  end if;
  if public.needs_owner_approval(v_school, p_actor) then
    raise exception 'APPROVAL_PENDING: adjustments wait for the Owner; send a request instead' using errcode = 'P0001';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  if p_direction not in ('reduce', 'increase') then
    raise exception 'choose reduce or increase' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  select * into v_old from public.journal_entries where id = p_entry and school_id = v_school;
  if v_old.id is null then
    raise exception 'entry not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'reversed' or v_old.reversal_of is not null then
    raise exception 'adjust a posted entry, not a reversed one or a reversal' using errcode = '23514';
  end if;
  select * into v_student from public.students where id = p_student and school_id = v_school and deleted_at is null;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if p_direction = 'reduce' and p_amount > (select coalesce(sum(amount_paisa - concession_paisa - paid_paisa), 0)
       from public.dues where student_id = p_student and status in ('open', 'partial')) then
    raise exception 'the student owes less than this; a due cannot go below zero' using errcode = '23514';
  end if;
  v_receivable := public.system_account(v_school, 'student_receivable');
  v_adjust := public.system_account(v_school, 'fee_adjustments');
  v_entry := public.post_journal(v_school, p_actor, coalesce(p_date, public.kathmandu_today()),
    'Adjustment of #' || v_old.entry_no || ' · ' || v_student.student_no || ' ' || v_student.full_name || ': ' || btrim(p_reason),
    'adjustment', v_id,
    jsonb_build_array(
      jsonb_build_object('account_id', case when p_direction = 'reduce' then v_adjust else v_receivable end,
        'debit_paisa', p_amount,
        'party_type', case when p_direction = 'increase' then 'student' end,
        'party_id', case when p_direction = 'increase' then p_student end),
      jsonb_build_object('account_id', case when p_direction = 'reduce' then v_receivable else v_adjust end,
        'credit_paisa', p_amount,
        'party_type', case when p_direction = 'reduce' then 'student' end,
        'party_id', case when p_direction = 'reduce' then p_student end)),
    'adj:' || p_idempotency_key, p_reason, v_old.document_no, null, v_old.id);
  if p_direction = 'reduce' then
    v_left := p_amount;
    for v_due in
      select d.id, d.amount_paisa - d.concession_paisa - d.paid_paisa as remaining
      from public.dues d where d.student_id = p_student and d.status in ('open', 'partial')
      order by (d.journal_entry_id = v_old.id) desc, d.period_start, d.created_at, d.id
      for update
    loop
      exit when v_left <= 0;
      v_take := least(v_left, v_due.remaining);
      continue when v_take <= 0;
      update public.dues set concession_paisa = concession_paisa + v_take where id = v_due.id;
      perform public.due_refresh(v_due.id);
      v_applied := v_applied || jsonb_build_array(jsonb_build_object('due_id', v_due.id, 'amount_paisa', v_take));
      v_left := v_left - v_take;
    end loop;
  else
    insert into public.dues (school_id, student_id, kind, label, period_start, due_date, amount_paisa, journal_entry_id,
      remarks, created_by)
    values (v_school, p_student, 'adjustment', left('Adjustment · ' || btrim(p_reason), 200),
      coalesce(p_date, public.kathmandu_today()), coalesce(p_date, public.kathmandu_today()), p_amount, v_entry,
      btrim(p_reason), p_actor)
    returning id into v_new_due;
  end if;
  insert into public.entry_adjustments (id, school_id, original_entry_id, adjustment_entry_id, kind, student_id, direction,
    amount_paisa, adjusted_on, reason, applied, due_id, idempotency_key, created_by)
  values (v_id, v_school, v_old.id, v_entry, 'student', p_student, p_direction, p_amount,
    coalesce(p_date, public.kathmandu_today()), btrim(p_reason), v_applied, v_new_due, p_idempotency_key, p_actor);
  if p_direction = 'increase' then
    perform public.apply_student_credit(p_student);
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'adjust', 'journal_entries', v_old.id::text,
          jsonb_build_object('adjustment', v_entry, 'student', v_student.student_no, 'direction', p_direction,
                             'amount_paisa', p_amount, 'reason', btrim(p_reason)), p_ip);
  return jsonb_build_object('id', v_id, 'journal_entry_id', v_entry, 'repeated', false);
end;
$$;

create or replace function public.post_ledger_adjustment(
  p_actor uuid, p_entry uuid, p_debit uuid, p_credit uuid, p_amount bigint, p_date date,
  p_reason text, p_idempotency_key text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_old public.journal_entries;
  v_existing public.entry_adjustments;
  v_id uuid := gen_random_uuid();
  v_entry uuid;
begin
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then
    raise exception 'an idempotency key is required' using errcode = '22023';
  end if;
  select * into v_existing from public.entry_adjustments where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_existing.id is not null then
    return jsonb_build_object('id', v_existing.id, 'journal_entry_id', v_existing.adjustment_entry_id, 'repeated', true);
  end if;
  if public.needs_owner_approval(v_school, p_actor) then
    raise exception 'APPROVAL_PENDING: adjustments wait for the Owner; send a request instead' using errcode = 'P0001';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'enter the amount' using errcode = '22023';
  end if;
  if p_debit = p_credit or not public.is_plain_account(v_school, p_debit) or not public.is_plain_account(v_school, p_credit) then
    raise exception 'choose two different ordinary accounts (student, supplier, stock and salary balances have their own screens)'
      using errcode = '22023';
  end if;
  select * into v_old from public.journal_entries where id = p_entry and school_id = v_school;
  if v_old.id is null then
    raise exception 'entry not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'reversed' or v_old.reversal_of is not null then
    raise exception 'adjust a posted entry, not a reversed one or a reversal' using errcode = '23514';
  end if;
  v_entry := public.post_journal(v_school, p_actor, coalesce(p_date, public.kathmandu_today()),
    'Adjustment of #' || v_old.entry_no || ': ' || btrim(p_reason), 'adjustment', v_id,
    jsonb_build_array(jsonb_build_object('account_id', p_debit, 'debit_paisa', p_amount),
                      jsonb_build_object('account_id', p_credit, 'credit_paisa', p_amount)),
    'adj:' || p_idempotency_key, p_reason, v_old.document_no, null, v_old.id);
  insert into public.entry_adjustments (id, school_id, original_entry_id, adjustment_entry_id, kind, debit_account_id,
    credit_account_id, amount_paisa, adjusted_on, reason, idempotency_key, created_by)
  values (v_id, v_school, v_old.id, v_entry, 'ledger', p_debit, p_credit, p_amount,
    coalesce(p_date, public.kathmandu_today()), btrim(p_reason), p_idempotency_key, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'adjust', 'journal_entries', v_old.id::text,
          jsonb_build_object('adjustment', v_entry, 'debit', p_debit, 'credit', p_credit, 'amount_paisa', p_amount,
                             'reason', btrim(p_reason)), p_ip);
  return jsonb_build_object('id', v_id, 'journal_entry_id', v_entry, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Requests (setting on): the Accountant asks, the Owner approves or rejects.
-- p_payload for adjustments: the arguments of the adjustment function.
-- ---------------------------------------------------------------------------
create or replace function public.request_correction(
  p_actor uuid, p_kind text, p_entry uuid, p_reason text, p_payload jsonb, p_idempotency_key text,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_id uuid;
begin
  select id into v_id from public.correction_requests where school_id = v_school and idempotency_key = p_idempotency_key;
  if v_id is not null then
    return v_id;
  end if;
  if p_kind not in ('reverse', 'student_adjustment', 'ledger_adjustment') then
    raise exception 'unknown request' using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason (at least 3 characters)' using errcode = '22023';
  end if;
  if not exists (select 1 from public.journal_entries where id = p_entry and school_id = v_school and status = 'posted'
                 and reversal_of is null) then
    raise exception 'entry not found or already reversed' using errcode = 'P0002';
  end if;
  if p_kind = 'reverse' and exists (select 1 from public.correction_requests where entry_id = p_entry and kind = 'reverse'
                                    and status = 'pending') then
    raise exception 'a reversal request for this entry is already waiting' using errcode = '23505';
  end if;
  insert into public.correction_requests (school_id, kind, entry_id, payload, reason, requested_by, idempotency_key)
  values (v_school, p_kind, p_entry, coalesce(p_payload, '{}'::jsonb), btrim(p_reason), p_actor, p_idempotency_key)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'request', 'correction_requests', v_id::text,
          jsonb_build_object('kind', p_kind, 'entry_id', p_entry, 'reason', btrim(p_reason), 'payload', p_payload), p_ip);
  return v_id;
end;
$$;

-- Owner decides. Approving runs the correction as the Owner (the request keeps who asked).
create or replace function public.decide_correction(
  p_actor uuid, p_request uuid, p_approve boolean, p_note text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_req public.correction_requests;
  v_result uuid;
  v_p jsonb;
begin
  select * into v_req from public.correction_requests where id = p_request and school_id = v_school for update;
  if v_req.id is null then
    raise exception 'request not found' using errcode = 'P0002';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'this request is already decided' using errcode = '23514';
  end if;
  if not p_approve and length(btrim(coalesce(p_note, ''))) < 3 then
    raise exception 'give a reason for rejecting' using errcode = '22023';
  end if;
  if p_approve then
    v_p := v_req.payload;
    if v_req.kind = 'reverse' then
      v_result := public.reverse_entry(p_actor, v_req.entry_id, v_req.reason, null, p_ip);
    elsif v_req.kind = 'student_adjustment' then
      v_result := (public.post_student_adjustment(p_actor, v_req.entry_id, (v_p ->> 'student_id')::uuid,
        v_p ->> 'direction', (v_p ->> 'amount_paisa')::bigint, nullif(v_p ->> 'date', '')::date, v_req.reason,
        'req:' || v_req.id::text, p_ip) ->> 'journal_entry_id')::uuid;
    else
      v_result := (public.post_ledger_adjustment(p_actor, v_req.entry_id, (v_p ->> 'debit_account_id')::uuid,
        (v_p ->> 'credit_account_id')::uuid, (v_p ->> 'amount_paisa')::bigint, nullif(v_p ->> 'date', '')::date,
        v_req.reason, 'req:' || v_req.id::text, p_ip) ->> 'journal_entry_id')::uuid;
    end if;
  end if;
  update public.correction_requests set status = case when p_approve then 'approved' else 'rejected' end,
    decided_by = p_actor, decided_at = now(), decision_note = nullif(btrim(coalesce(p_note, '')), ''),
    result_entry_id = v_result
  where id = v_req.id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_approve then 'approve' else 'reject' end, 'correction_requests', v_req.id::text,
          jsonb_build_object('status', 'pending'),
          jsonb_build_object('status', case when p_approve then 'approved' else 'rejected' end,
                             'result_entry_id', v_result, 'note', p_note), p_ip);
  return jsonb_build_object('status', case when p_approve then 'approved' else 'rejected' end, 'result_entry_id', v_result);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reversal hooks: earlier documents plus adjustments (undo their effect on dues).
-- ---------------------------------------------------------------------------
create or replace function public.on_entry_reversed(p_entry public.journal_entries, p_actor uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_alloc record;
  v_move record;
  v_due uuid;
  v_student uuid;
  v_rev record;
  v_adj public.entry_adjustments;
  v_item jsonb;
begin
  if p_entry.source_type in ('payment', 'opening') then
    update public.payments set status = 'reversed'
    where (p_entry.source_type = 'payment' and id = p_entry.source_id) or journal_entry_id = p_entry.id;
    for v_alloc in select a.* from public.payment_allocations a join public.payments p on p.id = a.payment_id
                   where p.journal_entry_id = p_entry.id and a.reversed_at is null loop
      update public.payment_allocations set reversed_at = now() where id = v_alloc.id;
      update public.dues set paid_paisa = paid_paisa - v_alloc.amount_paisa where id = v_alloc.due_id;
      perform public.due_refresh(v_alloc.due_id);
    end loop;
  end if;
  if p_entry.source_type = 'dues' then
    if exists (select 1 from public.dues d join public.payment_allocations a on a.due_id = d.id and a.reversed_at is null
               where d.journal_entry_id = p_entry.id) then
      raise exception 'receipts are allocated to these dues; reverse those receipts first' using errcode = '23514';
    end if;
    update public.dues set status = 'void' where journal_entry_id = p_entry.id;
  elsif p_entry.source_type = 'opening' then
    if exists (select 1 from public.dues d join public.payment_allocations a on a.due_id = d.id and a.reversed_at is null
               where d.journal_entry_id = p_entry.id) then
      raise exception 'receipts are allocated to this opening due; reverse those receipts first' using errcode = '23514';
    end if;
    update public.dues set status = 'void' where journal_entry_id = p_entry.id;
    update public.opening_balances set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'journal_receipt' then
    update public.journal_receipts set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'voucher' then
    update public.vouchers set status = 'reversed' where id = p_entry.source_id;
  elsif p_entry.source_type = 'purchase' then
    update public.purchases set status = 'reversed' where id = p_entry.source_id;
    update public.supplier_payment_allocations set reversed_at = now()
    where purchase_id = p_entry.source_id and reversed_at is null;
  elsif p_entry.source_type = 'supplier_payment' then
    update public.supplier_payments set status = 'reversed' where id = p_entry.source_id;
    update public.supplier_payment_allocations set reversed_at = now()
    where payment_id = p_entry.source_id and reversed_at is null;
  elsif p_entry.source_type = 'sale' then
    update public.sales set status = 'reversed' where id = p_entry.source_id returning due_id, student_id
      into v_due, v_student;
    if v_due is not null then
      for v_alloc in select * from public.payment_allocations where due_id = v_due and reversed_at is null loop
        update public.payment_allocations set reversed_at = now() where id = v_alloc.id;
        update public.dues set paid_paisa = paid_paisa - v_alloc.amount_paisa where id = v_due;
      end loop;
      update public.dues set status = 'void' where id = v_due;
      perform public.apply_student_credit(v_student);
    end if;
  elsif p_entry.source_type = 'adjustment' then
    update public.entry_adjustments set status = 'reversed' where id = p_entry.source_id returning * into v_adj;
    if v_adj.kind = 'student' and v_adj.direction = 'reduce' then
      for v_item in select * from jsonb_array_elements(v_adj.applied) loop
        update public.dues set concession_paisa = concession_paisa - (v_item ->> 'amount_paisa')::bigint
        where id = (v_item ->> 'due_id')::uuid;
        perform public.due_refresh((v_item ->> 'due_id')::uuid);
      end loop;
    elsif v_adj.kind = 'student' and v_adj.due_id is not null then
      for v_alloc in select * from public.payment_allocations where due_id = v_adj.due_id and reversed_at is null loop
        update public.payment_allocations set reversed_at = now() where id = v_alloc.id;
        update public.dues set paid_paisa = paid_paisa - v_alloc.amount_paisa where id = v_adj.due_id;
      end loop;
      update public.dues set status = 'void' where id = v_adj.due_id;
      perform public.apply_student_credit(v_adj.student_id);
    end if;
  end if;
  select id, entry_date into v_rev from public.journal_entries where reversal_of = p_entry.id;
  for v_move in select * from public.stock_movements where journal_entry_id = p_entry.id order by id loop
    perform public.apply_stock(v_move.variant_id, -v_move.quantity, abs(v_move.value_paisa), 'reversal',
      v_rev.entry_date, v_move.ref_type, v_move.ref_id, v_rev.id, p_actor, 'Reversal');
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- T1.11 CSV import of opening balances. p_rows: [{ row, party_type, key, size?, as_of,
-- amount_paisa?, quantity?, rate_paisa?, old_ledger_name?, old_ledger_no? }] already
-- parsed by the app (amounts in paisa, dates AD). Returns { posted, skipped, errors }.
-- ---------------------------------------------------------------------------
create or replace function public.opening_import(p_actor uuid, p_rows jsonb, p_dry_run boolean default true,
  p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_row jsonb;
  v_party uuid;
  v_type text;
  v_key text;
  v_posted integer := 0;
  v_skipped jsonb := '[]'::jsonb;
  v_errors jsonb := '[]'::jsonb;
  v_result jsonb;
begin
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then
    raise exception 'give at most 5000 rows' using errcode = '22023';
  end if;
  begin
    for v_row in select * from jsonb_array_elements(p_rows) loop
      v_type := lower(btrim(coalesce(v_row ->> 'party_type', '')));
      v_key := btrim(coalesce(v_row ->> 'key', ''));
      v_party := null;
      begin
        case v_type
          when 'student' then
            select id into v_party from public.students where school_id = v_school and deleted_at is null
              and lower(student_no) = lower(v_key);
          when 'supplier' then
            select id into v_party from public.suppliers where school_id = v_school and deleted_at is null
              and lower(btrim(name)) = lower(v_key);
          when 'employee' then
            select id into v_party from public.employees where school_id = v_school and deleted_at is null
              and lower(code) = lower(v_key);
          when 'bank' then
            select id into v_party from public.bank_accounts where school_id = v_school
              and lower(btrim(name)) = lower(v_key);
          when 'stock' then
            select v.id into v_party from public.item_variants v join public.items i on i.id = v.item_id
            where v.school_id = v_school and v.deleted_at is null and i.deleted_at is null
              and lower(btrim(i.name)) = lower(v_key)
              and lower(btrim(v.label)) = lower(coalesce(nullif(btrim(v_row ->> 'size'), ''), 'Standard'));
          when 'cash' then
            null;
          else
            raise exception 'type must be student, supplier, employee, cash, bank or stock' using errcode = '22023';
        end case;
        if v_type <> 'cash' and v_party is null then
          raise exception '% "%" not found', initcap(v_type), v_key || coalesce(' / ' || nullif(btrim(v_row ->> 'size'), ''), '')
            using errcode = 'P0002';
        end if;
        if exists (select 1 from public.opening_balances where school_id = v_school and status = 'posted'
                   and party_type = v_type and party_id is not distinct from v_party) then
          v_skipped := v_skipped || jsonb_build_array((v_row ->> 'row')::integer);
          continue;
        end if;
        if v_type = 'stock' then
          perform public.post_stock_opening(p_actor, v_party, (v_row ->> 'as_of')::date, (v_row ->> 'quantity')::integer,
            (v_row ->> 'rate_paisa')::bigint, null, p_ip);
        else
          perform public.post_opening_balance(p_actor, v_type, v_party, (v_row ->> 'as_of')::date,
            (v_row ->> 'amount_paisa')::bigint, v_row ->> 'old_ledger_name', v_row ->> 'old_ledger_no', null, p_ip);
        end if;
        v_posted := v_posted + 1;
      exception when others then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object('row', (v_row ->> 'row')::integer,
          'message', upper(left(regexp_replace(sqlerrm, '^[A-Z_]+: ', ''), 1)) || substr(regexp_replace(sqlerrm, '^[A-Z_]+: ', ''), 2)));
      end;
    end loop;
    v_result := jsonb_build_object('posted', v_posted, 'skipped', v_skipped, 'errors', v_errors, 'dry_run', p_dry_run);
    -- A dry run or any error undoes every posting of this run (all or nothing).
    if p_dry_run or jsonb_array_length(v_errors) > 0 then
      raise exception 'rollback' using errcode = 'P0004';
    end if;
  exception when sqlstate 'P0004' then
    return v_result || jsonb_build_object('posted', case when p_dry_run then v_posted else 0 end);
  end;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'import', 'opening_balances', null,
          jsonb_build_object('rows', jsonb_array_length(p_rows), 'posted', v_posted, 'skipped', jsonb_array_length(v_skipped)), p_ip);
  return v_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (O/M/A)
-- ---------------------------------------------------------------------------
-- Posted entries to reverse or adjust: search by document no., #entry no. or narration.
create or replace function public.list_entries(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select e.id, e.entry_no, e.entry_date, e.narration, e.document_no, e.status, e.source_type, e.reversal_of,
           e.adjustment_of, e.touches_cash_bank,
           (select sum(l.debit_paisa) from public.journal_lines l where l.entry_id = e.id) as amount_paisa,
           (select l.party_id from public.journal_lines l where l.entry_id = e.id and l.party_type = 'student' limit 1) as student_id,
           exists (select 1 from public.correction_requests r where r.entry_id = e.id and r.status = 'pending') as pending
    from public.journal_entries e
    where e.school_id = public.auth_school_id() and e.entry_date between p_from and p_to
      and (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(coalesce(e.document_no, '')) like '%' || lower(btrim(p_q)) || '%'
           or ('#' || e.entry_no) = btrim(p_q) or e.entry_no::text = btrim(p_q)
           or lower(e.narration) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted' and reversal_of is null),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) || jsonb_build_object('student',
        (select s.student_no || ' ' || s.full_name from public.students s where s.id = x.student_id))
        order by x.entry_date desc, x.entry_no desc)
      from (select * from f order by entry_date desc, entry_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_adjustments(
  p_from date, p_to date, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select a.*, o.entry_no as original_no, o.document_no, e.entry_no, s.student_no || ' ' || s.full_name as student,
           da.name as debit_name, ca.name as credit_name
    from public.entry_adjustments a
    join public.journal_entries o on o.id = a.original_entry_id
    join public.journal_entries e on e.id = a.adjustment_entry_id
    left join public.students s on s.id = a.student_id
    left join public.accounts da on da.id = a.debit_account_id
    left join public.accounts ca on ca.id = a.credit_account_id
    where a.school_id = public.auth_school_id() and a.adjusted_on between p_from and p_to)
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' - 'applied'
        || jsonb_build_object('journal_entry_id', x.adjustment_entry_id) order by x.adjusted_on desc, x.entry_no desc)
      from (select * from f order by adjusted_on desc, entry_no desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

create or replace function public.list_correction_requests(
  p_status text default 'pending', p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select r.*, e.entry_no, e.document_no, e.narration,
           (select sum(l.debit_paisa) from public.journal_lines l where l.entry_id = r.entry_id) as entry_amount_paisa,
           rp.full_name as requested_by_name, dp.full_name as decided_by_name
    from public.correction_requests r
    join public.journal_entries e on e.id = r.entry_id
    left join public.profiles rp on rp.user_id = r.requested_by
    left join public.profiles dp on dp.user_id = r.decided_by
    where r.school_id = public.auth_school_id() and (p_status is null or r.status = p_status))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'school_id' - 'idempotency_key' order by x.requested_at desc)
      from (select * from f order by requested_at desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Accounts a ledger adjustment may use (pick list).
create or replace function public.adjustable_accounts()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then coalesce((select jsonb_agg(jsonb_build_object('value', a.id,
      'label', a.code || ' ' || a.name) order by a.code)
    from public.accounts a where a.school_id = public.auth_school_id()
      and public.is_plain_account(a.school_id, a.id)), '[]'::jsonb) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.needs_owner_approval(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.is_plain_account(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.reverse_entry(uuid, uuid, text, date, text) from public, anon, authenticated;
revoke execute on function public.post_student_adjustment(uuid, uuid, uuid, text, bigint, date, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.post_ledger_adjustment(uuid, uuid, uuid, uuid, bigint, date, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.request_correction(uuid, text, uuid, text, jsonb, text, text) from public, anon, authenticated;
revoke execute on function public.decide_correction(uuid, uuid, boolean, text, text) from public, anon, authenticated;
revoke execute on function public.on_entry_reversed(public.journal_entries, uuid) from public, anon, authenticated;
revoke execute on function public.opening_import(uuid, jsonb, boolean, text) from public, anon, authenticated;
grant execute on function public.reverse_entry(uuid, uuid, text, date, text) to service_role;
grant execute on function public.post_student_adjustment(uuid, uuid, uuid, text, bigint, date, text, text, text) to service_role;
grant execute on function public.post_ledger_adjustment(uuid, uuid, uuid, uuid, bigint, date, text, text, text) to service_role;
grant execute on function public.request_correction(uuid, text, uuid, text, jsonb, text, text) to service_role;
grant execute on function public.decide_correction(uuid, uuid, boolean, text, text) to service_role;
grant execute on function public.opening_import(uuid, jsonb, boolean, text) to service_role;

revoke execute on function public.list_entries(date, date, text, integer, integer) from public, anon;
revoke execute on function public.list_adjustments(date, date, integer, integer) from public, anon;
revoke execute on function public.list_correction_requests(text, integer, integer) from public, anon;
revoke execute on function public.adjustable_accounts() from public, anon;
grant execute on function public.list_entries(date, date, text, integer, integer) to authenticated;
grant execute on function public.list_adjustments(date, date, integer, integer) to authenticated;
grant execute on function public.list_correction_requests(text, integer, integer) to authenticated;
grant execute on function public.adjustable_accounts() to authenticated;
