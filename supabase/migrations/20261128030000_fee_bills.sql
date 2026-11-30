-- T1.13 fee bills (D-052, ARCHITECTURE §22): after dues are generated, one button makes
-- a bill per student for the month and classes (bill number from its own series, BL),
-- and Print all prints them in class and roll order, one A4 page each, in chunks.
-- A bill is a view of dues (monthly fee statement): it posts nothing. Running again
-- makes no duplicates.

create table public.fee_bills (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  bill_no text not null,
  student_id uuid not null references public.students (id),
  bs_year smallint not null,
  bs_month smallint not null check (bs_month between 1 and 12),
  period_start date not null,
  due_date date,
  month_paisa bigint not null,
  previous_paisa bigint not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  constraint fee_bills_once unique (student_id, bs_year, bs_month)
);
create unique index fee_bills_no_key on public.fee_bills (school_id, bill_no);
create index fee_bills_school_month_idx on public.fee_bills (school_id, bs_year, bs_month);
create index fee_bills_created_by_idx on public.fee_bills (created_by);
alter table public.fee_bills enable row level security;
revoke all on public.fee_bills from public, anon, authenticated;
grant select on public.fee_bills to authenticated;
grant select, insert on public.fee_bills to service_role;
create policy fee_bills_select on public.fee_bills for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

create or replace function public.generate_fee_bills(
  p_actor uuid, p_bs_year smallint, p_bs_month smallint, p_class_ids uuid[], p_ip text default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_start date;
  v_student record;
  v_count integer := 0;
begin
  select start_date into v_start from public.bs_month_bounds(p_bs_year, p_bs_month);
  if v_start is null then
    raise exception 'this BS month is outside the supported calendar' using errcode = '22023';
  end if;
  for v_student in
    select s.id,
      coalesce(sum(d.amount_paisa - d.concession_paisa) filter (where d.period_start = v_start and d.kind in ('fee', 'fine')), 0) as month_paisa,
      coalesce(sum(d.amount_paisa - d.concession_paisa - d.paid_paisa) filter (where d.period_start < v_start and d.status in ('open', 'partial')), 0) as previous_paisa,
      max(d.due_date) filter (where d.period_start = v_start) as due_date
    from public.students s
    join public.classes c on c.id = s.class_id
    left join public.sections x on x.id = s.section_id
    join public.dues d on d.student_id = s.id and d.status <> 'void'
    where s.school_id = v_school and s.deleted_at is null and s.status = 'active' and s.class_id = any (p_class_ids)
      and not exists (select 1 from public.fee_bills b where b.student_id = s.id and b.bs_year = p_bs_year and b.bs_month = p_bs_month)
    group by s.id, c.display_order, c.name, x.name, s.roll_no, s.full_name
    having count(*) filter (where d.period_start = v_start) > 0
    order by c.display_order, lower(c.name), lower(x.name) nulls first, s.roll_no nulls last, lower(s.full_name)
  loop
    insert into public.fee_bills (school_id, bill_no, student_id, bs_year, bs_month, period_start, due_date,
      month_paisa, previous_paisa, created_by)
    values (v_school, public.next_document_no(v_school, 'bill', public.kathmandu_today()), v_student.id, p_bs_year,
      p_bs_month, v_start, v_student.due_date, v_student.month_paisa, v_student.previous_paisa, p_actor);
    v_count := v_count + 1;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, after, ip)
  values (v_school, p_actor, 'generate', 'fee_bills',
          jsonb_build_object('bs_year', p_bs_year, 'bs_month', p_bs_month, 'bills', v_count), p_ip);
  return v_count;
end;
$$;

-- Bills of a month for printing (O/M/A), class and roll order, in chunks (D-047).
create or replace function public.fee_bills_print(
  p_bs_year smallint, p_bs_month smallint, p_class_ids uuid[] default null, p_limit integer default 200, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with f as (
    select b.*, s.student_no, s.full_name, s.roll_no, c.name as class_name, c.display_order, x.name as section_name,
           (select g.full_name from public.student_guardians g where g.student_id = s.id and g.is_primary and g.deleted_at is null) as guardian_name
    from public.fee_bills b
    join public.students s on s.id = b.student_id
    join public.classes c on c.id = s.class_id
    left join public.sections x on x.id = s.section_id
    where b.school_id = public.auth_school_id() and b.bs_year = p_bs_year and b.bs_month = p_bs_month
      and (p_class_ids is null or s.class_id = any (p_class_ids)))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'school', (select jsonb_build_object('name', name, 'address', address, 'phone', phone) from public.schools where id = public.auth_school_id()),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('bill_no', x.bill_no, 'student_no', x.student_no,
        'full_name', x.full_name, 'roll_no', x.roll_no, 'class_name', x.class_name, 'section_name', x.section_name,
        'guardian_name', x.guardian_name, 'due_date', x.due_date, 'month_paisa', x.month_paisa,
        'previous_paisa', x.previous_paisa,
        'lines', (select coalesce(jsonb_agg(jsonb_build_object('label', d.label, 'amount_paisa', d.amount_paisa,
                    'concession_paisa', d.concession_paisa) order by d.created_at), '[]'::jsonb)
                  from public.dues d where d.student_id = x.student_id and d.period_start = x.period_start
                    and d.kind in ('fee', 'fine') and d.status <> 'void'))
        order by x.display_order, lower(x.class_name), lower(x.section_name) nulls first, x.roll_no nulls last, lower(x.full_name))
      from (select * from f order by display_order, lower(class_name), lower(section_name) nulls first, roll_no nulls last, lower(full_name)
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 200)) x), '[]'::jsonb)) end;
$$;

revoke execute on function public.generate_fee_bills(uuid, smallint, smallint, uuid[], text) from public, anon, authenticated;
grant execute on function public.generate_fee_bills(uuid, smallint, smallint, uuid[], text) to service_role;
revoke execute on function public.fee_bills_print(smallint, smallint, uuid[], integer, integer) from public, anon;
grant execute on function public.fee_bills_print(smallint, smallint, uuid[], integer, integer) to authenticated;
