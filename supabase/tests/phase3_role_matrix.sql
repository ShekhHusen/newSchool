-- T3.10 role matrix: every Phase 3 write function (T3.1-T3.10) called by Owner, Manager,
-- Accountant, Teacher, another school's Owner and the anon / authenticated roles. Allowed
-- roles pass the role check (any later error is about the dummy ids), others get 42501;
-- the app roles have no EXECUTE at all. Tables: RLS everywhere, anon nothing, authenticated
-- SELECT only. Own ids only. Rolled back.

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
  ('e3e00000-0000-0000-0000-000000000001', 'owner@g3e.test'),
  ('e3e00000-0000-0000-0000-000000000002', 'manager@g3e.test'),
  ('e3e00000-0000-0000-0000-000000000003', 'acct@g3e.test'),
  ('e3e00000-0000-0000-0000-000000000004', 'teacher@g3e.test'),
  ('e3e00000-0000-0000-0000-000000000009', 'owner@g3es.test');
insert into public.schools (id, name) values
  ('e3e11111-0000-0000-0000-000000000000', 'Phase 3 Matrix School R'),
  ('e3e22222-0000-0000-0000-000000000000', 'Phase 3 Matrix School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3e00000-0000-0000-0000-000000000001', 'e3e11111-0000-0000-0000-000000000000', 'X Owner', 'oe3e'),
  ('e3e00000-0000-0000-0000-000000000002', 'e3e11111-0000-0000-0000-000000000000', 'X Manager', 'me3e'),
  ('e3e00000-0000-0000-0000-000000000003', 'e3e11111-0000-0000-0000-000000000000', 'X Acct', 'ae3e'),
  ('e3e00000-0000-0000-0000-000000000004', 'e3e11111-0000-0000-0000-000000000000', 'X Teacher', 'te3e'),
  ('e3e00000-0000-0000-0000-000000000009', 'e3e22222-0000-0000-0000-000000000000', 'XS Owner', 'se3e');
insert into public.user_roles (school_id, user_id, role) values
  ('e3e11111-0000-0000-0000-000000000000', 'e3e00000-0000-0000-0000-000000000001', 'owner'),
  ('e3e11111-0000-0000-0000-000000000000', 'e3e00000-0000-0000-0000-000000000002', 'manager'),
  ('e3e11111-0000-0000-0000-000000000000', 'e3e00000-0000-0000-0000-000000000003', 'accountant'),
  ('e3e11111-0000-0000-0000-000000000000', 'e3e00000-0000-0000-0000-000000000004', 'teacher'),
  ('e3e22222-0000-0000-0000-000000000000', 'e3e00000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  ids constant jsonb := jsonb_build_object(
    'owner', 'e3e00000-0000-0000-0000-000000000001', 'manager', 'e3e00000-0000-0000-0000-000000000002',
    'accountant', 'e3e00000-0000-0000-0000-000000000003', 'teacher', 'e3e00000-0000-0000-0000-000000000004',
    'other', 'e3e00000-0000-0000-0000-000000000009');
  d constant text := '''00000000-0000-0000-0000-0000000000aa''';
  v_fn record;
  v_role text;
  v_state text;
  v_allowed boolean;
  v_bad text := '';
  v_n integer := 0;
begin
  -- name, call (%1$s = actor literal, %2$s = a dummy id), allowed roles, ids_free
  for v_fn in select * from (values
    ('grading_save', 'select public.grading_save(%1$s, ''{"rank_scope":"class"}'', null)', array['owner','manager'], true),
    ('grading_reset_bands', 'select public.grading_reset_bands(%1$s)', array['owner','manager'], true),
    ('class_subject_marks_save', 'select public.class_subject_marks_save(%1$s, %2$s, 1, ''[{"component":"theory","full_marks":10,"pass_marks":4}]'')', array['owner','manager'], false),
    ('symbol_pattern_save', 'select public.symbol_pattern_save(%1$s, ''[{"type":"roll","digits":3}]'')', array['owner','manager'], true),
    ('exam_save', 'select public.exam_save(%1$s, %2$s, ''{"weightage":1}'')', array['owner','manager'], false),
    ('exam_delete', 'select public.exam_delete(%1$s, %2$s)', array['owner','manager'], false),
    ('exam_subject_save', 'select public.exam_subject_save(%1$s, %2$s, 1, null, ''[]'')', array['owner','manager'], false),
    ('exam_sync_subjects', 'select public.exam_sync_subjects(%1$s, %2$s)', array['owner','manager'], false),
    ('exam_subject_remove', 'select public.exam_subject_remove(%1$s, %2$s)', array['owner','manager'], false),
    ('roll_set', 'select public.roll_set(%1$s, %2$s, %2$s, 1::smallint)', array['owner','manager'], false),
    ('roll_auto_assign', 'select public.roll_auto_assign(%1$s, %2$s, %2$s, null)', array['owner','manager'], false),
    ('exam_set_status', 'select public.exam_set_status(%1$s, %2$s, ''open'')', array['owner','manager'], false),
    ('symbols_generate', 'select public.symbols_generate(%1$s, %2$s, ''missing'')', array['owner','manager'], false),
    ('symbol_set', 'select public.symbol_set(%1$s, %2$s, %2$s, ''S1'')', array['owner','manager'], false),
    ('admit_card_instructions_save', 'select public.admit_card_instructions_save(%1$s, ''Bring the card'')', array['owner','manager'], true),
    ('marks_save', 'select public.marks_save(%1$s, gen_random_uuid(), %2$s, null, ''[]'')', array['owner','manager','teacher'], false),
    ('marks_submit', 'select public.marks_submit(%1$s, %2$s, null)', array['owner','manager','teacher'], false),
    ('marks_unlock', 'select public.marks_unlock(%1$s, %2$s, null, ''reason'')', array['owner','manager'], false),
    ('marks_verify', 'select public.marks_verify(%1$s, %2$s, null)', array['owner','manager'], false),
    ('marks_unverify', 'select public.marks_unverify(%1$s, %2$s, null, ''reason'')', array['owner'], false),
    ('results_publish_exam', 'select public.results_publish_exam(%1$s, %2$s)', array['owner','manager'], false),
    ('results_publish_year', 'select public.results_publish_year(%1$s, %2$s, %2$s)', array['owner','manager'], false),
    ('results_unpublish', 'select public.results_unpublish(%1$s, %2$s, ''reason'')', array['owner'], false),
    ('result_attendance_save', 'select public.result_attendance_save(%1$s, %2$s, %2$s, null, ''[]'')', array['owner','manager','teacher'], false),
    ('certificate_issue_character', 'select public.certificate_issue_character(%1$s, %2$s, current_date)', array['owner','manager'], false),
    ('certificate_issue_tc', 'select public.certificate_issue_tc(%1$s, %2$s, current_date, current_date, ''reason'', ''x'')', array['owner'], false),
    ('certificate_void', 'select public.certificate_void(%1$s, %2$s, ''reason'')', array['owner'], false),
    ('routine_save', 'select public.routine_save(%1$s, %2$s, ''{}'')', array['owner','manager'], false),
    ('routine_delete', 'select public.routine_delete(%1$s, %2$s)', array['owner','manager'], false),
    ('routine_bells_save', 'select public.routine_bells_save(%1$s, ''[]'')', array['owner','manager'], true),
    ('promotion_override_set', 'select public.promotion_override_set(%1$s, %2$s, %2$s, ''stay'', null, ''reason'')', array['owner','manager'], false),
    ('year_end_close', 'select public.year_end_close(%1$s, %2$s, ''x'', ''reason'')', array['owner'], false),
    ('new_year_copy (fees)', 'select public.new_year_copy(%1$s, %2$s, %2$s, array[''fee_structures''])', array['owner','accountant'], false),
    ('new_year_copy (academic)', 'select public.new_year_copy(%1$s, %2$s, %2$s, array[''routine''])', array['owner','manager'], false),
    ('new_year_holiday_confirm', 'select public.new_year_holiday_confirm(%1$s, %2$s)', array['owner','manager'], false),
    ('correct_closed_entry', 'select public.correct_closed_entry(%1$s, %2$s, ''reason'', null, ''matrix-key-1'')', array['owner'], false)
  ) as f(name, call, allowed, ids_free)
  loop
    foreach v_role in array array['owner', 'manager', 'accountant', 'teacher', 'other'] loop
      v_state := pg_temp.state_of(format(v_fn.call, quote_literal(ids ->> v_role), d));
      v_allowed := (case when v_role = 'other' then 'owner' else v_role end) = any (v_fn.allowed);
      if v_allowed and v_state = '42501' then
        v_bad := v_bad || format('%s: %s refused; ', v_fn.name, v_role);
      elsif not v_allowed and v_state <> '42501' then
        v_bad := v_bad || format('%s: %s got %s; ', v_fn.name, v_role, v_state);
      elsif v_role = 'other' and not v_fn.ids_free and v_state = 'none' then
        v_bad := v_bad || format('%s: other school succeeded; ', v_fn.name);
      end if;
      v_n := v_n + 1;
    end loop;
    -- anon and authenticated may not call it at all.
    perform set_config('request.jwt.claims', json_build_object('sub', ids ->> 'owner', 'aal', 'aal2')::text, true);
    if pg_temp.error_as('anon', format(v_fn.call, quote_literal(ids ->> 'owner'), d)) <> '42501'
       or pg_temp.error_as('authenticated', format(v_fn.call, quote_literal(ids ->> 'owner'), d)) <> '42501' then
      v_bad := v_bad || format('%s: callable by an app role; ', v_fn.name);
    end if;
    perform set_config('request.jwt.claims', '', true);
  end loop;
  perform pg_temp.ok('role matrix of every Phase 3 write function (' || v_n || ' calls)', v_bad = '', v_bad);

  -- Grants audit (tables): RLS on every public table; anon has nothing; authenticated
  -- SELECT only (writes go through service-role functions, D-071, D-072).
  perform pg_temp.ok('every public table has RLS',
    not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity));
  perform pg_temp.ok('anon has no table, column or sequence privileges',
    not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon')
    and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and grantee = 'anon')
    and not exists (select 1 from information_schema.usage_privileges where object_schema = 'public' and grantee = 'anon'));
  perform pg_temp.ok('authenticated has SELECT only on tables',
    not exists (select 1 from information_schema.role_table_grants where table_schema = 'public'
                and grantee = 'authenticated' and privilege_type <> 'SELECT')
    and not exists (select 1 from information_schema.column_privileges where table_schema = 'public'
                    and grantee = 'authenticated' and privilege_type <> 'SELECT'));
  perform pg_temp.ok('every Phase 3 table has school_id',
    not exists (select 1 from unnest(array['grading_settings', 'grading_bands', 'class_subject_components', 'exams',
      'exam_subjects', 'exam_subject_components', 'student_rolls', 'exam_symbols', 'marks', 'marks_sheets',
      'marks_sync_batches', 'result_publications', 'student_results', 'result_attendance_entries', 'certificates',
      'certificate_prints', 'class_routines', 'routine_bells', 'promotion_overrides', 'year_end_runs', 'new_year_setups']) t
      where not exists (select 1 from information_schema.columns c where c.table_schema = 'public'
                        and c.table_name = t and c.column_name = 'school_id')));
end;
$$;

do $$
begin
  raise notice 'T3.10 role matrix checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
