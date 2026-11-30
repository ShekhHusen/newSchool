-- T1.8 Students and admission (PRD FR-2 to FR-4, ARCHITECTURE §4.3, FIELDS §15-17, 19-22).
-- - students, student_guardians, families, student_status_history; school_id + RLS.
-- - Student number: unique per school ignoring case, never reused, never edited (trigger).
-- - Reading: O/M/A the whole school; a Teacher only students of classes where they are
--   class teacher (of the section) or teach a subject (SECURITY §3).
-- - Restricted columns (SECURITY §5, owner rule for T1.8, like D-081): birth certificate
--   no., IEMIS code, blood group, medical notes, emergency contact. Signed-in users get
--   SELECT on every other column only; the values come through student_private_fields(id)
--   for Owner and Manager. They are masked ("***") in audit_logs.
-- - Writes (O/M) go through service-role functions that re-check the actor and audit.

create type public.student_inactive_reason as enum ('left', 'tc_issued', 'passed_out');
create type public.guardian_relation as enum ('father', 'mother', 'grandfather', 'other');

create table public.families (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  label text not null check (length(btrim(label)) between 1 and 200),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create index families_school_idx on public.families (school_id);
create index families_created_by_idx on public.families (created_by);
create index families_updated_by_idx on public.families (updated_by);

create table public.students (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_no text not null check (student_no ~ '^[A-Za-z0-9][A-Za-z0-9._/-]{0,29}$'),
  joined_on date not null,
  iemis_code text check (iemis_code is null or length(iemis_code) <= 30),
  roll_no smallint check (roll_no is null or roll_no between 1 and 9999),
  class_id uuid not null references public.classes (id),
  section_id uuid references public.sections (id),
  status public.user_status not null default 'active',
  status_reason public.student_inactive_reason,
  status_note text check (status_note is null or length(status_note) <= 300),
  status_date date,
  tc_no text check (tc_no is null or length(tc_no) <= 30),
  -- Personal
  birth_certificate_no text check (birth_certificate_no is null or length(birth_certificate_no) <= 50),
  full_name text not null check (length(btrim(full_name)) between 1 and 200),
  gender text check (gender is null or gender in ('male', 'female', 'other')),
  date_of_birth date,
  blood_group text check (blood_group is null or blood_group in ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-')),
  province_id smallint references public.provinces (id),
  district_id smallint references public.districts (id),
  municipality_id integer references public.municipalities (id),
  ward_no smallint check (ward_no is null or ward_no between 1 and 35),
  tole text check (tole is null or length(tole) <= 100),
  -- Accounts (posted to the ledger by the opening-balance task, T1.11)
  old_ledger_name text check (old_ledger_name is null or length(old_ledger_name) <= 200),
  opening_date date,
  opening_balance_paisa bigint not null default 0,
  -- Linked
  family_id uuid references public.families (id),
  -- Optional fields (Configure, D-045)
  photo_path text check (photo_path is null or length(photo_path) <= 300),
  previous_school text check (previous_school is null or length(previous_school) <= 200),
  previous_class text check (previous_class is null or length(previous_class) <= 50),
  nationality text check (nationality is null or length(nationality) <= 50),
  residence_type text check (residence_type is null or residence_type in ('day_scholar', 'hostel')),
  emergency_contact_name text check (emergency_contact_name is null or length(emergency_contact_name) <= 200),
  emergency_contact_phone text check (emergency_contact_phone is null or length(emergency_contact_phone) <= 20),
  emergency_contact_relation text check (emergency_contact_relation is null or length(emergency_contact_relation) <= 50),
  medical_notes text check (medical_notes is null or length(medical_notes) <= 1000),
  documents_received text check (documents_received is null or length(documents_received) <= 500),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  deleted_at timestamptz,
  constraint students_inactive_needs_reason check (
    status = 'active' or (status_reason is not null and status_date is not null)),
  constraint students_address_consistent check (
    public.address_is_consistent(province_id, district_id, municipality_id))
);

-- Never reused: the index has no deleted_at filter.
create unique index students_school_no_key on public.students (school_id, lower(student_no));
create index students_school_list_idx on public.students (school_id, status, class_id, section_id, roll_no, lower(full_name), id)
  where deleted_at is null;
create index students_school_name_idx on public.students (school_id, lower(full_name)) where deleted_at is null;
create index students_class_idx on public.students (class_id);
create index students_section_idx on public.students (section_id);
create index students_family_idx on public.students (family_id);
create index students_province_idx on public.students (province_id);
create index students_district_idx on public.students (district_id);
create index students_municipality_idx on public.students (municipality_id);
create index students_created_by_idx on public.students (created_by);
create index students_updated_by_idx on public.students (updated_by);

create table public.student_guardians (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  relation public.guardian_relation not null,
  full_name text not null check (length(btrim(full_name)) between 1 and 200),
  phone text check (phone is null or length(phone) <= 20),
  email text check (email is null or length(email) <= 200),
  province_id smallint references public.provinces (id),
  district_id smallint references public.districts (id),
  municipality_id integer references public.municipalities (id),
  ward_no smallint check (ward_no is null or ward_no between 1 and 35),
  tole text check (tole is null or length(tole) <= 100),
  is_primary boolean not null default false,
  occupation text check (occupation is null or length(occupation) <= 100),
  alt_phone text check (alt_phone is null or length(alt_phone) <= 20),
  is_emergency_contact boolean,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  deleted_at timestamptz,
  constraint student_guardians_address_consistent check (
    public.address_is_consistent(province_id, district_id, municipality_id))
);
create index student_guardians_student_idx on public.student_guardians (student_id) where deleted_at is null;
create index student_guardians_school_idx on public.student_guardians (school_id);
create index student_guardians_match_idx on public.student_guardians (school_id, lower(full_name)) where deleted_at is null;
create index student_guardians_province_idx on public.student_guardians (province_id);
create index student_guardians_district_idx on public.student_guardians (district_id);
create index student_guardians_municipality_idx on public.student_guardians (municipality_id);
create index student_guardians_created_by_idx on public.student_guardians (created_by);
create index student_guardians_updated_by_idx on public.student_guardians (updated_by);
create unique index student_guardians_one_primary on public.student_guardians (student_id)
  where is_primary and deleted_at is null;

-- Admission, deactivation (TC, left, passed out) and re-admission, never edited.
create table public.student_status_history (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  student_id uuid not null references public.students (id),
  event text not null check (event in ('admitted', 'deactivated', 'readmitted')),
  status public.user_status not null,
  reason public.student_inactive_reason,
  note text check (note is null or length(note) <= 300),
  event_date date not null,
  class_id uuid references public.classes (id),
  section_id uuid references public.sections (id),
  roll_no smallint,
  tc_no text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create index student_status_history_student_idx on public.student_status_history (student_id, id);
create index student_status_history_school_idx on public.student_status_history (school_id);
create index student_status_history_class_idx on public.student_status_history (class_id);
create index student_status_history_section_idx on public.student_status_history (section_id);
create index student_status_history_created_by_idx on public.student_status_history (created_by);

create trigger families_set_updated_at before update on public.families
  for each row execute function public.set_updated_at();
create trigger students_set_updated_at before update on public.students
  for each row execute function public.set_updated_at();
create trigger student_guardians_set_updated_at before update on public.student_guardians
  for each row execute function public.set_updated_at();

-- The student number is permanent (FR-2): no update may change it.
create or replace function public.students_keep_number()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.student_no is distinct from old.student_no then
    raise exception 'the student number cannot be changed' using errcode = '23514';
  end if;
  return new;
end;
$$;
create trigger students_keep_number before update on public.students
  for each row execute function public.students_keep_number();

-- ---------------------------------------------------------------------------
-- RLS and column privileges
-- ---------------------------------------------------------------------------
-- A Teacher sees a class when they are its (section's) class teacher or teach a subject
-- in it, through the login's linked employee.
create or replace function public.teacher_sees_class(p_class_id uuid, p_section_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_class_teacher(p_class_id, p_section_id)
      or exists (
        select 1 from public.class_subjects cs
        join public.profiles p on p.employee_id = cs.teacher_employee_id
        where p.user_id = auth.uid() and cs.school_id = public.auth_school_id()
          and cs.class_id = p_class_id);
$$;

alter table public.families enable row level security;
alter table public.students enable row level security;
alter table public.student_guardians enable row level security;
alter table public.student_status_history enable row level security;
revoke all on public.families, public.students, public.student_guardians,
  public.student_status_history from public, anon, authenticated;
grant select on public.families, public.student_guardians, public.student_status_history to authenticated;
-- Every column except the restricted ones (a column added later is closed until granted).
grant select (
  id, school_id, student_no, joined_on, roll_no, class_id, section_id, status, status_reason,
  status_note, status_date, tc_no, full_name, gender, date_of_birth, province_id, district_id,
  municipality_id, ward_no, tole, old_ledger_name, opening_date, opening_balance_paisa, family_id,
  photo_path, previous_school, previous_class, nationality, residence_type, documents_received,
  created_at, created_by, updated_at, updated_by, deleted_at
) on public.students to authenticated;
grant select, insert, update on public.families, public.students, public.student_guardians,
  public.student_status_history to service_role;

create policy students_select on public.students for select to authenticated
  using (
    -- (select ...) runs each helper once per query instead of once per row.
    school_id = (select public.auth_school_id()) and deleted_at is null
    and ((select public.has_role('owner') or public.has_role('manager') or public.has_role('accountant'))
         or ((select public.has_role('teacher')) and public.teacher_sees_class(class_id, section_id)))
  );
create policy families_select on public.families for select to authenticated
  using (school_id = (select public.auth_school_id())
         and (select public.has_role('owner') or public.has_role('manager') or public.has_role('accountant')));
-- Guardians and history follow the student (the subquery runs under students' RLS).
create policy student_guardians_select on public.student_guardians for select to authenticated
  using (school_id = (select public.auth_school_id()) and deleted_at is null
         and exists (select 1 from public.students s where s.id = student_id));
create policy student_status_history_select on public.student_status_history for select to authenticated
  using (school_id = (select public.auth_school_id())
         and exists (select 1 from public.students s where s.id = student_id));

-- ---------------------------------------------------------------------------
-- Restricted fields
-- ---------------------------------------------------------------------------
create or replace function public.student_private_keys()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['birth_certificate_no', 'iemis_code', 'blood_group', 'medical_notes',
    'emergency_contact_name', 'emergency_contact_phone', 'emergency_contact_relation'];
$$;

create or replace function public.mask_student_private(p_row jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select case when p_row is null then null else (
    select p_row || coalesce(jsonb_object_agg(k, '***'), '{}'::jsonb)
    from unnest(public.student_private_keys()) as k
    where p_row ? k and p_row -> k <> 'null'::jsonb
  ) end;
$$;

-- Owner or Manager of the student's school; null for everyone else.
create or replace function public.student_private_fields(p_student_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner') or public.has_role('manager') then (
    select jsonb_build_object(
      'birth_certificate_no', s.birth_certificate_no, 'iemis_code', s.iemis_code,
      'blood_group', s.blood_group, 'medical_notes', s.medical_notes,
      'emergency_contact_name', s.emergency_contact_name,
      'emergency_contact_phone', s.emergency_contact_phone,
      'emergency_contact_relation', s.emergency_contact_relation)
    from public.students s
    where s.id = p_student_id and s.school_id = public.auth_school_id() and s.deleted_at is null) end;
$$;

-- ---------------------------------------------------------------------------
-- Writes (Owner, Manager), audited
-- ---------------------------------------------------------------------------
create or replace function public.student_fields()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['student_no', 'joined_on', 'iemis_code', 'roll_no', 'class_id', 'section_id',
    'birth_certificate_no', 'full_name', 'gender', 'date_of_birth', 'blood_group',
    'province_id', 'district_id', 'municipality_id', 'ward_no', 'tole',
    'old_ledger_name', 'opening_date', 'opening_balance_paisa',
    'photo_path', 'previous_school', 'previous_class', 'nationality', 'residence_type',
    'emergency_contact_name', 'emergency_contact_phone', 'emergency_contact_relation',
    'medical_notes', 'documents_received'];
$$;

create or replace function public.guardian_fields()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['id', 'relation', 'full_name', 'phone', 'email', 'province_id', 'district_id',
    'municipality_id', 'ward_no', 'tole', 'is_primary', 'occupation', 'alt_phone',
    'is_emergency_contact'];
$$;

-- Saves the guardian rows of a student: rows with an id are updated, rows without one
-- are added, and stored rows missing from p_rows are removed (soft). Returns the list
-- before and after for the audit entry. p_rows null = leave guardians unchanged.
create or replace function public.student_guardians_replace(
  p_school uuid, p_actor uuid, p_student uuid, p_rows jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row jsonb;
  v_key text;
  v_g public.student_guardians;
  v_keep uuid[] := '{}';
  v_before jsonb;
  v_after jsonb;
  v_primary integer;
begin
  if p_rows is null then
    return null;
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 6 then
    raise exception 'give at most 6 guardians' using errcode = '22023';
  end if;
  select count(*) into v_primary from jsonb_array_elements(p_rows) r
  where coalesce((r ->> 'is_primary')::boolean, false);
  if v_primary > 1 then
    raise exception 'only one guardian can be the primary contact' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(g) - 'school_id' - 'created_by' - 'updated_by' - 'created_at'
                            - 'updated_at' - 'deleted_at' order by g.created_at, g.id), '[]'::jsonb)
  into v_before
  from public.student_guardians g where g.student_id = p_student and g.deleted_at is null;

  -- Clear the primary flag first so the one-primary index never trips mid-way.
  update public.student_guardians set is_primary = false
  where student_id = p_student and deleted_at is null and is_primary;

  for v_row in select * from jsonb_array_elements(p_rows) loop
    for v_key in select jsonb_object_keys(v_row) loop
      if not (v_key = any (public.guardian_fields())) then
        raise exception 'unknown guardian field %', v_key using errcode = '22023';
      end if;
    end loop;
    if nullif(v_row ->> 'id', '') is null then
      v_g := jsonb_populate_record(null::public.student_guardians, v_row - 'id');
      insert into public.student_guardians (
        school_id, student_id, relation, full_name, phone, email, province_id, district_id,
        municipality_id, ward_no, tole, is_primary, occupation, alt_phone, is_emergency_contact,
        created_by, updated_by)
      values (
        p_school, p_student, v_g.relation, v_g.full_name, v_g.phone, v_g.email, v_g.province_id,
        v_g.district_id, v_g.municipality_id, v_g.ward_no, v_g.tole, coalesce(v_g.is_primary, false),
        v_g.occupation, v_g.alt_phone, v_g.is_emergency_contact, p_actor, p_actor)
      returning id into v_g.id;
    else
      if not exists (select 1 from public.student_guardians
                     where id = (v_row ->> 'id')::uuid and student_id = p_student and deleted_at is null) then
        raise exception 'guardian not found' using errcode = 'P0002';
      end if;
      select * into v_g from jsonb_populate_record(
        (select g from public.student_guardians g where g.id = (v_row ->> 'id')::uuid), v_row);
      update public.student_guardians g set
        relation = v_g.relation, full_name = v_g.full_name, phone = v_g.phone, email = v_g.email,
        province_id = v_g.province_id, district_id = v_g.district_id,
        municipality_id = v_g.municipality_id, ward_no = v_g.ward_no, tole = v_g.tole,
        is_primary = coalesce(v_g.is_primary, false), occupation = v_g.occupation,
        alt_phone = v_g.alt_phone, is_emergency_contact = v_g.is_emergency_contact,
        updated_by = p_actor
      where g.id = v_g.id;
    end if;
    v_keep := v_keep || v_g.id;
  end loop;

  update public.student_guardians set deleted_at = now(), is_primary = false, updated_by = p_actor
  where student_id = p_student and deleted_at is null and not (id = any (v_keep));

  -- With guardians but none chosen as primary, the first one is the primary contact.
  if not exists (select 1 from public.student_guardians
                 where student_id = p_student and deleted_at is null and is_primary)
     and array_length(v_keep, 1) > 0 then
    update public.student_guardians set is_primary = true where id = v_keep[1];
  end if;

  select coalesce(jsonb_agg(to_jsonb(g) - 'school_id' - 'created_by' - 'updated_by' - 'created_at'
                            - 'updated_at' - 'deleted_at' order by g.created_at, g.id), '[]'::jsonb)
  into v_after
  from public.student_guardians g where g.student_id = p_student and g.deleted_at is null;
  if v_before = v_after then
    return null;
  end if;
  return jsonb_build_object('before', v_before, 'after', v_after);
end;
$$;

-- Admission (p_id null) or edit (only the keys present). Values validated by the app.
-- The student number cannot change; class and section must belong to the school.
create or replace function public.student_save(
  p_actor uuid,
  p_id uuid,
  p_values jsonb,
  p_guardians jsonb default null,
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
  v_row public.students;
  v_guardians jsonb;
begin
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (public.student_fields())) then
      raise exception 'unknown student field %', v_key using errcode = '22023';
    end if;
  end loop;
  if p_values ->> 'photo_path' is not null
     and p_values ->> 'photo_path' not like v_school::text || '/student-%' then
    raise exception 'photo is not in this school''s folder' using errcode = '22023';
  end if;

  if v_id is null then
    v_row := jsonb_populate_record(null::public.students, p_values);
  else
    select to_jsonb(s) into v_before from public.students s
    where s.id = v_id and s.school_id = v_school and s.deleted_at is null;
    if v_before is null then
      raise exception 'student not found' using errcode = 'P0002';
    end if;
    if p_values ? 'student_no' and lower(p_values ->> 'student_no') <> lower(v_before ->> 'student_no') then
      raise exception 'the student number cannot be changed' using errcode = '23514';
    end if;
    select * into v_row from jsonb_populate_record(
      (select s from public.students s where s.id = v_id), p_values - 'student_no');
  end if;

  if not exists (select 1 from public.classes c where c.id = v_row.class_id and c.school_id = v_school) then
    raise exception 'class not found' using errcode = '22023';
  end if;
  if v_row.section_id is not null and not exists (
       select 1 from public.sections x
       where x.id = v_row.section_id and x.class_id = v_row.class_id and x.school_id = v_school) then
    raise exception 'the section is not in this class' using errcode = '22023';
  end if;

  if v_id is null then
    insert into public.students (
      school_id, student_no, joined_on, iemis_code, roll_no, class_id, section_id,
      birth_certificate_no, full_name, gender, date_of_birth, blood_group,
      province_id, district_id, municipality_id, ward_no, tole,
      old_ledger_name, opening_date, opening_balance_paisa,
      photo_path, previous_school, previous_class, nationality, residence_type,
      emergency_contact_name, emergency_contact_phone, emergency_contact_relation,
      medical_notes, documents_received, created_by, updated_by)
    values (
      v_school, btrim(v_row.student_no), v_row.joined_on, v_row.iemis_code, v_row.roll_no,
      v_row.class_id, v_row.section_id, v_row.birth_certificate_no, v_row.full_name, v_row.gender,
      v_row.date_of_birth, v_row.blood_group, v_row.province_id, v_row.district_id,
      v_row.municipality_id, v_row.ward_no, v_row.tole, v_row.old_ledger_name, v_row.opening_date,
      coalesce(v_row.opening_balance_paisa, 0), v_row.photo_path, v_row.previous_school,
      v_row.previous_class, v_row.nationality, v_row.residence_type, v_row.emergency_contact_name,
      v_row.emergency_contact_phone, v_row.emergency_contact_relation, v_row.medical_notes,
      v_row.documents_received, p_actor, p_actor)
    returning id into v_id;
    insert into public.student_status_history (school_id, student_id, event, status, event_date,
      class_id, section_id, roll_no, created_by)
    values (v_school, v_id, 'admitted', 'active', v_row.joined_on, v_row.class_id,
            v_row.section_id, v_row.roll_no, p_actor);
  else
    update public.students s set
      joined_on = v_row.joined_on, iemis_code = v_row.iemis_code, roll_no = v_row.roll_no,
      class_id = v_row.class_id, section_id = v_row.section_id,
      birth_certificate_no = v_row.birth_certificate_no, full_name = v_row.full_name,
      gender = v_row.gender, date_of_birth = v_row.date_of_birth, blood_group = v_row.blood_group,
      province_id = v_row.province_id, district_id = v_row.district_id,
      municipality_id = v_row.municipality_id, ward_no = v_row.ward_no, tole = v_row.tole,
      old_ledger_name = v_row.old_ledger_name, opening_date = v_row.opening_date,
      opening_balance_paisa = coalesce(v_row.opening_balance_paisa, 0),
      photo_path = v_row.photo_path, previous_school = v_row.previous_school,
      previous_class = v_row.previous_class, nationality = v_row.nationality,
      residence_type = v_row.residence_type, emergency_contact_name = v_row.emergency_contact_name,
      emergency_contact_phone = v_row.emergency_contact_phone,
      emergency_contact_relation = v_row.emergency_contact_relation,
      medical_notes = v_row.medical_notes, documents_received = v_row.documents_received,
      updated_by = p_actor
    where s.id = v_id;
  end if;

  select to_jsonb(s) into v_after from public.students s where s.id = v_id;
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(public.student_fields()) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end,
            'students', v_id::text,
            case when p_id is null then null else public.mask_student_private(v_before) end,
            public.mask_student_private(v_after), p_ip);
  end if;

  v_guardians := public.student_guardians_replace(v_school, p_actor, v_id, p_guardians);
  if v_guardians is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'update', 'student_guardians', v_id::text,
            jsonb_build_object('guardians', v_guardians -> 'before'),
            jsonb_build_object('guardians', v_guardians -> 'after'), p_ip);
  end if;
  return v_id;
end;
$$;

-- Deactivate: reason (left, TC issued, passed out), date, optional note and TC number.
create or replace function public.student_deactivate(
  p_actor uuid,
  p_id uuid,
  p_reason public.student_inactive_reason,
  p_date date,
  p_note text default null,
  p_tc_no text default null,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_old public.students;
begin
  select * into v_old from public.students
  where id = p_id and school_id = v_school and deleted_at is null for update;
  if not found then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'inactive' then
    raise exception 'this student is already inactive' using errcode = '23514';
  end if;
  if p_reason is null or p_date is null then
    raise exception 'give the reason and the date' using errcode = '22023';
  end if;
  update public.students set status = 'inactive', status_reason = p_reason,
    status_note = nullif(btrim(coalesce(p_note, '')), ''), status_date = p_date,
    tc_no = coalesce(nullif(btrim(coalesce(p_tc_no, '')), ''), tc_no), updated_by = p_actor
  where id = p_id;
  insert into public.student_status_history (school_id, student_id, event, status, reason, note,
    event_date, class_id, section_id, roll_no, tc_no, created_by)
  values (v_school, p_id, 'deactivated', 'inactive', p_reason, nullif(btrim(coalesce(p_note, '')), ''),
          p_date, v_old.class_id, v_old.section_id, v_old.roll_no,
          nullif(btrim(coalesce(p_tc_no, '')), ''), p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'deactivate', 'students', p_id::text,
          jsonb_build_object('status', v_old.status),
          jsonb_build_object('status', 'inactive', 'status_reason', p_reason, 'status_date', p_date,
                             'tc_no', nullif(btrim(coalesce(p_tc_no, '')), '')), p_ip);
end;
$$;

-- Re-admission (FR-4): same student and number, new date, class, section and roll.
create or replace function public.student_readmit(
  p_actor uuid,
  p_id uuid,
  p_date date,
  p_class_id uuid,
  p_section_id uuid,
  p_roll_no smallint,
  p_reason text,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_old public.students;
begin
  select * into v_old from public.students
  where id = p_id and school_id = v_school and deleted_at is null for update;
  if not found then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_old.status = 'active' then
    raise exception 'this student is already active' using errcode = '23514';
  end if;
  if p_date is null or length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give the date and a reason' using errcode = '22023';
  end if;
  if not exists (select 1 from public.classes c where c.id = p_class_id and c.school_id = v_school) then
    raise exception 'class not found' using errcode = '22023';
  end if;
  if p_section_id is not null and not exists (
       select 1 from public.sections x where x.id = p_section_id and x.class_id = p_class_id) then
    raise exception 'the section is not in this class' using errcode = '22023';
  end if;
  update public.students set status = 'active', status_reason = null, status_note = null,
    status_date = p_date, class_id = p_class_id, section_id = p_section_id, roll_no = p_roll_no,
    updated_by = p_actor
  where id = p_id;
  insert into public.student_status_history (school_id, student_id, event, status, note,
    event_date, class_id, section_id, roll_no, created_by)
  values (v_school, p_id, 'readmitted', 'active', btrim(p_reason), p_date, p_class_id,
          p_section_id, p_roll_no, p_actor);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'readmit', 'students', p_id::text,
          jsonb_build_object('status', v_old.status, 'class_id', v_old.class_id,
                             'section_id', v_old.section_id, 'roll_no', v_old.roll_no),
          jsonb_build_object('status', 'active', 'status_date', p_date, 'class_id', p_class_id,
                             'section_id', p_section_id, 'roll_no', p_roll_no,
                             'reason', btrim(p_reason)), p_ip);
end;
$$;

-- Sibling link (FR-3): puts p_student in p_sibling's family (created when neither has
-- one). Two different families are not merged; unlink one first.
create or replace function public.student_link_sibling(
  p_actor uuid, p_student uuid, p_sibling uuid, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_a public.students;
  v_b public.students;
  v_family uuid;
  v_label text;
begin
  if p_student = p_sibling then
    raise exception 'choose another student' using errcode = '22023';
  end if;
  select * into v_a from public.students where id = p_student and school_id = v_school and deleted_at is null;
  select * into v_b from public.students where id = p_sibling and school_id = v_school and deleted_at is null;
  if v_a.id is null or v_b.id is null then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_a.family_id is not null and v_b.family_id is not null then
    if v_a.family_id = v_b.family_id then
      return v_a.family_id;
    end if;
    raise exception 'both students are already in different families; unlink one first'
      using errcode = '23514';
  end if;
  v_family := coalesce(v_b.family_id, v_a.family_id);
  if v_family is null then
    select g.full_name into v_label from public.student_guardians g
    where g.student_id = p_sibling and g.deleted_at is null order by g.is_primary desc, g.created_at limit 1;
    insert into public.families (school_id, label, created_by, updated_by)
    values (v_school, coalesce(v_label, v_b.full_name) || ' family', p_actor, p_actor)
    returning id into v_family;
  end if;
  update public.students set family_id = v_family, updated_by = p_actor
  where id in (p_student, p_sibling) and family_id is distinct from v_family;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'link_sibling', 'students', p_student::text,
          jsonb_build_object('family_id', v_a.family_id, 'sibling_family_id', v_b.family_id),
          jsonb_build_object('family_id', v_family, 'sibling_id', p_sibling), p_ip);
  return v_family;
end;
$$;

create or replace function public.student_unlink_family(p_actor uuid, p_student uuid, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_family uuid;
begin
  select family_id into v_family from public.students
  where id = p_student and school_id = v_school and deleted_at is null;
  if not found then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if v_family is null then
    return;
  end if;
  update public.students set family_id = null, updated_by = p_actor where id = p_student;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'unlink_family', 'students', p_student::text,
          jsonb_build_object('family_id', v_family), jsonb_build_object('family_id', null), p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads. list_students and get_student run as the caller (SECURITY INVOKER), so RLS
-- (own class for Teachers) and the column privileges apply.
-- ---------------------------------------------------------------------------
create or replace function public.list_students(
  p_q text default null,
  p_class_id uuid default null,
  p_section_id uuid default null,
  p_status public.user_status default 'active',
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  with filtered as (
    select s.id, s.student_no, s.full_name, s.class_id, s.section_id, s.roll_no, s.gender,
           s.status, s.status_reason, s.status_date, s.joined_on, s.family_id, s.tc_no
    from public.students s
    where s.school_id = (select public.auth_school_id()) and s.deleted_at is null
      and (p_status is null or s.status = p_status)
      and (p_class_id is null or s.class_id = p_class_id)
      and (p_section_id is null or s.section_id = p_section_id)
      and (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(s.full_name) like '%' || lower(btrim(p_q)) || '%'
           or lower(s.student_no) like lower(btrim(p_q)) || '%')
  ),
  page as (
    select f.*, c.name as class_name, c.display_order, x.name as section_name
    from filtered f
    join public.classes c on c.id = f.class_id
    left join public.sections x on x.id = f.section_id
    order by c.display_order, lower(c.name), lower(x.name) nulls first, f.roll_no nulls last,
             lower(f.full_name), f.id
    offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)
  )
  select jsonb_build_object(
    'rows', coalesce((
      select jsonb_agg(to_jsonb(pg) - 'display_order' || jsonb_build_object(
               'guardian_name', g.full_name, 'guardian_phone', g.phone)
             order by pg.display_order, lower(pg.class_name), lower(pg.section_name) nulls first,
                      pg.roll_no nulls last, lower(pg.full_name), pg.id)
      from page pg
      left join public.student_guardians g
        on g.student_id = pg.id and g.is_primary and g.deleted_at is null), '[]'::jsonb),
    'total', (select count(*) from filtered));
$$;

create or replace function public.get_student(p_id uuid)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'id', s.id, 'student_no', s.student_no, 'joined_on', s.joined_on, 'roll_no', s.roll_no,
    'class_id', s.class_id, 'section_id', s.section_id, 'class_name', c.name, 'section_name', x.name,
    'status', s.status, 'status_reason', s.status_reason, 'status_note', s.status_note,
    'status_date', s.status_date, 'tc_no', s.tc_no, 'full_name', s.full_name, 'gender', s.gender,
    'date_of_birth', s.date_of_birth, 'province_id', s.province_id, 'district_id', s.district_id,
    'municipality_id', s.municipality_id, 'ward_no', s.ward_no, 'tole', s.tole,
    'old_ledger_name', s.old_ledger_name, 'opening_date', s.opening_date,
    'opening_balance_paisa', s.opening_balance_paisa, 'family_id', s.family_id,
    'photo_path', s.photo_path, 'previous_school', s.previous_school,
    'previous_class', s.previous_class, 'nationality', s.nationality,
    'residence_type', s.residence_type, 'documents_received', s.documents_received,
    'created_at', s.created_at, 'updated_at', s.updated_at,
    'guardians', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', g.id, 'relation', g.relation, 'full_name', g.full_name, 'phone', g.phone,
        'email', g.email, 'province_id', g.province_id, 'district_id', g.district_id,
        'municipality_id', g.municipality_id, 'ward_no', g.ward_no, 'tole', g.tole,
        'is_primary', g.is_primary, 'occupation', g.occupation, 'alt_phone', g.alt_phone,
        'is_emergency_contact', g.is_emergency_contact) order by g.is_primary desc, g.created_at, g.id)
      from public.student_guardians g where g.student_id = s.id and g.deleted_at is null), '[]'::jsonb),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object(
        'event', h.event, 'status', h.status, 'reason', h.reason, 'note', h.note,
        'event_date', h.event_date, 'class_name', hc.name, 'section_name', hx.name,
        'roll_no', h.roll_no, 'tc_no', h.tc_no) order by h.id)
      from public.student_status_history h
      left join public.classes hc on hc.id = h.class_id
      left join public.sections hx on hx.id = h.section_id
      where h.student_id = s.id), '[]'::jsonb),
    'siblings', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id, 'student_no', o.student_no, 'full_name', o.full_name, 'class_name', oc.name,
        'status', o.status) order by oc.display_order, lower(o.full_name))
      from public.students o join public.classes oc on oc.id = o.class_id
      where s.family_id is not null and o.family_id = s.family_id and o.id <> s.id
        and o.deleted_at is null), '[]'::jsonb),
    'family_label', (select f.label from public.families f where f.id = s.family_id))
  from public.students s
  join public.classes c on c.id = s.class_id
  left join public.sections x on x.id = s.section_id
  where s.id = p_id and s.school_id = public.auth_school_id() and s.deleted_at is null;
$$;

-- Possible siblings (O/M/A): other students with a guardian of the same name and phone.
create or replace function public.sibling_suggestions(p_student uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner') or public.has_role('manager') or public.has_role('accountant') then
    coalesce((
      select jsonb_agg(distinct jsonb_build_object(
        'id', o.id, 'student_no', o.student_no, 'full_name', o.full_name, 'class_name', c.name,
        'guardian_name', og.full_name))
      from public.student_guardians mg
      join public.students me on me.id = mg.student_id
      join public.student_guardians og
        on og.school_id = mg.school_id and og.deleted_at is null and og.student_id <> mg.student_id
       and lower(btrim(og.full_name)) = lower(btrim(mg.full_name))
       and regexp_replace(coalesce(og.phone, ''), '\D', '', 'g')
           = regexp_replace(coalesce(mg.phone, ''), '\D', '', 'g')
       and coalesce(mg.phone, '') <> ''
      join public.students o on o.id = og.student_id and o.deleted_at is null
      join public.classes c on c.id = o.class_id
      where mg.student_id = p_student and mg.deleted_at is null
        and me.school_id = public.auth_school_id()
        and (me.family_id is null or o.family_id is distinct from me.family_id)), '[]'::jsonb)
  end;
$$;

-- Async student search (O/M/A), at most 20 rows: number prefix or name.
create or replace function public.student_lookup(p_q text default null, p_active_only boolean default true)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner') or public.has_role('manager') or public.has_role('accountant') then
    coalesce((
      select jsonb_agg(jsonb_build_object('value', x.id,
        'label', x.student_no || ' · ' || x.full_name || ' (' || x.class_name
                 || coalesce(' ' || x.section_name, '') || ')'))
      from (
        select s.id, s.student_no, s.full_name, c.name as class_name, sc.name as section_name
        from public.students s
        join public.classes c on c.id = s.class_id
        left join public.sections sc on sc.id = s.section_id
        where s.school_id = public.auth_school_id() and s.deleted_at is null
          and (not p_active_only or s.status = 'active')
          and (nullif(btrim(coalesce(p_q, '')), '') is null
               or lower(s.student_no) like lower(btrim(p_q)) || '%'
               or lower(s.full_name) like '%' || lower(btrim(p_q)) || '%')
        order by lower(s.student_no) = lower(btrim(coalesce(p_q, ''))) desc, lower(s.full_name), s.id
        limit 20) x), '[]'::jsonb)
  end;
$$;

-- Suggests the next number: highest "STU-0001"-style number plus one (T1.11b adds series).
create or replace function public.student_next_no()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select 'STU-' || lpad((coalesce(max((substring(student_no from '^STU-(\d{1,9})$'))::bigint), 0) + 1)::text, 4, '0')
  from public.students
  where school_id = public.auth_school_id();
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.students_keep_number() from public, anon, authenticated, service_role;
revoke execute on function public.teacher_sees_class(uuid, uuid) from public, anon;
grant execute on function public.teacher_sees_class(uuid, uuid) to authenticated;

revoke execute on function public.student_private_keys() from public, anon, authenticated;
revoke execute on function public.mask_student_private(jsonb) from public, anon, authenticated;
revoke execute on function public.student_fields() from public, anon, authenticated;
revoke execute on function public.guardian_fields() from public, anon, authenticated;
revoke execute on function public.student_guardians_replace(uuid, uuid, uuid, jsonb)
  from public, anon, authenticated, service_role;
grant execute on function public.student_private_keys() to service_role;
grant execute on function public.mask_student_private(jsonb) to service_role;
grant execute on function public.student_fields() to service_role;
grant execute on function public.guardian_fields() to service_role;

revoke execute on function public.student_save(uuid, uuid, jsonb, jsonb, text) from public, anon, authenticated;
revoke execute on function public.student_deactivate(uuid, uuid, public.student_inactive_reason, date, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.student_readmit(uuid, uuid, date, uuid, uuid, smallint, text, text)
  from public, anon, authenticated;
revoke execute on function public.student_link_sibling(uuid, uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.student_unlink_family(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.student_save(uuid, uuid, jsonb, jsonb, text) to service_role;
grant execute on function public.student_deactivate(uuid, uuid, public.student_inactive_reason, date, text, text, text)
  to service_role;
grant execute on function public.student_readmit(uuid, uuid, date, uuid, uuid, smallint, text, text)
  to service_role;
grant execute on function public.student_link_sibling(uuid, uuid, uuid, text) to service_role;
grant execute on function public.student_unlink_family(uuid, uuid, text) to service_role;

revoke execute on function public.student_private_fields(uuid) from public, anon;
revoke execute on function public.list_students(text, uuid, uuid, public.user_status, integer, integer) from public, anon;
revoke execute on function public.get_student(uuid) from public, anon;
revoke execute on function public.sibling_suggestions(uuid) from public, anon;
revoke execute on function public.student_lookup(text, boolean) from public, anon;
revoke execute on function public.student_next_no() from public, anon;
grant execute on function public.student_private_fields(uuid) to authenticated;
grant execute on function public.list_students(text, uuid, uuid, public.user_status, integer, integer) to authenticated;
grant execute on function public.get_student(uuid) to authenticated;
grant execute on function public.sibling_suggestions(uuid) to authenticated;
grant execute on function public.student_lookup(text, boolean) to authenticated;
grant execute on function public.student_next_no() to authenticated;
