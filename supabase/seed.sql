-- Seed for the hosted dev project (fake data only; D-059, D-065).
-- `pnpm db:reset` runs migrations, this file, then scripts/seed-demo-users.mjs
-- (the four demo logins live in Supabase Auth, created through the admin API;
-- that script also writes their profiles and user_roles for the school below).
--
-- Rows are added here by the tasks that create their tables:
--   T1.1  fake school (id must match DEMO_SCHOOL_ID in scripts/demo-users.mjs)
--   T1.6  classes and sections
insert into public.schools (id, name, address, phone, email)
values (
  'd0000000-0000-4000-8000-000000000001',
  'Demo Boarding School',
  'Demo Tole, Ward 1, Demo Municipality',
  '01-0000000',
  'office@demo.school'
)
on conflict (id) do nothing;

-- T1.8 classes, sections and 2,000 fake students with a primary guardian (performance
-- check of the student list). Names are generated; no real person. Safe to repeat.
insert into public.classes (school_id, name, display_order, class_group)
select 'd0000000-0000-4000-8000-000000000001', c.name, c.ord, c.grp
from (values ('Nursery', 0, 'primary'), ('LKG', 1, 'primary'), ('UKG', 2, 'primary'),
             ('Class 1', 3, 'primary'), ('Class 2', 4, 'primary'), ('Class 3', 5, 'primary'),
             ('Class 4', 6, 'primary'), ('Class 5', 7, 'primary'), ('Class 6', 8, 'secondary'),
             ('Class 7', 9, 'secondary'), ('Class 8', 10, 'secondary'), ('Class 9', 11, 'secondary'),
             ('Class 10', 12, 'secondary')) as c(name, ord, grp)
on conflict do nothing;

insert into public.sections (school_id, class_id, name)
select c.school_id, c.id, x.name
from public.classes c cross join (values ('A'), ('B')) as x(name)
where c.school_id = 'd0000000-0000-4000-8000-000000000001'
on conflict do nothing;

with given(n, first_name) as (
  select row_number() over (), v from unnest(array['Aarav', 'Asha', 'Bikash', 'Binita', 'Chandra',
    'Deepa', 'Gita', 'Hari', 'Kiran', 'Laxmi', 'Manish', 'Nisha', 'Prakash', 'Puja', 'Ramesh',
    'Sabina', 'Suman', 'Sunita', 'Umesh', 'Yamuna']) v
), family(n, last_name) as (
  select row_number() over (), v from unnest(array['Adhikari', 'Bhandari', 'Gurung', 'KC', 'Magar',
    'Rai', 'Shrestha', 'Tamang', 'Thapa', 'Yadav']) v
), slots as (
  select g as i, s.id as section_id, s.class_id,
         row_number() over (partition by s.id order by g) as roll
  from generate_series(1, 2000) g
  join lateral (
    select x.id, x.class_id from public.sections x
    join public.classes c on c.id = x.class_id
    where x.school_id = 'd0000000-0000-4000-8000-000000000001'
    order by c.display_order, x.name
    offset ((g - 1) % 26) limit 1) s on true
)
insert into public.students (school_id, student_no, joined_on, roll_no, class_id, section_id,
  full_name, gender, date_of_birth)
select 'd0000000-0000-4000-8000-000000000001', 'STU-' || lpad(sl.i::text, 4, '0'), date '2025-04-14',
       sl.roll, sl.class_id, sl.section_id,
       gv.first_name || ' ' || fm.last_name,
       case when gv.n % 2 = 0 then 'female' else 'male' end,
       date '2012-01-01' + (sl.i % 3000)
from slots sl
join given gv on gv.n = 1 + (sl.i % 20)
join family fm on fm.n = 1 + ((sl.i / 20) % 10)
on conflict do nothing;

insert into public.student_guardians (school_id, student_id, relation, full_name, phone, is_primary)
select s.school_id, s.id, 'father', 'Guardian of ' || s.full_name,
       '98' || lpad((substring(s.student_no from 5))::text, 8, '0'), true
from public.students s
where s.school_id = 'd0000000-0000-4000-8000-000000000001' and s.student_no like 'STU-%'
  and not exists (select 1 from public.student_guardians g where g.student_id = s.id);

-- T1.11 / T1.12 demo money setup: one bank, three fee heads and class fees for the
-- current academic year (Tuition by class every month, Computer every month from
-- Class 1, Exam in Ashwin and Falgun). Fake amounts. Safe to repeat.
do $$
declare
  v_school constant uuid := 'd0000000-0000-4000-8000-000000000001';
  v_year uuid := public.academic_year_for(v_school, public.kathmandu_today());
  v_head record;
begin
  if not exists (select 1 from public.bank_accounts where school_id = v_school) then
    insert into public.bank_accounts (school_id, name, bank_name, account_ref_masked, ledger_account_id)
    values (v_school, 'Demo Bank Current', 'Demo Bank', '****1234',
            public.add_child_account(v_school, null, 'bank', 'Demo Bank Current'));
  end if;
  for v_head in select * from (values ('Tuition', 1, 'tuition'), ('Computer', 2, 'computer'), ('Exam', 3, 'exam'))
                as h(name, ord, category) loop
    if not exists (select 1 from public.fee_heads where school_id = v_school and lower(name) = lower(v_head.name)) then
      insert into public.fee_heads (school_id, name, category, display_order, default_frequency, income_account_id)
      values (v_school, v_head.name, v_head.category, v_head.ord, 'monthly',
              public.add_child_account(v_school, null, 'fee_income', v_head.name));
    end if;
  end loop;
  insert into public.fee_structure_lines (school_id, academic_year_id, class_id, fee_head_id, bs_month, amount_paisa)
  select v_school, v_year, c.id, h.id, m.month,
         case h.name when 'Tuition' then 250000 + c.display_order * 25000
                     when 'Computer' then 50000 else 80000 end
  from public.classes c
  cross join public.fee_heads h
  cross join lateral (select null::smallint as month where h.name <> 'Exam'
                      union all select x::smallint from unnest(array[6, 11]) x where h.name = 'Exam') m
  where c.school_id = v_school and h.school_id = v_school
    and (h.name <> 'Computer' or c.display_order >= 3)
  on conflict do nothing;
end;
$$;
