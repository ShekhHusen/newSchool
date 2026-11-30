-- T3.3 checks: roll numbers (unique per class + section + year, auto-assign idempotent,
-- manual edit), symbol numbers from the saved pattern (unique per exam, generated per exam,
-- locked once the exam is Open: Owner + reason + audit), admit card data, paging, Teacher
-- and cross-school refusals. Own schools and ids only (passes on real data). Rolled back.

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

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated;
  execute p_sql into v;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return v;
end;
$$;

create function pg_temp.error_as(p_role text, p_sql text) returns text
language plpgsql as $$
begin
  begin
    execute format('set local role %I', p_role);
    execute p_sql;
    reset role;
  exception when others then
    reset role;
    return sqlstate;
  end;
  return 'none';
end;
$$;

insert into auth.users (id, email) values
  ('e3300000-0000-0000-0000-000000000001', 'owner@g33.test'),
  ('e3300000-0000-0000-0000-000000000002', 'manager@g33.test'),
  ('e3300000-0000-0000-0000-000000000003', 'acct@g33.test'),
  ('e3300000-0000-0000-0000-000000000004', 'teacher@g33.test'),
  ('e3300000-0000-0000-0000-000000000009', 'owner@g33s.test');
insert into public.schools (id, name) values
  ('e3311111-0000-0000-0000-000000000000', 'Numbers Test School R'),
  ('e3322222-0000-0000-0000-000000000000', 'Numbers Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3300000-0000-0000-0000-000000000001', 'e3311111-0000-0000-0000-000000000000', 'X Owner', 'yowner'),
  ('e3300000-0000-0000-0000-000000000002', 'e3311111-0000-0000-0000-000000000000', 'X Manager', 'ymanager'),
  ('e3300000-0000-0000-0000-000000000003', 'e3311111-0000-0000-0000-000000000000', 'X Acct', 'yacct'),
  ('e3300000-0000-0000-0000-000000000004', 'e3311111-0000-0000-0000-000000000000', 'X Teacher', 'yteacher'),
  ('e3300000-0000-0000-0000-000000000009', 'e3322222-0000-0000-0000-000000000000', 'XS Owner', 'ysowner');
insert into public.user_roles (school_id, user_id, role) values
  ('e3311111-0000-0000-0000-000000000000', 'e3300000-0000-0000-0000-000000000001', 'owner'),
  ('e3311111-0000-0000-0000-000000000000', 'e3300000-0000-0000-0000-000000000002', 'manager'),
  ('e3311111-0000-0000-0000-000000000000', 'e3300000-0000-0000-0000-000000000003', 'accountant'),
  ('e3311111-0000-0000-0000-000000000000', 'e3300000-0000-0000-0000-000000000004', 'teacher'),
  ('e3322222-0000-0000-0000-000000000000', 'e3300000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3311111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3300000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3300000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3300000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3300000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3300000-0000-0000-0000-000000000009';
  v_year uuid;
  v_label text;
  v_start date;
  v_class uuid;
  v_a uuid;
  v_b uuid;
  v_exam uuid;
  v_exam2 uuid;
  v_id uuid;
  v_s uuid[] := '{}';
  v_j jsonb;
  v_prefix text;
  v_prefix_all text;
  v_role uuid;
  v_n integer;
  i integer;
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date, label_bs into v_start, v_label from public.academic_years where id = v_year;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G33 Class 5","display_order":5,"class_code":"05"}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  v_b := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'B'));
  -- Fake students: four active in A (names out of order), two in B, one inactive in A.
  for i in 1..7 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name, status,
                                 status_reason, status_date)
    values (r_school, 'G33-' || i, v_start, v_class, case when i <= 4 or i = 7 then v_a else v_b end,
            (array['Dipa Test', 'Asha Test', 'Chandra Test', 'Bimal Test', 'Kiran Test', 'Hari Test', 'Zed Gone'])[i],
            (case when i = 7 then 'inactive' else 'active' end)::public.user_status,
            case when i = 7 then 'left'::public.student_inactive_reason end,
            case when i = 7 then v_start end)
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;

  -- 1. Auto-assign by name in section A: Asha 1, Bimal 2, Chandra 3, Dipa 4; inactive left out.
  v_n := public.roll_auto_assign(r_manager, v_year, v_class, v_a, '198.51.100.60');
  perform pg_temp.ok('auto-assign numbers section A by name',
    v_n = 4 and (select string_agg(s.full_name || '=' || r.roll_no, ',' order by r.roll_no)
                 from public.student_rolls r join public.students s on s.id = r.student_id
                 where r.academic_year_id = v_year and r.section_id = v_a)
      = 'Asha Test=1,Bimal Test=2,Chandra Test=3,Dipa Test=4');
  v_n := public.roll_auto_assign(r_manager, v_year, v_class, v_a);
  perform pg_temp.ok('auto-assign is idempotent (second run changes nothing)',
    v_n = 0
    and (select count(*) from public.student_rolls where academic_year_id = v_year and section_id = v_a) = 4);
  perform pg_temp.ok('auto-assign audited once with the changes',
    (select count(*) from public.audit_logs where school_id = r_school and table_name = 'student_rolls'
       and action = 'auto_assign' and ip = '198.51.100.60') = 1);
  perform pg_temp.ok('current-year rolls mirrored to the student record',
    (select roll_no from public.students where id = v_s[2]) = 1);
  perform public.roll_auto_assign(r_owner, v_year, v_class, v_b);
  perform pg_temp.ok('section B has its own 1 and 2 (unique per section, not per class)',
    (select string_agg(r.roll_no::text, ',' order by r.roll_no) from public.student_rolls r
     where r.academic_year_id = v_year and r.section_id = v_b) = '1,2');

  -- 2. Manual edit: duplicate refused, free number accepted, audited; auto-assign restores.
  perform pg_temp.ok('duplicate roll in the same section and year refused',
    pg_temp.state_of(format('select public.roll_set(%L, %L, %L, 1::smallint)', r_owner, v_year, v_s[1])) = '23505');
  perform public.roll_set(r_manager, v_year, v_s[1], 10::smallint);
  perform pg_temp.ok('manual roll saved and audited',
    (select roll_no from public.student_rolls where academic_year_id = v_year and student_id = v_s[1]) = 10
    and exists (select 1 from public.audit_logs where table_name = 'student_rolls' and record_id = v_s[1]::text
                and after ->> 'roll_no' = '10'));
  perform pg_temp.ok('inactive student cannot get a roll',
    pg_temp.state_of(format('select public.roll_set(%L, %L, %L, 20::smallint)', r_owner, v_year, v_s[7])) = 'P0002');
  v_n := public.roll_auto_assign(r_owner, v_year, v_class, v_a);
  perform pg_temp.ok('auto-assign again restores the name order (Dipa back to 4)',
    v_n = 1
    and (select roll_no from public.student_rolls where academic_year_id = v_year and student_id = v_s[1]) = 4);

  -- 3. Roll list: paged, O/M only, school only.
  v_j := pg_temp.as_user(r_manager, format('select public.roll_list(%L, %L, %L, 0, 3)::text', v_year, v_class, v_a))::jsonb;
  perform pg_temp.ok('roll list paged: 4 active, page of 3, ordered by roll',
    (v_j ->> 'total')::int = 4 and jsonb_array_length(v_j -> 'rows') = 3
    and v_j #>> '{rows,0,full_name}' = 'Asha Test' and (v_j ->> 'without_roll')::int = 0, v_j::text);
  perform pg_temp.ok('teacher gets no roll list',
    pg_temp.as_user(r_teacher, format('select coalesce(public.roll_list(%L, %L, %L)::text, ''null'')', v_year, v_class, v_a)) = 'null');
  perform pg_temp.ok('other school sees none of these students',
    coalesce((pg_temp.as_user(s_owner, format('select public.roll_list(%L, %L, %L)::text', v_year, v_class, v_a))::jsonb ->> 'total')::int, 0) = 0);
  perform pg_temp.ok('teacher cannot read student_rolls rows directly',
    pg_temp.as_user(r_teacher, 'select count(*)::text from public.student_rolls') = '0');

  -- 4. Symbol numbers from the SAVED pattern. The default (year+month+day+class code+roll)
  --    gives section A roll 1 and section B roll 1 the same number: refused, nothing saved.
  v_exam := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 100,
    'end_date', v_start + 105));
  perform pg_temp.ok('default pattern with two sections: equal numbers refused, nothing saved',
    pg_temp.state_of(format('select public.symbols_generate(%L, %L, ''missing'')', r_manager, v_exam)) = '23505'
    and not exists (select 1 from public.exam_symbols where exam_id = v_exam));
  perform public.symbol_pattern_save(r_manager,
    '[{"type":"year"},{"type":"month"},{"type":"day"},{"type":"class_code"},{"type":"serial","digits":3}]');
  select right(v_label, 3) || lpad(m.bs_month::text, 2, '0') || lpad((v_start + 100 - m.start_date + 1)::text, 2, '0') || '05'
  into v_prefix from public.bs_month_of(v_start + 100) m;
  v_j := public.symbols_generate(r_manager, v_exam, 'missing', '198.51.100.61');
  perform pg_temp.ok('six symbols generated, none skipped',
    (v_j ->> 'generated')::int = 6 and (v_j ->> 'skipped_no_roll')::int = 0, v_j::text);
  perform pg_temp.ok('symbol = saved pattern: year, BS month/day, class code, serial by section and roll',
    (select symbol_no from public.exam_symbols where exam_id = v_exam and student_id = v_s[2]) = v_prefix || '001'
    and (select symbol_no from public.exam_symbols where exam_id = v_exam and student_id = v_s[1]) = v_prefix || '004'
    and (select symbol_no from public.exam_symbols where exam_id = v_exam and student_id = v_s[6]) = v_prefix || '005',
    (select string_agg(s.full_name || ':' || e.symbol_no, ',' order by e.symbol_no) from public.exam_symbols e
     join public.students s on s.id = e.student_id where e.exam_id = v_exam));
  perform pg_temp.ok('generation audited',
    exists (select 1 from public.audit_logs where table_name = 'exam_symbols' and action = 'generate'
            and record_id = v_exam::text and ip = '198.51.100.61'));
  v_j := public.symbols_generate(r_manager, v_exam, 'missing');
  perform pg_temp.ok('generate missing again is idempotent',
    (v_j ->> 'generated')::int = 0
    and (select count(*) from public.exam_symbols where exam_id = v_exam) = 6);
  v_prefix_all := (select string_agg(student_id || symbol_no, ',' order by student_id) from public.exam_symbols where exam_id = v_exam);
  perform public.symbols_generate(r_owner, v_exam, 'all');
  perform public.symbols_generate(r_owner, v_exam, 'all');
  perform pg_temp.ok('regenerate all (twice) gives the same numbers',
    (select string_agg(student_id || symbol_no, ',' order by student_id) from public.exam_symbols where exam_id = v_exam) = v_prefix_all);

  -- 5. Manual edit while draft; duplicate refused; regenerate keeps manual ones.
  perform public.symbol_set(r_manager, v_exam, v_s[3], 'M-100');
  perform pg_temp.ok('manual symbol saved while draft',
    (select symbol_no || '|' || is_manual from public.exam_symbols where exam_id = v_exam and student_id = v_s[3]) = 'M-100|true');
  perform pg_temp.ok('duplicate symbol in the exam refused',
    pg_temp.state_of(format('select public.symbol_set(%L, %L, %L, ''M-100'')', r_owner, v_exam, v_s[4])) = '23505');
  perform pg_temp.ok('bad characters refused',
    pg_temp.state_of(format('select public.symbol_set(%L, %L, %L, ''a b'')', r_owner, v_exam, v_s[4])) = '22023');
  perform public.symbols_generate(r_owner, v_exam, 'all');
  perform pg_temp.ok('regenerate all keeps the manual number and rebuilds the rest',
    (select symbol_no from public.exam_symbols where exam_id = v_exam and student_id = v_s[3]) = 'M-100'
    and (select count(*) from public.exam_symbols where exam_id = v_exam) = 6);
  perform pg_temp.ok('student from another class refused',
    pg_temp.state_of(format('select public.symbol_set(%L, %L, gen_random_uuid(), ''X1'')', r_owner, v_exam)) = 'P0002');

  -- 6. Per exam: another exam gets numbers only when generated, with the pattern then saved.
  v_exam2 := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'class_test', 'name', 'Unit Test', 'start_date', v_start + 50, 'end_date', v_start + 50));
  perform pg_temp.ok('a new exam has no symbols until generated',
    not exists (select 1 from public.exam_symbols where exam_id = v_exam2));
  perform public.symbol_pattern_save(r_owner, '[{"type":"text","value":"UT-"},{"type":"serial","digits":3}]');
  perform public.symbols_generate(r_owner, v_exam2, 'missing');
  perform pg_temp.ok('serial pattern: UT-001 .. UT-006; First Terminal unchanged',
    (select string_agg(symbol_no, ',' order by symbol_no) from public.exam_symbols where exam_id = v_exam2)
      = 'UT-001,UT-002,UT-003,UT-004,UT-005,UT-006'
    and (select symbol_no from public.exam_symbols where exam_id = v_exam and student_id = v_s[2]) = v_prefix || '001');
  perform public.symbol_pattern_save(r_owner, '[{"type":"roll","digits":2}]');
  perform pg_temp.ok('roll-only pattern over two sections refused, old numbers kept',
    pg_temp.state_of(format('select public.symbols_generate(%L, %L, ''all'')', r_owner, v_exam2)) = '23505'
    and (select count(*) from public.exam_symbols where exam_id = v_exam2 and symbol_no like 'UT-%') = 6);
  perform public.symbol_pattern_save(r_owner, '[{"type":"class_code"},{"type":"serial","digits":3}]');
  update public.classes set class_code = null where id = v_class;
  perform pg_temp.ok('class code needed by the pattern',
    pg_temp.state_of(format('select public.symbols_generate(%L, %L, ''all'')', r_owner, v_exam2)) = '22023');
  update public.classes set class_code = '05' where id = v_class;

  -- 7. Open exam locks: no generation, Manager cannot edit, Owner edits with a reason (audited).
  perform public.exam_set_status(r_manager, v_exam, 'open');
  perform pg_temp.ok('exam opened and audited',
    (select status from public.exams where id = v_exam) = 'open'
    and exists (select 1 from public.audit_logs where table_name = 'exams' and action = 'status' and record_id = v_exam::text));
  perform pg_temp.ok('generation refused once open',
    pg_temp.state_of(format('select public.symbols_generate(%L, %L, ''all'')', r_owner, v_exam)) = '23514');
  perform pg_temp.ok('manager cannot change a locked symbol',
    pg_temp.state_of(format('select public.symbol_set(%L, %L, %L, ''L-1'', ''typo'')', r_manager, v_exam, v_s[4])) = '42501');
  perform pg_temp.ok('owner needs a reason for a locked symbol',
    pg_temp.state_of(format('select public.symbol_set(%L, %L, %L, ''L-1'')', r_owner, v_exam, v_s[4])) = '22023');
  perform public.symbol_set(r_owner, v_exam, v_s[4], 'L-1', 'Board correction', '198.51.100.62');
  perform pg_temp.ok('owner changed the locked symbol; audit has the reason',
    (select symbol_no from public.exam_symbols where exam_id = v_exam and student_id = v_s[4]) = 'L-1'
    and exists (select 1 from public.audit_logs where table_name = 'exam_symbols' and user_id = r_owner
                and after ->> 'reason' = 'Board correction' and (before ->> 'locked')::boolean and ip = '198.51.100.62'));
  perform pg_temp.ok('manager cannot put the exam back to draft',
    pg_temp.state_of(format('select public.exam_set_status(%L, %L, ''draft'')', r_manager, v_exam)) = '42501');
  perform pg_temp.ok('open to closed not allowed here',
    pg_temp.state_of(format('select public.exam_set_status(%L, %L, ''closed'')', r_owner, v_exam)) = '22023');

  -- 8. Lists and admit cards: paged, O/M only, school only.
  perform public.admit_card_instructions_save(r_manager, 'Bring this card to every paper.');
  v_j := pg_temp.as_user(r_manager, format('select public.symbol_list(%L, null, 0, 4)::text', v_exam))::jsonb;
  perform pg_temp.ok('symbol list paged with lock flag and instructions',
    (v_j ->> 'total')::int = 6 and jsonb_array_length(v_j -> 'rows') = 4 and (v_j ->> 'locked')::boolean
    and v_j ->> 'instructions' = 'Bring this card to every paper.' and (v_j ->> 'without_symbol')::int = 0, v_j::text);
  v_j := pg_temp.as_user(r_owner, format('select public.admit_cards_print(%L, %L, 0, 200)::text', v_exam, v_a))::jsonb;
  perform pg_temp.ok('admit cards for section A: 4 cards with full name, symbol, roll, exam and year only',
    (v_j ->> 'total')::int = 4 and v_j #>> '{rows,0,full_name}' = 'Asha Test'
    and v_j #>> '{rows,0,symbol_no}' = v_prefix || '001' and v_j #>> '{rows,0,roll_no}' = '1'
    and v_j #>> '{exam,name}' = 'First Terminal' and v_j #>> '{exam,year_label}' = v_label
    and (select count(*) from jsonb_object_keys(v_j #> '{rows,0}')) = 4, v_j::text);
  perform pg_temp.ok('teacher and accountant get no admit cards or symbol list',
    pg_temp.as_user(r_teacher, format('select coalesce(public.admit_cards_print(%L)::text, ''null'')', v_exam)) = 'null'
    and pg_temp.as_user(r_acct, format('select coalesce(public.symbol_list(%L)::text, ''null'')', v_exam)) = 'null');
  perform pg_temp.ok('other school gets no admit cards',
    pg_temp.as_user(s_owner, format('select coalesce(public.admit_cards_print(%L)::text, ''null'')', v_exam)) = 'null');
  perform pg_temp.ok('other school cannot set rolls or symbols (not found)',
    pg_temp.state_of(format('select public.roll_set(%L, %L, %L, 30::smallint)', s_owner, v_year, v_s[1])) = 'P0002'
    and pg_temp.state_of(format('select public.symbol_set(%L, %L, %L, ''S-1'', ''x y z'')', s_owner, v_exam, v_s[1])) = 'P0002'
    and pg_temp.state_of(format('select public.symbols_generate(%L, %L, ''missing'')', s_owner, v_exam2)) = 'P0002');

  -- 9. Role matrix: Accountant and Teacher cannot write anything here.
  foreach v_role in array array[r_acct, r_teacher] loop
    perform pg_temp.ok('role ' || v_role || ' cannot auto-assign or set rolls',
      pg_temp.state_of(format('select public.roll_auto_assign(%L, %L, %L, %L)', v_role, v_year, v_class, v_a)) = '42501'
      and pg_temp.state_of(format('select public.roll_set(%L, %L, %L, 50::smallint)', v_role, v_year, v_s[2])) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot generate or set symbols',
      pg_temp.state_of(format('select public.symbols_generate(%L, %L, ''missing'')', v_role, v_exam2)) = '42501'
      and pg_temp.state_of(format('select public.symbol_set(%L, %L, %L, ''T-1'')', v_role, v_exam2, v_s[2])) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot open an exam or save instructions',
      pg_temp.state_of(format('select public.exam_set_status(%L, %L, ''open'')', v_role, v_exam2)) = '42501'
      and pg_temp.state_of(format('select public.admit_card_instructions_save(%L, ''x'')', v_role)) = '42501');
  end loop;

  -- 10. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('write functions closed to app users',
    pg_temp.error_as('authenticated', format('select public.roll_auto_assign(%L, %L, %L, %L)', r_owner, v_year, v_class, v_a)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.symbol_set(%L, %L, %L, ''Q1'')', r_owner, v_exam2, v_s[2])) = '42501'
    and pg_temp.error_as('authenticated', format('select public.symbols_generate(%L, %L, ''all'')', r_owner, v_exam2)) = '42501');
  perform pg_temp.ok('no direct writes to student_rolls or exam_symbols',
    pg_temp.error_as('authenticated', 'delete from public.student_rolls') = '42501'
    and pg_temp.error_as('authenticated', 'update public.exam_symbols set symbol_no = ''x''') = '42501');
  perform pg_temp.ok('anon cannot read admit cards',
    pg_temp.error_as('anon', format('select public.admit_cards_print(%L)', v_exam)) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.3 roll and symbol number checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
