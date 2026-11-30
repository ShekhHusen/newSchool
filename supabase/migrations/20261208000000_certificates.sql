-- T3.7 Certificates (FIELDS Entries §27, §20; D-055, D-108, D-115).
-- - certificates: character certificate and transfer certificate (TC), numbered from
--   Number Series (character_certificate, transfer_certificate; gap-free), with a
--   snapshot of the student data printed on them (one full name). Issued or void.
-- - certificate_prints: every print and reprint (who, when) = reprint history.
-- - TC: Owner only, typed confirmation (the student number) and a reason; it moves the
--   student to inactive (reason TC issued) through student_deactivate. Voiding a TC
--   keeps the student inactive (re-admission is its own action). Nothing is deleted.
-- Writes: service role with the role check inside; reads: O/M, checked inside.

create table public.certificates (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  kind text not null check (kind in ('character', 'transfer')),
  certificate_no text not null check (length(certificate_no) between 1 and 40),
  student_id uuid not null references public.students (id),
  issued_on date not null,
  issued_by uuid references auth.users (id),
  status text not null default 'issued' check (status in ('issued', 'void')),
  reason text check (reason is null or length(reason) <= 300),
  snapshot jsonb not null,
  void_reason text check (void_reason is null or length(void_reason) <= 300),
  voided_by uuid references auth.users (id),
  voided_at timestamptz,
  created_at timestamptz not null default now(),
  constraint certificates_no_key unique (school_id, kind, certificate_no)
);
create index certificates_school_list_idx on public.certificates (school_id, issued_on desc, id);
create index certificates_student_idx on public.certificates (student_id);
create index certificates_issued_by_idx on public.certificates (issued_by);
create index certificates_voided_by_idx on public.certificates (voided_by);

create table public.certificate_prints (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  certificate_id uuid not null references public.certificates (id),
  printed_by uuid references auth.users (id),
  printed_at timestamptz not null default now()
);
create index certificate_prints_certificate_idx on public.certificate_prints (certificate_id, printed_at);
create index certificate_prints_school_idx on public.certificate_prints (school_id);
create index certificate_prints_printed_by_idx on public.certificate_prints (printed_by);

alter table public.certificates enable row level security;
alter table public.certificate_prints enable row level security;
revoke all on public.certificates, public.certificate_prints from public, anon, authenticated;
grant select on public.certificates, public.certificate_prints to authenticated;
grant select, insert, update on public.certificates, public.certificate_prints to service_role;
create policy certificates_select on public.certificates for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));
create policy certificate_prints_select on public.certificate_prints for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- Snapshot of what a certificate prints about the student (internal).
create or replace function public.certificate_snapshot(p_student uuid, p_fields jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
      'full_name', s.full_name, 'student_no', s.student_no, 'date_of_birth', s.date_of_birth,
      'gender', s.gender, 'joined_on', s.joined_on, 'class_name', c.name, 'section_name', sec.name,
      'roll_no', s.roll_no,
      'father_name', (select g.full_name from public.student_guardians g where g.student_id = s.id
                      and g.relation = 'father' order by g.is_primary desc limit 1),
      'mother_name', (select g.full_name from public.student_guardians g where g.student_id = s.id
                      and g.relation = 'mother' order by g.is_primary desc limit 1),
      'academic_year', (select a.label_bs from public.academic_years a where a.school_id = s.school_id
                        and public.kathmandu_today() between a.start_date and a.end_date))
    || coalesce(p_fields, '{}'::jsonb)
  from public.students s
  join public.classes c on c.id = s.class_id
  left join public.sections sec on sec.id = s.section_id
  where s.id = p_student;
$$;

-- Only these optional fields (Configure, FIELDS §27) may be typed; short plain text.
create or replace function public.certificate_fields(p_fields jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_key text;
begin
  if p_fields is null then
    return '{}'::jsonb;
  end if;
  if jsonb_typeof(p_fields) <> 'object' then
    raise exception 'certificate fields must be an object' using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_fields) loop
    if not (v_key = any (array['conduct_remark', 'date_of_leaving', 'last_class_attended',
                                'reason_for_leaving', 'purpose'])) then
      raise exception 'unknown certificate field %', v_key using errcode = '22023';
    end if;
    if length(coalesce(p_fields ->> v_key, '')) > 300 then
      raise exception 'certificate field % is too long', v_key using errcode = '22023';
    end if;
  end loop;
  return jsonb_strip_nulls(p_fields);
end;
$$;

create or replace function public.certificate_issue_character(
  p_actor uuid,
  p_student uuid,
  p_issued_on date,
  p_fields jsonb default null,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_id uuid;
  v_no text;
begin
  if not exists (select 1 from public.students where id = p_student and school_id = v_school and deleted_at is null) then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if p_issued_on is null or p_issued_on > public.kathmandu_today() then
    raise exception 'the issue date cannot be in the future' using errcode = '22023';
  end if;
  v_no := public.next_document_no(v_school, 'character_certificate', p_issued_on);
  insert into public.certificates (school_id, kind, certificate_no, student_id, issued_on, issued_by, snapshot)
  values (v_school, 'character', v_no, p_student, p_issued_on, p_actor,
          public.certificate_snapshot(p_student, public.certificate_fields(p_fields)))
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'issue', 'certificates', v_id::text,
          jsonb_build_object('kind', 'character', 'certificate_no', v_no, 'student_id', p_student), p_ip);
  return v_id;
end;
$$;

-- TC: Owner, typed confirmation = the student number, a reason; the student goes inactive.
create or replace function public.certificate_issue_tc(
  p_actor uuid,
  p_student uuid,
  p_issued_on date,
  p_date_of_leaving date,
  p_reason text,
  p_confirm text,
  p_fields jsonb default null,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_student public.students;
  v_id uuid;
  v_no text;
  v_fields jsonb;
begin
  select * into v_student from public.students
  where id = p_student and school_id = v_school and deleted_at is null for update;
  if v_student.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_student.status <> 'active' then
    raise exception 'this student is already inactive' using errcode = '23514';
  end if;
  if coalesce(btrim(p_confirm), '') <> v_student.student_no then
    raise exception 'type the student number % to confirm', v_student.student_no using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give the reason for the transfer certificate' using errcode = '22023';
  end if;
  if p_issued_on is null or p_date_of_leaving is null or p_issued_on > public.kathmandu_today()
     or p_date_of_leaving < v_student.joined_on then
    raise exception 'check the issue date and the date of leaving' using errcode = '22023';
  end if;
  v_fields := public.certificate_fields(p_fields)
    || jsonb_build_object('date_of_leaving', p_date_of_leaving, 'reason_for_leaving', btrim(p_reason));
  v_no := public.next_document_no(v_school, 'transfer_certificate', p_issued_on);
  insert into public.certificates (school_id, kind, certificate_no, student_id, issued_on, issued_by, reason, snapshot)
  values (v_school, 'transfer', v_no, p_student, p_issued_on, p_actor, btrim(p_reason),
          public.certificate_snapshot(p_student, v_fields))
  returning id into v_id;
  perform public.student_deactivate(p_actor, p_student, 'tc_issued', p_date_of_leaving, btrim(p_reason), v_no, p_ip);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'issue', 'certificates', v_id::text,
          jsonb_build_object('kind', 'transfer', 'certificate_no', v_no, 'student_id', p_student,
                             'reason', btrim(p_reason), 'date_of_leaving', p_date_of_leaving), p_ip);
  return v_id;
end;
$$;

-- Void (Owner, reason). The number stays used; a voided TC does not re-admit.
create or replace function public.certificate_void(p_actor uuid, p_id uuid, p_reason text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_cert public.certificates;
begin
  select * into v_cert from public.certificates where id = p_id and school_id = v_school;
  if v_cert.id is null then
    raise exception 'certificate not found' using errcode = 'P0002';
  end if;
  if v_cert.status = 'void' then
    raise exception 'this certificate is already void' using errcode = '23514';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason' using errcode = '22023';
  end if;
  update public.certificates set status = 'void', void_reason = btrim(p_reason), voided_by = p_actor,
    voided_at = now() where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'void', 'certificates', p_id::text, jsonb_build_object('status', 'issued'),
          jsonb_build_object('status', 'void', 'reason', btrim(p_reason)), p_ip);
end;
$$;

-- Register: every certificate, newest first, filter by kind and text, paged (O/M).
create or replace function public.certificates_register(
  p_kind text default null, p_q text default null, p_offset integer default 0, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with sc as (select public.academic_reader_school() as id),
  f as (
    select c.id, c.kind, c.certificate_no, c.issued_on, c.status, c.reason, c.void_reason,
           c.snapshot ->> 'full_name' as full_name, c.snapshot ->> 'student_no' as student_no,
           c.snapshot ->> 'class_name' as class_name, p.full_name as issued_by_name,
           (select count(*) from public.certificate_prints x where x.certificate_id = c.id) as prints,
           (select max(x.printed_at) from public.certificate_prints x where x.certificate_id = c.id) as last_printed_at
    from sc
    join public.certificates c on c.school_id = sc.id
    left join public.profiles p on p.user_id = c.issued_by
    where (p_kind is null or c.kind = p_kind)
      and (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(c.certificate_no) like '%' || lower(btrim(p_q)) || '%'
           or lower(c.snapshot ->> 'full_name') like '%' || lower(btrim(p_q)) || '%'
           or lower(c.snapshot ->> 'student_no') like '%' || lower(btrim(p_q)) || '%')
  )
  select case when (select id from sc) is null then null else jsonb_build_object(
    'total', (select count(*) from f),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) - 'o' order by x.o)
             from (select f.*, row_number() over (order by f.issued_on desc, f.certificate_no desc, f.id) o
                   from f order by o
                   offset greatest(coalesce(p_offset, 0), 0)
                   limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb)) end;
$$;

-- One certificate to print (O/M). Each call is a print: history row + audit.
create or replace function public.certificate_print(p_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_cert public.certificates;
  v_count integer;
begin
  if v_school is null then
    return null;
  end if;
  select * into v_cert from public.certificates where id = p_id and school_id = v_school;
  if v_cert.id is null then
    return null;
  end if;
  insert into public.certificate_prints (school_id, certificate_id, printed_by) values (v_school, p_id, auth.uid());
  select count(*) into v_count from public.certificate_prints where certificate_id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), case when v_count = 1 then 'print' else 'reprint' end, 'certificates', p_id::text,
          jsonb_build_object('certificate_no', v_cert.certificate_no, 'print_no', v_count));
  return jsonb_build_object(
    'id', v_cert.id, 'kind', v_cert.kind, 'certificate_no', v_cert.certificate_no,
    'issued_on', v_cert.issued_on, 'status', v_cert.status, 'reason', v_cert.reason,
    'snapshot', v_cert.snapshot, 'print_no', v_count,
    'school', (select jsonb_build_object('name', s.name, 'address', s.address, 'phone', s.phone,
                 'registration_no', s.registration_no, 'school_code', s.school_code,
                 'principal_name', s.principal_name, 'principal_designation', s.principal_designation)
               from public.schools s where s.id = v_school));
end;
$$;

revoke execute on function public.certificate_snapshot(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.certificate_fields(jsonb) from public, anon, authenticated;
revoke execute on function public.certificate_issue_character(uuid, uuid, date, jsonb, text) from public, anon, authenticated;
revoke execute on function public.certificate_issue_tc(uuid, uuid, date, date, text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function public.certificate_void(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.certificates_register(text, text, integer, integer) from public, anon, authenticated;
revoke execute on function public.certificate_print(uuid) from public, anon, authenticated;
grant execute on function public.certificate_issue_character(uuid, uuid, date, jsonb, text) to service_role;
grant execute on function public.certificate_issue_tc(uuid, uuid, date, date, text, text, jsonb, text) to service_role;
grant execute on function public.certificate_void(uuid, uuid, text, text) to service_role;
grant execute on function public.certificates_register(text, text, integer, integer) to authenticated;
grant execute on function public.certificate_print(uuid) to authenticated;
