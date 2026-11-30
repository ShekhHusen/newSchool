-- T1.7 Employees (PRD FR-5, ARCHITECTURE §4.3, FIELDS §18; Field Sheet approved).
-- Owner and Manager create, edit, deactivate; Accountant views; a Teacher sees only
-- the own row (My Account later). Linking a login is Owner only. Writes go through
-- service-role functions that re-check the actor and write audit (D-072).
-- Address (province to tole) is added by T1.6 together with the lookups; Documents
-- come with the attachments task (owner's answers to the Field Sheet).

create type public.employment_type as enum ('permanent', 'contract', 'part_time', 'daily_wage');

create table public.employees (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  code text not null check (code ~ '^[A-Za-z0-9][A-Za-z0-9._/-]{0,19}$'),
  full_name text not null check (length(btrim(full_name)) between 1 and 200),
  employment_type public.employment_type not null,
  designation text not null check (length(btrim(designation)) between 1 and 100),
  phone text check (phone is null or length(phone) <= 20),
  joined_on date not null,
  status public.user_status not null default 'active',
  status_reason text check (status_reason is null or length(status_reason) <= 300),
  status_date date,
  -- Optional fields (Configure, D-045)
  photo_path text check (photo_path is null or length(photo_path) <= 300),
  date_of_birth date,
  gender text check (gender is null or gender in ('male', 'female', 'other')),
  email text check (email is null or length(email) <= 200),
  qualification text check (qualification is null or length(qualification) <= 200),
  pan_or_citizenship_no text check (pan_or_citizenship_no is null or length(pan_or_citizenship_no) <= 50),
  bank_name text check (bank_name is null or length(bank_name) <= 100),
  bank_account_no text check (bank_account_no is null or length(bank_account_no) <= 40),
  bank_account_name text check (bank_account_name is null or length(bank_account_name) <= 200),
  ssf_pf_no text check (ssf_pf_no is null or length(ssf_pf_no) <= 50),
  emergency_contact_name text check (emergency_contact_name is null or length(emergency_contact_name) <= 200),
  emergency_contact_phone text check (emergency_contact_phone is null or length(emergency_contact_phone) <= 20),
  emergency_contact_relation text check (emergency_contact_relation is null or length(emergency_contact_relation) <= 50),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  deleted_at timestamptz,
  constraint employees_inactive_needs_reason check (
    status = 'active' or (status_reason is not null and status_date is not null))
);

-- Codes are unique per school, ignoring case; a deleted (unused) employee frees its code.
create unique index employees_school_code_key on public.employees (school_id, lower(code))
  where deleted_at is null;
create index employees_school_list_idx on public.employees (school_id, status, lower(full_name), id)
  where deleted_at is null;
create index employees_created_by_idx on public.employees (created_by);
create index employees_updated_by_idx on public.employees (updated_by);
create trigger employees_set_updated_at before update on public.employees
  for each row execute function public.set_updated_at();

-- profiles.employee_id (T1.1) now points at employees; one login per employee.
alter table public.profiles
  add constraint profiles_employee_fkey foreign key (employee_id) references public.employees (id);
create unique index profiles_employee_key on public.profiles (employee_id) where employee_id is not null;

alter table public.employees enable row level security;
revoke all on public.employees from public, anon, authenticated;
grant select on public.employees to authenticated;
grant select, insert, update on public.employees to service_role;

-- Owner, Manager, Accountant: the school's employees. Anyone: the own employee row.
create policy employees_select on public.employees
  for select to authenticated
  using (
    school_id = public.auth_school_id() and deleted_at is null
    and (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')
         or id = (select p.employee_id from public.profiles p where p.user_id = auth.uid()))
  );

-- ---------------------------------------------------------------------------
-- Internal: the actor's school when the actor is active, has set a password and
-- holds one of the roles; raises 42501 otherwise. (Generalises account_owner_school.)
-- ---------------------------------------------------------------------------
create or replace function public.actor_school(p_actor uuid, p_roles public.app_role[])
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid;
begin
  select p.school_id into v_school
  from public.profiles p
  where p.user_id = p_actor and p.status = 'active' and not p.must_change_password
    and exists (select 1 from public.user_roles r
                where r.user_id = p.user_id and r.school_id = p.school_id and r.role = any (p_roles));
  if v_school is null then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return v_school;
end;
$$;

-- Plain-text fields an employee save may set (status, login and audit columns excluded).
create or replace function public.employee_fields()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['code', 'full_name', 'employment_type', 'designation', 'phone', 'joined_on',
    'photo_path', 'date_of_birth', 'gender', 'email', 'qualification', 'pan_or_citizenship_no',
    'bank_name', 'bank_account_no', 'bank_account_name', 'ssf_pf_no',
    'emergency_contact_name', 'emergency_contact_phone', 'emergency_contact_relation'];
$$;

-- ---------------------------------------------------------------------------
-- Create (p_id null) or edit (only the keys present). Values validated by the app.
-- ---------------------------------------------------------------------------
create or replace function public.employee_save(
  p_actor uuid,
  p_id uuid,
  p_values jsonb,
  p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_key text;
  v_id uuid := p_id;
  v_before jsonb;
  v_after jsonb;
  v_row public.employees;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (public.employee_fields())) then
      raise exception 'unknown employee field %', v_key using errcode = '22023';
    end if;
  end loop;
  if p_values ->> 'photo_path' is not null
     and p_values ->> 'photo_path' not like v_school::text || '/employee-%' then
    raise exception 'photo is not in this school''s folder' using errcode = '22023';
  end if;

  if v_id is null then
    v_row := jsonb_populate_record(null::public.employees, p_values);
    insert into public.employees (
      school_id, code, full_name, employment_type, designation, phone, joined_on,
      photo_path, date_of_birth, gender, email, qualification, pan_or_citizenship_no,
      bank_name, bank_account_no, bank_account_name, ssf_pf_no,
      emergency_contact_name, emergency_contact_phone, emergency_contact_relation,
      created_by, updated_by)
    values (
      v_school, v_row.code, v_row.full_name, v_row.employment_type, v_row.designation, v_row.phone,
      v_row.joined_on, v_row.photo_path, v_row.date_of_birth, v_row.gender, v_row.email,
      v_row.qualification, v_row.pan_or_citizenship_no, v_row.bank_name, v_row.bank_account_no,
      v_row.bank_account_name, v_row.ssf_pf_no, v_row.emergency_contact_name,
      v_row.emergency_contact_phone, v_row.emergency_contact_relation, p_actor, p_actor)
    returning id into v_id;
    v_before := null;
  else
    select to_jsonb(e) into v_before from public.employees e
    where e.id = v_id and e.school_id = v_school and e.deleted_at is null;
    if v_before is null then
      raise exception 'employee not found' using errcode = 'P0002';
    end if;
    -- jsonb_populate_record over the current row: only the given keys change.
    select * into v_row from jsonb_populate_record(
      (select e from public.employees e where e.id = v_id), p_values);
    update public.employees e set
      code = v_row.code, full_name = v_row.full_name, employment_type = v_row.employment_type,
      designation = v_row.designation, phone = v_row.phone, joined_on = v_row.joined_on,
      photo_path = v_row.photo_path, date_of_birth = v_row.date_of_birth, gender = v_row.gender,
      email = v_row.email, qualification = v_row.qualification,
      pan_or_citizenship_no = v_row.pan_or_citizenship_no, bank_name = v_row.bank_name,
      bank_account_no = v_row.bank_account_no, bank_account_name = v_row.bank_account_name,
      ssf_pf_no = v_row.ssf_pf_no, emergency_contact_name = v_row.emergency_contact_name,
      emergency_contact_phone = v_row.emergency_contact_phone,
      emergency_contact_relation = v_row.emergency_contact_relation, updated_by = p_actor
    where e.id = v_id;
  end if;

  select to_jsonb(e) into v_after from public.employees e where e.id = v_id;
  -- Audit only the fields that changed (all of them on create).
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(public.employee_fields()) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end,
            'employees', v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- Deactivate (reason and date required) or reactivate.
create or replace function public.employee_set_status(
  p_actor uuid,
  p_id uuid,
  p_status public.user_status,
  p_reason text,
  p_date date,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_old public.employees;
begin
  select * into v_old from public.employees
  where id = p_id and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'employee not found' using errcode = 'P0002';
  end if;
  if p_status = 'inactive' and length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason' using errcode = '22023';
  end if;
  if p_date is null then
    raise exception 'give the date' using errcode = '22023';
  end if;
  if v_old.status = p_status then
    return;
  end if;
  update public.employees
  set status = p_status, status_reason = nullif(btrim(coalesce(p_reason, '')), ''),
      status_date = p_date, updated_by = p_actor
  where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_status = 'inactive' then 'deactivate' else 'reactivate' end,
          'employees', p_id::text,
          jsonb_build_object('status', v_old.status, 'status_reason', v_old.status_reason,
                             'status_date', v_old.status_date),
          jsonb_build_object('status', p_status, 'status_reason', nullif(btrim(coalesce(p_reason, '')), ''),
                             'status_date', p_date), p_ip);
end;
$$;

-- Links or unlinks a login (Owner only). One login per employee, same school.
create or replace function public.employee_link_login(
  p_actor uuid,
  p_id uuid,
  p_user_id uuid,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_before uuid;
begin
  if not exists (select 1 from public.employees
                 where id = p_id and school_id = v_school and deleted_at is null) then
    raise exception 'employee not found' using errcode = 'P0002';
  end if;
  select user_id into v_before from public.profiles where employee_id = p_id;
  if p_user_id is not null then
    if not exists (select 1 from public.profiles where user_id = p_user_id and school_id = v_school) then
      raise exception 'login not found' using errcode = 'P0002';
    end if;
    if exists (select 1 from public.profiles
               where user_id = p_user_id and employee_id is not null and employee_id <> p_id) then
      raise exception 'this login is already linked to another employee' using errcode = '23514';
    end if;
  end if;
  if v_before is not distinct from p_user_id then
    return;
  end if;
  update public.profiles set employee_id = null where employee_id = p_id;
  if p_user_id is not null then
    update public.profiles set employee_id = p_id where user_id = p_user_id;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'link_login', 'employees', p_id::text,
          jsonb_build_object('user_id', v_before), jsonb_build_object('user_id', p_user_id), p_ip);
end;
$$;

-- Delete only an unused employee (D-030); used ones are deactivated instead. Later
-- tasks add their references (class teacher, attendance, salary) to this check.
create or replace function public.employee_delete(p_actor uuid, p_id uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
begin
  select to_jsonb(e) into v_row from public.employees e
  where e.id = p_id and e.school_id = v_school and e.deleted_at is null;
  if v_row is null then
    raise exception 'employee not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.profiles where employee_id = p_id) then
    raise exception 'this employee is in use (linked login); deactivate instead' using errcode = '23514';
  end if;
  update public.employees set deleted_at = now(), updated_by = p_actor where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'delete', 'employees', p_id::text,
          jsonb_build_object('code', v_row ->> 'code', 'full_name', v_row ->> 'full_name'), null, p_ip);
end;
$$;

-- Paged list for Owner, Manager and Accountant; null for others.
create or replace function public.list_employees(
  p_q text default null,
  p_status public.user_status default null,
  p_type public.employment_type default null,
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
  v_q text := nullif(lower(btrim(coalesce(p_q, ''))), '');
begin
  if v_school is null
     or not (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')) then
    return null;
  end if;
  return (
    with filtered as (
      select e.*
      from public.employees e
      where e.school_id = v_school and e.deleted_at is null
        and (p_status is null or e.status = p_status)
        and (p_type is null or e.employment_type = p_type)
        and (v_q is null or lower(e.full_name) like '%' || v_q || '%'
             or lower(e.code) like '%' || v_q || '%'
             or coalesce(e.phone, '') like '%' || v_q || '%'
             or lower(e.designation) like '%' || v_q || '%')
    ),
    page as (
      select f.* from filtered f
      order by f.status, lower(f.full_name), f.id
      offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)
    )
    select jsonb_build_object(
      'rows', coalesce((
        select jsonb_agg(to_jsonb(pg) - 'school_id' - 'created_by' - 'updated_by' - 'deleted_at'
                         || jsonb_build_object('login_username', p.username)
                         order by pg.status, lower(pg.full_name), pg.id)
        from page pg left join public.profiles p on p.employee_id = pg.id), '[]'::jsonb),
      'total', (select count(*) from filtered)
    )
  );
end;
$$;

-- Suggests the next code: highest number among "EMP-0001"-style codes plus one.
create or replace function public.employee_next_code()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select 'EMP-' || lpad((coalesce(max((substring(code from '^EMP-(\d{1,9})$'))::bigint), 0) + 1)::text, 4, '0')
  from public.employees
  where school_id = public.auth_school_id();
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.actor_school(uuid, public.app_role[]) from public, anon, authenticated, service_role;
revoke execute on function public.employee_fields() from public, anon, authenticated;
grant execute on function public.employee_fields() to service_role;

revoke execute on function public.employee_save(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.employee_set_status(uuid, uuid, public.user_status, text, date, text)
  from public, anon, authenticated;
revoke execute on function public.employee_link_login(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.employee_delete(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.employee_save(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.employee_set_status(uuid, uuid, public.user_status, text, date, text)
  to service_role;
grant execute on function public.employee_link_login(uuid, uuid, uuid, text) to service_role;
grant execute on function public.employee_delete(uuid, uuid, text) to service_role;

revoke execute on function public.list_employees(text, public.user_status, public.employment_type, integer, integer)
  from public, anon;
revoke execute on function public.employee_next_code() from public, anon;
grant execute on function public.list_employees(text, public.user_status, public.employment_type, integer, integer)
  to authenticated;
grant execute on function public.employee_next_code() to authenticated;
