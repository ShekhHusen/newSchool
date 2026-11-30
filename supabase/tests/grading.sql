-- T3.1 checks: grading settings and bands (GRADING §1-§2), band validation (contiguous,
-- no overlap, 0 to 100), reset to defaults, class subject components and one credit-hour
-- value, audit, and the role matrix (O/M change; A/T cannot). Uses its own schools and
-- ids only, so it passes on a database with real data. Pass = no error. Rolled back.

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
  ('e3100000-0000-0000-0000-000000000001', 'owner@g31.test'),
  ('e3100000-0000-0000-0000-000000000002', 'manager@g31.test'),
  ('e3100000-0000-0000-0000-000000000003', 'acct@g31.test'),
  ('e3100000-0000-0000-0000-000000000004', 'teacher@g31.test'),
  ('e3100000-0000-0000-0000-000000000009', 'owner@g31s.test');
insert into public.schools (id, name) values
  ('e3111111-0000-0000-0000-000000000000', 'Grading Test School R'),
  ('e3122222-0000-0000-0000-000000000000', 'Grading Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3100000-0000-0000-0000-000000000001', 'e3111111-0000-0000-0000-000000000000', 'G Owner', 'gowner'),
  ('e3100000-0000-0000-0000-000000000002', 'e3111111-0000-0000-0000-000000000000', 'G Manager', 'gmanager'),
  ('e3100000-0000-0000-0000-000000000003', 'e3111111-0000-0000-0000-000000000000', 'G Acct', 'gacct'),
  ('e3100000-0000-0000-0000-000000000004', 'e3111111-0000-0000-0000-000000000000', 'G Teacher', 'gteacher'),
  ('e3100000-0000-0000-0000-000000000009', 'e3122222-0000-0000-0000-000000000000', 'GS Owner', 'gsowner');
insert into public.user_roles (school_id, user_id, role) values
  ('e3111111-0000-0000-0000-000000000000', 'e3100000-0000-0000-0000-000000000001', 'owner'),
  ('e3111111-0000-0000-0000-000000000000', 'e3100000-0000-0000-0000-000000000002', 'manager'),
  ('e3111111-0000-0000-0000-000000000000', 'e3100000-0000-0000-0000-000000000003', 'accountant'),
  ('e3111111-0000-0000-0000-000000000000', 'e3100000-0000-0000-0000-000000000004', 'teacher'),
  ('e3122222-0000-0000-0000-000000000000', 'e3100000-0000-0000-0000-000000000009', 'owner');

do $$
declare
  r_school constant uuid := 'e3111111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3100000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3100000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3100000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3100000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3100000-0000-0000-0000-000000000009';
  v_cfg jsonb;
  v_bands jsonb;
  v_class uuid;
  v_eng uuid;
  v_sci uuid;
  v_cs_eng uuid;
  v_cs_sci uuid;
  v_j jsonb;
  v_role uuid;
begin
  -- 1. Defaults (GRADING §1 and §2) when nothing is stored.
  v_cfg := pg_temp.as_user(r_teacher, 'select public.grading_config()::text')::jsonb;
  perform pg_temp.ok('default settings',
    v_cfg -> 'settings' = '{"result_display":"both","overall_grade_from":"cgpa","combine_theory_practical":false,
      "rank_scope":"class","rank_order":"pass_fail_absent","yearly_mode":"weighted",
      "attendance_box":"automatic","extra_components":[],
      "marksheet_show_rank":true,"marksheet_show_symbol":true}'::jsonb, v_cfg::text);
  perform pg_temp.ok('8 default bands, A+ first, NG last',
    jsonb_array_length(v_cfg -> 'bands') = 8 and v_cfg #>> '{bands,0,grade}' = 'A+'
    and v_cfg #>> '{bands,7,grade}' = 'NG' and (v_cfg ->> 'bands_are_default')::boolean);
  perform pg_temp.ok('default bands are contiguous 0 to 100',
    pg_temp.state_of(format('select public.grading_check_bands(%L)', public.grading_default_bands())) = 'none');
  perform pg_temp.ok('default band 80-89.99 is A, 3.6, Distinction',
    exists (select 1 from jsonb_to_recordset(public.grading_default_bands())
              as x(min_percent numeric, max_percent numeric, grade text, grade_point numeric, division text)
            where x.min_percent = 80 and x.max_percent = 89.99 and x.grade = 'A' and x.grade_point = 3.6
              and x.division = 'Distinction'));
  perform pg_temp.ok('anon cannot read grading config',
    pg_temp.error_as('anon', 'select public.grading_config()') = '42501');

  -- 2. Band validation: gaps, overlaps, ends, decimals.
  v_bands := '[{"min_percent":50,"max_percent":100,"grade":"P","grade_point":4,"division":"Pass"},
               {"min_percent":0,"max_percent":49.99,"grade":"F","grade_point":0,"division":"Fail"}]';
  perform pg_temp.ok('two contiguous bands accepted',
    pg_temp.state_of(format('select public.grading_check_bands(%L)', v_bands)) = 'none');
  perform pg_temp.ok('gap refused',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":50,"max_percent":100,"grade":"P","grade_point":4,"division":"Pass"},
        {"min_percent":0,"max_percent":48,"grade":"F","grade_point":0,"division":"Fail"}]')) = '22023');
  perform pg_temp.ok('overlap refused',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":50,"max_percent":100,"grade":"P","grade_point":4,"division":"Pass"},
        {"min_percent":0,"max_percent":50,"grade":"F","grade_point":0,"division":"Fail"}]')) = '22023');
  perform pg_temp.ok('must start at 0',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":1,"max_percent":100,"grade":"P","grade_point":4,"division":"Pass"}]')) = '22023');
  perform pg_temp.ok('must end at 100',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":0,"max_percent":99.99,"grade":"P","grade_point":4,"division":"Pass"}]')) = '22023');
  perform pg_temp.ok('three decimals refused',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":0,"max_percent":49.995,"grade":"F","grade_point":0,"division":"Fail"},
        {"min_percent":50,"max_percent":100,"grade":"P","grade_point":4,"division":"Pass"}]')) = '22023');
  perform pg_temp.ok('Min above Max refused',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":0,"max_percent":100,"grade":"P","grade_point":4,"division":"Pass"},
        {"min_percent":60,"max_percent":50,"grade":"F","grade_point":0,"division":"Fail"}]')) = '22023');
  perform pg_temp.ok('missing grade refused',
    pg_temp.state_of(format('select public.grading_check_bands(%L)',
      '[{"min_percent":0,"max_percent":100,"grade":" ","grade_point":4,"division":"Pass"}]')) = '22023');

  -- 3. Owner saves settings and bands; Manager changes a band; audited; other school untouched.
  perform public.grading_save(r_owner, '{"rank_scope":"section","extra_components":["homework"]}', null, '198.51.100.31');
  v_cfg := public.grading_config_for(r_school);
  perform pg_temp.ok('settings saved, others keep defaults',
    v_cfg #>> '{settings,rank_scope}' = 'section' and v_cfg #>> '{settings,yearly_mode}' = 'weighted'
    and v_cfg #> '{settings,extra_components}' = '["homework"]'::jsonb);
  perform pg_temp.ok('settings change audited',
    (select count(*) from public.audit_logs where school_id = r_school and table_name = 'grading_settings'
       and user_id = r_owner and ip = '198.51.100.31') = 1);
  v_bands := jsonb_set(public.grading_default_bands(), '{0,grade_point}', '4.0');
  v_bands := jsonb_set(v_bands, '{1,min_percent}', '85');
  v_bands := jsonb_set(v_bands, '{2,max_percent}', '84.99');
  perform public.grading_save(r_manager, null, v_bands);
  v_cfg := public.grading_config_for(r_school);
  perform pg_temp.ok('manager saved the band table (A from 85, B+ to 84.99)',
    not (v_cfg ->> 'bands_are_default')::boolean
    and v_cfg #>> '{bands,1,min_percent}' = '85.00' and v_cfg #>> '{bands,2,max_percent}' = '84.99',
    v_cfg::text);
  perform pg_temp.ok('band change audited',
    (select count(*) from public.audit_logs where school_id = r_school and table_name = 'grading_bands'
       and action = 'update' and user_id = r_manager) = 1);
  perform pg_temp.ok('a band table with a gap is refused on save and nothing changes',
    pg_temp.state_of(format('select public.grading_save(%L, null, %L)', r_owner,
      jsonb_set(v_bands, '{1,min_percent}', '86'))) = '22023'
    and (public.grading_config_for(r_school) #>> '{bands,1,min_percent}') = '85.00');
  perform pg_temp.ok('unknown setting refused',
    pg_temp.state_of(format('select public.grading_save(%L, ''{"pass_percent":40}'', null)', r_owner)) = '22023');
  perform pg_temp.ok('bad setting value refused',
    pg_temp.state_of(format('select public.grading_save(%L, ''{"rank_scope":"school"}'', null)', r_owner)) = '23514');
  perform pg_temp.ok('unknown extra component refused',
    pg_temp.state_of(format('select public.grading_save(%L, ''{"extra_components":["music"]}'', null)', r_owner)) = '23514');
  perform pg_temp.ok('other school still on defaults',
    (pg_temp.as_user(s_owner, 'select public.grading_config()::text')::jsonb ->> 'bands_are_default')::boolean
    and pg_temp.as_user(s_owner, 'select public.grading_config()::text')::jsonb #>> '{settings,rank_scope}' = 'class');
  perform pg_temp.ok('teacher reads the school''s bands',
    pg_temp.as_user(r_teacher, 'select count(*)::text from public.grading_bands') = '8');
  perform pg_temp.ok('other school cannot read these bands',
    pg_temp.as_user(s_owner, format('select count(*)::text from public.grading_bands where school_id = %L', r_school)) = '0');

  -- 4. Reset to defaults.
  perform public.grading_reset_bands(r_owner);
  v_cfg := public.grading_config_for(r_school);
  perform pg_temp.ok('reset restores the default bands and is audited',
    (v_cfg ->> 'bands_are_default')::boolean and v_cfg #>> '{bands,1,min_percent}' = '80'
    and exists (select 1 from public.audit_logs where school_id = r_school and table_name = 'grading_bands'
                and action = 'reset'));

  -- 5. Class subject: components seeded from the subject defaults; one credit-hour value.
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G31 Class PG","display_order":1}');
  v_eng := public.academic_save(r_owner, 'subjects', null, '{"name":"G31 English","code":"G31ENG",
    "exam_type":"theory","theory_full_marks":100,"theory_pass_marks":40,"credit_hours":5}');
  v_sci := public.academic_save(r_owner, 'subjects', null, '{"name":"G31 Science","code":"G31SCI",
    "exam_type":"theory_practical","theory_full_marks":75,"theory_pass_marks":27,
    "practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
  v_cs_eng := public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_eng));
  v_cs_sci := public.academic_save(r_owner, 'class_subjects', null,
    jsonb_build_object('class_id', v_class, 'subject_id', v_sci, 'theory_full_marks', 70));
  perform pg_temp.ok('theory component seeded from the subject default',
    (select string_agg(component || ':' || full_marks || '/' || pass_marks, ',') from public.class_subject_components
     where class_subject_id = v_cs_eng) = 'theory:100.00/40.00');
  perform pg_temp.ok('class override used when seeding (theory 70, practical 25)',
    (select string_agg(component || ':' || full_marks || '/' || pass_marks, ',' order by component)
     from public.class_subject_components where class_subject_id = v_cs_sci)
      = 'practical:25.00/10.00,theory:70.00/27.00');
  v_j := pg_temp.as_user(r_teacher, format('select public.class_detail(%L)::text', v_class))::jsonb;
  perform pg_temp.ok('class detail shows components and credit hours in force',
    v_j #>> '{subjects,0,subject_name}' = 'G31 English' and v_j #>> '{subjects,0,credit_hours_in_force}' = '5.00'
    and jsonb_array_length(v_j #> '{subjects,1,components}') = 2
    and v_j #>> '{subjects,1,components,0,component}' = 'theory', v_j::text);

  perform public.class_subject_marks_save(r_manager, v_cs_sci, 4.5,
    '[{"component":"theory","full_marks":60,"pass_marks":21.5},
      {"component":"practical","full_marks":20,"pass_marks":8},
      {"component":"internal","full_marks":20,"pass_marks":8}]', '198.51.100.32');
  perform pg_temp.ok('components replaced with decimals and credit hours set',
    (select string_agg(component || ':' || full_marks || '/' || pass_marks, ',' order by component)
     from public.class_subject_components where class_subject_id = v_cs_sci)
      = 'internal:20.00/8.00,practical:20.00/8.00,theory:60.00/21.50'
    and (select credit_hours from public.class_subjects where id = v_cs_sci) = 4.5);
  perform pg_temp.ok('marks setup change audited',
    (select count(*) from public.audit_logs where school_id = r_school and table_name = 'class_subject_components'
       and record_id = v_cs_sci::text and user_id = r_manager) = 1);
  perform public.class_subject_marks_save(r_manager, v_cs_sci, 4.5,
    '[{"component":"theory","full_marks":80,"pass_marks":28},{"component":"practical","full_marks":20,"pass_marks":8}]');
  perform pg_temp.ok('a component left out is removed',
    (select count(*) from public.class_subject_components where class_subject_id = v_cs_sci) = 2);
  perform pg_temp.ok('pass above full refused',
    pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 4, %L)', r_owner, v_cs_eng,
      '[{"component":"theory","full_marks":100,"pass_marks":101}]')) = '22023');
  perform pg_temp.ok('duplicate component refused',
    pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 4, %L)', r_owner, v_cs_eng,
      '[{"component":"theory","full_marks":50,"pass_marks":20},{"component":"theory","full_marks":50,"pass_marks":20}]')) = '22023');
  perform pg_temp.ok('extra component allowed only when switched on (homework on, discipline off)',
    pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 5, %L)', r_owner, v_cs_eng,
      '[{"component":"theory","full_marks":90,"pass_marks":36},{"component":"homework","full_marks":10,"pass_marks":0}]')) = 'none'
    and pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 5, %L)', r_owner, v_cs_eng,
      '[{"component":"theory","full_marks":90,"pass_marks":36},{"component":"discipline","full_marks":10,"pass_marks":0}]')) = '22023');
  perform pg_temp.ok('no component refused',
    pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 5, ''[]'')', r_owner, v_cs_eng)) = '22023');
  perform pg_temp.ok('other school cannot change it (not found)',
    pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 5, %L)', s_owner, v_cs_eng,
      '[{"component":"theory","full_marks":100,"pass_marks":40}]')) = 'P0002');
  perform public.academic_delete(r_owner, 'class_subjects', v_cs_eng);
  perform pg_temp.ok('removing a class subject removes its components',
    not exists (select 1 from public.class_subject_components where class_subject_id = v_cs_eng));

  -- 6. Role matrix: Accountant and Teacher cannot change grading settings, bands or marks setup.
  foreach v_role in array array[r_acct, r_teacher] loop
    perform pg_temp.ok('role ' || v_role || ' cannot save grading settings',
      pg_temp.state_of(format('select public.grading_save(%L, ''{"rank_scope":"class"}'', null)', v_role)) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot save bands',
      pg_temp.state_of(format('select public.grading_save(%L, null, %L)', v_role, public.grading_default_bands())) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot reset bands',
      pg_temp.state_of(format('select public.grading_reset_bands(%L)', v_role)) = '42501');
    perform pg_temp.ok('role ' || v_role || ' cannot change subject marks setup',
      pg_temp.state_of(format('select public.class_subject_marks_save(%L, %L, 4, %L)', v_role, v_cs_sci,
        '[{"component":"theory","full_marks":100,"pass_marks":40}]')) = '42501');
  end loop;

  -- 7. Grants: writes closed to app users; no direct table writes.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('grading_save closed to app users',
    pg_temp.error_as('authenticated', format('select public.grading_save(%L, null, null)', r_owner)) = '42501');
  perform pg_temp.ok('class_subject_marks_save closed to app users',
    pg_temp.error_as('authenticated', format('select public.class_subject_marks_save(%L, %L, 1, ''[]'')', r_owner, v_cs_sci)) = '42501');
  perform pg_temp.ok('no direct writes to grading_bands',
    pg_temp.error_as('authenticated', 'delete from public.grading_bands') = '42501');
  perform pg_temp.ok('no direct writes to class_subject_components',
    pg_temp.error_as('authenticated', 'update public.class_subject_components set pass_marks = 0') = '42501');
  perform pg_temp.ok('grading_config_for closed to app users',
    pg_temp.error_as('authenticated', format('select public.grading_config_for(%L)', r_school)) = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.1 grading checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
