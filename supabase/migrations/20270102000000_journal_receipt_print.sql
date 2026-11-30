-- T7.5 print test (D-143): the A4 journal receipt (DESIGN §101: student and journal
-- receipts print on A4, one or two copies per page). The student receipt had its print
-- page since T1.14; the journal receipt (money from anyone else) had none. Office roles
-- (Owner, Manager, Accountant) of the school only, like the register; null otherwise.

create or replace function public.journal_receipt_print(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then (
    select jsonb_build_object('receipt_no', r.receipt_no, 'received_on', r.received_on,
      'received_from', r.received_from, 'phone', r.phone, 'address', r.address,
      'head_name', h.name, 'amount_paisa', r.amount_paisa, 'method', r.method,
      'bank_name', b.name, 'reference', r.reference, 'narration', r.narration,
      'status', r.status, 'received_by', pr.full_name,
      'school', jsonb_build_object('name', sc.name, 'address', sc.address, 'phone', sc.phone))
    from public.journal_receipts r
    join public.income_expense_heads h on h.id = r.income_head_id
    left join public.bank_accounts b on b.id = r.bank_account_id
    left join public.profiles pr on pr.user_id = r.created_by
    join public.schools sc on sc.id = r.school_id
    where r.id = p_id and r.school_id = public.auth_school_id()) end;
$$;

revoke execute on function public.journal_receipt_print(uuid) from public, anon;
grant execute on function public.journal_receipt_print(uuid) to authenticated;
