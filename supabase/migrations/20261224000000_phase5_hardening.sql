-- T5.4 Phase 5 hardening (D-131).
-- 1. Offline attendance pack carries the confirmed student holidays of the next 14 days.
-- 2. Portal OTP: the app says whether the MOCK provider may serve logins (false in
--    production); with mock in production the portal is "not available".

create or replace function public.my_offline_pack()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_school uuid := public.auth_school_id();
  v_today date := public.kathmandu_today();
begin
  if v_user is null or v_school is null then
    raise exception 'sign in first' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'user_id', v_user,
    'today', v_today,
    'generated_at', now(),
    -- T5.4: confirmed student holidays from today for 14 days, so the device shows
    -- "Holiday: <title>" offline instead of queuing a mark the server will refuse.
    'holidays', coalesce((
      select jsonb_agg(jsonb_build_object('start_date', e.start_date, 'end_date', e.end_date, 'title', e.title)
        order by e.start_date, e.title)
      from public.calendar_events e
      where e.school_id = v_school and e.is_holiday and not e.is_draft and e.archived_at is null
        and e.deleted_at is null and e.applies_to in ('both', 'students')
        and e.end_date >= v_today and e.start_date <= v_today + 14), '[]'::jsonb),
    'types', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', t.id, 'code', t.code, 'name', t.name, 'short_code', t.short_code,
          'is_leave', t.is_leave, 'display_order', t.display_order)
        order by t.display_order, t.code)
      from public.attendance_types t
      where t.school_id = v_school and t.is_active and t.applies_to in ('student', 'both')), '[]'::jsonb),
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
          'section_id', x.section_id, 'class_id', x.class_id, 'class_name', x.class_name,
          'section_name', x.section_name, 'students', x.students)
        order by x.display_order, lower(x.class_name), lower(x.section_name))
      from (
        select s.id as section_id, c.id as class_id, c.name as class_name, s.name as section_name,
               c.display_order,
               coalesce((
                 select jsonb_agg(jsonb_build_object('id', st.id, 'roll_no', st.roll_no, 'full_name', st.full_name)
                   order by st.roll_no nulls last, lower(st.full_name), st.id)
                 from (select st.id, st.roll_no, st.full_name from public.students st
                       where st.school_id = v_school and st.section_id = s.id and st.deleted_at is null
                         and st.status = 'active' and st.joined_on <= v_today
                       order by st.roll_no nulls last, lower(st.full_name), st.id
                       limit 300) st), '[]'::jsonb) as students
        from public.sections s
        join public.classes c on c.id = s.class_id
        where s.school_id = v_school and s.archived_at is null and c.archived_at is null
          and public.actor_class_teacher_on(v_user, s.id, v_today)
        order by c.display_order, lower(c.name), lower(s.name)
        limit 20
      ) x), '[]'::jsonb),
    'marks', coalesce((
      select jsonb_agg(jsonb_build_object(
          'exam_subject_id', y.id, 'exam_id', y.exam_id, 'exam_name', y.exam_name,
          'class_name', y.class_name, 'subject_name', y.subject_name, 'components', y.components,
          'marks_snapshot', true, 'sections', y.sections) order by y.start_date desc, lower(y.class_name), lower(y.subject_name))
      from (
        select es.id, e.id as exam_id, e.name as exam_name, e.start_date, c.name as class_name,
               sb.name as subject_name,
               coalesce((select jsonb_agg(jsonb_build_object('component', k.component, 'full_marks', k.full_marks)
                           order by array_position(public.marks_components(), k.component))
                         from public.exam_subject_components k where k.exam_subject_id = es.id), '[]'::jsonb)
                 as components,
               coalesce((
                 select jsonb_agg(jsonb_build_object('section_id', g.section_id, 'section_name', g.section_name,
                          'status', public.marks_sheet_status(es.id, g.section_id), 'students', g.students)
                          order by lower(coalesce(g.section_name, '')))
                 from (
                   select sec.id as section_id, sec.name as section_name,
                          coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'roll_no', q.roll_no,
                                      'full_name', q.full_name,
                                      'marks', coalesce((select jsonb_object_agg(m.component,
                                                  jsonb_build_object('marks', m.marks, 'absent', m.absent))
                                                from public.marks m
                                                where m.exam_subject_id = es.id and m.student_id = q.id), '{}'::jsonb))
                                      order by q.roll_no nulls last, lower(q.full_name), q.id)
                                    from (select st.id, r.roll_no, st.full_name from public.students st
                                          left join public.student_rolls r on r.student_id = st.id
                                            and r.academic_year_id = e.academic_year_id
                                          where st.school_id = v_school and st.class_id = c.id
                                            and st.section_id is not distinct from sec.id
                                            and st.status = 'active' and st.deleted_at is null
                                          order by r.roll_no nulls last, lower(st.full_name), st.id
                                          limit 300) q), '[]'::jsonb) as students
                   from (select x.id, x.name from public.sections x
                         where x.class_id = c.id and x.archived_at is null
                         union all
                         select null::uuid, null::text
                         where not exists (select 1 from public.sections x
                                           where x.class_id = c.id and x.archived_at is null)) sec
                 ) g), '[]'::jsonb) as sections
        from public.exam_subjects es
        join public.exams e on e.id = es.exam_id and e.status = 'open'
        join public.classes c on c.id = e.class_id
        join public.class_subjects cs on cs.id = es.class_subject_id
        join public.subjects sb on sb.id = cs.subject_id
        where es.school_id = v_school and public.user_teaches_exam_subject(v_user, es.id)
        order by e.start_date desc
        limit 30
      ) y), '[]'::jsonb));
end;
$$;

drop function public.portal_otp_request(text, text, text, text, text);
drop function public.portal_otp_verify(text, text, text, text, text);
drop function public.portal_school_by_code(text);

create or replace function public.portal_school_by_code(p_code text, p_allow_mock boolean)
returns public.portal_settings
language sql
stable
security definer
set search_path = ''
as $$
  select p.* from public.portal_settings p
  where p.school_code = lower(btrim(coalesce(p_code, ''))) and p.enabled
    and public.sms_enabled_for(p.school_id)
    -- T5.4: the app passes false in production, so the MOCK provider never serves real logins.
    and (p_allow_mock or not exists (select 1 from public.sms_settings s
                                     where s.school_id = p.school_id and s.provider = 'mock'));
$$;

create or replace function public.portal_otp_request(
  p_school_code text, p_phone text, p_ip text, p_code_hash text, p_sms_body text, p_allow_mock boolean
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg public.portal_settings := public.portal_school_by_code(p_school_code, p_allow_mock);
  v_phone text := public.sms_normalize_phone(p_phone);
  v_ip text := left(coalesce(nullif(btrim(p_ip), ''), 'unknown'), 100);
  v_otp uuid;
  v_msg uuid;
begin
  if v_cfg.school_id is null then
    return 'unavailable';
  end if;
  if p_code_hash is null or p_code_hash !~ '^[0-9a-f]{64}$' or p_sms_body is null or length(p_sms_body) > 300 then
    raise exception 'bad request' using errcode = '22023';
  end if;
  if public.portal_locked(v_cfg.school_id, v_phone, v_ip)
     or (select count(*) from public.portal_login_attempts a where a.school_id = v_cfg.school_id
         and a.phone = coalesce(v_phone, left(p_phone, 20)) and a.kind = 'request' and a.at > now() - interval '15 minutes') >= 3
     or (select count(*) from public.portal_login_attempts a where a.ip = v_ip and a.kind = 'request'
         and a.at > now() - interval '15 minutes') >= 10 then
    return 'rate_limited';
  end if;
  insert into public.portal_login_attempts (school_id, phone, ip, kind)
  values (v_cfg.school_id, coalesce(v_phone, left(p_phone, 20)), v_ip, 'request');
  if v_phone is null or not exists (select 1 from public.portal_children(v_cfg.school_id, v_phone)) then
    return 'sent';
  end if;
  update public.portal_otps o set dead_at = now()
  where o.school_id = v_cfg.school_id and o.phone = v_phone and o.used_at is null and o.dead_at is null;
  insert into public.portal_otps (school_id, phone, code_hash, expires_at, ip)
  values (v_cfg.school_id, v_phone, p_code_hash, now() + interval '5 minutes', v_ip)
  returning id into v_otp;
  begin
    perform public.sms_assert_capacity(v_cfg.school_id, 1);
    v_msg := public.sms_enqueue_core(v_cfg.school_id, null, v_phone, p_sms_body, 'otp', 'otp:' || v_otp, null);
    update public.portal_otps o set outbound_message_id = v_msg where o.id = v_otp;
  exception when others then
    -- Same answer either way (a full daily cap must not tell whether the number exists).
    update public.portal_otps o set dead_at = now() where o.id = v_otp;
  end;
  return 'sent';
end;
$$;

create or replace function public.portal_otp_verify(
  p_school_code text, p_phone text, p_code_hash text, p_token_hash text, p_ip text, p_allow_mock boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg public.portal_settings := public.portal_school_by_code(p_school_code, p_allow_mock);
  v_phone text := public.sms_normalize_phone(p_phone);
  v_ip text := left(coalesce(nullif(btrim(p_ip), ''), 'unknown'), 100);
  v_otp public.portal_otps;
  v_session public.portal_sessions;
  v_children integer;
  v_fails integer;
begin
  if v_cfg.school_id is null then
    return jsonb_build_object('status', 'unavailable');
  end if;
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'bad request' using errcode = '22023';
  end if;
  if public.portal_locked(v_cfg.school_id, coalesce(v_phone, left(p_phone, 20)), v_ip) then
    return jsonb_build_object('status', 'rate_limited');
  end if;
  select * into v_otp from public.portal_otps o
  where o.school_id = v_cfg.school_id and o.phone = v_phone and o.used_at is null and o.dead_at is null
    and o.expires_at > now()
  order by o.created_at desc limit 1 for update;

  if v_otp.id is null or v_otp.attempts >= 5 or p_code_hash is distinct from v_otp.code_hash then
    if v_otp.id is not null then
      update public.portal_otps o set attempts = least(o.attempts + 1, 5),
        dead_at = case when o.attempts + 1 >= 5 then now() else o.dead_at end
      where o.id = v_otp.id;
    end if;
    insert into public.portal_login_attempts (school_id, phone, ip, kind)
    values (v_cfg.school_id, coalesce(v_phone, left(p_phone, 20)), v_ip, 'verify_fail');
    v_fails := (select count(*) from public.portal_login_attempts a where a.school_id = v_cfg.school_id
                and a.phone = coalesce(v_phone, left(p_phone, 20)) and a.kind = 'verify_fail'
                and a.at > now() - interval '60 minutes');
    if v_fails = 10 then
      insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
      values (v_cfg.school_id, null, 'portal_login', 'portal_sessions', null, null,
              jsonb_build_object('result', 'locked', 'failures', v_fails), v_ip);
    end if;
    return jsonb_build_object('status', 'invalid');
  end if;

  v_children := (select count(*) from public.portal_children(v_cfg.school_id, v_phone));
  update public.portal_otps o set used_at = now() where o.id = v_otp.id;
  if v_children = 0 then
    return jsonb_build_object('status', 'invalid');
  end if;
  insert into public.portal_sessions (school_id, phone, token_hash, expires_at, ip)
  values (v_cfg.school_id, v_phone, p_token_hash, now() + make_interval(mins => v_cfg.session_minutes), v_ip)
  returning * into v_session;
  insert into public.portal_login_attempts (school_id, phone, ip, kind)
  values (v_cfg.school_id, v_phone, v_ip, 'verify_ok');
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_cfg.school_id, null, 'portal_login', 'portal_sessions', v_session.id::text, null,
          jsonb_build_object('result', 'success', 'children', v_children,
            'failures_before', (select count(*) from public.portal_login_attempts a
              where a.school_id = v_cfg.school_id and a.phone = v_phone and a.kind = 'verify_fail'
                and a.at > now() - interval '60 minutes')), v_ip);
  return jsonb_build_object('status', 'ok', 'expires_at', v_session.expires_at,
                            'max_age_seconds', v_cfg.session_minutes * 60);
end;
$$;

revoke execute on function public.portal_school_by_code(text, boolean) from public, anon, authenticated;
revoke execute on function public.portal_otp_request(text, text, text, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.portal_otp_verify(text, text, text, text, text, boolean) from public, anon, authenticated;
grant execute on function public.portal_otp_request(text, text, text, text, text, boolean) to service_role;
grant execute on function public.portal_otp_verify(text, text, text, text, text, boolean) to service_role;
