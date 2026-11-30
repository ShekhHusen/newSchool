-- T1.6 Address lookups, classes, sections, subjects (PRD FR-1, ARCHITECTURE §4.2, §4.3;
-- FIELDS §7-12, §35; D-049; Field Sheet approved). O/M manage, A/T read.
-- - provinces (7) and districts (77) are seeded here. Local levels (753 municipalities
--   and rural municipalities) are loaded by a later data migration once the owner has
--   approved the list (no single reliable copy of the official MoFAGA list was found;
--   see D-080). Reference tables without school_id, read-only for signed-in users.
-- - Employee address (province, district, municipality, ward, tole) joins T1.7's table.
-- - Writes go through service-role functions that re-check O/M and audit (D-072).

-- ---------------------------------------------------------------------------
-- Address lookups
-- ---------------------------------------------------------------------------
create type public.local_level_type as enum
  ('metropolitan', 'sub_metropolitan', 'municipality', 'rural_municipality');

create table public.provinces (
  id smallint primary key check (id between 1 and 7),
  name text not null unique
);

create table public.districts (
  id smallint primary key check (id between 1 and 77),
  province_id smallint not null references public.provinces (id),
  name text not null unique
);
create index districts_province_idx on public.districts (province_id, name);

create table public.municipalities (
  id integer primary key check (id between 1 and 9999),
  district_id smallint not null references public.districts (id),
  name text not null,
  kind public.local_level_type not null,
  constraint municipalities_district_name_key unique (district_id, name)
);
create index municipalities_district_idx on public.municipalities (district_id, name);

alter table public.provinces enable row level security;
alter table public.districts enable row level security;
alter table public.municipalities enable row level security;
revoke all on public.provinces, public.districts, public.municipalities from public, anon, authenticated;
grant select on public.provinces, public.districts, public.municipalities to authenticated, service_role;
create policy provinces_select on public.provinces for select to authenticated using (true);
create policy districts_select on public.districts for select to authenticated using (true);
create policy municipalities_select on public.municipalities for select to authenticated using (true);

-- Seven provinces and 77 districts (Constitution of Nepal 2015, Schedule 4; district
-- lists per province: Koshi 14, Madhesh 8, Bagmati 13, Gandaki 11, Lumbini 12,
-- Karnali 10, Sudurpashchim 9). English names as used by the Survey Department.
insert into public.provinces (id, name) values
  (1, 'Koshi'), (2, 'Madhesh'), (3, 'Bagmati'), (4, 'Gandaki'), (5, 'Lumbini'),
  (6, 'Karnali'), (7, 'Sudurpashchim');

insert into public.districts (id, province_id, name) values
  (1, 1, 'Bhojpur'), (2, 1, 'Dhankuta'), (3, 1, 'Ilam'), (4, 1, 'Jhapa'), (5, 1, 'Khotang'),
  (6, 1, 'Morang'), (7, 1, 'Okhaldhunga'), (8, 1, 'Panchthar'), (9, 1, 'Sankhuwasabha'),
  (10, 1, 'Solukhumbu'), (11, 1, 'Sunsari'), (12, 1, 'Taplejung'), (13, 1, 'Terhathum'),
  (14, 1, 'Udayapur'),
  (15, 2, 'Bara'), (16, 2, 'Dhanusha'), (17, 2, 'Mahottari'), (18, 2, 'Parsa'), (19, 2, 'Rautahat'),
  (20, 2, 'Saptari'), (21, 2, 'Sarlahi'), (22, 2, 'Siraha'),
  (23, 3, 'Bhaktapur'), (24, 3, 'Chitwan'), (25, 3, 'Dhading'), (26, 3, 'Dolakha'),
  (27, 3, 'Kathmandu'), (28, 3, 'Kavrepalanchok'), (29, 3, 'Lalitpur'), (30, 3, 'Makwanpur'),
  (31, 3, 'Nuwakot'), (32, 3, 'Ramechhap'), (33, 3, 'Rasuwa'), (34, 3, 'Sindhuli'),
  (35, 3, 'Sindhupalchok'),
  (36, 4, 'Baglung'), (37, 4, 'Gorkha'), (38, 4, 'Kaski'), (39, 4, 'Lamjung'), (40, 4, 'Manang'),
  (41, 4, 'Mustang'), (42, 4, 'Myagdi'), (43, 4, 'Nawalparasi (Bardaghat Susta East)'),
  (44, 4, 'Parbat'), (45, 4, 'Syangja'), (46, 4, 'Tanahun'),
  (47, 5, 'Arghakhanchi'), (48, 5, 'Banke'), (49, 5, 'Bardiya'), (50, 5, 'Dang'), (51, 5, 'Gulmi'),
  (52, 5, 'Kapilvastu'), (53, 5, 'Nawalparasi (Bardaghat Susta West)'), (54, 5, 'Palpa'),
  (55, 5, 'Pyuthan'), (56, 5, 'Rolpa'), (57, 5, 'Rukum East'), (58, 5, 'Rupandehi'),
  (59, 6, 'Dailekh'), (60, 6, 'Dolpa'), (61, 6, 'Humla'), (62, 6, 'Jajarkot'), (63, 6, 'Jumla'),
  (64, 6, 'Kalikot'), (65, 6, 'Mugu'), (66, 6, 'Rukum West'), (67, 6, 'Salyan'), (68, 6, 'Surkhet'),
  (69, 7, 'Achham'), (70, 7, 'Baitadi'), (71, 7, 'Bajhang'), (72, 7, 'Bajura'), (73, 7, 'Dadeldhura'),
  (74, 7, 'Darchula'), (75, 7, 'Doti'), (76, 7, 'Kailali'), (77, 7, 'Kanchanpur');

-- ---------------------------------------------------------------------------
-- Employee address (FIELDS §18, optional under Configure)
-- ---------------------------------------------------------------------------
alter table public.employees
  add column province_id smallint references public.provinces (id),
  add column district_id smallint references public.districts (id),
  add column municipality_id integer references public.municipalities (id),
  add column ward_no smallint check (ward_no is null or ward_no between 1 and 35),
  add column tole text check (tole is null or length(tole) <= 100);
create index employees_province_idx on public.employees (province_id);
create index employees_district_idx on public.employees (district_id);
create index employees_municipality_idx on public.employees (municipality_id);

-- District inside the province, municipality inside the district (any address table).
create or replace function public.address_is_consistent(
  p_province smallint, p_district smallint, p_municipality integer
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (p_district is null or exists (
            select 1 from public.districts d where d.id = p_district and d.province_id = p_province))
     and (p_municipality is null or exists (
            select 1 from public.municipalities m where m.id = p_municipality and m.district_id = p_district));
$$;

alter table public.employees add constraint employees_address_consistent
  check (public.address_is_consistent(province_id, district_id, municipality_id));

create or replace function public.employee_fields()
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array['code', 'full_name', 'employment_type', 'designation', 'phone', 'joined_on',
    'photo_path', 'date_of_birth', 'gender', 'email', 'qualification', 'pan_or_citizenship_no',
    'bank_name', 'bank_account_no', 'bank_account_name', 'ssf_pf_no',
    'emergency_contact_name', 'emergency_contact_phone', 'emergency_contact_relation',
    'province_id', 'district_id', 'municipality_id', 'ward_no', 'tole'];
$$;

-- employee_save (T1.7) also writes the address columns now.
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
            'employees', v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Classes, sections, subjects (FIELDS §7-9, D-049)
-- ---------------------------------------------------------------------------
create table public.classes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 50),
  display_order smallint not null default 0 check (display_order between 0 and 999),
  class_group text check (class_group is null or class_group in ('primary', 'secondary')),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index classes_school_name_key on public.classes (school_id, lower(name));
create index classes_school_order_idx on public.classes (school_id, display_order, lower(name));
create index classes_created_by_idx on public.classes (created_by);
create index classes_updated_by_idx on public.classes (updated_by);

create table public.sections (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  class_id uuid not null references public.classes (id),
  name text not null check (length(btrim(name)) between 1 and 30),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create unique index sections_class_name_key on public.sections (class_id, lower(name));
create index sections_school_idx on public.sections (school_id);
create index sections_created_by_idx on public.sections (created_by);
create index sections_updated_by_idx on public.sections (updated_by);

create table public.subjects (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  name text not null check (length(btrim(name)) between 1 and 100),
  code text not null check (length(btrim(code)) between 1 and 20),
  subject_type text check (subject_type is null or subject_type in ('compulsory', 'optional')),
  is_language boolean,
  exam_type text check (exam_type is null or exam_type in ('theory_practical', 'theory', 'practical')),
  theory_full_marks numeric(6, 2) check (theory_full_marks is null or theory_full_marks between 0 and 1000),
  theory_pass_marks numeric(6, 2) check (theory_pass_marks is null or theory_pass_marks between 0 and 1000),
  practical_full_marks numeric(6, 2) check (practical_full_marks is null or practical_full_marks between 0 and 1000),
  practical_pass_marks numeric(6, 2) check (practical_pass_marks is null or practical_pass_marks between 0 and 1000),
  credit_hours_theory numeric(4, 2) check (credit_hours_theory is null or credit_hours_theory between 0 and 99),
  credit_hours_practical numeric(4, 2) check (credit_hours_practical is null or credit_hours_practical between 0 and 99),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint subjects_theory_pass check (theory_pass_marks is null or theory_full_marks is null or theory_pass_marks <= theory_full_marks),
  constraint subjects_practical_pass check (practical_pass_marks is null or practical_full_marks is null or practical_pass_marks <= practical_full_marks)
);
create unique index subjects_school_code_key on public.subjects (school_id, lower(code));
create unique index subjects_school_name_key on public.subjects (school_id, lower(name));
create index subjects_created_by_idx on public.subjects (created_by);
create index subjects_updated_by_idx on public.subjects (updated_by);

-- FIELDS §10: class subject with teacher; marks and credit hours override the subject
-- defaults when filled (D-049).
create table public.class_subjects (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  class_id uuid not null references public.classes (id),
  subject_id uuid not null references public.subjects (id),
  teacher_employee_id uuid references public.employees (id),
  periods_per_week smallint check (periods_per_week is null or periods_per_week between 0 and 60),
  is_optional boolean,
  theory_full_marks numeric(6, 2) check (theory_full_marks is null or theory_full_marks between 0 and 1000),
  theory_pass_marks numeric(6, 2) check (theory_pass_marks is null or theory_pass_marks between 0 and 1000),
  practical_full_marks numeric(6, 2) check (practical_full_marks is null or practical_full_marks between 0 and 1000),
  practical_pass_marks numeric(6, 2) check (practical_pass_marks is null or practical_pass_marks between 0 and 1000),
  credit_hours_theory numeric(4, 2) check (credit_hours_theory is null or credit_hours_theory between 0 and 99),
  credit_hours_practical numeric(4, 2) check (credit_hours_practical is null or credit_hours_practical between 0 and 99),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint class_subjects_key unique (class_id, subject_id)
);
create index class_subjects_school_idx on public.class_subjects (school_id);
create index class_subjects_subject_idx on public.class_subjects (subject_id);
create index class_subjects_teacher_idx on public.class_subjects (teacher_employee_id);
create index class_subjects_created_by_idx on public.class_subjects (created_by);
create index class_subjects_updated_by_idx on public.class_subjects (updated_by);

-- FIELDS §12: one class teacher per section and academic year; drives "own class".
create table public.class_teachers (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  class_id uuid not null references public.classes (id),
  section_id uuid not null references public.sections (id),
  teacher_employee_id uuid not null references public.employees (id),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint class_teachers_key unique (academic_year_id, section_id)
);
create index class_teachers_school_idx on public.class_teachers (school_id);
create index class_teachers_class_idx on public.class_teachers (class_id);
create index class_teachers_section_idx on public.class_teachers (section_id);
create index class_teachers_teacher_idx on public.class_teachers (teacher_employee_id);
create index class_teachers_created_by_idx on public.class_teachers (created_by);
create index class_teachers_updated_by_idx on public.class_teachers (updated_by);

create trigger classes_set_updated_at before update on public.classes
  for each row execute function public.set_updated_at();
create trigger sections_set_updated_at before update on public.sections
  for each row execute function public.set_updated_at();
create trigger subjects_set_updated_at before update on public.subjects
  for each row execute function public.set_updated_at();
create trigger class_subjects_set_updated_at before update on public.class_subjects
  for each row execute function public.set_updated_at();
create trigger class_teachers_set_updated_at before update on public.class_teachers
  for each row execute function public.set_updated_at();

alter table public.classes enable row level security;
alter table public.sections enable row level security;
alter table public.subjects enable row level security;
alter table public.class_subjects enable row level security;
alter table public.class_teachers enable row level security;
revoke all on public.classes, public.sections, public.subjects, public.class_subjects,
  public.class_teachers from public, anon, authenticated;
grant select on public.classes, public.sections, public.subjects, public.class_subjects,
  public.class_teachers to authenticated;
grant select, insert, update, delete on public.classes, public.sections, public.subjects,
  public.class_subjects, public.class_teachers to service_role;

-- Every signed-in user of the school reads the academic structure (O/M manage, A/T read).
create policy classes_select on public.classes for select to authenticated
  using (school_id = public.auth_school_id());
create policy sections_select on public.sections for select to authenticated
  using (school_id = public.auth_school_id());
create policy subjects_select on public.subjects for select to authenticated
  using (school_id = public.auth_school_id());
create policy class_subjects_select on public.class_subjects for select to authenticated
  using (school_id = public.auth_school_id());
create policy class_teachers_select on public.class_teachers for select to authenticated
  using (school_id = public.auth_school_id());

-- ---------------------------------------------------------------------------
-- RLS helpers for "own class" and "own subjects" (SECURITY §3), via the login's
-- linked employee. Used by later tasks (students, attendance, marks).
-- ---------------------------------------------------------------------------
create or replace function public.is_class_teacher(p_class_id uuid, p_section_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.class_teachers ct
    join public.profiles p on p.employee_id = ct.teacher_employee_id
    join public.academic_years a on a.id = ct.academic_year_id
    where p.user_id = auth.uid()
      and ct.school_id = public.auth_school_id()
      and ct.class_id = p_class_id
      and (p_section_id is null or ct.section_id = p_section_id)
      and public.kathmandu_today() between a.start_date and a.end_date
  );
$$;

create or replace function public.teaches_subject(p_subject_id uuid, p_class_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.class_subjects cs
    join public.profiles p on p.employee_id = cs.teacher_employee_id
    where p.user_id = auth.uid()
      and cs.school_id = public.auth_school_id()
      and cs.subject_id = p_subject_id
      and cs.class_id = p_class_id
  );
$$;

-- ---------------------------------------------------------------------------
-- Writes (O/M), audited. Values are validated by the app; unknown keys refused.
-- ---------------------------------------------------------------------------

-- Saves one row of classes, sections, subjects or class_subjects. p_id null = create.
-- Only the keys present change. Returns the id.
create or replace function public.academic_save(
  p_actor uuid,
  p_kind text,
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
  v_allowed text[];
  v_key text;
  v_id uuid := p_id;
  v_before jsonb;
  v_after jsonb;
  v_merged jsonb;
begin
  v_allowed := case p_kind
    when 'classes' then array['name', 'display_order', 'class_group']
    when 'sections' then array['class_id', 'name']
    when 'subjects' then array['name', 'code', 'subject_type', 'is_language', 'exam_type',
      'theory_full_marks', 'theory_pass_marks', 'practical_full_marks', 'practical_pass_marks',
      'credit_hours_theory', 'credit_hours_practical']
    when 'class_subjects' then array['class_id', 'subject_id', 'teacher_employee_id',
      'periods_per_week', 'is_optional', 'theory_full_marks', 'theory_pass_marks',
      'practical_full_marks', 'practical_pass_marks', 'credit_hours_theory', 'credit_hours_practical']
  end;
  if v_allowed is null then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(p_values) loop
    if not (v_key = any (v_allowed)) then
      raise exception 'unknown field %', v_key using errcode = '22023';
    end if;
  end loop;
  -- References must belong to the same school.
  if (p_values ? 'class_id' and not exists (select 1 from public.classes
        where id = (p_values ->> 'class_id')::uuid and school_id = v_school))
     or (p_values ? 'subject_id' and not exists (select 1 from public.subjects
        where id = (p_values ->> 'subject_id')::uuid and school_id = v_school))
     or (p_values ->> 'teacher_employee_id' is not null and not exists (select 1 from public.employees
        where id = (p_values ->> 'teacher_employee_id')::uuid and school_id = v_school
          and deleted_at is null and status = 'active')) then
    raise exception 'a linked record was not found' using errcode = 'P0002';
  end if;

  if v_id is not null then
    execute format('select to_jsonb(t) from public.%I t where t.id = $1 and t.school_id = $2', p_kind)
      into v_before using v_id, v_school;
    if v_before is null then
      raise exception 'record not found' using errcode = 'P0002';
    end if;
  end if;
  v_merged := coalesce(v_before, '{}'::jsonb) || p_values
    || jsonb_build_object('school_id', v_school, 'updated_by', p_actor);

  if v_id is null then
    v_merged := v_merged || jsonb_build_object('id', gen_random_uuid(), 'created_by', p_actor,
                                               'created_at', now(), 'updated_at', now());
    execute format(
      'insert into public.%1$I select * from jsonb_populate_record(null::public.%1$I, $1) returning id',
      p_kind) into v_id using v_merged;
  else
    execute format(
      'update public.%1$I t set (%2$s) = (select %2$s from jsonb_populate_record(null::public.%1$I, $1)) where t.id = $2',
      p_kind, array_to_string(v_allowed || array['updated_by'], ', '))
      using v_merged, v_id;
  end if;

  execute format('select to_jsonb(t) from public.%I t where t.id = $1', p_kind) into v_after using v_id;
  select jsonb_object_agg(k, v_before -> k), jsonb_object_agg(k, v_after -> k)
  into v_before, v_after
  from unnest(v_allowed) as k
  where v_before is null or v_before -> k is distinct from v_after -> k;
  if p_id is null or v_after is not null then
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, case when p_id is null then 'create' else 'update' end,
            p_kind, v_id::text, case when p_id is null then null else v_before end, v_after, p_ip);
  end if;
  return v_id;
end;
$$;

-- Archive (hide from pick lists, keep history) or restore a class, section or subject.
create or replace function public.academic_archive(
  p_actor uuid,
  p_kind text,
  p_id uuid,
  p_archived boolean,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_found boolean;
begin
  if p_kind not in ('classes', 'sections', 'subjects') then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  execute format(
    'update public.%I set archived_at = case when $3 then coalesce(archived_at, now()) end, updated_by = $4
     where id = $1 and school_id = $2 returning true', p_kind)
    into v_found using p_id, v_school, p_archived, p_actor;
  if v_found is null then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, case when p_archived then 'archive' else 'restore' end, p_kind, p_id::text,
          jsonb_build_object('archived', p_archived), p_ip);
end;
$$;

-- Delete only when unused (D-030); otherwise archive. Mapping rows (class subject,
-- class teacher) can always be removed.
create or replace function public.academic_delete(
  p_actor uuid,
  p_kind text,
  p_id uuid,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
  v_used boolean;
begin
  if p_kind not in ('classes', 'sections', 'subjects', 'class_subjects', 'class_teachers') then
    raise exception 'unknown kind %', p_kind using errcode = '22023';
  end if;
  execute format('select to_jsonb(t) from public.%I t where t.id = $1 and t.school_id = $2', p_kind)
    into v_row using p_id, v_school;
  if v_row is null then
    raise exception 'record not found' using errcode = 'P0002';
  end if;
  v_used := case p_kind
    when 'classes' then exists (select 1 from public.sections where class_id = p_id)
      or exists (select 1 from public.class_subjects where class_id = p_id)
      or exists (select 1 from public.class_teachers where class_id = p_id)
    when 'sections' then exists (select 1 from public.class_teachers where section_id = p_id)
    when 'subjects' then exists (select 1 from public.class_subjects where subject_id = p_id)
    else false
  end;
  if v_used then
    raise exception 'this record is in use; archive it instead' using errcode = '23514';
  end if;
  execute format('delete from public.%I where id = $1', p_kind) using p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, ip)
  values (v_school, p_actor, 'delete', p_kind, p_id::text,
          v_row - 'school_id' - 'created_by' - 'updated_by' - 'created_at' - 'updated_at', p_ip);
end;
$$;

-- Sets or clears the class teacher of a section for the current academic year.
create or replace function public.class_teacher_set(
  p_actor uuid,
  p_section_id uuid,
  p_teacher_employee_id uuid,
  p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_class uuid;
  v_year uuid := public.academic_year_for(v_school, public.kathmandu_today());
  v_before uuid;
begin
  select class_id into v_class from public.sections where id = p_section_id and school_id = v_school;
  if v_class is null then
    raise exception 'section not found' using errcode = 'P0002';
  end if;
  if p_teacher_employee_id is not null and not exists (
       select 1 from public.employees where id = p_teacher_employee_id and school_id = v_school
         and deleted_at is null and status = 'active') then
    raise exception 'teacher not found' using errcode = 'P0002';
  end if;
  select teacher_employee_id into v_before from public.class_teachers
  where academic_year_id = v_year and section_id = p_section_id;
  if v_before is not distinct from p_teacher_employee_id then
    return;
  end if;
  if p_teacher_employee_id is null then
    delete from public.class_teachers where academic_year_id = v_year and section_id = p_section_id;
  else
    insert into public.class_teachers (school_id, academic_year_id, class_id, section_id,
                                       teacher_employee_id, created_by, updated_by)
    values (v_school, v_year, v_class, p_section_id, p_teacher_employee_id, p_actor, p_actor)
    on conflict (academic_year_id, section_id) do update
      set teacher_employee_id = excluded.teacher_employee_id, updated_by = excluded.updated_by;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'class_teachers', p_section_id::text,
          jsonb_build_object('teacher_employee_id', v_before, 'academic_year_id', v_year),
          jsonb_build_object('teacher_employee_id', p_teacher_employee_id, 'academic_year_id', v_year), p_ip);
end;
$$;

-- One class with its sections, class teachers (current year) and subjects with
-- teacher names, for every signed-in user of the school (Teachers read too).
create or replace function public.class_detail(p_class_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with c as (
    select * from public.classes where id = p_class_id and school_id = public.auth_school_id()
  ), yr as (
    select a.id from public.academic_years a
    where a.school_id = public.auth_school_id()
      and public.kathmandu_today() between a.start_date and a.end_date
  )
  select jsonb_build_object(
    'class', to_jsonb(c) - 'school_id' - 'created_by' - 'updated_by',
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id, 'name', s.name, 'archived_at', s.archived_at,
        'teacher', (select jsonb_build_object('id', e.id, 'name', e.full_name, 'code', e.code)
                    from public.class_teachers ct join public.employees e on e.id = ct.teacher_employee_id
                    where ct.section_id = s.id and ct.academic_year_id = (select id from yr)))
        order by lower(s.name))
      from public.sections s where s.class_id = c.id), '[]'::jsonb),
    'subjects', coalesce((
      select jsonb_agg((to_jsonb(cs) - 'school_id' - 'created_by' - 'updated_by')
        || jsonb_build_object('subject_name', sb.name, 'subject_code', sb.code,
                              'teacher_name', e.full_name, 'teacher_code', e.code)
        order by lower(sb.name))
      from public.class_subjects cs
      join public.subjects sb on sb.id = cs.subject_id
      left join public.employees e on e.id = cs.teacher_employee_id
      where cs.class_id = c.id), '[]'::jsonb)
  )
  from c;
$$;

-- Subjects a teacher (employee) teaches, for the employee view (FIELDS §18).
create or replace function public.subjects_taught(p_employee_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('class', c.name, 'subject', sb.name)
                            order by c.display_order, lower(c.name), lower(sb.name)), '[]'::jsonb)
  from public.class_subjects cs
  join public.classes c on c.id = cs.class_id
  join public.subjects sb on sb.id = cs.subject_id
  where cs.teacher_employee_id = p_employee_id and cs.school_id = public.auth_school_id();
$$;

-- Active employees for the teacher pick lists (O/M), at most 20 per search.
create or replace function public.employee_lookup(p_q text default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner') or public.has_role('manager') then coalesce((
    select jsonb_agg(jsonb_build_object('value', x.id, 'label', x.full_name || ' (' || x.code || ')'))
    from (
      select e.id, e.full_name, e.code from public.employees e
      where e.school_id = public.auth_school_id() and e.deleted_at is null and e.status = 'active'
        and (nullif(btrim(coalesce(p_q, '')), '') is null
             or lower(e.full_name) like '%' || lower(btrim(p_q)) || '%'
             or lower(e.code) like '%' || lower(btrim(p_q)) || '%')
      order by lower(e.full_name) limit 20) x), '[]'::jsonb) end;
$$;

-- employee_delete (T1.7) now also treats teaching assignments as use.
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
  if exists (select 1 from public.profiles where employee_id = p_id)
     or exists (select 1 from public.class_subjects where teacher_employee_id = p_id)
     or exists (select 1 from public.class_teachers where teacher_employee_id = p_id) then
    raise exception 'this employee is in use (login or teaching); deactivate instead' using errcode = '23514';
  end if;
  update public.employees set deleted_at = now(), updated_by = p_actor where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'delete', 'employees', p_id::text,
          jsonb_build_object('code', v_row ->> 'code', 'full_name', v_row ->> 'full_name'), null, p_ip);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.address_is_consistent(smallint, smallint, integer)
  from public, anon, authenticated;
grant execute on function public.address_is_consistent(smallint, smallint, integer) to service_role;

revoke execute on function public.academic_save(uuid, text, uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.academic_archive(uuid, text, uuid, boolean, text) from public, anon, authenticated;
revoke execute on function public.academic_delete(uuid, text, uuid, text) from public, anon, authenticated;
revoke execute on function public.class_teacher_set(uuid, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.academic_save(uuid, text, uuid, jsonb, text) to service_role;
grant execute on function public.academic_archive(uuid, text, uuid, boolean, text) to service_role;
grant execute on function public.academic_delete(uuid, text, uuid, text) to service_role;
grant execute on function public.class_teacher_set(uuid, uuid, uuid, text) to service_role;

revoke execute on function public.is_class_teacher(uuid, uuid) from public, anon;
revoke execute on function public.teaches_subject(uuid, uuid) from public, anon;
revoke execute on function public.class_detail(uuid) from public, anon;
revoke execute on function public.subjects_taught(uuid) from public, anon;
revoke execute on function public.employee_lookup(text) from public, anon;
grant execute on function public.is_class_teacher(uuid, uuid) to authenticated;
grant execute on function public.teaches_subject(uuid, uuid) to authenticated;
grant execute on function public.class_detail(uuid) to authenticated;
grant execute on function public.subjects_taught(uuid) to authenticated;
grant execute on function public.employee_lookup(text) to authenticated;
