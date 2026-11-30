-- T4.3 Collection reminders (PRD FR-21, D-124).
-- - outstanding_list(): students who owe (Student Receivable balance > 0, the same figure
--   as the student ledger and the TC form) with class, section, route, minimum amount,
--   months overdue and name / number filters; server-paged, totals over the whole filter;
--   each row carries the last reminder (who, when).
-- - reminder_templates: one WhatsApp text template per school (Owner / Accountant edit,
--   placeholders {school} {student} {amount} {due_date} {contact}); the app fills it per
--   student from that student's own row only.
-- - collection_reminders: insert-only log (who, when, student, amount, channel). The amount
--   is read by the database at the moment of the reminder, never sent by the browser.
-- Owner, Manager and Accountant only; Teacher and other schools get nothing (42501).

create table public.reminder_templates (
  school_id uuid primary key references public.schools (id),
  template text not null check (length(btrim(template)) between 10 and 1000),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create index reminder_templates_updated_by_idx on public.reminder_templates (updated_by);

create table public.collection_reminders (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  amount_paisa bigint not null check (amount_paisa > 0),
  channel text not null check (channel in ('whatsapp', 'copy')),
  reminded_at timestamptz not null default now(),
  reminded_by uuid not null references auth.users (id)
);
create index collection_reminders_student_idx on public.collection_reminders (school_id, student_id, reminded_at desc);
create index collection_reminders_school_at_idx on public.collection_reminders (school_id, reminded_at desc, id);
create index collection_reminders_student_fk_idx on public.collection_reminders (student_id);
create index collection_reminders_by_idx on public.collection_reminders (reminded_by);

-- The log is append-only for every role (like audit_logs).
create or replace function public.collection_reminders_block_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'reminder log rows cannot be changed or deleted' using errcode = '42501';
end;
$$;
create trigger collection_reminders_no_change before update or delete on public.collection_reminders
  for each row execute function public.collection_reminders_block_change();
create trigger collection_reminders_no_truncate before truncate on public.collection_reminders
  for each statement execute function public.collection_reminders_block_change();

alter table public.reminder_templates enable row level security;
alter table public.collection_reminders enable row level security;
revoke all on public.reminder_templates, public.collection_reminders from public, anon, authenticated;
grant select on public.reminder_templates, public.collection_reminders to authenticated;
grant select, insert, update on public.reminder_templates to service_role;
grant select, insert on public.collection_reminders to service_role;
create policy reminder_templates_select on public.reminder_templates for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));
create policy collection_reminders_select on public.collection_reminders for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- ---------------------------------------------------------------------------
-- Template
-- ---------------------------------------------------------------------------
create or replace function public.reminder_default_template()
returns text
language sql
immutable
set search_path = ''
as $$
  select 'Dear Parent, this is a reminder from {school}. The fee due for {student} is {amount} '
      || '(due on {due_date}). Please pay at the school office. For questions call {contact}. Thank you.';
$$;

create or replace function public.reminder_template_of(p_school uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select t.template from public.reminder_templates t where t.school_id = p_school),
                  public.reminder_default_template());
$$;

-- Save (Owner, Accountant: money screen per D-045). An empty text goes back to the default.
create or replace function public.reminder_template_save(p_actor uuid, p_template text, p_ip text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_before text := public.reminder_template_of(v_school);
  v_text text := nullif(btrim(coalesce(p_template, '')), '');
begin
  if v_text is null then
    v_text := public.reminder_default_template();
  end if;
  if length(v_text) < 10 or length(v_text) > 1000 then
    raise exception 'the message must be 10 to 1000 characters' using errcode = '22023';
  end if;
  if position('{amount}' in v_text) = 0 then
    raise exception 'the message must contain {amount}' using errcode = '22023';
  end if;
  insert into public.reminder_templates (school_id, template, updated_at, updated_by)
  values (v_school, v_text, now(), p_actor)
  on conflict (school_id) do update set template = excluded.template, updated_at = now(), updated_by = p_actor;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'reminder_templates', v_school::text,
          jsonb_build_object('template', v_before), jsonb_build_object('template', v_text), p_ip);
  return v_text;
end;
$$;

-- ---------------------------------------------------------------------------
-- Outstanding list (O/M/A), as of today
-- ---------------------------------------------------------------------------
-- months_overdue = whole months since the due date of the oldest unpaid due that is past
-- its due date (0 when nothing is past due yet). due_date = the oldest unpaid due's date.
create or replace function public.outstanding_list(
  p_class uuid default null,
  p_section uuid default null,
  p_route uuid default null,
  p_min_paisa bigint default null,
  p_months_overdue integer default null,
  p_q text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_today date := public.kathmandu_today();
  v_recv uuid;
  v_q text := lower(nullif(btrim(coalesce(p_q, '')), ''));
  v_out jsonb;
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  select a.id into v_recv from public.accounts a
  where a.school_id = v_school and a.system_key = 'student_receivable';

  with bal as (
    select l.party_id as student_id, sum(l.debit_paisa - l.credit_paisa)::bigint as due_paisa
    from public.journal_lines l
    where l.school_id = v_school and l.account_id = v_recv and l.party_type = 'student'
    group by l.party_id
    having sum(l.debit_paisa - l.credit_paisa) > 0
  ),
  od as (
    select d.student_id, min(d.due_date) as due_date,
           min(d.due_date) filter (where d.due_date < v_today) as overdue_since
    from public.dues d
    where d.school_id = v_school and d.status in ('open', 'partial')
      and d.amount_paisa - d.concession_paisa - d.paid_paisa > 0
    group by d.student_id
  ),
  f as (
    select s.id as student_id, s.student_no, s.full_name, s.status::text as status,
           c.name as class_name, c.display_order, sec.name as section_name,
           tr.name as route_name, b.due_paisa, od.due_date,
           case when od.overdue_since is null then 0
                else (extract(year from age(v_today, od.overdue_since)) * 12
                      + extract(month from age(v_today, od.overdue_since)))::integer end as months_overdue,
           g.full_name as guardian_name, g.phone as guardian_phone
    from bal b
    join public.students s on s.id = b.student_id and s.school_id = v_school and s.deleted_at is null
    join public.classes c on c.id = s.class_id
    left join public.sections sec on sec.id = s.section_id
    left join od on od.student_id = s.id
    left join public.student_transport st on st.student_id = s.id and st.status = 'active'
    left join public.transport_routes tr on tr.id = st.route_id
    left join lateral (
      select sg.full_name, coalesce(nullif(btrim(sg.phone), ''), nullif(btrim(sg.alt_phone), '')) as phone
      from public.student_guardians sg
      where sg.student_id = s.id and sg.deleted_at is null
      order by sg.is_primary desc,
               (coalesce(nullif(btrim(sg.phone), ''), nullif(btrim(sg.alt_phone), '')) is null),
               sg.created_at
      limit 1) g on true
    where (p_class is null or s.class_id = p_class)
      and (p_section is null or s.section_id = p_section)
      and (p_route is null or st.route_id = p_route)
      and (p_min_paisa is null or b.due_paisa >= p_min_paisa)
      and (v_q is null or lower(s.full_name) like '%' || v_q || '%' or lower(s.student_no) like '%' || v_q || '%')
  ),
  f2 as (
    select * from f where p_months_overdue is null or f.months_overdue >= p_months_overdue
  ),
  page as (
    select * from f2
    order by due_paisa desc, display_order, class_name, full_name, student_id
    offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)
  )
  select jsonb_build_object(
    'as_of', v_today,
    'total', (select count(*) from f2),
    'total_due_paisa', (select coalesce(sum(due_paisa), 0) from f2),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'student_id', p.student_id, 'student_no', p.student_no, 'full_name', p.full_name,
        'status', p.status, 'class_name', p.class_name, 'section_name', p.section_name,
        'route_name', p.route_name, 'due_paisa', p.due_paisa, 'due_date', p.due_date,
        'months_overdue', p.months_overdue, 'guardian_name', p.guardian_name,
        'guardian_phone', p.guardian_phone,
        'last_reminded_at', lr.reminded_at, 'last_reminded_by', lr.by_name,
        'last_reminded_paisa', lr.amount_paisa, 'reminders_count', lr.n)
        order by p.due_paisa desc, p.display_order, p.class_name, p.full_name, p.student_id)
      from page p
      left join lateral (
        select r.reminded_at, r.amount_paisa, pr.full_name as by_name,
               (select count(*) from public.collection_reminders r2
                where r2.school_id = v_school and r2.student_id = p.student_id) as n
        from public.collection_reminders r
        left join public.profiles pr on pr.user_id = r.reminded_by
        where r.school_id = v_school and r.student_id = p.student_id
        order by r.reminded_at desc, r.id limit 1) lr on true), '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- School name, contact and the template for the message (O/M/A).
create or replace function public.reminder_context()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return (select jsonb_build_object('school_name', s.name, 'school_phone', s.phone,
            'template', public.reminder_template_of(v_school),
            'default_template', public.reminder_default_template(),
            'custom', exists (select 1 from public.reminder_templates t where t.school_id = v_school))
          from public.schools s where s.id = v_school);
end;
$$;

-- One student's reminder data (the student's own row only), for the text and the log.
create or replace function public.reminder_student(p_school uuid, p_student uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'student_id', s.id, 'student_no', s.student_no, 'full_name', s.full_name,
    'due_paisa', public.student_outstanding_paisa(p_school, s.id),
    'due_date', (select min(d.due_date) from public.dues d
                 where d.school_id = p_school and d.student_id = s.id and d.status in ('open', 'partial')
                   and d.amount_paisa - d.concession_paisa - d.paid_paisa > 0),
    'guardian_phone', (select coalesce(nullif(btrim(sg.phone), ''), nullif(btrim(sg.alt_phone), ''))
                       from public.student_guardians sg where sg.student_id = s.id and sg.deleted_at is null
                       order by sg.is_primary desc,
                                (coalesce(nullif(btrim(sg.phone), ''), nullif(btrim(sg.alt_phone), '')) is null),
                                sg.created_at
                       limit 1))
  from public.students s
  where s.id = p_student and s.school_id = p_school and s.deleted_at is null;
$$;

-- ---------------------------------------------------------------------------
-- Log a reminder (O/M/A): the amount is the student's due at this moment.
-- ---------------------------------------------------------------------------
create or replace function public.reminder_log_add(
  p_actor uuid, p_student uuid, p_channel text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_student jsonb;
  v_amount bigint;
  v_row public.collection_reminders;
begin
  if p_channel is null or p_channel not in ('whatsapp', 'copy') then
    raise exception 'choose WhatsApp or copy' using errcode = '22023';
  end if;
  v_student := public.reminder_student(v_school, p_student);
  if v_student is null then
    raise exception 'this student was not found' using errcode = 'P0002';
  end if;
  v_amount := (v_student ->> 'due_paisa')::bigint;
  if v_amount <= 0 then
    raise exception 'NOTHING_DUE: this student has nothing to pay' using errcode = 'P0001';
  end if;
  insert into public.collection_reminders (school_id, student_id, amount_paisa, channel, reminded_by)
  values (v_school, p_student, v_amount, p_channel, p_actor)
  returning * into v_row;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'create', 'collection_reminders', v_row.id::text, null,
          jsonb_build_object('student_id', p_student, 'amount_paisa', v_amount, 'channel', p_channel), p_ip);
  return v_student || jsonb_build_object('id', v_row.id, 'reminded_at', v_row.reminded_at,
                                         'amount_paisa', v_amount, 'channel', p_channel);
end;
$$;

-- Reminder log (O/M/A): newest first in a date range (Nepal days), server-paged.
create or replace function public.reminder_log_list(
  p_from date, p_to date, p_q text default null, p_student uuid default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_q text := lower(nullif(btrim(coalesce(p_q, '')), ''));
  v_from timestamptz := coalesce(p_from, public.kathmandu_today())::timestamp at time zone 'Asia/Kathmandu';
  v_to timestamptz := (coalesce(p_to, public.kathmandu_today()) + 1)::timestamp at time zone 'Asia/Kathmandu';
  v_out jsonb;
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  with f as (
    select r.id, r.reminded_at, r.amount_paisa, r.channel, s.id as student_id, s.student_no, s.full_name,
           c.name as class_name, sec.name as section_name, pr.full_name as by_name
    from public.collection_reminders r
    join public.students s on s.id = r.student_id
    join public.classes c on c.id = s.class_id
    left join public.sections sec on sec.id = s.section_id
    left join public.profiles pr on pr.user_id = r.reminded_by
    where r.school_id = v_school and r.reminded_at >= v_from and r.reminded_at < v_to
      and (p_student is null or r.student_id = p_student)
      and (v_q is null or lower(s.full_name) like '%' || v_q || '%' or lower(s.student_no) like '%' || v_q || '%')
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'total_amount_paisa', (select coalesce(sum(amount_paisa), 0) from f),
    'students', (select count(distinct student_id) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.reminded_at desc, y.id)
      from (select * from f order by reminded_at desc, id
            offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) y),
      '[]'::jsonb))
  into v_out;
  return v_out;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first, then grant only who may call.
-- ---------------------------------------------------------------------------
revoke execute on function public.collection_reminders_block_change() from public, anon, authenticated;
revoke execute on function public.reminder_default_template() from public, anon, authenticated;
revoke execute on function public.reminder_template_of(uuid) from public, anon, authenticated;
revoke execute on function public.reminder_student(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.reminder_template_save(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.reminder_log_add(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.reminder_template_save(uuid, text, text) to service_role;
grant execute on function public.reminder_log_add(uuid, uuid, text, text) to service_role;

revoke execute on function public.outstanding_list(uuid, uuid, uuid, bigint, integer, text, integer, integer)
  from public, anon, authenticated;
revoke execute on function public.reminder_context() from public, anon, authenticated;
revoke execute on function public.reminder_log_list(date, date, text, uuid, integer, integer)
  from public, anon, authenticated;
grant execute on function public.outstanding_list(uuid, uuid, uuid, bigint, integer, text, integer, integer)
  to authenticated;
grant execute on function public.reminder_context() to authenticated;
grant execute on function public.reminder_log_list(date, date, text, uuid, integer, integer) to authenticated;
