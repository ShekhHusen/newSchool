-- T1.20 Dashboard v1: one read function, role-based widgets from real data.
-- - Owner, Accountant, Manager (view-only on the screen): today's money in and out,
--   this BS month's collection, cash and each bank, what students owe (Student
--   Receivable), supplier payable, stock value and low stock, unclosed days, counts.
-- - Teacher: own classes (class teacher of a section this academic year, with active
--   student counts) and subjects taught; no money.
-- p_month_from / p_month_to: the current BS month in AD (the app computes it from
-- lib/dates-bs, the same table as bs_years).

create or replace function public.dashboard(p_month_from date, p_month_to date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sch as (select public.auth_school_id() as id, public.kathmandu_today() as today),
  me as (select p.employee_id from public.profiles p where p.user_id = auth.uid())
  select case
    when public.is_office() then jsonb_build_object(
      'role', 'office',
      'today', (select jsonb_build_object(
        'student_receipts', (select count(*) from public.payments p where p.school_id = sch.id and p.paid_on = sch.today
                             and p.status = 'posted' and p.receipt_no not like 'OPENING-%'),
        'collected_paisa', (select coalesce(sum(p.amount_paisa), 0) from public.payments p where p.school_id = sch.id
                            and p.paid_on = sch.today and p.status = 'posted' and p.receipt_no not like 'OPENING-%'),
        'journal_receipts_paisa', (select coalesce(sum(r.amount_paisa), 0) from public.journal_receipts r
                                   where r.school_id = sch.id and r.received_on = sch.today and r.status = 'posted'),
        'sales_paisa', (select coalesce(sum(s.total_paisa), 0) from public.sales s where s.school_id = sch.id
                        and s.sale_date = sch.today and s.status = 'posted'),
        'paid_out_paisa', (select coalesce(sum(v.amount_paisa), 0) from public.vouchers v where v.school_id = sch.id
                           and v.voucher_date = sch.today and v.status = 'posted')
                        + (select coalesce(sum(p.amount_paisa), 0) from public.supplier_payments p where p.school_id = sch.id
                           and p.paid_on = sch.today and p.status = 'posted'),
        'closed', public.is_day_closed(sch.id, sch.today))),
      'month', (select jsonb_build_object(
        'from', p_month_from, 'to', p_month_to,
        'collected_paisa', (select coalesce(sum(p.amount_paisa), 0) from public.payments p where p.school_id = sch.id
                            and p.paid_on between p_month_from and p_month_to and p.status = 'posted'
                            and p.receipt_no not like 'OPENING-%'),
        'dues_paisa', (select coalesce(sum(d.amount_paisa - d.concession_paisa), 0) from public.dues d
                       where d.school_id = sch.id and d.kind in ('fee', 'fine') and d.status <> 'void'
                         and d.period_start between p_month_from and p_month_to),
        'expenses_paisa', (select coalesce(sum(v.amount_paisa), 0) from public.vouchers v where v.school_id = sch.id
                           and v.voucher_date between p_month_from and p_month_to and v.status = 'posted'),
        'unclosed_days', (select count(distinct e.entry_date) from public.journal_entries e
                          where e.school_id = sch.id and e.touches_cash_bank and e.entry_date between p_month_from and sch.today - 1
                            and not public.is_day_closed(sch.id, e.entry_date)))),
      'balances', public.cash_bank_position((select id from sch), (select today from sch))
        || (select jsonb_build_object(
          'student_receivable_paisa', public.account_balance_on(public.system_account(sch.id, 'student_receivable'), sch.today),
          'students_owing', (select count(distinct d.student_id) from public.dues d where d.school_id = sch.id
                             and d.status in ('open', 'partial')),
          'supplier_payable_paisa', -public.account_balance_on(public.system_account(sch.id, 'supplier_payable'), sch.today),
          'stock_value_paisa', public.account_balance_on(public.system_account(sch.id, 'inventory'), sch.today),
          'low_stock', (select count(*) from public.item_variants v join public.items i on i.id = v.item_id
                        where v.school_id = sch.id and v.deleted_at is null and v.is_active and i.is_active
                          and i.deleted_at is null and v.stock_qty <= v.reorder_level))),
      'counts', (select jsonb_build_object(
        'students', (select count(*) from public.students s where s.school_id = sch.id and s.deleted_at is null
                     and s.status = 'active'),
        'employees', (select count(*) from public.employees e where e.school_id = sch.id and e.deleted_at is null
                      and e.status = 'active'),
        'pending_requests', (select count(*) from public.correction_requests r where r.school_id = sch.id
                             and r.status = 'pending'))))
    when public.has_role('teacher') then jsonb_build_object(
      'role', 'teacher',
      'classes', coalesce((select jsonb_agg(jsonb_build_object('class', c.name, 'section', x.name,
          'class_id', c.id, 'section_id', x.id,
          'students', (select count(*) from public.students s where s.section_id = x.id and s.deleted_at is null
                       and s.status = 'active')) order by c.display_order, x.name)
        from public.class_teachers ct
        join public.academic_years a on a.id = ct.academic_year_id
        join public.classes c on c.id = ct.class_id
        join public.sections x on x.id = ct.section_id
        where ct.school_id = (select id from sch) and ct.teacher_employee_id = (select employee_id from me)
          and (select today from sch) between a.start_date and a.end_date), '[]'::jsonb),
      'subjects', coalesce((select jsonb_agg(jsonb_build_object('class', c.name, 'subject', sb.name)
          order by c.display_order, sb.name)
        from public.class_subjects cs
        join public.classes c on c.id = cs.class_id
        join public.subjects sb on sb.id = cs.subject_id
        where cs.school_id = (select id from sch) and cs.teacher_employee_id = (select employee_id from me)), '[]'::jsonb))
  end
  from sch;
$$;

revoke execute on function public.dashboard(date, date) from public, anon;
grant execute on function public.dashboard(date, date) to authenticated;
