-- T4.3 checks (D-124): outstanding list (filters, paging, totals over the whole filter,
-- due = Student Receivable balance), reminder template (Owner/Accountant), reminder log
-- (who, when, student, amount; insert-only; "last reminded" in the list), Teacher and
-- another school refused, grants. Own ids only ("Test School R"). Pass = no error. Rolled back.

begin;

create temp table t_results (label text not null) on commit drop;

create function pg_temp.ok(p_label text, p_condition boolean, p_detail text default null)
returns void
language plpgsql as $$
begin
  if p_condition is distinct from true then
    raise exception 'FAIL: % %', p_label, coalesce('(' || p_detail || ')', '');
  end if;
  insert into t_results values (p_label);
end;
$$;

create function pg_temp.state_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'none';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  begin
    set local role authenticated;
    execute p_sql into v;
    reset role;
  exception when others then
    reset role;
    v := 'ERROR:' || sqlstate;
  end;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;

insert into auth.users (id, email) values
  ('f6000000-0000-0000-0000-000000000001', 'owner@r.test'),
  ('f6000000-0000-0000-0000-000000000002', 'manager@r.test'),
  ('f6000000-0000-0000-0000-000000000003', 'acct@r.test'),
  ('f6000000-0000-0000-0000-000000000004', 'teacher@r.test'),
  ('f6000000-0000-0000-0000-000000000005', 'owner@q.test');
insert into public.schools (id, name, phone) values
  ('f6111111-0000-0000-0000-000000000000', 'Test School R', '061-000111'),
  ('f6222222-0000-0000-0000-000000000000', 'Test School Q', null);
insert into public.profiles (user_id, school_id, full_name, username) values
  ('f6000000-0000-0000-0000-000000000001', 'f6111111-0000-0000-0000-000000000000', 'R Owner', 'rowner'),
  ('f6000000-0000-0000-0000-000000000002', 'f6111111-0000-0000-0000-000000000000', 'R Manager', 'rmanager'),
  ('f6000000-0000-0000-0000-000000000003', 'f6111111-0000-0000-0000-000000000000', 'R Acct', 'racct'),
  ('f6000000-0000-0000-0000-000000000004', 'f6111111-0000-0000-0000-000000000000', 'R Teacher', 'rteacher'),
  ('f6000000-0000-0000-0000-000000000005', 'f6222222-0000-0000-0000-000000000000', 'Q Owner', 'qowner');
insert into public.user_roles (school_id, user_id, role) values
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000001', 'owner'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000002', 'manager'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000003', 'accountant'),
  ('f6111111-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000004', 'teacher'),
  ('f6222222-0000-0000-0000-000000000000', 'f6000000-0000-0000-0000-000000000005', 'owner');

do $$
declare
  t_owner constant uuid := 'f6000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'f6000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'f6000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'f6000000-0000-0000-0000-000000000004';
  t_other constant uuid := 'f6000000-0000-0000-0000-000000000005';
  v_school constant uuid := 'f6111111-0000-0000-0000-000000000000';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_year uuid; v_c1 uuid; v_c2 uuid; v_sec uuid; v_s1 uuid; v_s2 uuid; v_s3 uuid; v_s4 uuid;
  v_tuition uuid; v_route uuid; v_stop uuid; v_j jsonb; v_list text;
begin
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;

  v_year := public.academic_year_for(v_school, v_bs.start_date);
  v_c1 := public.academic_save(t_owner, 'classes', null, '{"name":"R Class 4","display_order":4}');
  v_c2 := public.academic_save(t_owner, 'classes', null, '{"name":"R Class 5","display_order":5}');
  v_sec := public.academic_save(t_owner, 'sections', null, format('{"class_id":"%s","name":"A"}', v_c1)::jsonb);
  v_s1 := public.student_save(t_owner, null, format('{"student_no":"R-1","joined_on":"2025-04-14","class_id":"%s","section_id":"%s","full_name":"Rem One"}', v_c1, v_sec)::jsonb,
    '[{"relation":"father","full_name":"Father One","phone":"9801111001","is_primary":true}]'::jsonb);
  v_s2 := public.student_save(t_owner, null, format('{"student_no":"R-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Rem Two"}', v_c1)::jsonb,
    '[{"relation":"mother","full_name":"Mother Two","alt_phone":"9802222002"}]'::jsonb);
  v_s3 := public.student_save(t_owner, null, format('{"student_no":"R-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Rem Three"}', v_c2)::jsonb);
  v_s4 := public.student_save(t_owner, null, format('{"student_no":"R-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Rem Four"}', v_c2)::jsonb);
  v_tuition := public.money_master_save(t_acct, 'fee_heads', null, '{"name":"Tuition"}');
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_c1, 'fee_head_id', v_tuition, 'amount_paisa', 500000));
  perform public.money_master_save(t_acct, 'fee_structure_lines', null, jsonb_build_object(
    'academic_year_id', v_year, 'class_id', v_c2, 'fee_head_id', v_tuition, 'amount_paisa', 400000));
  v_route := public.transport_route_save(t_owner, null, '{"name":"R Route"}');
  v_stop := public.route_stop_save(t_owner, null, v_route, '{"name":"R Stop","fee_paisa":100000}');

  -- Fake money: s1 opening Rs. 2,500 from 75 days ago + this month's dues; s2 pays part;
  -- s3 pays all; s4 owes this month only.
  perform public.post_opening_balance(t_acct, 'student', v_s1, v_today - 75, 250000, null, null, 'idem-r-open-1');
  perform public.generate_dues(t_acct, v_bs.bs_year::smallint, v_bs.month, array[v_c1, v_c2],
    v_bs.start_date + 9, '{}', null, 'idem-r-dues-1');
  perform public.collect_payment(t_acct, v_s2, v_today, 'cash', null, 300000, 0, null, null, null, null, null, null, null, 'idem-r-pay-0001');
  perform public.collect_payment(t_acct, v_s3, v_today, 'cash', null, 400000, 0, null, null, null, null, null, null, null, 'idem-r-pay-0002');
  perform public.transport_assign(t_manager, v_s1, v_stop, v_bs.bs_year::smallint, v_bs.month);

  -- 1. Outstanding list: who owes, totals over the whole filter, due = ledger balance.
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list()::text')::jsonb;
  perform pg_temp.ok('list holds only students who owe',
    (v_j ->> 'total')::int = 3
    and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'student_id' = v_s3::text), v_j::text);
  perform pg_temp.ok('total due over the whole filter = 7,500 + 2,000 + 4,000',
    (v_j ->> 'total_due_paisa')::bigint = 1350000, v_j::text);
  perform pg_temp.ok('highest due first',
    v_j -> 'rows' -> 0 ->> 'student_id' = v_s1::text and (v_j -> 'rows' -> 0 ->> 'due_paisa')::bigint = 750000, v_j::text);
  perform pg_temp.ok('row due equals the student ledger balance (Student Receivable)',
    not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r
                where (r ->> 'due_paisa')::bigint <> public.student_outstanding_paisa(v_school, (r ->> 'student_id')::uuid)));
  perform pg_temp.ok('row carries class, section, route and guardian phone',
    (select r ->> 'class_name' = 'R Class 4' and r ->> 'section_name' = 'A' and r ->> 'route_name' = 'R Route'
       and r ->> 'guardian_phone' = '9801111001' and (r ->> 'due_date')::date = v_today - 75
     from jsonb_array_elements(v_j -> 'rows') r where r ->> 'student_id' = v_s1::text), v_j::text);
  perform pg_temp.ok('alternate phone used when the guardian has no phone',
    (select r ->> 'guardian_phone' = '9802222002' from jsonb_array_elements(v_j -> 'rows') r
     where r ->> 'student_id' = v_s2::text), v_j::text);
  perform pg_temp.ok('months overdue counted from the oldest unpaid due',
    (select (r ->> 'months_overdue')::int >= 2 from jsonb_array_elements(v_j -> 'rows') r where r ->> 'student_id' = v_s1::text), v_j::text);

  -- 2. Filters and paging.
  v_j := pg_temp.as_user(t_acct, format('select public.outstanding_list(p_class => %L)::text', v_c2))::jsonb;
  perform pg_temp.ok('class filter', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s4::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, format('select public.outstanding_list(p_section => %L)::text', v_sec))::jsonb;
  perform pg_temp.ok('section filter', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s1::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, format('select public.outstanding_list(p_route => %L)::text', v_route))::jsonb;
  perform pg_temp.ok('route filter', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s1::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list(p_min_paisa => 300000)::text')::jsonb;
  perform pg_temp.ok('minimum amount filter, total over the filter',
    (v_j ->> 'total')::int = 2 and (v_j ->> 'total_due_paisa')::bigint = 1150000, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list(p_months_overdue => 2)::text')::jsonb;
  perform pg_temp.ok('months overdue filter', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s1::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list(p_q => ''two'')::text')::jsonb;
  perform pg_temp.ok('search by name', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s2::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list(p_q => ''r-4'')::text')::jsonb;
  perform pg_temp.ok('search by number', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s4::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list(p_limit => 1, p_offset => 1)::text')::jsonb;
  perform pg_temp.ok('paged: one row, totals still cover the whole filter',
    jsonb_array_length(v_j -> 'rows') = 1 and (v_j ->> 'total')::int = 3
    and (v_j ->> 'total_due_paisa')::bigint = 1350000 and v_j -> 'rows' -> 0 ->> 'student_id' = v_s4::text, v_j::text);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list(p_limit => 1000)::text')::jsonb;
  perform pg_temp.ok('page size capped at 100', jsonb_array_length(v_j -> 'rows') <= 100);

  -- 3. Rights: Owner, Manager, Accountant read; Teacher and other schools do not.
  perform pg_temp.ok('manager and owner read the list',
    (pg_temp.as_user(t_manager, 'select public.outstanding_list()::text')::jsonb ->> 'total')::int = 3
    and (pg_temp.as_user(t_owner, 'select public.outstanding_list()::text')::jsonb ->> 'total')::int = 3);
  perform pg_temp.ok('teacher refused',
    pg_temp.as_user(t_teacher, 'select public.outstanding_list()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, 'select public.reminder_context()::text') = 'ERROR:42501'
    and pg_temp.as_user(t_teacher, format('select public.reminder_log_list(%L, %L)::text', v_today, v_today)) = 'ERROR:42501');
  perform pg_temp.ok('another school sees none of these students',
    (pg_temp.as_user(t_other, 'select public.outstanding_list()::text')::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('anon cannot call the reads',
    not has_function_privilege('anon', 'public.outstanding_list(uuid, uuid, uuid, bigint, integer, text, integer, integer)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.reminder_context()', 'EXECUTE'));

  -- 4. Template: Owner / Accountant save (audited); Manager reads.
  v_j := pg_temp.as_user(t_manager, 'select public.reminder_context()::text')::jsonb;
  perform pg_temp.ok('context: school, contact, default template',
    v_j ->> 'school_name' = 'Test School R' and v_j ->> 'school_phone' = '061-000111'
    and v_j ->> 'template' = public.reminder_default_template() and not (v_j ->> 'custom')::boolean, v_j::text);
  perform pg_temp.ok('manager cannot change the template',
    pg_temp.state_of(format('select public.reminder_template_save(%L, ''Pay {amount} please now'')', t_manager)) = '42501');
  perform pg_temp.ok('teacher cannot change the template',
    pg_temp.state_of(format('select public.reminder_template_save(%L, ''Pay {amount} please now'')', t_teacher)) = '42501');
  perform pg_temp.ok('a template without {amount} refused',
    pg_temp.state_of(format('select public.reminder_template_save(%L, ''Please pay the fee soon'')', t_acct)) = '22023');
  perform public.reminder_template_save(t_acct, '{school}: {student} owes {amount} since {due_date}. Call {contact}.');
  v_j := pg_temp.as_user(t_owner, 'select public.reminder_context()::text')::jsonb;
  perform pg_temp.ok('saved template is used', v_j ->> 'template' like '{school}: {student} owes%' and (v_j ->> 'custom')::boolean);
  perform public.reminder_template_save(t_owner, '  ');
  perform pg_temp.ok('empty text goes back to the default',
    public.reminder_template_of(v_school) = public.reminder_default_template());
  perform pg_temp.ok('template changes audited with before and after',
    (select count(*) from public.audit_logs where table_name = 'reminder_templates' and school_id = v_school) = 2);
  perform pg_temp.ok('another school keeps its own default',
    public.reminder_template_of('f6222222-0000-0000-0000-000000000000') = public.reminder_default_template());

  -- 5. Reminder log: amount from the database; last reminded in the list.
  perform pg_temp.ok('teacher cannot log a reminder',
    pg_temp.state_of(format('select public.reminder_log_add(%L, %L, ''copy'')', t_teacher, v_s1)) = '42501');
  perform pg_temp.ok('another school cannot log a reminder for this student',
    pg_temp.state_of(format('select public.reminder_log_add(%L, %L, ''copy'')', t_other, v_s1)) = 'P0002');
  perform pg_temp.ok('nothing due: refused',
    pg_temp.state_of(format('select public.reminder_log_add(%L, %L, ''copy'')', t_acct, v_s3)) = 'P0001:NOTHING_DUE');
  perform pg_temp.ok('unknown channel refused',
    pg_temp.state_of(format('select public.reminder_log_add(%L, %L, ''sms'')', t_acct, v_s1)) = '22023');
  v_j := public.reminder_log_add(t_manager, v_s1, 'whatsapp', '198.51.100.40');
  perform pg_temp.ok('log returns the student''s own amount, due date and phone',
    (v_j ->> 'amount_paisa')::bigint = 750000 and v_j ->> 'full_name' = 'Rem One'
    and v_j ->> 'guardian_phone' = '9801111001' and (v_j ->> 'due_date')::date = v_today - 75, v_j::text);
  perform public.reminder_log_add(t_acct, v_s2, 'copy');
  perform pg_temp.ok('log row: who, student, amount, channel',
    (select count(*) = 1 from public.collection_reminders where school_id = v_school and student_id = v_s1
       and reminded_by = t_manager and amount_paisa = 750000 and channel = 'whatsapp'));
  perform pg_temp.ok('reminder audited',
    (select count(*) from public.audit_logs where table_name = 'collection_reminders' and school_id = v_school) = 2);
  v_j := pg_temp.as_user(t_acct, 'select public.outstanding_list()::text')::jsonb;
  perform pg_temp.ok('list shows last reminded (who, when, count)',
    (select r ->> 'last_reminded_by' = 'R Manager' and r ->> 'last_reminded_at' is not null
       and (r ->> 'reminders_count')::int = 1 and (r ->> 'last_reminded_paisa')::bigint = 750000
     from jsonb_array_elements(v_j -> 'rows') r where r ->> 'student_id' = v_s1::text)
    and (select r ->> 'last_reminded_at' is null from jsonb_array_elements(v_j -> 'rows') r
         where r ->> 'student_id' = v_s4::text), v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.reminder_log_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('log list: today, totals over the filter',
    (v_j ->> 'total')::int = 2 and (v_j ->> 'total_amount_paisa')::bigint = 950000
    and (v_j ->> 'students')::int = 2, v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.reminder_log_list(%L, %L, ''one'')::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('log list search', (v_j ->> 'total')::int = 1 and v_j -> 'rows' -> 0 ->> 'by_name' = 'R Manager', v_j::text);
  v_j := pg_temp.as_user(t_owner, format('select public.reminder_log_list(%L, %L)::text', v_today - 10, v_today - 1))::jsonb;
  perform pg_temp.ok('log list outside the range is empty', (v_j ->> 'total')::int = 0, v_j::text);
  perform pg_temp.ok('another school''s log is empty',
    (pg_temp.as_user(t_other, format('select public.reminder_log_list(%L, %L)::text', v_today, v_today))::jsonb ->> 'total')::int = 0);

  -- 6. Log is append-only; tables are read-only for app users; writes are service-role only.
  perform pg_temp.ok('log rows cannot be changed',
    pg_temp.state_of(format('update public.collection_reminders set amount_paisa = 1 where student_id = %L', v_s1)) = '42501');
  perform pg_temp.ok('log rows cannot be deleted',
    pg_temp.state_of(format('delete from public.collection_reminders where student_id = %L', v_s1)) = '42501');
  perform pg_temp.ok('owner cannot insert into the log directly',
    pg_temp.as_user(t_owner, format('insert into public.collection_reminders (school_id, student_id, amount_paisa, channel, reminded_by) values (%L, %L, 1, ''copy'', %L) returning 1', v_school, v_s1, t_owner)) = 'ERROR:42501');
  perform pg_temp.ok('teacher reads no log rows',
    pg_temp.as_user(t_teacher, 'select count(*)::text from public.collection_reminders') = '0'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.reminder_templates') = '0');
  perform pg_temp.ok('accountant reads the log rows of the school',
    pg_temp.as_user(t_acct, 'select count(*)::text from public.collection_reminders') = '2');
  perform pg_temp.ok('app roles cannot call the write functions',
    not has_function_privilege('authenticated', 'public.reminder_log_add(uuid, uuid, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.reminder_template_save(uuid, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.reminder_student(uuid, uuid)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.reminder_log_add(uuid, uuid, text, text)', 'EXECUTE'));
  perform pg_temp.ok('RLS on and school_id on the new tables',
    (select bool_and(c.relrowsecurity) from pg_class c
     where c.oid in ('public.reminder_templates'::regclass, 'public.collection_reminders'::regclass))
    and (select count(*) = 2 from information_schema.columns where table_schema = 'public'
         and table_name in ('reminder_templates', 'collection_reminders') and column_name = 'school_id'));
end;
$$;

select count(*) || ' collection reminder checks passed' as result from t_results;

rollback;
