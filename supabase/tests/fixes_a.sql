-- D-147 Fixes A checks. A1: request ids make laundry add, guardian visit add and health
-- visit save idempotent (same id = one row; another id = another row; another school's
-- same id = its own row). A2: receipt_print_log is insert-only; receipt_print_mark counts
-- the prints (original, then duplicates), audits them, office roles of the school only.
-- A3: an approved outpass not used by its return date expires (listed, audited, never
-- blocks a new one, cannot go Out); a student who leaves the hostel: Out = Returned
-- "Student left the hostel", Requested / Approved = Cancelled (a move changes nothing);
-- a pick-up person who is not a saved guardian needs a confirm and is marked. A4: rest
-- until (max 14 days) pre-fills Sick on every night of the rest, no medical text; edit and
-- void take it away. A5: a warden's night older than 7 days is refused with the plain
-- message; night_roll_calls counts only the night's roster. Grants. Own ids only
-- ("Test School FA" / "Test School FZ"). Pass = no error. Rolled back.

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
  return 'ok';
exception when others then
  return sqlstate || coalesce(':' || substring(sqlerrm from '^([A-Z_]+):'), '');
end;
$$;

create function pg_temp.message_of(p_sql text) returns text
language plpgsql as $$
begin
  execute p_sql;
  return 'ok';
exception when others then
  return sqlstate || ' ' || sqlerrm;
end;
$$;

create function pg_temp.as_user(p_uid uuid, p_sql text) returns text
language plpgsql as $$
declare
  v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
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

-- health_rest of one student on one night, read by the warden.
create function pg_temp.rest_on(p_warden uuid, p_hostel uuid, p_student uuid, p_date date) returns boolean
language sql as $$
  select coalesce((select (r ->> 'health_rest')::boolean
    from jsonb_array_elements(pg_temp.as_user(p_warden, format('select public.night_roll_sheet(%L, %L)::text', p_hostel, p_date))::jsonb -> 'rows') r
    where (r ->> 'student_id')::uuid = p_student), false);
$$;

insert into auth.users (id, email) values
  ('fa000000-0000-0000-0000-000000000001', 'owner@fa.test'),
  ('fa000000-0000-0000-0000-000000000002', 'manager@fa.test'),
  ('fa000000-0000-0000-0000-000000000003', 'acct@fa.test'),
  ('fa000000-0000-0000-0000-000000000004', 'teacher@fa.test'),
  ('fa000000-0000-0000-0000-000000000005', 'warden@fa.test'),
  ('fa000000-0000-0000-0000-000000000006', 'nurse@fa.test'),
  ('fa000000-0000-0000-0000-000000000007', 'owner@fz.test');
insert into public.schools (id, name) values
  ('fa111111-0000-0000-0000-000000000000', 'Test School FA'),
  ('fa222222-0000-0000-0000-000000000000', 'Test School FZ');
insert into public.profiles (user_id, school_id, full_name, username) values
  ('fa000000-0000-0000-0000-000000000001', 'fa111111-0000-0000-0000-000000000000', 'FA Owner', 'faowner'),
  ('fa000000-0000-0000-0000-000000000002', 'fa111111-0000-0000-0000-000000000000', 'FA Manager', 'famanager'),
  ('fa000000-0000-0000-0000-000000000003', 'fa111111-0000-0000-0000-000000000000', 'FA Acct', 'faacct'),
  ('fa000000-0000-0000-0000-000000000004', 'fa111111-0000-0000-0000-000000000000', 'FA Teacher', 'fateacher'),
  ('fa000000-0000-0000-0000-000000000005', 'fa111111-0000-0000-0000-000000000000', 'FA Warden', 'fawarden'),
  ('fa000000-0000-0000-0000-000000000006', 'fa111111-0000-0000-0000-000000000000', 'FA Nurse', 'fanurse'),
  ('fa000000-0000-0000-0000-000000000007', 'fa222222-0000-0000-0000-000000000000', 'FZ Owner', 'fzowner');
insert into public.user_roles (school_id, user_id, role) values
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000001', 'owner'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000002', 'manager'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000003', 'accountant'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000004', 'teacher'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000005', 'teacher'),
  ('fa111111-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000006', 'teacher'),
  ('fa222222-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000007', 'owner');

do $$
declare
  t_owner constant uuid := 'fa000000-0000-0000-0000-000000000001';
  t_manager constant uuid := 'fa000000-0000-0000-0000-000000000002';
  t_acct constant uuid := 'fa000000-0000-0000-0000-000000000003';
  t_teacher constant uuid := 'fa000000-0000-0000-0000-000000000004';
  t_warden constant uuid := 'fa000000-0000-0000-0000-000000000005';
  t_nurse constant uuid := 'fa000000-0000-0000-0000-000000000006';
  t_other constant uuid := 'fa000000-0000-0000-0000-000000000007';
  v_school constant uuid := 'fa111111-0000-0000-0000-000000000000';
  v_zschool constant uuid := 'fa222222-0000-0000-0000-000000000000';
  r1 constant uuid := 'fa999999-0000-4000-8000-000000000001';
  r2 constant uuid := 'fa999999-0000-4000-8000-000000000002';
  r3 constant uuid := 'fa999999-0000-4000-8000-000000000003';
  r4 constant uuid := 'fa999999-0000-4000-8000-000000000004';
  r5 constant uuid := 'fa999999-0000-4000-8000-000000000005';
  v_today date := public.kathmandu_today();
  v_bs record;
  v_class uuid; v_zclass uuid; v_h uuid; v_zh uuid; v_room uuid; v_zroom uuid; v_bed uuid[]; v_zbed uuid[];
  v_a uuid; v_b uuid; v_c uuid; v_d uuid; v_e uuid; v_f uuid; v_z uuid;
  v_id uuid; v_id2 uuid; v_o1 uuid; v_o3 uuid; v_oc uuid; v_ob uuid; v_ob2 uuid; v_od uuid; v_hv uuid;
  v_j jsonb; v_n integer;
  v_head uuid; v_pay uuid; v_jr uuid;
begin
  select b.bs_year, m.n::smallint as month into v_bs
  from public.bs_years b cross join generate_series(1, 12) m(n)
  cross join lateral public.bs_month_bounds(b.bs_year, m.n::smallint) mb
  where v_today between mb.start_date and mb.end_date;
  v_class := public.academic_save(t_owner, 'classes', null, '{"name":"FA Class 7","display_order":7}');
  v_a := public.student_save(t_owner, null, format('{"student_no":"FA-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Fix Anil","gender":"male"}', v_class)::jsonb,
    '[{"relation":"father","full_name":"Ram Father","phone":"9841000001","is_primary":true}]');
  v_b := public.student_save(t_owner, null, format('{"student_no":"FA-2","joined_on":"2025-04-14","class_id":"%s","full_name":"Fix Bikash","gender":"male"}', v_class)::jsonb);
  v_c := public.student_save(t_owner, null, format('{"student_no":"FA-3","joined_on":"2025-04-14","class_id":"%s","full_name":"Fix Chandra","gender":"male"}', v_class)::jsonb);
  v_d := public.student_save(t_owner, null, format('{"student_no":"FA-4","joined_on":"2025-04-14","class_id":"%s","full_name":"Fix Dipak","gender":"male"}', v_class)::jsonb);
  v_e := public.student_save(t_owner, null, format('{"student_no":"FA-5","joined_on":"2025-04-14","class_id":"%s","full_name":"Fix Era","gender":"male"}', v_class)::jsonb);
  v_f := public.student_save(t_owner, null, format('{"student_no":"FA-6","joined_on":"2025-04-14","class_id":"%s","full_name":"Fix Firoj","gender":"male"}', v_class)::jsonb);
  v_h := public.hostel_save(t_owner, null, '{"name":"FA Boys","hostel_type":"boys","monthly_fee_paisa":1}');
  v_room := public.hostel_room_save(t_owner, null, v_h, '{"room_no":"F1","capacity":7}');
  select array_agg(id order by sort_no, bed_no) into v_bed from public.hostel_beds where room_id = v_room;
  perform public.hostel_allocate(t_owner, v_a, v_bed[1], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_b, v_bed[2], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_c, v_bed[3], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_d, v_bed[4], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_e, v_bed[5], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_allocate(t_owner, v_f, v_bed[6], v_today - 30, v_bs.bs_year::smallint, v_bs.month);
  perform public.hostel_warden_add(t_owner, v_h, null, t_warden);
  -- The other school: its own hostel student.
  v_zclass := public.academic_save(t_other, 'classes', null, '{"name":"FZ Class 7","display_order":7}');
  v_z := public.student_save(t_other, null, format('{"student_no":"FZ-1","joined_on":"2025-04-14","class_id":"%s","full_name":"Zone Kid","gender":"male"}', v_zclass)::jsonb);
  v_zh := public.hostel_save(t_other, null, '{"name":"FZ Boys","hostel_type":"boys","monthly_fee_paisa":1}');
  v_zroom := public.hostel_room_save(t_other, null, v_zh, '{"room_no":"Z1","capacity":1}');
  select array_agg(id) into v_zbed from public.hostel_beds where room_id = v_zroom;
  perform public.hostel_allocate(t_other, v_z, v_zbed[1], v_today - 30, v_bs.bs_year::smallint, v_bs.month);

  -- =========================================================================
  -- A5. Night: the plain 7-day message; counts only on the night's roster.
  -- =========================================================================
  perform pg_temp.ok('a warden''s night older than 7 days: 22023 with the plain message (Pending Sync shows it)',
    pg_temp.message_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_warden, v_h, v_today - 8,
      jsonb_build_array(jsonb_build_object('student_id', v_a, 'status', 'present'))))
      = '22023 this night is older than 7 days. Ask the Manager to mark it');
  perform pg_temp.ok('the offline batch gets the same refusal',
    pg_temp.message_of(format('select public.night_attendance_sync(%L, %L, %L, %L, %L)', t_warden, r4, v_h, v_today - 8,
      jsonb_build_array(jsonb_build_object('student_id', v_a, 'status', 'present')))) like '22023 this night is older than 7 days.%');
  perform pg_temp.ok('the Manager still marks that night; the warden still marks 7 nights back',
    pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_manager, v_h, v_today - 8,
      jsonb_build_array(jsonb_build_object('student_id', v_a, 'status', 'present')))) = 'ok'
    and pg_temp.state_of(format('select public.night_attendance_save(%L, %L, %L, %L)', t_warden, v_h, v_today - 7,
      jsonb_build_array(jsonb_build_object('student_id', v_a, 'status', 'present')))) = 'ok');
  perform public.night_attendance_save(t_warden, v_h, v_today - 1, (
    select jsonb_agg(jsonb_build_object('student_id', x, 'status', 'present')) from unnest(array[v_a, v_b, v_c, v_d, v_e, v_f]) x));
  -- Firoj's stay is ended two nights back (a late vacate): his mark of last night is off the roster.
  perform public.hostel_vacate(t_owner, v_f, v_today - 2);
  v_j := pg_temp.as_user(t_owner, format('select public.night_roll_calls(%L)::text', v_today - 1))::jsonb;
  perform pg_temp.ok('roll calls: present, marked and students all count the roster only (5, not 6)',
    (select (r ->> 'students')::int = 5 and (r ->> 'marked')::int = 5 and (r ->> 'present')::int = 5 and (r ->> 'missing')::int = 0
     from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'hostel_id')::uuid = v_h), v_j::text);

  -- =========================================================================
  -- A1. Request ids (double click)
  -- =========================================================================
  v_id := public.laundry_add(t_warden, v_h, v_b, v_today, 5, 'Fake uniform', null, r1);
  v_id2 := public.laundry_add(t_warden, v_h, v_b, v_today, 5, 'Fake uniform', null, r1);
  perform pg_temp.ok('laundry: the same request id twice = one row, one audit row',
    v_id = v_id2
    and (select count(*) from public.laundry_logs where school_id = v_school and request_id = r1) = 1
    and (select count(*) from public.audit_logs where table_name = 'laundry_logs' and record_id = v_id::text) = 1);
  perform pg_temp.ok('laundry: another request id = another row; no id = a new row each time (old clients)',
    public.laundry_add(t_warden, v_h, v_b, v_today, 5, null, null, r2) <> v_id
    and public.laundry_add(t_warden, v_h, v_b, v_today, 2) <> public.laundry_add(t_warden, v_h, v_b, v_today, 2));
  v_id2 := public.laundry_add(t_other, v_zh, v_z, v_today, 3, null, null, r1);
  perform pg_temp.ok('laundry: another school''s same request id is its own row; neither is mixed',
    v_id2 <> v_id
    and (select school_id from public.laundry_logs where id = v_id2) = v_zschool
    and (select student_id = v_b and school_id = v_school from public.laundry_logs where id = v_id)
    and (select count(*) from public.laundry_logs where request_id = r1) = 2);
  perform pg_temp.ok('laundry: a repeat still needs the actor''s right (accountant refused)',
    pg_temp.state_of(format('select public.laundry_add(%L, %L, %L, %L, 5, null, null, %L)', t_acct, v_h, v_b, v_today, r1)) = '42501');

  perform pg_temp.ok('visit: an unregistered visitor without confirm saves nothing',
    pg_temp.state_of(format('select public.guardian_visit_add(%L, %L, %L, ''Hari Uncle'', ''Uncle'', ''9800000099'', ''Visit'', now(), false, null, %L)',
      t_warden, v_h, v_b, r3)) = 'P0001:UNREGISTERED_VISITOR'
    and not exists (select 1 from public.guardian_visits where request_id = r3));
  v_j := public.guardian_visit_add(t_warden, v_h, v_b, 'Hari Uncle', 'Uncle', '9800000099', 'Visit', now(), true, null, r3);
  perform pg_temp.ok('visit: the confirm with the same request id saves it once',
    not (v_j ->> 'duplicate')::boolean and not (v_j ->> 'registered')::boolean);
  perform pg_temp.ok('visit: the same request id again = the first visit (duplicate), one row, one audit row',
    (public.guardian_visit_add(t_warden, v_h, v_b, 'Hari Uncle', 'Uncle', '9800000099', 'Visit', now(), true, null, r3) ->> 'id') = v_j ->> 'id'
    and (select count(*) from public.guardian_visits where request_id = r3) = 1
    and (select count(*) from public.audit_logs where table_name = 'guardian_visits' and record_id = v_j ->> 'id') = 1);
  v_id := (public.guardian_visit_add(t_warden, v_h, v_b, 'Hari Uncle', null, null, null, now(), true, null, r5) ->> 'id')::uuid;
  v_id2 := (public.guardian_visit_add(t_other, v_zh, v_z, 'Zed', null, null, null, now(), true, null, r3) ->> 'id')::uuid;
  perform pg_temp.ok('visit: another request id = another visit; another school''s same id is its own',
    v_id::text <> v_j ->> 'id' and v_id2::text <> v_j ->> 'id'
    and (select school_id from public.guardian_visits where id = v_id2) = v_zschool
    and (select student_id from public.guardian_visits where id = (v_j ->> 'id')::uuid) = v_b);

  perform public.health_staff_add(t_owner, t_nurse);
  v_hv := public.health_visit_save(t_nurse, null, v_e, '{"complaint":"Fake cold","outcome":"back_to_class"}', null, r1);
  perform pg_temp.ok('health: the same request id twice = one visit, one audit row',
    public.health_visit_save(t_nurse, null, v_e, '{"complaint":"Fake cold","outcome":"back_to_class"}', null, r1) = v_hv
    and (select count(*) from public.health_visits where request_id = r1) = 1
    and (select count(*) from public.audit_logs where table_name = 'health_visits' and record_id = v_hv::text and action = 'create') = 1);
  perform pg_temp.ok('health: another request id = another visit',
    public.health_visit_save(t_nurse, null, v_e, '{"complaint":"Fake cold","outcome":"back_to_class"}', null, r2) <> v_hv);
  perform pg_temp.ok('the unique keys hold even for a direct insert (a race cannot make two rows)',
    pg_temp.state_of(format('insert into public.laundry_logs (school_id, hostel_id, student_id, given_on, items_count, request_id) values (%L, %L, %L, %L, 1, %L)',
      v_school, v_h, v_b, v_today, r1)) = '23505'
    and pg_temp.state_of(format('insert into public.health_visits (school_id, student_id, visit_at, complaint, outcome, request_id) values (%L, %L, now(), ''Fake'', ''rest'', %L)',
      v_school, v_e, r1)) = '23505');

  -- =========================================================================
  -- A2. Receipt prints
  -- =========================================================================
  v_head := public.money_master_save(t_acct, 'income_expense_heads', null, '{"name":"FA Donation","kind":"income"}');
  v_jr := (public.post_journal_receipt(t_acct, v_today, 'Fake Donor', null, null, v_head, 100000, 'cash', null, null, null, 'idem-fa-jr-1') ->> 'id')::uuid;
  v_pay := (public.collect_payment(t_acct, v_e, v_today, 'cash', null, 150000, 0, null, null, null, null, null, null, null, 'idem-fa-pay-1') ->> 'payment_id')::uuid;
  v_j := public.receipt_print_mark(t_acct, 'student', v_pay);
  perform pg_temp.ok('first print of a receipt = the original (print 1, not duplicate)',
    (v_j ->> 'print_no')::int = 1 and not (v_j ->> 'duplicate')::boolean and (v_j ->> 'reprints')::int = 0, v_j::text);
  v_j := public.receipt_print_mark(t_acct, 'student', v_pay);
  perform pg_temp.ok('second print = duplicate, printed again once',
    (v_j ->> 'print_no')::int = 2 and (v_j ->> 'duplicate')::boolean and (v_j ->> 'reprints')::int = 1, v_j::text);
  v_j := public.receipt_print_mark(t_manager, 'student', v_pay);
  perform pg_temp.ok('the Manager prints too; the count goes on (3)', (v_j ->> 'print_no')::int = 3);
  perform pg_temp.ok('the journal receipt is counted on its own (print 1)',
    (public.receipt_print_mark(t_owner, 'journal', v_jr) ->> 'print_no')::int = 1);
  perform pg_temp.ok('log rows and audit rows: print once, reprint twice, with the receipt number',
    (select count(*) from public.receipt_print_log where receipt_kind = 'student' and receipt_id = v_pay and school_id = v_school) = 3
    and (select count(*) from public.audit_logs where table_name = 'payments' and record_id = v_pay::text and action = 'print') = 1
    and (select count(*) from public.audit_logs where table_name = 'payments' and record_id = v_pay::text and action = 'reprint'
         and (after ->> 'print_no')::int in (2, 3) and after ->> 'receipt_no' is not null) = 2
    and exists (select 1 from public.audit_logs where table_name = 'journal_receipts' and record_id = v_jr::text and action = 'print'));
  perform pg_temp.ok('a teacher, a warden and another school cannot mark a print; a wrong kind or id is refused',
    pg_temp.state_of(format('select public.receipt_print_mark(%L, ''student'', %L)', t_teacher, v_pay)) = '42501'
    and pg_temp.state_of(format('select public.receipt_print_mark(%L, ''student'', %L)', t_warden, v_pay)) = '42501'
    and pg_temp.state_of(format('select public.receipt_print_mark(%L, ''student'', %L)', t_other, v_pay)) = 'P0002'
    and pg_temp.state_of(format('select public.receipt_print_mark(%L, ''journal'', %L)', t_acct, v_pay)) = 'P0002'
    and pg_temp.state_of(format('select public.receipt_print_mark(%L, ''salary'', %L)', t_acct, v_pay)) = '22023');
  perform pg_temp.ok('receipt_print_log is insert-only, even for the database admin',
    pg_temp.state_of('update public.receipt_print_log set printed_at = now()') = '42501'
    and pg_temp.state_of('delete from public.receipt_print_log') = '42501'
    and pg_temp.state_of('truncate public.receipt_print_log') = '42501');
  perform pg_temp.ok('RLS: office of the school reads its prints; a teacher and another school none; no direct writes',
    pg_temp.as_user(t_acct, 'select count(*)::text from public.receipt_print_log') = '4'
    and pg_temp.as_user(t_teacher, 'select count(*)::text from public.receipt_print_log') = '0'
    and pg_temp.as_user(t_other, 'select count(*)::text from public.receipt_print_log') = '0'
    and pg_temp.as_user(t_owner, format('insert into public.receipt_print_log (school_id, receipt_kind, receipt_id) values (%L, ''student'', %L) returning id::text', v_school, v_pay)) = 'ERROR:42501');

  -- =========================================================================
  -- A3c. Pick-up person
  -- =========================================================================
  perform pg_temp.ok('a pick-up person who is not a saved guardian: UNSAVED_PICKUP, nothing saved',
    pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Fake trip'', ''Hari Uncle'', ''9800000099'')', t_warden, v_h, v_a, v_today, v_today + 1)) = 'P0001:UNSAVED_PICKUP'
    and not exists (select 1 from public.outpasses where student_id = v_a));
  v_o1 := public.outpass_request(t_warden, v_h, v_a, v_today, v_today + 1, 'Fake trip', 'Hari Uncle', '9800000099', null, true);
  v_j := pg_temp.as_user(t_warden, format('select public.outpass_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('confirmed: marked "not a saved guardian" in the list, the slip and the audit',
    (select pickup_unregistered and pickup_guardian_id is null from public.outpasses where id = v_o1)
    and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'id')::uuid = v_o1 and (r ->> 'pickup_unregistered')::boolean)
    and (pg_temp.as_user(t_warden, format('select public.outpass_get(%L)::text', v_o1))::jsonb ->> 'pickup_unregistered')::boolean
    and (select after ->> 'pickup_saved_guardian' = 'false' from public.audit_logs where table_name = 'outpasses' and record_id = v_o1::text and action = 'request'));
  perform public.outpass_step(t_warden, v_o1, 'cancel', 'Fake test done');
  v_o1 := public.outpass_request(t_warden, v_h, v_a, v_today, v_today + 1, 'Fake trip', null, '+977 984-1000001');
  perform pg_temp.ok('the saved guardian''s phone (any format) needs no confirm and is linked',
    (select not pickup_unregistered and pickup_guardian_id is not null from public.outpasses where id = v_o1));
  perform public.outpass_step(t_warden, v_o1, 'cancel', 'Fake test done');
  v_o3 := public.outpass_request(t_warden, v_h, v_a, v_today, v_today + 2, 'Fake home visit', 'ram father', null);
  perform pg_temp.ok('the saved guardian''s name needs no confirm; no pick-up person = no check',
    (select not pickup_unregistered from public.outpasses where id = v_o3)
    and pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Fake dentist'')', t_warden, v_h, v_e, v_today, v_today)) = 'ok');
  perform public.outpass_step(t_manager, v_o3, 'approve');
  perform public.outpass_step(t_warden, v_o3, 'out');

  -- =========================================================================
  -- A3a. Approved but not used by the return date = expired
  -- =========================================================================
  v_oc := public.outpass_request(t_warden, v_h, v_c, v_today, v_today + 1, 'Fake market trip');
  perform public.outpass_step(t_owner, v_oc, 'approve');
  -- Test only: move the trip into the past (approved, never Out, the return date was yesterday).
  update public.outpasses set out_date = v_today - 3, return_date = v_today - 1 where id = v_oc;
  v_j := pg_temp.as_user(t_owner, format('select public.outpass_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('the list shows it as expired (not used) on the day after the return date, not as approved',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'id')::uuid = v_oc and r ->> 'status' = 'expired' and (r ->> 'expired')::boolean)
    and (v_j -> 'totals' ->> 'expired')::int = 1 and (v_j -> 'totals' ->> 'approved')::int = 0, v_j::text);
  perform pg_temp.ok('the expired filter finds it; the approved filter does not',
    (pg_temp.as_user(t_owner, format('select public.outpass_list(%L, %L, ''{"status":"expired"}'')::text', v_today, v_today))::jsonb ->> 'total')::int = 1
    and (pg_temp.as_user(t_owner, format('select public.outpass_list(%L, %L, ''{"status":"approved"}'')::text', v_today, v_today))::jsonb ->> 'total')::int = 0);
  perform pg_temp.ok('an expired outpass cannot be marked Out',
    pg_temp.state_of(format('select public.outpass_step(%L, %L, ''out'')', t_warden, v_oc)) = 'P0001:STEP_NOT_ALLOWED');
  perform pg_temp.ok('the list sweep: the Accountant and a plain Teacher are refused',
    pg_temp.state_of(format('select public.outpass_expire_unused(%L)', t_acct)) = '42501'
    and pg_temp.state_of(format('select public.outpass_expire_unused(%L)', t_teacher)) = '42501');
  v_n := public.outpass_expire_unused(t_warden);
  perform pg_temp.ok('the warden''s list sweep expires it once, audited with no user',
    v_n = 1 and public.outpass_expire_unused(t_warden) = 0
    and (select status = 'expired' and expired_at is not null from public.outpasses where id = v_oc)
    and exists (select 1 from public.audit_logs where table_name = 'outpasses' and record_id = v_oc::text and action = 'expire'
                and user_id is null and before ->> 'status' = 'approved' and after ->> 'status' = 'expired'));
  perform pg_temp.ok('the other school''s sweep touches nothing here', public.outpass_expire_unused(t_other) = 0);
  perform pg_temp.ok('a new outpass for the same student is not blocked',
    pg_temp.state_of(format('select public.outpass_request(%L, %L, %L, %L, %L, ''Fake second trip'')', t_warden, v_h, v_c, v_today, v_today + 1)) = 'ok');
  v_ob := public.outpass_request(t_warden, v_h, v_b, v_today, v_today + 1, 'Fake bank visit');
  perform public.outpass_step(t_owner, v_ob, 'approve');
  update public.outpasses set out_date = v_today - 4, return_date = v_today - 2 where id = v_ob;
  v_ob2 := public.outpass_request(t_warden, v_h, v_b, v_today, v_today + 3, 'Fake family function');
  perform pg_temp.ok('requesting again expires the unused one first (no OPEN_OUTPASS), audited',
    (select status = 'expired' from public.outpasses where id = v_ob)
    and (select status = 'requested' from public.outpasses where id = v_ob2)
    and exists (select 1 from public.audit_logs where table_name = 'outpasses' and record_id = v_ob::text and action = 'expire'));

  -- =========================================================================
  -- A3b. The student leaves the hostel
  -- =========================================================================
  v_od := public.outpass_request(t_warden, v_h, v_d, v_today, v_today + 2, 'Fake hospital check-up');
  perform public.outpass_step(t_owner, v_od, 'approve');
  -- Bikash moves to the free bed (same hostel): his requested outpass stays.
  perform public.hostel_allocate(t_owner, v_b, v_bed[7], v_today, v_bs.bs_year::smallint, v_bs.month);
  perform pg_temp.ok('a move to another bed changes no outpass', (select status = 'requested' from public.outpasses where id = v_ob2));
  perform public.hostel_vacate(t_owner, v_a, v_today);
  perform pg_temp.ok('vacated while Out: Returned "Student left the hostel", not late, audited',
    (select status = 'returned' and return_note = 'Student left the hostel' and not late and returned_on = v_today and returned_by = t_owner
     from public.outpasses where id = v_o3)
    and exists (select 1 from public.audit_logs where table_name = 'outpasses' and record_id = v_o3::text and action = 'returned'
                and after ->> 'note' = 'Student left the hostel'));
  perform public.student_deactivate(t_manager, v_d, 'left', v_today, 'Fake: moved city');
  perform pg_temp.ok('left the school (stay ended by the database): the approved outpass is Cancelled, audited',
    (select status = 'cancelled' and decision_note = 'Student left the hostel' from public.outpasses where id = v_od)
    and exists (select 1 from public.audit_logs where table_name = 'outpasses' and record_id = v_od::text and action = 'cancel'
                and before ->> 'status' = 'approved'));
  v_j := pg_temp.as_user(t_owner, format('select public.outpass_list(%L, %L)::text', v_today, v_today))::jsonb;
  perform pg_temp.ok('the list shows the note on the returned one',
    exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'id')::uuid = v_o3 and r ->> 'return_note' = 'Student left the hostel'), v_j::text);

  -- =========================================================================
  -- A4. Health room: rest until
  -- =========================================================================
  perform pg_temp.ok('rest until: at most 14 days, not before the visit day, only with the outcome rest',
    pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, %L)', t_nurse, v_e,
      jsonb_build_object('complaint', 'Fake flu', 'outcome', 'rest', 'rest_until', v_today + 15))) = '22023'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, %L)', t_nurse, v_e,
      jsonb_build_object('complaint', 'Fake flu', 'outcome', 'rest', 'rest_until', v_today - 1))) = '22023'
    and pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, %L)', t_nurse, v_e,
      jsonb_build_object('complaint', 'Fake flu', 'outcome', 'back_to_class', 'rest_until', v_today + 2))) = '22023');
  v_hv := public.health_visit_save(t_nurse, null, v_e, jsonb_build_object('complaint', 'Fake flu', 'outcome', 'rest', 'rest_until', v_today + 3), null, r4);
  perform pg_temp.ok('night roll call: Sick pre-fill from the visit day to rest until, not the day after',
    pg_temp.rest_on(t_warden, v_h, v_e, v_today) and pg_temp.rest_on(t_warden, v_h, v_e, v_today + 1)
    and pg_temp.rest_on(t_warden, v_h, v_e, v_today + 3) and not pg_temp.rest_on(t_warden, v_h, v_e, v_today + 4)
    and not pg_temp.rest_on(t_warden, v_h, v_e, v_today - 1));
  perform pg_temp.ok('14 days is allowed', pg_temp.state_of(format('select public.health_visit_save(%L, null, %L, %L)', t_owner, v_c,
      jsonb_build_object('complaint', 'Fake sprain', 'outcome', 'rest', 'rest_until', v_today + 14))) = 'ok');
  perform pg_temp.ok('the warden''s sheet for a rest night holds no medical text',
    pg_temp.as_user(t_warden, format('select public.night_roll_sheet(%L, %L)::text', v_h, v_today + 2)) !~* '(flu|sprain|cold|rest_until)');
  perform pg_temp.ok('the list and the student page show rest until (health staff only)',
    exists (select 1 from jsonb_array_elements(pg_temp.as_user(t_nurse, format('select public.health_visit_list(%L, %L)::text', v_today, v_today))::jsonb -> 'rows') r
            where (r ->> 'id')::uuid = v_hv and (r ->> 'rest_until')::date = v_today + 3)
    and exists (select 1 from jsonb_array_elements(pg_temp.as_user(t_nurse, format('select public.student_health(%L)::text', v_e))::jsonb -> 'visits') r
            where (r ->> 'id')::uuid = v_hv and (r ->> 'rest_until')::date = v_today + 3));
  perform public.health_visit_save(t_nurse, v_hv, null, '{"outcome":"back_to_class"}');
  perform pg_temp.ok('changing the outcome away from rest clears rest until and the pre-fill',
    (select rest_until is null from public.health_visits where id = v_hv) and not pg_temp.rest_on(t_warden, v_h, v_e, v_today + 2));
  perform public.health_visit_save(t_nurse, v_hv, null, jsonb_build_object('outcome', 'rest', 'rest_until', v_today + 2));
  perform pg_temp.ok('an edit can set it again', pg_temp.rest_on(t_warden, v_h, v_e, v_today + 2));
  perform public.health_visit_void(t_nurse, v_hv, 'Fake wrong student');
  perform pg_temp.ok('void: the pre-fill goes on every night', not pg_temp.rest_on(t_warden, v_h, v_e, v_today) and not pg_temp.rest_on(t_warden, v_h, v_e, v_today + 2));
  perform pg_temp.ok('no audit row holds the health text',
    not exists (select 1 from public.audit_logs where school_id = v_school and table_name = 'health_visits'
      and (coalesce(after::text, '') || coalesce(before::text, '')) ~* '(flu|sprain|cold)'));

  -- =========================================================================
  -- Grants (D-072) and the new table
  -- =========================================================================
  perform pg_temp.ok('grants: writes service role only; helpers closed; reads authenticated',
    has_function_privilege('service_role', 'public.receipt_print_mark(uuid, text, uuid, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.receipt_print_mark(uuid, text, uuid, text)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.receipt_print_mark(uuid, text, uuid, text)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.outpass_expire_unused(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.outpass_expire_unused(uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.outpass_expire_core(uuid, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.saved_guardian_of(uuid, text, text)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.health_rest_until_check(text, date, date)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.outpasses_close_on_hostel_end()', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.laundry_add(uuid, uuid, uuid, date, integer, text, text, uuid)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.guardian_visit_add(uuid, uuid, uuid, text, text, text, text, timestamptz, boolean, text, uuid)', 'EXECUTE')
    and has_function_privilege('service_role', 'public.health_visit_save(uuid, uuid, uuid, jsonb, text, uuid)', 'EXECUTE')
    and not has_function_privilege('authenticated', 'public.outpass_request(uuid, uuid, uuid, date, date, text, text, text, text, boolean)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.outpass_list(date, date, jsonb, integer, integer)', 'EXECUTE')
    and has_function_privilege('authenticated', 'public.night_roll_calls(date, boolean)', 'EXECUTE')
    and not has_function_privilege('anon', 'public.night_roll_calls(date, boolean)', 'EXECUTE'));
  perform pg_temp.ok('the old signatures are gone (no second callable version)',
    not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace
                and p.proname in ('laundry_add', 'guardian_visit_add', 'health_visit_save', 'outpass_request')
                group by p.proname having count(*) > 1));
  perform pg_temp.ok('receipt_print_log: RLS on, school_id, select-only for authenticated, nothing for anon',
    (select c.relrowsecurity from pg_class c where c.relname = 'receipt_print_log' and c.relnamespace = 'public'::regnamespace)
    and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'receipt_print_log' and column_name = 'school_id')
    and not exists (select 1 from information_schema.role_table_grants where table_name = 'receipt_print_log'
         and ((grantee = 'authenticated' and privilege_type <> 'SELECT') or grantee = 'anon'))
    and not exists (select 1 from information_schema.role_table_grants where table_name = 'receipt_print_log'
         and grantee = 'service_role' and privilege_type in ('UPDATE', 'DELETE', 'TRUNCATE')));
end;
$$;

select count(*) as checks_passed from t_results;
rollback;
