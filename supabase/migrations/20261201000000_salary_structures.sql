-- T2.7 Salary structures (PRD FR-50, FR-51, §6.1; FIELDS Masters §27; D-099 answers, D-100).
-- - One row per employee and effective month. effective_from is always the 1st of a BS
--   month (Q6): an increment is a new row from a later month; older rows stay as history.
-- - pay_basis follows the employment type: daily wage = a daily rate (Q7), everyone else
--   a monthly basic.
-- - components (jsonb array): { name, kind: earning|deduction, amount_paisa | percent_bp }.
--   A percent is of basic (Q2), in basis points (1250 = 12.50 %). Daily-wage rows take
--   fixed deductions only (allowances for them are one-time earnings).
-- - Statutory (Q3, D-017): SSF and PF are opt-in flags per row (rates are settings);
--   income tax is a manual monthly amount. Nothing is deducted for an employee without
--   the flags.
-- - A row used by a verified run cannot change; an unused row can be corrected in place.
-- Office (O/M/A) reads; Owner and Accountant write (PRD §4). Functions closed (D-072).

-- ---------------------------------------------------------------------------
-- BS month helpers
-- ---------------------------------------------------------------------------
create or replace function public.bs_month_of(p_date date)
returns table (bs_year integer, bs_month smallint, start_date date, end_date date)
language sql
stable
security definer
set search_path = ''
as $$
  select x.bs_year, x.m::smallint, x.s, x.e
  from (
    select b.bs_year, m.i as m,
           b.start_date + coalesce((select sum(d) from unnest(b.month_days[1:m.i - 1]) d), 0)::integer as s,
           b.start_date + (select sum(d) from unnest(b.month_days[1:m.i]) d)::integer - 1 as e
    from public.bs_years b cross join generate_series(1, 12) m(i)
    where b.month_days is not null) x
  where p_date between x.s and x.e;
$$;

create or replace function public.bs_month_name(p_month integer)
returns text
language sql
immutable
set search_path = ''
as $$
  select (array['Baisakh', 'Jestha', 'Asar', 'Shrawan', 'Bhadra', 'Ashwin', 'Kartik', 'Mangsir',
                'Poush', 'Magh', 'Falgun', 'Chaitra'])[p_month];
$$;

-- Round half up of p_num / p_den for non-negative numbers (integer paisa, PRD §6.1).
create or replace function public.round_half_up(p_num numeric, p_den numeric)
returns bigint
language sql
immutable
set search_path = ''
as $$
  select floor((2 * p_num + p_den) / (2 * p_den))::bigint;
$$;

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------
create table public.salary_structures (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  employee_id uuid not null references public.employees (id),
  effective_from date not null,
  bs_year integer not null,
  bs_month smallint not null check (bs_month between 1 and 12),
  pay_basis text not null check (pay_basis in ('monthly', 'daily')),
  basic_paisa bigint not null check (basic_paisa between 1 and 100000000000),
  components jsonb not null default '[]'::jsonb check (jsonb_typeof(components) = 'array'),
  ssf_opt_in boolean not null default false,
  pf_opt_in boolean not null default false,
  monthly_tax_paisa bigint not null default 0 check (monthly_tax_paisa between 0 and 100000000000),
  note text check (note is null or length(note) <= 300),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  constraint salary_structures_key unique (employee_id, effective_from)
);
create index salary_structures_school_idx on public.salary_structures (school_id, employee_id, effective_from desc);
create index salary_structures_created_by_idx on public.salary_structures (created_by);
create index salary_structures_updated_by_idx on public.salary_structures (updated_by);
create trigger salary_structures_set_updated_at before update on public.salary_structures
  for each row execute function public.set_updated_at();

alter table public.salary_structures enable row level security;
revoke all on public.salary_structures from public, anon, authenticated;
grant select on public.salary_structures to authenticated;
grant select, insert, update on public.salary_structures to service_role;
create policy salary_structures_select on public.salary_structures for select to authenticated
  using (school_id = (select public.auth_school_id()) and (select public.is_office()));

-- The structure in force for an employee in the BS month starting on p_month_start.
create or replace function public.salary_structure_for(p_employee uuid, p_month_start date)
returns public.salary_structures
language sql
stable
security definer
set search_path = ''
as $$
  select * from public.salary_structures
  where employee_id = p_employee and effective_from <= p_month_start
  order by effective_from desc limit 1;
$$;

-- Monthly gross of a structure: basic + earnings (percent of basic rounded half up).
-- For a daily rate this is the rate itself.
create or replace function public.salary_structure_gross(p_row public.salary_structures)
returns bigint
language sql
immutable
set search_path = ''
as $$
  select p_row.basic_paisa + coalesce((
    select sum(case when c ? 'amount_paisa' then (c ->> 'amount_paisa')::bigint
                    else public.round_half_up(p_row.basic_paisa * (c ->> 'percent_bp')::numeric, 10000) end)
    from jsonb_array_elements(p_row.components) c where c ->> 'kind' = 'earning'), 0);
$$;

-- Validated, trimmed components (raises 22023 with a plain message).
create or replace function public.salary_clean_components(p_components jsonb, p_daily boolean)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_item jsonb;
  v_name text;
  v_out jsonb := '[]'::jsonb;
  v_names text[] := '{}';
begin
  if p_components is null then
    return v_out;
  end if;
  if jsonb_typeof(p_components) <> 'array' or jsonb_array_length(p_components) > 20 then
    raise exception 'give at most 20 components' using errcode = '22023';
  end if;
  for v_item in select * from jsonb_array_elements(p_components) loop
    v_name := btrim(coalesce(v_item ->> 'name', ''));
    if length(v_name) not between 1 and 60 then
      raise exception 'each component needs a name (up to 60 characters)' using errcode = '22023';
    end if;
    if lower(v_name) = any (v_names) then
      raise exception 'component "%" is listed twice', v_name using errcode = '22023';
    end if;
    v_names := v_names || lower(v_name);
    if coalesce(v_item ->> 'kind', '') not in ('earning', 'deduction') then
      raise exception 'component "%": choose earning or deduction', v_name using errcode = '22023';
    end if;
    if (v_item ? 'amount_paisa' and v_item ->> 'amount_paisa' is not null)
       = (v_item ? 'percent_bp' and v_item ->> 'percent_bp' is not null) then
      raise exception 'component "%": give an amount or a percent of basic', v_name using errcode = '22023';
    end if;
    if v_item ->> 'amount_paisa' is not null
       and (v_item ->> 'amount_paisa')::bigint not between 1 and 100000000000 then
      raise exception 'component "%": the amount must be above zero', v_name using errcode = '22023';
    end if;
    if v_item ->> 'percent_bp' is not null and (v_item ->> 'percent_bp')::integer not between 1 and 100000 then
      raise exception 'component "%": the percent must be between 0.01 and 1000', v_name using errcode = '22023';
    end if;
    if p_daily and (v_item ->> 'kind' = 'earning' or v_item ->> 'percent_bp' is not null) then
      raise exception 'a daily-wage structure takes fixed deductions only; give allowances as one-time earnings'
        using errcode = '22023';
    end if;
    v_out := v_out || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
      'name', v_name, 'kind', v_item ->> 'kind',
      'amount_paisa', (v_item ->> 'amount_paisa')::bigint,
      'percent_bp', (v_item ->> 'percent_bp')::integer)));
  end loop;
  return v_out;
end;
$$;

-- Is the structure used by a run that is past draft (awaiting, verified, paid)?
-- salary_slips arrives with T2.9; until then nothing is used.
create or replace function public.salary_structure_used(p_structure uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select false;
$$;

-- Was the salary of the employee's school for this BS month already verified (or sent
-- for approval)? Replaced in T2.9 once runs exist.
create or replace function public.salary_month_locked(p_school uuid, p_bs_year integer, p_bs_month integer)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select false;
$$;

-- ---------------------------------------------------------------------------
-- Save (Owner, Accountant). p_effective_from must be the 1st of a BS month.
-- ---------------------------------------------------------------------------
create or replace function public.salary_structure_save(
  p_actor uuid, p_employee uuid, p_effective_from date, p_basic bigint, p_components jsonb,
  p_ssf boolean, p_pf boolean, p_monthly_tax bigint, p_note text, p_ip text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'accountant']::public.app_role[]);
  v_emp public.employees;
  v_month record;
  v_old public.salary_structures;
  v_daily boolean;
  v_components jsonb;
  v_id uuid;
begin
  select * into v_emp from public.employees where id = p_employee and school_id = v_school and deleted_at is null;
  if v_emp.id is null then
    raise exception 'employee not found' using errcode = 'P0002';
  end if;
  select * into v_month from public.bs_month_of(p_effective_from);
  if v_month.start_date is null or v_month.start_date <> p_effective_from then
    raise exception 'a salary structure starts on the 1st of a BS month' using errcode = '22023';
  end if;
  if coalesce(p_basic, 0) <= 0 then
    raise exception 'enter the basic salary' using errcode = '22023';
  end if;
  if coalesce(p_monthly_tax, 0) < 0 then
    raise exception 'income tax cannot be negative' using errcode = '22023';
  end if;
  v_daily := v_emp.employment_type = 'daily_wage';
  v_components := public.salary_clean_components(p_components, v_daily);
  if public.salary_month_locked(v_school, v_month.bs_year, v_month.bs_month) then
    raise exception 'IN_USE: salary for % % is already verified; start the change from the next month',
      public.bs_month_name(v_month.bs_month), v_month.bs_year using errcode = 'P0001';
  end if;
  select * into v_old from public.salary_structures where employee_id = p_employee and effective_from = p_effective_from
  for update;
  if v_old.id is not null then
    if public.salary_structure_used(v_old.id) then
      raise exception 'IN_USE: this structure is used by a verified salary run; add an increment from a later month'
        using errcode = 'P0001';
    end if;
    update public.salary_structures set basic_paisa = p_basic, components = v_components,
      pay_basis = case when v_daily then 'daily' else 'monthly' end,
      ssf_opt_in = coalesce(p_ssf, false), pf_opt_in = coalesce(p_pf, false),
      monthly_tax_paisa = coalesce(p_monthly_tax, 0), note = nullif(btrim(coalesce(p_note, '')), ''),
      updated_by = p_actor
    where id = v_old.id;
    v_id := v_old.id;
  else
    insert into public.salary_structures (school_id, employee_id, effective_from, bs_year, bs_month, pay_basis,
      basic_paisa, components, ssf_opt_in, pf_opt_in, monthly_tax_paisa, note, created_by, updated_by)
    values (v_school, p_employee, p_effective_from, v_month.bs_year, v_month.bs_month,
      case when v_daily then 'daily' else 'monthly' end, p_basic, v_components, coalesce(p_ssf, false),
      coalesce(p_pf, false), coalesce(p_monthly_tax, 0), nullif(btrim(coalesce(p_note, '')), ''), p_actor, p_actor)
    returning id into v_id;
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when v_old.id is null then 'create' else 'update' end, 'salary_structures', v_id::text,
          case when v_old.id is not null then jsonb_build_object('basic_paisa', v_old.basic_paisa,
            'components', v_old.components, 'ssf', v_old.ssf_opt_in, 'pf', v_old.pf_opt_in,
            'monthly_tax_paisa', v_old.monthly_tax_paisa) end,
          jsonb_build_object('employee', v_emp.code, 'effective_from', p_effective_from, 'basic_paisa', p_basic,
            'components', v_components, 'ssf', coalesce(p_ssf, false), 'pf', coalesce(p_pf, false),
            'monthly_tax_paisa', coalesce(p_monthly_tax, 0)), p_ip);
  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reads (office)
-- ---------------------------------------------------------------------------
-- Employees with the structure in force in the current BS month (or none), paged.
create or replace function public.list_salary_structures(
  p_q text default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with m as (select start_date from public.bs_month_of(public.kathmandu_today())),
  f as (
    select e.id, e.code, e.full_name, e.employment_type, e.designation, e.status,
           s.id as structure_id, s.effective_from, s.bs_year, s.bs_month, s.pay_basis, s.basic_paisa,
           s.components, s.ssf_opt_in, s.pf_opt_in, s.monthly_tax_paisa,
           case when s.id is not null then public.salary_structure_gross(s) end as gross_paisa,
           (select count(*) from public.salary_structures x where x.employee_id = e.id) as versions,
           (select min(x.effective_from) from public.salary_structures x
            where x.employee_id = e.id and x.effective_from > (select start_date from m)) as next_from
    from public.employees e
    left join lateral (select * from public.salary_structures x
                       where x.employee_id = e.id and x.effective_from <= coalesce((select start_date from m), current_date)
                       order by x.effective_from desc limit 1) s on true
    where e.school_id = public.auth_school_id() and e.deleted_at is null and e.status = 'active'
      and (nullif(btrim(coalesce(p_q, '')), '') is null
           or lower(e.full_name) like '%' || lower(btrim(p_q)) || '%'
           or lower(e.code) like '%' || lower(btrim(p_q)) || '%'))
  select case when public.is_office() then jsonb_build_object(
    'total', (select count(*) from f),
    'without_structure', (select count(*) from f where structure_id is null),
    'total_gross_paisa', (select coalesce(sum(gross_paisa), 0) from f where pay_basis = 'monthly'),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) order by lower(x.full_name), x.id)
      from (select * from f order by lower(full_name), id
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

-- Every structure row of one employee, newest first (history of increments).
create or replace function public.salary_structure_history(p_employee uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_office() then coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'effective_from', s.effective_from, 'bs_year', s.bs_year,
      'bs_month', s.bs_month, 'pay_basis', s.pay_basis, 'basic_paisa', s.basic_paisa, 'components', s.components,
      'ssf_opt_in', s.ssf_opt_in, 'pf_opt_in', s.pf_opt_in, 'monthly_tax_paisa', s.monthly_tax_paisa,
      'note', s.note, 'gross_paisa', public.salary_structure_gross(s), 'used', public.salary_structure_used(s.id),
      'created_at', s.created_at) order by s.effective_from desc)
    from public.salary_structures s
    where s.employee_id = p_employee and s.school_id = public.auth_school_id()), '[]'::jsonb) end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072)
-- ---------------------------------------------------------------------------
revoke execute on function public.bs_month_of(date) from public, anon, authenticated;
revoke execute on function public.bs_month_name(integer) from public, anon, authenticated;
revoke execute on function public.round_half_up(numeric, numeric) from public, anon, authenticated;
revoke execute on function public.salary_structure_for(uuid, date) from public, anon, authenticated;
revoke execute on function public.salary_structure_gross(public.salary_structures) from public, anon, authenticated;
revoke execute on function public.salary_clean_components(jsonb, boolean) from public, anon, authenticated;
revoke execute on function public.salary_structure_used(uuid) from public, anon, authenticated;
revoke execute on function public.salary_month_locked(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.salary_structure_save(uuid, uuid, date, bigint, jsonb, boolean, boolean, bigint, text, text)
  from public, anon, authenticated;
revoke execute on function public.list_salary_structures(text, integer, integer) from public, anon;
revoke execute on function public.salary_structure_history(uuid) from public, anon;
grant execute on function public.salary_structure_save(uuid, uuid, date, bigint, jsonb, boolean, boolean, bigint, text, text)
  to service_role;
grant execute on function public.list_salary_structures(text, integer, integer) to authenticated;
grant execute on function public.salary_structure_history(uuid) to authenticated;
