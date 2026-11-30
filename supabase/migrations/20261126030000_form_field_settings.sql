-- T0.8b Field configuration (D-045, ARCHITECTURE §20).
-- form_field_settings: per-school overrides of the code registry
-- (src/config/form-fields.ts). Read by every signed-in user of the school (forms
-- need it); written only through save_form_field_settings(), which the PUT route
-- calls with the service role after checking the D-045 role for that screen
-- (the screen's area lives in the code registry, D-076).
--
-- dev_demo_contacts: development-only demo data for the Configure check (D-066,
-- D-076). Its endpoints answer 404 in production; the table stays empty there.

create table public.form_field_settings (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  screen text not null check (screen ~ '^[a-z][a-z0-9_]{1,62}$'),
  field_key text not null check (field_key ~ '^[a-z][a-z0-9_]{0,62}$'),
  enabled boolean not null default true,
  required boolean not null default false,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint form_field_settings_key unique (school_id, screen, field_key),
  -- A hidden field cannot be required.
  constraint form_field_settings_required_needs_enabled check (enabled or not required)
);

create index form_field_settings_created_by_idx on public.form_field_settings (created_by);
create index form_field_settings_updated_by_idx on public.form_field_settings (updated_by);
create trigger form_field_settings_set_updated_at before update on public.form_field_settings
  for each row execute function public.set_updated_at();

alter table public.form_field_settings enable row level security;
revoke all on public.form_field_settings from public, anon, authenticated;
grant select on public.form_field_settings to authenticated;
grant select, insert, update on public.form_field_settings to service_role;

create policy form_field_settings_select on public.form_field_settings
  for select to authenticated
  using (school_id = public.auth_school_id());

-- Saves the given optional fields of one screen for the actor's school and writes one
-- audit entry with before/after. p_rows: [{ "key": "phone", "enabled": true,
-- "required": false }, ...]. The route has already checked the actor's role for this
-- screen and that every key is an optional field of it; here we re-check that the
-- actor is an active Owner, Manager or Accountant (Teachers never configure).
create or replace function public.save_form_field_settings(
  p_user_id uuid,
  p_screen text,
  p_rows jsonb,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid;
  v_before jsonb;
  v_after jsonb;
begin
  select p.school_id into v_school
  from public.profiles p
  where p.user_id = p_user_id and p.status = 'active' and not p.must_change_password;
  if v_school is null or not exists (
    select 1 from public.user_roles r
    where r.user_id = p_user_id and r.school_id = v_school
      and r.role in ('owner', 'manager', 'accountant')
  ) then
    raise exception 'not allowed to configure fields' using errcode = '42501';
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'no fields given' using errcode = '22023';
  end if;

  select coalesce(jsonb_object_agg(f.field_key,
           jsonb_build_object('enabled', f.enabled, 'required', f.required)), '{}'::jsonb)
  into v_before
  from public.form_field_settings f
  where f.school_id = v_school and f.screen = p_screen;

  insert into public.form_field_settings (school_id, screen, field_key, enabled, required,
                                          created_by, updated_by)
  select v_school, p_screen, r.key, r.enabled, r.enabled and r.required, p_user_id, p_user_id
  from jsonb_to_recordset(p_rows) as r(key text, enabled boolean, required boolean)
  on conflict (school_id, screen, field_key) do update
    set enabled = excluded.enabled,
        required = excluded.required,
        updated_by = excluded.updated_by;

  select jsonb_object_agg(f.field_key,
           jsonb_build_object('enabled', f.enabled, 'required', f.required))
  into v_after
  from public.form_field_settings f
  where f.school_id = v_school and f.screen = p_screen;

  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_user_id, 'update', 'form_field_settings', p_screen, v_before, v_after, p_ip);
end;
$$;

revoke execute on function public.save_form_field_settings(uuid, text, jsonb, text)
  from public, anon, authenticated;
grant execute on function public.save_form_field_settings(uuid, text, jsonb, text) to service_role;

-- ---------------------------------------------------------------------------
-- Development-only demo screen (D-076)
-- ---------------------------------------------------------------------------
create table public.dev_demo_contacts (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  phone text check (phone is null or length(phone) <= 20),
  email text check (email is null or length(email) <= 200),
  note text check (note is null or length(note) <= 500),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index dev_demo_contacts_school_created_idx
  on public.dev_demo_contacts (school_id, created_at desc, id desc);
create index dev_demo_contacts_created_by_idx on public.dev_demo_contacts (created_by);
create trigger dev_demo_contacts_set_updated_at before update on public.dev_demo_contacts
  for each row execute function public.set_updated_at();

alter table public.dev_demo_contacts enable row level security;
revoke all on public.dev_demo_contacts from public, anon, authenticated;
grant select on public.dev_demo_contacts to authenticated;
grant select, insert, update on public.dev_demo_contacts to service_role;

create policy dev_demo_contacts_select on public.dev_demo_contacts
  for select to authenticated
  using (school_id = public.auth_school_id() and deleted_at is null);
