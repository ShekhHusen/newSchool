-- Speed measuring data (owner's perf request 2026-11-29). FAKE data only, for the demo
-- school of supabase/seed.sql (2,000 students): this BS month's dues for every class,
-- 2,000 student receipts dated today (cash, Rs. 1,500 each), today's attendance of every
-- section, the demo teacher as class teacher of Class 5 A, a mixed hostel of 80 boarders
-- with the teacher as warden and tonight's roll call, 20 outpass requests, and an open
-- First Terminal of Class 5 with two subjects and their marks. Needs the four demo users
-- (hosted: `pnpm db:seed`; local Postgres: scripts/perf/local-demo-users.sql).
-- Safe to repeat (each part is skipped when it exists; money calls carry fixed keys).
-- Takes about a minute. Never run it on a real school's project.

do $$
declare
  v_school constant uuid := 'd0000000-0000-4000-8000-000000000001';
  v_owner uuid := (select user_id from public.profiles where school_id = v_school and username = 'owner');
  v_manager uuid := (select user_id from public.profiles where school_id = v_school and username = 'manager');
  v_acct uuid := (select user_id from public.profiles where school_id = v_school and username = 'accountant');
  v_teacher uuid := (select user_id from public.profiles where school_id = v_school and username = 'teacher');
  v_today date := public.kathmandu_today();
  v_bs record;
  v_year uuid;
  v_emp uuid;
  v_class5 uuid;
  v_5a uuid;
  v_classes uuid[];
  v_section record;
  v_present uuid;
  v_absent uuid;
  v_hostel uuid;
  v_room uuid;
  v_beds uuid[];
  v_student record;
  v_i integer := 0;
  v_subject uuid;
  v_exam uuid;
  v_es record;
  v_start timestamptz := clock_timestamp();
begin
  if v_owner is null or v_acct is null or v_teacher is null or v_manager is null then
    raise exception 'the four demo users are missing: run pnpm db:seed (hosted) or scripts/perf/local-demo-users.sql (local)';
  end if;
  if exists (select 1 from public.schools where id <> v_school) and current_setting('perf.allow_other_schools', true) is distinct from 'yes' then
    raise exception 'another school exists in this database: this script is for the demo project only';
  end if;
  select b.bs_year, m.n::smallint as month, mb.start_date, mb.end_date into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_year := public.academic_year_for(v_school, v_today);
  select array_agg(id order by display_order) into v_classes from public.classes where school_id = v_school;
  select id into v_class5 from public.classes where school_id = v_school and name = 'Class 5';
  select id into v_5a from public.sections where class_id = v_class5 and name = 'A';

  -- The demo teacher: an employee, class teacher of Class 5 A.
  select employee_id into v_emp from public.profiles where user_id = v_teacher;
  if v_emp is null then
    v_emp := public.employee_save(v_owner, null, '{"code":"DEMO-T1","full_name":"Demo Teacher",
      "employment_type":"permanent","designation":"Teacher","joined_on":"2025-04-14"}');
    update public.profiles set employee_id = v_emp where user_id = v_teacher;
  end if;
  perform public.class_teacher_set(v_owner, v_5a, v_emp);

  -- This month's dues and 2,000 receipts today (idempotent keys).
  perform public.generate_dues(v_acct, v_bs.bs_year::smallint, v_bs.month, v_classes, v_bs.start_date + 9, '{}', null,
    format('perf-dues-%s-%s', v_bs.bs_year, v_bs.month));
  for v_student in select id from public.students where school_id = v_school and student_no like 'STU-%' order by student_no loop
    perform public.collect_payment(v_acct, v_student.id, v_today, 'cash', null, 150000, 0, null, null, null, null, null, null, null,
      format('perf-pay-%s-%s', v_student.id, v_today));
  end loop;
  raise notice 'dues and receipts ready in % s', round(extract(epoch from clock_timestamp() - v_start)::numeric, 1);

  -- Today's attendance of every section (about 1 in 12 absent), marked by the Owner.
  v_present := public.attendance_type_id(v_school, 'P');
  v_absent := public.attendance_type_id(v_school, 'A');
  for v_section in select id from public.sections where school_id = v_school loop
    begin
      perform public.student_attendance_save(v_owner, v_section.id, v_today, (
        select jsonb_agg(jsonb_build_object('student_id', s.id,
                 'type_id', case when s.roll_no % 12 = 0 then v_absent else v_present end))
        from public.students s where s.section_id = v_section.id and s.status = 'active'));
    exception when others then
      raise notice 'attendance of section % skipped: %', v_section.id, sqlerrm;  -- e.g. a holiday
    end;
  end loop;

  -- A mixed hostel of 10 rooms x 8 beds, 80 boarders, the teacher as warden.
  select id into v_hostel from public.hostels where school_id = v_school and name = 'Perf Hostel';
  if v_hostel is null then
    v_hostel := public.hostel_save(v_owner, null, '{"name":"Perf Hostel","hostel_type":"mixed","monthly_fee_paisa":500000}');
    for v_i in 1..10 loop
      perform public.hostel_room_save(v_owner, null, v_hostel, format('{"room_no":"P%s","floor":1,"capacity":8}', v_i)::jsonb);
    end loop;
    select array_agg(b.id order by r.room_no, b.bed_no) into v_beds
    from public.hostel_beds b join public.hostel_rooms r on r.id = b.room_id where r.hostel_id = v_hostel;
    v_i := 0;
    for v_student in select id from public.students where school_id = v_school and student_no like 'STU-%'
                     order by student_no desc limit 80 loop
      v_i := v_i + 1;
      perform public.hostel_allocate(v_owner, v_student.id, v_beds[v_i], v_today - 30, v_bs.bs_year::smallint, v_bs.month, true);
    end loop;
    perform public.hostel_warden_add(v_owner, v_hostel, null, v_teacher);
  end if;
  begin
    perform public.night_attendance_save(v_teacher, v_hostel, v_today, (
      select jsonb_agg(jsonb_build_object('student_id', x.student_id, 'status',
               case when x.n % 15 = 0 then 'absent' else 'present' end))
      from (select r.student_id, row_number() over (order by r.student_id) as n
            from public.night_roster(v_hostel, v_today) r) x));
  exception when others then
    raise notice 'night roll call skipped: %', sqlerrm;
  end;
  if not exists (select 1 from public.outpasses where school_id = v_school) then
    for v_student in select r.student_id from public.night_roster(v_hostel, v_today) r limit 20 loop
      perform public.outpass_request(v_manager, v_hostel, v_student.student_id, v_today, v_today + 2, 'Fake: home visit');
    end loop;
  end if;

  -- Class 5: two subjects (the teacher teaches Mathematics), an open First Terminal, marks.
  if not exists (select 1 from public.exams where school_id = v_school and class_id = v_class5) then
    v_subject := public.academic_save(v_owner, 'subjects', null, '{"name":"Perf Mathematics","code":"PFMTH",
      "theory_full_marks":75,"theory_pass_marks":27,"practical_full_marks":25,"practical_pass_marks":10,"credit_hours":4}');
    perform public.academic_save(v_owner, 'class_subjects', null,
      jsonb_build_object('class_id', v_class5, 'subject_id', v_subject, 'teacher_employee_id', v_emp));
    v_subject := public.academic_save(v_owner, 'subjects', null, '{"name":"Perf English","code":"PFENG",
      "theory_full_marks":100,"theory_pass_marks":40,"credit_hours":4}');
    perform public.academic_save(v_owner, 'class_subjects', null, jsonb_build_object('class_id', v_class5, 'subject_id', v_subject));
    v_exam := public.exam_save(v_owner, null, jsonb_build_object('academic_year_id', v_year, 'class_id', v_class5,
      'kind', 'terminal', 'terminal_no', 1, 'name', 'First Terminal', 'start_date', v_today - 10, 'end_date', v_today - 5));
    perform public.exam_set_status(v_owner, v_exam, 'open');
    for v_es in select s.id from public.exam_subjects s where s.exam_id = v_exam loop
      for v_section in select id from public.sections where class_id = v_class5 loop
        perform public.marks_save(v_owner, gen_random_uuid(), v_es.id, v_section.id, (
          select jsonb_agg(jsonb_build_object('student_id', st.id, 'component', c.component,
                   'marks', least(c.full_marks, round((st.roll_no * 7 % 100) * c.full_marks / 100.0))))
          from public.students st
          cross join public.exam_subject_components c
          where st.section_id = v_section.id and st.status = 'active' and c.exam_subject_id = v_es.id));
      end loop;
    end loop;
  end if;
  raise notice 'perf screens data ready in % s', round(extract(epoch from clock_timestamp() - v_start)::numeric, 1);
end;
$$;
