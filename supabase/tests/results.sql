-- T3.5 checks: verification, results_compute (GRADING §3 rules 1-12) with the worked example
-- of GRADING §4, band boundaries, fail by one component, combine theory + practical, absent,
-- tie ranks and rank orders, weighted / unweighted yearly result, publish lock, unpublish
-- (Owner + reason), idempotent re-runs, Teacher and cross-school refusals. Own ids only.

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
  ('e3500000-0000-0000-0000-000000000001', 'owner@g35.test'),
  ('e3500000-0000-0000-0000-000000000002', 'manager@g35.test'),
  ('e3500000-0000-0000-0000-000000000003', 'acct@g35.test'),
  ('e3500000-0000-0000-0000-000000000004', 'teacher@g35.test'),
  ('e3500000-0000-0000-0000-000000000009', 'owner@g35s.test');
insert into public.schools (id, name) values
  ('e3511111-0000-0000-0000-000000000000', 'Results Test School R'),
  ('e3522222-0000-0000-0000-000000000000', 'Results Test School S');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('e3500000-0000-0000-0000-000000000001', 'e3511111-0000-0000-0000-000000000000', 'X Owner', 'rowner35'),
  ('e3500000-0000-0000-0000-000000000002', 'e3511111-0000-0000-0000-000000000000', 'X Manager', 'rmanager35'),
  ('e3500000-0000-0000-0000-000000000003', 'e3511111-0000-0000-0000-000000000000', 'X Acct', 'racct35'),
  ('e3500000-0000-0000-0000-000000000004', 'e3511111-0000-0000-0000-000000000000', 'X Teacher', 'rteacher35'),
  ('e3500000-0000-0000-0000-000000000009', 'e3522222-0000-0000-0000-000000000000', 'XS Owner', 'rsowner35');
insert into public.user_roles (school_id, user_id, role) values
  ('e3511111-0000-0000-0000-000000000000', 'e3500000-0000-0000-0000-000000000001', 'owner'),
  ('e3511111-0000-0000-0000-000000000000', 'e3500000-0000-0000-0000-000000000002', 'manager'),
  ('e3511111-0000-0000-0000-000000000000', 'e3500000-0000-0000-0000-000000000003', 'accountant'),
  ('e3511111-0000-0000-0000-000000000000', 'e3500000-0000-0000-0000-000000000004', 'teacher'),
  ('e3522222-0000-0000-0000-000000000000', 'e3500000-0000-0000-0000-000000000009', 'owner');


-- Marks matrix of the fake students for the first terminal (GRADING §4 is student 1).
create temp table t_m (st integer, sub integer, val numeric, absent boolean) on commit drop;
insert into t_m
select st, sub, case when v = -1 then null else v end, v = -1
from (values
  (1, array[96, 49, 81, 49, 97.5, 40, 45, 48]),
  (2, array[80, 40, 80, 40, 80, 40, 40, 40]),
  (3, array[80, 40, 80, 40, 80, 40, 40, 40]),
  (4, array[70, 35, 70, 35, 70, 35, 35, 35]),
  (5, array[35, 47.5, 95, 47.5, 95, 47.5, 47.5, 47.5]),
  (6, array[60, 30, 60, 30, 60, 30, -1, 30])
) x(st, vals)
cross join lateral unnest(x.vals) with ordinality as u(v, sub);

-- Enter every subject of an exam from t_m (subject index = the number in the code),
-- then submit (Owner) and verify (Manager). p_t2: English is theory + practical.
create function pg_temp.enter_exam(p_owner uuid, p_manager uuid, p_exam uuid, p_section uuid,
                                   p_students uuid[], p_t2 boolean)
returns void
language plpgsql as $$
declare
  v_es record;
  v_rows jsonb;
begin
  for v_es in
    select s.id, substring(sb.code from '[0-9]+$')::integer as sub
    from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
    join public.subjects sb on sb.id = cs.subject_id where s.exam_id = p_exam
  loop
    if p_t2 and v_es.sub = 1 then
      select jsonb_agg(r) into v_rows from (
        select jsonb_build_object('student_id', p_students[x.st], 'component', c.comp, 'marks', c.val) r
        from (values (1, 'theory', 70), (1, 'practical', 9), (2, 'theory', 60), (2, 'practical', 20),
                     (3, 'theory', 60), (3, 'practical', 20), (4, 'theory', 52.5), (4, 'practical', 17.5),
                     (5, 'theory', 20), (5, 'practical', 15), (6, 'theory', 45), (6, 'practical', 15)) c(st, comp, val)
        join (select generate_series(1, 6) st) x on x.st = c.st) q;
    else
      select jsonb_agg(jsonb_build_object('student_id', p_students[m.st], 'component', 'theory',
               'marks', m.val, 'absent', m.absent)) into v_rows
      from t_m m where m.sub = v_es.sub;
    end if;
    perform public.marks_save(p_owner, gen_random_uuid(), v_es.id, p_section, v_rows);
    perform public.marks_submit(p_owner, v_es.id, p_section);
    perform public.marks_verify(p_manager, v_es.id, p_section);
  end loop;
end;
$$;

create function pg_temp.stu(p_result jsonb, p_student uuid) returns jsonb
language sql as $$
  select x from jsonb_array_elements(p_result -> 'students') x where x ->> 'student_id' = p_student::text;
$$;

create function pg_temp.sub(p_student jsonb, p_code text) returns jsonb
language sql as $$
  select x from jsonb_array_elements(p_student -> 'subjects') x where x ->> 'subject_code' = p_code;
$$;

do $$
declare
  r_school constant uuid := 'e3511111-0000-0000-0000-000000000000';
  r_owner constant uuid := 'e3500000-0000-0000-0000-000000000001';
  r_manager constant uuid := 'e3500000-0000-0000-0000-000000000002';
  r_acct constant uuid := 'e3500000-0000-0000-0000-000000000003';
  r_teacher constant uuid := 'e3500000-0000-0000-0000-000000000004';
  s_owner constant uuid := 'e3500000-0000-0000-0000-000000000009';
  v_year uuid;
  v_start date;
  v_class uuid;
  v_a uuid;
  v_band_class uuid;
  v_s uuid[] := '{}';
  v_b uuid[] := '{}';
  v_id uuid;
  v_t1 uuid;
  v_t2 uuid;
  v_bx uuid;
  v_es uuid;
  v_pub uuid;
  v_pub2 uuid;
  v_ypub uuid;
  v_r jsonb;
  v_r2 jsonb;
  v_x jsonb;
  k integer;
  v_names text[] := array['English', 'English Oral', 'Nepali', 'Nepali Oral', 'Mathematics',
                          'Mathematics Oral', 'Drawing', 'Rhymes'];
  v_full numeric[] := array[100, 50, 100, 50, 100, 50, 50, 50];
  v_ch numeric[] := array[5, 5, 5, 5, 5, 5, 5, 4];
begin
  v_year := public.academic_year_for(r_school, public.kathmandu_today());
  select start_date into v_start from public.academic_years where id = v_year;
  v_class := public.academic_save(r_owner, 'classes', null, '{"name":"G35 Class PG","display_order":0}');
  v_a := public.academic_save(r_owner, 'sections', null, jsonb_build_object('class_id', v_class, 'name', 'A'));
  for k in 1..8 loop
    v_id := public.academic_save(r_owner, 'subjects', null, jsonb_build_object('name', 'G35 ' || v_names[k],
      'code', 'G35S' || k, 'theory_full_marks', v_full[k], 'theory_pass_marks', v_full[k] * 0.4,
      'credit_hours', v_ch[k]));
    perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class, 'subject_id', v_id));
  end loop;
  for k in 1..6 loop
    insert into public.students (school_id, student_no, joined_on, class_id, section_id, full_name)
    values (r_school, 'G35-' || k, v_start, v_class, v_a,
            (array['Asha Example', 'Bimal Tie', 'Chandra Tie', 'Dipa Pass', 'Esha Fail', 'Firoj Absent'])[k])
    returning id into v_id;
    v_s := v_s || v_id;
  end loop;
  perform public.roll_auto_assign(r_owner, v_year, v_class, v_a);
  v_t1 := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_start + 30,
    'end_date', v_start + 35, 'weightage', 40));
  perform public.exam_set_status(r_owner, v_t1, 'open');

  -- 1. Verification: Teacher cannot verify; only submitted sheets.
  select id into v_es from public.exam_subjects where exam_id = v_t1 limit 1;
  perform pg_temp.ok('a sheet that is not submitted cannot be verified',
    pg_temp.state_of(format('select public.marks_verify(%L, %L, %L)', r_manager, v_es, v_a)) = '23514');
  perform pg_temp.ok('teacher and accountant cannot verify',
    pg_temp.state_of(format('select public.marks_verify(%L, %L, %L)', r_teacher, v_es, v_a)) = '42501'
    and pg_temp.state_of(format('select public.marks_verify(%L, %L, %L)', r_acct, v_es, v_a)) = '42501');
  perform pg_temp.ok('publish refused while sheets are not verified',
    pg_temp.state_of(format('select public.results_publish_exam(%L, %L)', r_manager, v_t1)) = '23514');
  perform pg_temp.enter_exam(r_owner, r_manager, v_t1, v_a, v_s, false);
  perform pg_temp.ok('all sheets verified and audited',
    public.exam_unverified_sheets(v_t1) = 0
    and (select count(*) from public.audit_logs where school_id = r_school and action = 'verify') = 8);

  -- 2. GRADING §4 worked example (student 1), exactly.
  v_r := public.results_compute(r_school, v_t1);
  v_x := pg_temp.stu(v_r, v_s[1]);
  perform pg_temp.ok('worked example: full total 550, total 505.5, 91.91%',
    (v_x ->> 'full_total')::numeric = 550 and (v_x ->> 'total')::numeric = 505.5
    and (v_x ->> 'percentage')::numeric = 91.91, v_x::text);
  perform pg_temp.ok('worked example: subject GPs 4.0, 4.0, 3.6, 4.0, 4.0, 3.6, 4.0, 4.0',
    (select array_agg((pg_temp.sub(v_x, 'G35S' || i) ->> 'grade_point')::numeric order by i)
     from generate_series(1, 8) i) = array[4.0, 4.0, 3.6, 4.0, 4.0, 3.6, 4.0, 4.0]::numeric[]);
  perform pg_temp.ok('worked example: credit hours 39.0, CGPA 3.90, grade A (from CGPA), Distinction, PASS',
    (select sum((s ->> 'credit_hours')::numeric) from jsonb_array_elements(v_x -> 'subjects') s) = 39
    and (v_x ->> 'cgpa')::numeric = 3.90 and v_x ->> 'grade' = 'A' and v_x ->> 'division' = 'Distinction'
    and v_x ->> 'result' = 'PASS', v_x::text);
  perform pg_temp.ok('Mathematics 97.5 kept with its decimal; Mathematics Oral 40/50 = 80% grade A',
    (pg_temp.sub(v_x, 'G35S5') ->> 'obtained')::numeric = 97.5
    and pg_temp.sub(v_x, 'G35S6') ->> 'grade' = 'A' and (pg_temp.sub(v_x, 'G35S6') ->> 'percentage')::numeric = 80);

  -- 3. Fail, absent, ties and the highest per subject.
  perform pg_temp.ok('fail in one subject (English 35 < 40) = FAIL with division Fail, even at 84.09%',
    pg_temp.stu(v_r, v_s[5]) ->> 'result' = 'FAIL' and (pg_temp.stu(v_r, v_s[5]) ->> 'percentage')::numeric = 84.09
    and pg_temp.stu(v_r, v_s[5]) ->> 'division' = 'Fail'
    and not (pg_temp.sub(pg_temp.stu(v_r, v_s[5]), 'G35S1') ->> 'passed')::boolean);
  perform pg_temp.ok('absent in Drawing = ABSENT; the paper counts 0 (54.55%)',
    pg_temp.stu(v_r, v_s[6]) ->> 'result' = 'ABSENT' and (pg_temp.stu(v_r, v_s[6]) ->> 'percentage')::numeric = 54.55
    and (pg_temp.sub(pg_temp.stu(v_r, v_s[6]), 'G35S7') ->> 'absent')::boolean);
  perform pg_temp.ok('ranks pass, then fail, then absent with ties: 1, 2, 2, 4, 5, 6',
    (select string_agg(pg_temp.stu(v_r, v_s[i]) ->> 'rank', ',' order by i) from generate_series(1, 6) i) = '1,2,2,4,5,6');
  perform pg_temp.ok('highest per subject ignores the absent student (Drawing 47.5; English 96)',
    (select (s ->> 'highest')::numeric from jsonb_array_elements(v_r -> 'subjects') s where s ->> 'subject_code' = 'G35S7') = 47.5
    and (select (s ->> 'highest')::numeric from jsonb_array_elements(v_r -> 'subjects') s where s ->> 'subject_code' = 'G35S1') = 96);
  perform pg_temp.ok('re-run gives the same result (idempotent)',
    public.results_compute(r_school, v_t1) = v_r);

  -- 4. Rank orders and scope (settings), on the live preview.
  perform public.grading_save(r_owner, '{"rank_order":"sat_together"}', null);
  v_r2 := public.results_compute(r_school, v_t1);
  perform pg_temp.ok('pass and fail together, then absent: 1, 3, 3, 5, 2, 6',
    (select string_agg(pg_temp.stu(v_r2, v_s[i]) ->> 'rank', ',' order by i) from generate_series(1, 6) i) = '1,3,3,5,2,6');
  perform public.grading_save(r_owner, '{"rank_order":"everyone","overall_grade_from":"percentage"}', null);
  v_r2 := public.results_compute(r_school, v_t1);
  perform pg_temp.ok('everyone together (absent paper = 0) and overall grade from the percentage (A+)',
    (select string_agg(pg_temp.stu(v_r2, v_s[i]) ->> 'rank', ',' order by i) from generate_series(1, 6) i) = '1,3,3,5,2,6'
    and pg_temp.stu(v_r2, v_s[1]) ->> 'grade' = 'A+');
  perform public.grading_save(r_owner, '{"rank_order":"pass_fail_absent","overall_grade_from":"cgpa"}', null);

  -- 5. Publish (Manager); stored = computed; locked; Teacher and other school see nothing.
  v_pub := public.results_publish_exam(r_manager, v_t1, '198.51.100.80');
  perform pg_temp.ok('published rows equal the computed result',
    (select data from public.student_results where publication_id = v_pub and student_id = v_s[1]) = pg_temp.stu(v_r, v_s[1])
    and (select count(*) from public.student_results where publication_id = v_pub) = 6
    and exists (select 1 from public.audit_logs where action = 'publish' and record_id = v_pub::text and ip = '198.51.100.80'));
  perform pg_temp.ok('second publish refused',
    pg_temp.state_of(format('select public.results_publish_exam(%L, %L)', r_owner, v_t1)) = '23514');
  perform pg_temp.ok('published: even the Owner cannot change marks, setup or sheets',
    pg_temp.state_of(format('select public.marks_save(%L, gen_random_uuid(), %L, %L, %L, ''late fix'')', r_owner, v_es, v_a,
      jsonb_build_array(jsonb_build_object('student_id', v_s[1], 'component', 'theory', 'marks', 1)))) = '23514'
    and pg_temp.state_of(format('select public.marks_unverify(%L, %L, %L, ''late fix'')', r_owner, v_es, v_a)) = '23514'
    and pg_temp.state_of(format('update public.exam_subject_components set pass_marks = 0 where exam_subject_id = %L', v_es)) = '23514');
  perform public.grading_save(r_owner, '{"rank_scope":"section"}',
    jsonb_set(public.grading_default_bands(), '{0,min_percent}', '95') #- '{1}'
      || '[{"min_percent":80,"max_percent":94.99,"grade":"A","grade_point":3.6,"division":"Distinction"}]'::jsonb);
  v_r2 := pg_temp.as_user(r_manager, format('select public.exam_results_view(%L, 0, 2)::text', v_t1))::jsonb;
  perform pg_temp.ok('published numbers stay after a band change (Drawing 90% stays A+ 4.0; live bands would give A)',
    (v_r2 ->> 'published')::boolean and jsonb_array_length(v_r2 -> 'students') = 2 and (v_r2 ->> 'total')::int = 6
    and pg_temp.sub(v_r2 #> '{students,0}', 'G35S7') ->> 'grade' = 'A+'
    and pg_temp.sub(pg_temp.stu(public.results_compute(r_school, v_t1), v_s[1]), 'G35S7') ->> 'grade' = 'A', v_r2::text);
  perform public.grading_reset_bands(r_owner);
  perform public.grading_save(r_owner, '{"rank_scope":"class"}', null);
  perform pg_temp.ok('teacher, accountant and the other school get no results',
    pg_temp.as_user(r_teacher, format('select coalesce(public.exam_results_view(%L)::text, ''null'')', v_t1)) = 'null'
    and pg_temp.as_user(r_acct, format('select coalesce(public.exam_results_view(%L)::text, ''null'')', v_t1)) = 'null'
    and pg_temp.as_user(s_owner, format('select coalesce(public.exam_results_view(%L)::text, ''null'')', v_t1)) = 'null'
    and pg_temp.as_user(r_teacher, 'select count(*)::text from public.student_results') = '0');
  perform pg_temp.ok('teacher and other school cannot publish',
    pg_temp.state_of(format('select public.results_publish_exam(%L, %L)', r_teacher, v_t1)) = '42501'
    and pg_temp.state_of(format('select public.results_publish_exam(%L, %L)', s_owner, v_t1)) = 'P0002');

  -- 6. Second terminal: English is theory + practical; fail by one component; combine.
  v_t2 := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class,
    'kind', 'terminal', 'terminal_no', 2, 'name', 'Second Terminal', 'start_date', v_start + 100,
    'end_date', v_start + 105, 'weightage', 50));
  select s.id into v_es from public.exam_subjects s join public.class_subjects cs on cs.id = s.class_subject_id
  join public.subjects sb on sb.id = cs.subject_id where s.exam_id = v_t2 and sb.code = 'G35S1';
  perform public.exam_subject_save(r_owner, v_es, 5, null,
    '[{"component":"theory","full_marks":75,"pass_marks":30},{"component":"practical","full_marks":25,"pass_marks":10}]');
  perform public.exam_set_status(r_owner, v_t2, 'open');
  perform pg_temp.enter_exam(r_owner, r_manager, v_t2, v_a, v_s, true);
  v_r := public.results_compute(r_school, v_t2);
  v_x := pg_temp.stu(v_r, v_s[1]);
  perform pg_temp.ok('fail by one component: practical 9 < 10 fails English (79/100) and the result',
    not (pg_temp.sub(v_x, 'G35S1') ->> 'passed')::boolean and (pg_temp.sub(v_x, 'G35S1') ->> 'obtained')::numeric = 79
    and pg_temp.sub(v_x, 'G35S1') ->> 'grade' = 'B+' and v_x ->> 'result' = 'FAIL'
    and (v_x ->> 'total')::numeric = 488.5 and (v_x ->> 'percentage')::numeric = 88.82, v_x::text);
  perform pg_temp.ok('each component keeps its own grade (theory 70/75 = 93.33% A+, practical 36% NG)',
    (select string_agg(c ->> 'grade', ',' order by c ->> 'component' desc) from jsonb_array_elements(pg_temp.sub(v_x, 'G35S1') -> 'components') c) = 'A+,NG');
  perform public.grading_save(r_owner, '{"combine_theory_practical":true}', null);
  v_x := pg_temp.stu(public.results_compute(r_school, v_t2), v_s[1]);
  perform pg_temp.ok('combine theory and practical: 79 >= 40 passes English, result PASS',
    (pg_temp.sub(v_x, 'G35S1') ->> 'passed')::boolean and v_x ->> 'result' = 'PASS');
  perform public.grading_save(r_owner, '{"combine_theory_practical":false}', null);
  perform public.results_publish_exam(r_owner, v_t2);

  -- 7. Yearly: weighted needs weightage 100 in total; then the hand-calculated figures.
  perform pg_temp.ok('weighted yearly refused: weightage totals 90%',
    pg_temp.state_of(format('select public.results_publish_year(%L, %L, %L)', r_manager, v_year, v_class)) = '22023'
    and (pg_temp.as_user(r_manager, format('select public.year_results_view(%L, %L)::text', v_year, v_class))::jsonb ->> 'error')
        like '%totals 90.00%%must be 100%%');
  update public.exams set weightage = 60 where id = v_t2;
  v_r := public.results_compute(r_school, null, v_year, v_class);
  v_x := pg_temp.stu(v_r, v_s[1]);
  perform pg_temp.ok('weighted year (40/60): 0.4 x 91.91 + 0.6 x 88.82 = 90.06%; English 85.80%',
    (v_x ->> 'percentage')::numeric = 90.06 and (pg_temp.sub(v_x, 'G35S1') ->> 'percentage')::numeric = 85.80, v_x::text);
  perform pg_temp.ok('weighted year: English practical share 21.6 < 24 fails; CGPA 3.85, grade A, Fail',
    not (pg_temp.sub(v_x, 'G35S1') ->> 'passed')::boolean and (v_x ->> 'cgpa')::numeric = 3.85
    and v_x ->> 'grade' = 'A' and v_x ->> 'result' = 'FAIL' and v_x ->> 'division' = 'Fail');
  perform public.grading_save(r_owner, '{"yearly_mode":"unweighted"}', null);
  v_x := pg_temp.stu(public.results_compute(r_school, null, v_year, v_class), v_s[1]);
  perform pg_temp.ok('unweighted year: 994 / 1100 = 90.36%',
    (v_x ->> 'total')::numeric = 994 and (v_x ->> 'full_total')::numeric = 1100 and (v_x ->> 'percentage')::numeric = 90.36);
  perform public.grading_save(r_owner, '{"yearly_mode":"terminal_only"}', null);
  perform pg_temp.ok('terminal-wise only: no yearly result',
    pg_temp.state_of(format('select public.results_compute(%L, null, %L, %L)', r_school, v_year, v_class)) = '22023');
  perform public.grading_save(r_owner, '{"yearly_mode":"weighted"}', null);
  v_ypub := public.results_publish_year(r_manager, v_year, v_class);
  perform pg_temp.ok('yearly published with the weighted figures',
    (select percentage from public.student_results where publication_id = v_ypub and student_id = v_s[1]) = 90.06);

  -- 8. Unpublish: Owner only, reason, not under a published yearly result; re-publish equal.
  perform pg_temp.ok('manager cannot unpublish; owner needs a reason',
    pg_temp.state_of(format('select public.results_unpublish(%L, %L, ''x y z'')', r_manager, v_pub)) = '42501'
    and pg_temp.state_of(format('select public.results_unpublish(%L, %L, '''')', r_owner, v_pub)) = '22023');
  perform pg_temp.ok('an exam inside the published yearly result cannot be unpublished',
    pg_temp.state_of(format('select public.results_unpublish(%L, %L, ''recheck'')', r_owner, v_pub)) = '23514');
  perform public.results_unpublish(r_owner, v_ypub, 'Weightage review');
  perform public.results_unpublish(r_owner, v_pub, 'Recheck English papers');
  perform pg_temp.ok('unpublished with the reason in the audit trail; marks unlocked',
    (select status from public.result_publications where id = v_pub) = 'unpublished'
    and exists (select 1 from public.audit_logs where action = 'unpublish' and record_id = v_pub::text
                and after ->> 'reason' = 'Recheck English papers')
    and not public.exam_is_published(v_t1));
  v_pub2 := public.results_publish_exam(r_owner, v_t1);
  perform pg_temp.ok('publishing again gives the same student results (idempotent)',
    (select jsonb_agg(data order by student_id) from public.student_results where publication_id = v_pub2)
      = (select jsonb_agg(data order by student_id) from public.student_results where publication_id = v_pub)
    and (select count(*) from public.result_publications where exam_id = v_t1) = 2);

  -- 9. Band boundaries 89.99, 90, 44.99, 45, 39.99, 40 (one subject full 100, pass 40).
  v_band_class := public.academic_save(r_owner, 'classes', null, '{"name":"G35 Bands","display_order":1}');
  v_id := public.academic_save(r_owner, 'subjects', null, '{"name":"G35 Band Subject","code":"G35B1",
    "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":1}');
  perform public.academic_save(r_owner, 'class_subjects', null, jsonb_build_object('class_id', v_band_class, 'subject_id', v_id));
  for k in 1..6 loop
    insert into public.students (school_id, student_no, joined_on, class_id, full_name)
    values (r_school, 'G35B-' || k, v_start, v_band_class, 'Band Student ' || k) returning id into v_id;
    v_b := v_b || v_id;
  end loop;
  v_bx := public.exam_save(r_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_band_class,
    'kind', 'class_test', 'name', 'Band Test', 'start_date', v_start + 40, 'end_date', v_start + 40));
  perform public.exam_set_status(r_owner, v_bx, 'open');
  select id into v_es from public.exam_subjects where exam_id = v_bx;
  perform public.marks_save(r_owner, gen_random_uuid(), v_es, null, (
    select jsonb_agg(jsonb_build_object('student_id', v_b[i], 'component', 'theory',
             'marks', (array[89.99, 90, 44.99, 45, 39.99, 40])[i])) from generate_series(1, 6) i));
  v_r := public.results_compute(r_school, v_bx);
  perform pg_temp.ok('boundaries: 89.99 A 3.6 | 90 A+ 4.0 | 44.99 C Third | 45 C Second | 39.99 NG Fail | 40 C Third',
    (select string_agg(concat_ws(' ', x ->> 'percentage', x ->> 'grade', to_char((x ->> 'grade_point')::numeric, 'FM0.00'), x ->> 'division', x ->> 'result'), ' | ' order by i)
     from generate_series(1, 6) i, lateral (select pg_temp.stu(v_r, v_b[i]) x) q)
      = '89.99 A 3.60 Distinction PASS | 90.00 A+ 4.00 Distinction PASS | 44.99 C 2.00 Third Division PASS | 45.00 C 2.00 Second Division PASS | 39.99 NG 0.00 Fail FAIL | 40.00 C 2.00 Third Division PASS',
    v_r::text);

  -- 10. Grants.
  perform set_config('request.jwt.claims', json_build_object('sub', r_owner, 'aal', 'aal2')::text, true);
  perform pg_temp.ok('compute and write functions closed to app users',
    pg_temp.error_as('authenticated', format('select public.results_compute(%L, %L)', r_school, v_t1)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.results_publish_exam(%L, %L)', r_owner, v_t1)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.results_unpublish(%L, %L, ''x y z'')', r_owner, v_pub2)) = '42501'
    and pg_temp.error_as('authenticated', format('select public.marks_verify(%L, %L, null)', r_owner, v_es)) = '42501');
  perform pg_temp.ok('no direct writes to results',
    pg_temp.error_as('authenticated', 'update public.student_results set rank = 1') = '42501'
    and pg_temp.error_as('authenticated', 'delete from public.result_publications') = '42501');
  perform set_config('request.jwt.claims', '', true);
end;
$$;

do $$
begin
  raise notice 'T3.5 results checks: all % passed', (select count(*) from t_results);
end;
$$;

rollback;
