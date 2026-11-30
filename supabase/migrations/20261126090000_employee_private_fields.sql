-- Employee private fields (owner request before T1.8, D-081):
-- pan_or_citizenship_no, bank_name, bank_account_no, bank_account_name, ssf_pf_no are
-- readable only by the Owner, the Accountant and the employee themself, at the database
-- level; their values are masked in audit_logs.
-- - Column privileges: signed-in users may SELECT every employees column except these
--   five. A column added later is not readable until a migration grants it.
-- - employee_private_fields(id): the five values for O/A or the employee; null otherwise.
-- - list_employees(): leaves the five keys out unless the caller is O/A.
-- - employee_save(): only an Owner or Accountant actor may set them; audit shows "***".
-- Existing audit rows are not rewritten (audit_logs is insert-only).

revoke select on public.employees from authenticated;
grant select (
  id, school_id, code, full_name, employment_type, designation, phone, joined_on,
  status, status_reason, status_date, photo_path, date_of_birth, gender, email,
  qualification, emergency_contact_name, emergency_contact_phone, emergency_contact_relation,
  province_id, district_id, municipality_id, ward_no, tole,
  created_at, created_by, updated_at, updated_by, deleted_at
) on public.employees to authenticated;

create or replace function public.employee_private_keys()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['pan_or_citizenship_no', 'bank_name', 'bank_account_no', 'bank_account_name', 'ssf_pf_no'];
$$;

-- Replaces the values of private keys present in p_row with "***" (audit).
create or replace function public.mask_employee_private(p_row jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case when p_row is null then null else (
    select p_row || coalesce(jsonb_object_agg(k, '***'), '{}'::jsonb)
    from unnest(public.employee_private_keys()) as k
    where p_row ? k and p_row -> k <> 'null'::jsonb
  ) end;
$$;

-- Owner or Accountant of the employee's school, or the employee's own login.
create or replace function public.can_read_employee_private(p_employee_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.employees e
    where e.id = p_employee_id and e.school_id = public.auth_school_id() and e.deleted_at is null
      and (public.has_role('owner') or public.has_role('accountant')
           or e.id = (select p.employee_id from public.profiles p where p.user_id = auth.uid()))
  );
$$;

create or replace function public.employee_private_fields(p_employee_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.can_read_employee_private(p_employee_id) then (
    select jsonb_build_object(
      'pan_or_citizenship_no', e.pan_or_citizenship_no, 'bank_name', e.bank_name,
      'bank_account_no', e.bank_account_no, 'bank_account_name', e.bank_account_name,
      'ssf_pf_no', e.ssf_pf_no)
    from public.employees e where e.id = p_employee_id) end;
$$;

-- list_employees (T1.7) without the private keys for Managers.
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
  v_hide text[] := array['school_id', 'created_by', 'updated_by', 'deleted_at'];
begin
  if v_school is null
     or not (public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')) then
    return null;
  end if;
  if not (public.has_role('owner') or public.has_role('accountant')) then
    v_hide := v_hide || public.employee_private_keys();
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
        select jsonb_agg((to_jsonb(pg) - v_hide) || jsonb_build_object('login_username', p.username)
                         order by pg.status, lower(pg.full_name), pg.id)
        from page pg left join public.profiles p on p.employee_id = pg.id), '[]'::jsonb),
      'total', (select count(*) from filtered)
    )
  );
end;
$$;

-- employee_save (T1.6 version) with: private keys only from an Owner/Accountant actor,
-- and masked values in the audit entry.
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
  if p_values ?| public.employee_private_keys() and not exists (
       select 1 from public.user_roles r
       where r.user_id = p_actor and r.school_id = v_school and r.role in ('owner', 'accountant')) then
    raise exception 'only the Owner or Accountant can set PAN, bank and SSF/PF details'
      using errcode = '42501';
  end if;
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
      province_id, district_id, municipality_id, ward_no, tole, created_by, updated_by)
    values (
      v_school, v_row.code, v_row.full_name, v_row.employment_type, v_row.designation, v_row.phone,
      v_row.joined_on, v_row.photo_path, v_row.date_of_birth, v_row.gender, v_row.email,
      v_row.qualification, v_row.pan_or_citizenship_no, v_row.bank_name, v_row.bank_account_no,
      v_row.bank_account_name, v_row.ssf_pf_no, v_row.emergency_contact_name,
      v_row.emergency_contact_phone, v_row.emergency_contact_relation,
      v_row.province_id, v_row.district_id, v_row.municipality_id, v_row.ward_no, v_row.tole,
      p_actor, p_actor)
    returning id into v_id;
    v_before := null;
  else
    select to_jsonb(e) into v_before from public.employees e
    where e.id = v_id and e.school_id = v_school and e.deleted_at is null;
    if v_before is null then
      raise exception 'employee not found' using errcode = 'P0002';
    end if;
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
      emergency_contact_relation = v_row.emergency_contact_relation,
      province_id = v_row.province_id, district_id = v_row.district_id,
      municipality_id = v_row.municipality_id, ward_no = v_row.ward_no, tole = v_row.tole,
      updated_by = p_actor
    where e.id = v_id;
  end if;

  select to_jsonb(e) into v_after from public.employees e where e.id = v_id;
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(public.employee_fields()) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end,
            'employees', v_id::text,
            case when p_id is null then null else public.mask_employee_private(v_before) end,
            public.mask_employee_private(v_after), p_ip);
  end if;
  return v_id;
end;
$$;

-- Grants (D-072)
revoke execute on function public.employee_private_keys() from public, anon, authenticated;
revoke execute on function public.mask_employee_private(jsonb) from public, anon, authenticated;
revoke execute on function public.can_read_employee_private(uuid) from public, anon, authenticated, service_role;
grant execute on function public.employee_private_keys() to service_role;
grant execute on function public.mask_employee_private(jsonb) to service_role;

revoke execute on function public.employee_private_fields(uuid) from public, anon;
grant execute on function public.employee_private_fields(uuid) to authenticated;
