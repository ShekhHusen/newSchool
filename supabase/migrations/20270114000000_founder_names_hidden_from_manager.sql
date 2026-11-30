-- D-159 (P2): a founder's name reaches only the Owner and the Accountant. The Founders pages,
-- their APIs and functions are already Owner / Accountant only (D-127) and the one-day Day
-- Book shows the Manager "Founder transaction" (D-149 B3). Other paths still carried the
-- name to the Manager (search 2026-11-29):
--   * report_documents(): Payment Register and the Day Book report over a range show the
--     founder as received from / paid to, and the entry's own narration;
--   * day_book(date): the name is masked (D-149 B3) but the founder entry's own narration
--     (free text, e.g. "Paid by <name>") still went to the Manager;
--   * journal_entries.narration of a founder entry is "Founder capital in FE-1 · <name> ·
--     <narration>", shown by ledger_lines() (account ledger, e.g. Cash), list_entries()
--     (Corrections search, and its text search could find a name) and
--     list_correction_requests().
-- For anyone but the Owner and the Accountant those now show "Founder" and
-- "Founder capital in FE-1" / "Founder withdrawal FE-1"; amounts and totals unchanged.
-- Older migrations are not edited: bodies kept under new names, thin wrappers.

-- ---------------------------------------------------------------------------
-- Internal helpers (no app grant)
-- ---------------------------------------------------------------------------
create or replace function public.founder_names_visible()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(public.is_owner_or_accountant(), false);
$$;

-- The narration of a journal entry as this viewer may see it.
create or replace function public.entry_narration_for_viewer(p_source_type text, p_narration text, p_document_no text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_source_type is distinct from 'founder_entry' or public.founder_names_visible() then p_narration
    when p_narration like 'Founder capital in %' then 'Founder capital in ' || coalesce(p_document_no, '')
    else 'Founder withdrawal ' || coalesce(p_document_no, '') end;
$$;

-- Day Book rows of founder entries (head "Founder capital" / "Founder withdrawal") without
-- their free-text narration; other rows unchanged, order kept.
create or replace function public.founder_rows_without_narration(p_rows jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select coalesce(jsonb_agg(case when r ->> 'head_name' in ('Founder capital', 'Founder withdrawal')
                                 then r || jsonb_build_object('narration', null) else r end order by t.n), '[]'::jsonb)
  from jsonb_array_elements(coalesce(p_rows, '[]'::jsonb)) with ordinality t(r, n);
$$;

-- ---------------------------------------------------------------------------
-- Registers and the Day Book report
-- ---------------------------------------------------------------------------
alter function public.report_documents(uuid, date, date) rename to report_documents_t6;

create function public.report_documents(p_school uuid, p_from date, p_to date)
returns table (
  section text, kind text, doc_date date, doc_no text, status text, party text, party_no text,
  student_id uuid, class_id uuid, class_name text, section_name text, head text, method text, bank_name text,
  amount_paisa bigint, discount_paisa bigint, tax_paisa bigint, narration text
)
language sql
stable
security definer
set search_path = ''
as $$
  select d.section, d.kind, d.doc_date, d.doc_no, d.status,
         case when d.kind in ('founder_capital', 'founder_withdrawal') and not public.founder_names_visible()
              then 'Founder' else d.party end,
         d.party_no, d.student_id, d.class_id, d.class_name, d.section_name, d.head, d.method, d.bank_name,
         d.amount_paisa, d.discount_paisa, d.tax_paisa,
         case when d.kind in ('founder_capital', 'founder_withdrawal') and not public.founder_names_visible()
              then null else d.narration end
  from public.report_documents_t6(p_school, p_from, p_to) d;
$$;

-- ---------------------------------------------------------------------------
-- One-day Day Book: also drop the founder entry's own narration for the Manager.
-- ---------------------------------------------------------------------------
alter function public.day_book(date) rename to day_book_t6;

create function public.day_book(p_date date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with v as (select public.day_book_t6(p_date) as j)
  select case when (select j from v) is null or public.founder_names_visible() then (select j from v)
    else jsonb_set(jsonb_set((select j from v),
      '{journal_receipts,rows}', public.founder_rows_without_narration((select j from v) #> '{journal_receipts,rows}')),
      '{vouchers,rows}', public.founder_rows_without_narration((select j from v) #> '{vouchers,rows}')) end;
$$;

-- ---------------------------------------------------------------------------
-- Account / party ledger
-- ---------------------------------------------------------------------------
alter function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) rename to ledger_lines_t6;

create function public.ledger_lines(
  p_account uuid default null, p_party_type text default null, p_party_id uuid default null,
  p_from date default null, p_to date default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with v as (select public.ledger_lines_t6(p_account, p_party_type, p_party_id, p_from, p_to, p_limit, p_offset) as j)
  select case when (select j from v) is null or public.founder_names_visible() then (select j from v)
    else jsonb_set((select j from v), '{rows}', coalesce((
      select jsonb_agg(case when r ->> 'source_type' = 'founder_entry'
                            then r || jsonb_build_object('narration',
                                   public.entry_narration_for_viewer(r ->> 'source_type', r ->> 'narration', r ->> 'document_no'))
                            else r end order by t.n)
      from jsonb_array_elements((select j from v) -> 'rows') with ordinality t(r, n)), '[]'::jsonb)) end;
$$;

-- ---------------------------------------------------------------------------
-- Corrections: entry search and correction requests (same body, narration masked; the
-- text search runs on what the viewer sees, so a name finds nothing for the Manager).
-- ---------------------------------------------------------------------------
create or replace function public.list_entries(
  p_from date, p_to date, p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with e as (
    select j.*, public.entry_narration_for_viewer(j.source_type, j.narration, j.document_no) as shown_narration
    from public.journal_entries j
    where j.school_id = public.auth_school_id() and j.entry_date between p_from and p_to),
  f as (
    select e.id, e.entry_no, e.entry_date, e.shown_narration as narration, e.document_no, e.status, e.source_type,
           e.reversal_of, e.adjustment_of, e.touches_cash_bank,
           (select sum(l.debit_paisa) from public.journal_lines l where l.entry_id = e.id) as amount_paisa,
           (select l.party_id from public.journal_lines l where l.entry_id = e.id and l.party_type = 'student' limit 1) as student_id,
           exists (select 1 from public.correction_requests r where r.entry_id = e.id and r.status = 'pending') as pending
    from e
    where (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(coalesce(e.document_no, '')) like '%' || lower(btrim(p_q)) || '%'
           or ('#' || e.entry_no) = btrim(p_q) or e.entry_no::text = btrim(p_q)
           or lower(e.shown_narration) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted' and reversal_of is null),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) || jsonb_build_object('student',
        (select s.student_no || ' ' || s.full_name from public.students s where s.id = x.student_id))
        order by x.entry_date desc, x.entry_no desc)
      from (select * from f order by entry_date desc, entry_no desc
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
    select r.*, e.entry_no, e.document_no,
           public.entry_narration_for_viewer(e.source_type, e.narration, e.document_no) as narration,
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

-- ---------------------------------------------------------------------------
-- Grants (D-072): the renamed bodies lose every app grant; wrappers as before.
-- ---------------------------------------------------------------------------
revoke execute on function public.founder_names_visible() from public, anon, authenticated, service_role;
revoke execute on function public.entry_narration_for_viewer(text, text, text) from public, anon, authenticated, service_role;
revoke execute on function public.report_documents_t6(uuid, date, date) from public, anon, authenticated, service_role;
revoke execute on function public.founder_rows_without_narration(jsonb) from public, anon, authenticated, service_role;
revoke execute on function public.day_book_t6(date) from public, anon, authenticated, service_role;
revoke execute on function public.day_book(date) from public, anon;
grant execute on function public.day_book(date) to authenticated;
revoke execute on function public.report_documents(uuid, date, date) from public, anon, authenticated;
revoke execute on function public.ledger_lines_t6(uuid, text, uuid, date, date, integer, integer)
  from public, anon, authenticated, service_role;
revoke execute on function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) from public, anon;
grant execute on function public.ledger_lines(uuid, text, uuid, date, date, integer, integer) to authenticated;
revoke execute on function public.list_entries(date, date, text, integer, integer) from public, anon;
grant execute on function public.list_entries(date, date, text, integer, integer) to authenticated;
revoke execute on function public.list_correction_requests(text, integer, integer) from public, anon;
grant execute on function public.list_correction_requests(text, integer, integer) to authenticated;
