-- T1.11b checks: custom number series. SR- body 4 start 1250 gives SR-1250, SR-1251;
-- raise only; end number and valid dates refuse; default series per type; student
-- number series; roles (O/A write, M reads, T nothing); audit.
-- Run: `pnpm db:test` or the SQL Editor. Pass = no error. Rolled back. Own ids only.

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
  return sqlstate;
end;
$$;

-- Runs p_sql as a signed-in user; returns its text result, or 'ERROR:<sqlstate>'.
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
  ('e5000000-0000-0000-0000-000000000001', 'owner@n.test'),
  ('e5000000-0000-0000-0000-000000000002', 'manager@n.test'),
  ('e5000000-0000-0000-0000-000000000003', 'acct@n.test'),
  ('e5000000-0000-0000-0000-000000000004', 'teacher@n.test');
insert into public.schools (id, name) values ('e5111111-0000-0000-0000-000000000000', 'Test School N');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e5000000-0000-0000-0000-000000000001', 'e5111111-0000-0000-0000-000000000000', 'N Owner', 'nowner'),
  ('e5000000-0000-0000-0000-000000000002', 'e5111111-0000-0000-0000-000000000000', 'N Manager', 'nmanager'),
  ('e5000000-0000-0000-0000-000000000003', 'e5111111-0000-0000-0000-000000000000', 'N Acct', 'nacct'),
  ('e5000000-0000-0000-0000-000000000004', 'e5111111-0000-0000-0000-000000000000', 'N Teacher', 'nteacher');
insert into public.user_roles (school_id, user_id, role) values
  ('e5111111-0000-0000-0000-000000000000', 'e5000000-0000-0000-0000-000000000001', 'owner'),
  ('e5111111-0000-0000-0000-000000000000', 'e5000000-0000-0000-0000-000000000002', 'manager'),
  ('e5111111-0000-0000-0000-000000000000', 'e5000000-0000-0000-0000-000000000003', 'accountant'),
  ('e5111111-0000-0000-0000-000000000000', 'e5000000-0000-0000-0000-000000000004', 'teacher');

do $$
declare
  t_owner constant uuid := 'e5000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'e5000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'e5000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'e5000000-0000-0000-0000-000000000004';
  v_school constant uuid := 'e5111111-0000-0000-0000-000000000000';
  v_sr uuid; v_class uuid; v_stu uuid;
  v_text text;
begin
  -- 1. The Done-when example.
  v_sr := public.number_series_save(t_acct, null, '{"document_type":"student_receipt","kind":"alphanumeric",
    "prefix":"SR-","body_length":4,"start_no":1250,"restart_each_year":false}', '198.51.100.95');
  perform pg_temp.ok('preview SR-1250',
    pg_temp.as_user(t_acct, 'select public.preview_document_no(''student_receipt'', ''2026-11-25'')') = 'SR-1250');
  perform pg_temp.ok('first SR-1250', public.next_document_no(v_school, 'student_receipt', '2026-11-25') = 'SR-1250');
  perform pg_temp.ok('then SR-1251', public.next_document_no(v_school, 'student_receipt', '2026-11-26') = 'SR-1251');

  -- 2. Raise only.
  perform pg_temp.ok('start at a used number refused',
    pg_temp.state_of(format('select public.number_series_save(%L, %L, ''{"start_no":1251}'')', t_acct, v_sr)) = '23514');
  perform pg_temp.ok('start below refused',
    pg_temp.state_of(format('select public.number_series_save(%L, %L, ''{"start_no":10}'')', t_acct, v_sr)) = '23514');
  perform public.number_series_save(t_acct, v_sr, '{"start_no":1300}');
  perform pg_temp.ok('raised start jumps ahead', public.next_document_no(v_school, 'student_receipt', '2026-11-26') = 'SR-1300');

  -- 3. End number and dates.
  perform public.number_series_save(t_owner, v_sr, '{"end_no":1301}');
  perform public.next_document_no(v_school, 'student_receipt', '2026-11-26');
  perform pg_temp.ok('past the end number refused with a message',
    pg_temp.state_of(format('select public.next_document_no(%L, ''student_receipt'', ''2026-11-26'')', v_school)) = 'P0001');
  perform pg_temp.ok('end below the last used refused',
    pg_temp.state_of(format('select public.number_series_save(%L, %L, ''{"end_no":1200}'')', t_acct, v_sr)) = '23514');
  perform public.number_series_save(t_acct, v_sr, '{"end_no":null,"valid_to":"2026-11-30"}');
  perform pg_temp.ok('outside the valid dates refused',
    pg_temp.state_of(format('select public.next_document_no(%L, ''student_receipt'', ''2026-12-01'')', v_school)) = 'P0001');
  perform public.number_series_save(t_acct, null, '{"document_type":"student_receipt","prefix":"SRN-","body_length":3,
    "start_no":1,"valid_from":"2026-12-01"}');
  perform pg_temp.ok('a new series takes over from its date',
    public.next_document_no(v_school, 'student_receipt', '2026-12-01') = 'SRN-001');

  -- 4. Default series: {prefix}-{FY}-{6 digits}, restarting every fiscal year.
  v_text := public.next_document_no(v_school, 'journal_receipt', '2026-11-25');
  perform pg_temp.ok('default journal receipt number', v_text = 'JR-2083/84-000001', v_text);
  perform pg_temp.ok('each fiscal year has its own count',
    public.next_document_no(v_school, 'journal_receipt', '2026-03-01') = 'JR-2082/83-000001');
  perform pg_temp.ok('the old year goes on',
    public.next_document_no(v_school, 'journal_receipt', '2026-11-26') = 'JR-2083/84-000002');

  -- 5. Student numbers from a series: suggestion and use.
  perform public.number_series_save(t_owner, null, '{"document_type":"student_no","kind":"alphanumeric",
    "prefix":"ADM-","body_length":5,"start_no":801,"restart_each_year":false}');
  perform pg_temp.ok('student number suggestion from the series',
    pg_temp.as_user(t_owner, 'select public.student_next_no()') = 'ADM-00801');
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"N Class","display_order":1}');
  v_stu := public.student_save(t_owner, null, format('{"student_no":"ADM-00801","joined_on":"2026-11-25","class_id":"%s","full_name":"Series Kid"}', v_class)::jsonb);
  perform pg_temp.ok('saving the suggested number uses it up',
    pg_temp.as_user(t_owner, 'select public.student_next_no()') = 'ADM-00802');

  -- 6. Roles and audit.
  perform pg_temp.ok('manager cannot design series',
    pg_temp.state_of(format('select public.number_series_save(%L, null, ''{"document_type":"sale"}'')', t_manager)) = '42501');
  perform pg_temp.ok('teacher cannot design series',
    pg_temp.state_of(format('select public.number_series_save(%L, null, ''{"document_type":"sale"}'')', t_teacher)) = '42501');
  perform pg_temp.ok('manager reads the list',
    (pg_temp.as_user(t_manager, 'select jsonb_array_length(public.list_number_series())::text'))::int >= 3);
  perform pg_temp.ok('list shows next and last used',
    pg_temp.as_user(t_acct, format('select (select x ->> ''last_used'' from jsonb_array_elements(public.list_number_series()) x where x ->> ''id'' = %L)', v_sr)) = '1301');
  perform pg_temp.ok('teacher sees no series',
    pg_temp.as_user(t_teacher, 'select coalesce(public.list_number_series()::text, ''null'')') = 'null');
  perform pg_temp.ok('next_document_no closed to signed-in users',
    pg_temp.as_user(t_acct, format('select public.next_document_no(%L, ''sale'', ''2026-11-25'')', v_school)) = 'ERROR:42501');
  perform pg_temp.ok('numeric series refuses a prefix',
    pg_temp.state_of(format('select public.number_series_save(%L, null, ''{"document_type":"sale","kind":"numeric","prefix":"S-"}'')', t_acct)) = '23514');
  perform pg_temp.ok('every change audited',
    (select count(*) from public.audit_logs where school_id = v_school and table_name = 'number_series') = 6);
end;
$$;

do $$
begin
  raise notice 'T1.11b number series checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
