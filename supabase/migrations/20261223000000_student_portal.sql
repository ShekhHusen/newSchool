-- T5.3 Student / guardian OTP portal (read-only) (PRD FR-80, SECURITY §2, D-130).
-- - portal_settings: on/off per school (default off), the school's portal code (the login
--   link), which parts show (attendance, dues, results), session minutes.
-- - portal_otps: 6-digit codes, stored ONLY as an HMAC made by the app with a server secret;
--   5 minutes, single use, at most 5 tries. Sent only through the SMS queue (purpose otp).
-- - portal_sessions: the portal's own sessions (own cookie; only a hash of the token is
--   stored), short lifetime, logout, revoke-all by the Owner. A portal user has no auth
--   user, no staff role and no staff grant.
-- - portal_login_attempts: rate limits per phone and per IP, lock after repeated failures.
-- - sms_mock_outbox: what the MOCK provider "sent" (development only; the app writes it
--   only outside production).
-- Portal reads are service-role functions that take the session token hash and filter to
-- the children linked to that number inside; every portal table is closed to app roles.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.portal_settings (
  school_id uuid primary key references public.schools (id),
  enabled boolean not null default false,
  school_code text not null unique check (school_code ~ '^[a-z0-9][a-z0-9-]{3,30}$'),
  show_attendance boolean not null default true,
  show_dues boolean not null default true,
  show_results boolean not null default true,
  session_minutes integer not null default 30 check (session_minutes between 10 and 120),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id)
);
create index portal_settings_updated_by_idx on public.portal_settings (updated_by);

create table public.portal_otps (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  phone text not null check (phone ~ '^9[678][0-9]{8}$'),
  code_hash text not null check (code_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  attempts integer not null default 0 check (attempts between 0 and 5),
  used_at timestamptz,
  dead_at timestamptz,
  ip text check (ip is null or length(ip) <= 100),
  outbound_message_id uuid references public.outbound_messages (id)
);
create index portal_otps_phone_idx on public.portal_otps (school_id, phone, created_at desc);
create index portal_otps_outbound_idx on public.portal_otps (outbound_message_id);

create table public.portal_sessions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  phone text not null check (phone ~ '^9[678][0-9]{8}$'),
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_seen_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoked_by uuid references auth.users (id),
  ip text check (ip is null or length(ip) <= 100)
);
create index portal_sessions_school_idx on public.portal_sessions (school_id, expires_at);
create index portal_sessions_revoked_by_idx on public.portal_sessions (revoked_by);

create table public.portal_login_attempts (
  id bigint generated always as identity primary key,
  school_id uuid references public.schools (id),
  phone text check (phone is null or length(phone) <= 20),
  ip text not null check (length(ip) <= 100),
  kind text not null check (kind in ('request', 'verify_ok', 'verify_fail')),
  at timestamptz not null default now()
);
create index portal_login_attempts_phone_idx on public.portal_login_attempts (school_id, phone, kind, at desc);
create index portal_login_attempts_ip_idx on public.portal_login_attempts (ip, kind, at desc);
create index portal_login_attempts_school_idx on public.portal_login_attempts (school_id, at desc);

create table public.sms_mock_outbox (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools (id),
  recipient text not null,
  body text not null,
  created_at timestamptz not null default now()
);
create index sms_mock_outbox_school_idx on public.sms_mock_outbox (school_id, created_at desc, id);

alter table public.portal_settings enable row level security;
alter table public.portal_otps enable row level security;
alter table public.portal_sessions enable row level security;
alter table public.portal_login_attempts enable row level security;
alter table public.sms_mock_outbox enable row level security;
revoke all on public.portal_settings, public.portal_otps, public.portal_sessions, public.portal_login_attempts,
  public.sms_mock_outbox from public, anon, authenticated;
revoke all on sequence public.portal_login_attempts_id_seq, public.sms_mock_outbox_id_seq from public, anon, authenticated;
grant select, insert, update on public.portal_settings, public.portal_otps, public.portal_sessions to service_role;
grant select, insert on public.portal_login_attempts, public.sms_mock_outbox to service_role;
grant delete on public.sms_mock_outbox to service_role;

-- ---------------------------------------------------------------------------
-- OTP text leaves the queue once it is sent, failed or expired (T5.2 trigger widened:
-- only an OTP's text may change, and only to the fixed mask).
-- ---------------------------------------------------------------------------
create or replace function public.sms_otp_mask()
returns text
language sql
immutable
set search_path = ''
as $$
  select 'SchoolFlow portal code: ****** (removed after sending)';
$$;

create or replace function public.outbound_messages_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'messages cannot be deleted' using errcode = '42501';
  end if;
  if new.recipient <> old.recipient or new.purpose <> old.purpose
     or new.school_id <> old.school_id or new.idempotency_key <> old.idempotency_key
     or (new.body <> old.body and not (old.purpose = 'otp' and new.body = public.sms_otp_mask())) then
    raise exception 'a queued message cannot be changed' using errcode = '42501';
  end if;
  if new.status <> old.status
     and public.sms_status_rank(new.status) <= public.sms_status_rank(old.status) then
    raise exception 'message status can only move forward (% to %)', old.status, new.status
      using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.sms_worker_result(
  p_id uuid, p_ok boolean, p_provider_id text default null, p_error text default null, p_retry boolean default true
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.outbound_messages;
begin
  select * into v_row from public.outbound_messages m where m.id = p_id and m.status = 'queued' for update;
  if v_row.id is null then
    return 'ignored';
  end if;
  if p_ok then
    update public.outbound_messages m set status = 'sent', sent_at = now(), locked_until = null, error_text = null,
      provider_message_id = left(p_provider_id, 200),
      body = case when m.purpose = 'otp' then public.sms_otp_mask() else m.body end
    where m.id = p_id;
    return 'sent';
  end if;
  if p_retry and v_row.attempts < v_row.max_attempts
     and not (v_row.purpose = 'otp' and v_row.created_at < now() - interval '5 minutes') then
    update public.outbound_messages m set locked_until = null, error_text = left(p_error, 500),
      next_attempt_at = now() + least(interval '30 seconds' * power(2, greatest(v_row.attempts - 1, 0)), interval '30 minutes')
    where m.id = p_id;
    return 'retry';
  end if;
  update public.outbound_messages m set status = 'failed', failed_at = now(), locked_until = null,
    error_text = left(coalesce(p_error, 'failed'), 500),
    body = case when m.purpose = 'otp' then public.sms_otp_mask() else m.body end
  where m.id = p_id;
  return 'failed';
end;
$$;

-- Queued OTPs older than 5 minutes are useless: failed, text removed. Run by the worker.
create or replace function public.sms_otp_expire()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer;
begin
  update public.outbound_messages m set status = 'failed', failed_at = now(), locked_until = null,
    error_text = 'The code expired before it was sent.', body = public.sms_otp_mask()
  where m.purpose = 'otp' and m.status = 'queued' and m.created_at < now() - interval '5 minutes';
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- Mock outbox (development): written by the worker for the mock provider only.
create or replace function public.sms_mock_outbox_add(p_school uuid, p_to text, p_body text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.sms_mock_outbox (school_id, recipient, body) values (p_school, p_to, left(p_body, 1000));
  delete from public.sms_mock_outbox o where o.school_id = p_school and o.created_at < now() - interval '1 day';
$$;

-- Owner reads the mock outbox (the dev page is 404 in production).
create or replace function public.sms_mock_outbox_list(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.has_role('owner') then
    raise exception 'only the Owner can open the mock outbox' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc, x.id desc)
    from (select o.id, o.recipient, o.body, o.created_at from public.sms_mock_outbox o
          where o.school_id = v_school order by o.created_at desc, o.id desc
          limit least(greatest(coalesce(p_limit, 50), 1), 100)) x), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- Who is behind a number: active students with a (not deleted) guardian whose phone or
-- alternate phone is that mobile. Siblings share it.
-- ---------------------------------------------------------------------------
create or replace function public.portal_children(p_school uuid, p_phone text)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct s.id
  from public.students s
  join public.student_guardians g on g.student_id = s.id and g.deleted_at is null
  where s.school_id = p_school and s.status = 'active' and s.deleted_at is null
    and p_phone is not null
    and (public.sms_normalize_phone(g.phone) = p_phone or public.sms_normalize_phone(g.alt_phone) = p_phone);
$$;

create or replace function public.portal_school_by_code(p_code text)
returns public.portal_settings
language sql
stable
security definer
set search_path = ''
as $$
  select p.* from public.portal_settings p
  where p.school_code = lower(btrim(coalesce(p_code, ''))) and p.enabled
    and public.sms_enabled_for(p.school_id);
$$;

-- Lock: 10 wrong codes for a number in an hour locks it for 30 minutes after the last one;
-- 30 wrong codes from one IP in an hour lock that IP the same way.
create or replace function public.portal_locked(p_school uuid, p_phone text, p_ip text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select count(*) from public.portal_login_attempts a
          where a.school_id = p_school and a.phone = p_phone and a.kind = 'verify_fail'
            and a.at > now() - interval '60 minutes') >= 10
      or (select count(*) from public.portal_login_attempts a
          where a.ip = p_ip and a.kind = 'verify_fail' and a.at > now() - interval '60 minutes') >= 30;
$$;

-- ---------------------------------------------------------------------------
-- OTP request (route: public, rate limited). One answer for every number: 'sent'.
-- 'unavailable' when the portal or SMS is off (no code is made); 'rate_limited' by phone
-- (3 in 15 minutes), by IP (10 in 15 minutes) or while locked.
-- ---------------------------------------------------------------------------
create or replace function public.portal_otp_request(
  p_school_code text, p_phone text, p_ip text, p_code_hash text, p_sms_body text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg public.portal_settings := public.portal_school_by_code(p_school_code);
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

-- ---------------------------------------------------------------------------
-- OTP verify: one answer 'invalid' for a wrong code, an expired or used code and an
-- unknown number. At most 5 tries per code. 'ok' makes the portal session.
-- ---------------------------------------------------------------------------
create or replace function public.portal_otp_verify(
  p_school_code text, p_phone text, p_code_hash text, p_token_hash text, p_ip text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg public.portal_settings := public.portal_school_by_code(p_school_code);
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

-- ---------------------------------------------------------------------------
-- The session behind a token hash (internal). Refused (28000) when unknown, expired,
-- revoked, or the portal was switched off.
-- ---------------------------------------------------------------------------
create or replace function public.portal_session_of(p_token_hash text)
returns public.portal_sessions
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions;
begin
  select s.* into v from public.portal_sessions s
  join public.portal_settings p on p.school_id = s.school_id and p.enabled
  where s.token_hash = p_token_hash and s.revoked_at is null and s.expires_at > now();
  if v.id is null then
    raise exception 'PORTAL_SESSION: your portal session has ended; sign in again' using errcode = '28000';
  end if;
  update public.portal_sessions s set last_seen_at = now() where s.id = v.id;
  return v;
end;
$$;

-- One child of this session, or not found (P0002) — the IDOR guard of every portal read.
create or replace function public.portal_child_of(p_session public.portal_sessions, p_student uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_student is null or not exists (select 1 from public.portal_children(p_session.school_id, p_session.phone) c
                                      where c = p_student) then
    raise exception 'this student was not found' using errcode = 'P0002';
  end if;
  return p_student;
end;
$$;

create or replace function public.portal_section_on(p_school uuid, p_section text)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.portal_settings;
begin
  select * into v from public.portal_settings p where p.school_id = p_school;
  if not coalesce((case p_section when 'attendance' then v.show_attendance when 'dues' then v.show_dues
                                  when 'results' then v.show_results else false end), false) then
    raise exception 'PORTAL_SECTION_OFF: the school does not show this part in the portal' using errcode = 'P0001';
  end if;
end;
$$;

create or replace function public.portal_logout(p_token_hash text)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.portal_sessions s set revoked_at = now()
  where s.token_hash = p_token_hash and s.revoked_at is null;
$$;

-- Me: school, parts shown, the children (name, number, class) — never other guardians'
-- phones, remarks or health data. The phone is shown only as its last 3 digits.
create or replace function public.portal_me(p_token_hash text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
  v_cfg public.portal_settings;
begin
  select * into v_cfg from public.portal_settings p where p.school_id = v.school_id;
  return jsonb_build_object(
    'school_name', (select s.name from public.schools s where s.id = v.school_id),
    'phone_hint', '•••••••' || right(v.phone, 3),
    'expires_at', v.expires_at,
    'show', jsonb_build_object('attendance', v_cfg.show_attendance, 'dues', v_cfg.show_dues,
                               'results', v_cfg.show_results),
    'children', coalesce((select jsonb_agg(jsonb_build_object('student_id', s.id, 'full_name', s.full_name,
        'student_no', s.student_no, 'class_name', c.name, 'section_name', x.name)
        order by c.display_order, c.name, s.full_name, s.id)
      from public.students s join public.classes c on c.id = s.class_id
      left join public.sections x on x.id = s.section_id
      where s.id in (select public.portal_children(v.school_id, v.phone))), '[]'::jsonb));
end;
$$;

-- Attendance of one child for one BS month: counts per type and each marked day (no remarks).
create or replace function public.portal_attendance(p_token_hash text, p_student uuid, p_bs_year smallint, p_bs_month smallint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
  v_student uuid := public.portal_child_of(v, p_student);
  v_from date;
  v_to date;
begin
  perform public.portal_section_on(v.school_id, 'attendance');
  select b.start_date, b.end_date into v_from, v_to from public.bs_month_bounds(p_bs_year, p_bs_month) b;
  if v_from is null then
    raise exception 'this month is outside the calendar' using errcode = '22023';
  end if;
  return jsonb_build_object('from', v_from, 'to', v_to,
    'summary', coalesce((select jsonb_agg(jsonb_build_object('code', t.code, 'name', t.name, 'days', n) order by t.display_order, t.code)
      from (select a.type_id, count(*) as n from public.student_attendance a
            where a.student_id = v_student and a.school_id = v.school_id and a.date between v_from and v_to
            group by a.type_id) g join public.attendance_types t on t.id = g.type_id), '[]'::jsonb),
    'days', coalesce((select jsonb_agg(jsonb_build_object('date', a.date, 'code', coalesce(t.short_code, t.code), 'name', t.name)
        order by a.date)
      from public.student_attendance a join public.attendance_types t on t.id = a.type_id
      where a.student_id = v_student and a.school_id = v.school_id and a.date between v_from and v_to), '[]'::jsonb));
end;
$$;

-- Dues: each child's balance (the student ledger figure) and open dues; family total.
-- p_student null = every child of the number (the family view).
create or replace function public.portal_dues(p_token_hash text, p_student uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
  v_ids uuid[];
begin
  perform public.portal_section_on(v.school_id, 'dues');
  v_ids := case when p_student is null then array(select public.portal_children(v.school_id, v.phone))
                else array[public.portal_child_of(v, p_student)] end;
  return (with kids as (
      select s.id, s.full_name, s.student_no, public.student_outstanding_paisa(v.school_id, s.id) as due_paisa
      from public.students s where s.id = any (v_ids))
    select jsonb_build_object(
      'family_due_paisa', (select coalesce(sum(due_paisa), 0) from kids),
      'children', coalesce((select jsonb_agg(jsonb_build_object('student_id', k.id, 'full_name', k.full_name,
          'student_no', k.student_no, 'due_paisa', k.due_paisa,
          'open_dues', coalesce((select jsonb_agg(jsonb_build_object('label', d.label, 'bs_year', d.bs_year,
              'bs_month', d.bs_month, 'due_date', d.due_date, 'amount_paisa', d.amount_paisa,
              'concession_paisa', d.concession_paisa, 'paid_paisa', d.paid_paisa,
              'balance_paisa', d.amount_paisa - d.concession_paisa - d.paid_paisa) order by d.due_date, d.label)
            from (select * from public.dues d where d.school_id = v.school_id and d.student_id = k.id
                  and d.status in ('open', 'partial') and d.amount_paisa - d.concession_paisa - d.paid_paisa > 0
                  order by d.due_date, d.label limit 100) d), '[]'::jsonb))
        order by k.full_name, k.id) from kids k), '[]'::jsonb)));
end;
$$;

-- Receipts of one child or the family, newest first, server-paged (no remarks, no cashier).
create or replace function public.portal_receipts(
  p_token_hash text, p_student uuid default null, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
  v_ids uuid[];
begin
  perform public.portal_section_on(v.school_id, 'dues');
  v_ids := case when p_student is null then array(select public.portal_children(v.school_id, v.phone))
                else array[public.portal_child_of(v, p_student)] end;
  return (with f as (
      select p.id, p.receipt_no, p.paid_on, p.method, p.amount_paisa, p.discount_paisa, p.status::text as status,
             s.full_name, s.student_no
      from public.payments p join public.students s on s.id = p.student_id
      where p.school_id = v.school_id and p.student_id = any (v_ids))
    select jsonb_build_object('total', (select count(*) from f),
      'total_paid_paisa', (select coalesce(sum(amount_paisa), 0) from f where status = 'posted'),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.paid_on desc, y.receipt_no desc)
        from (select * from f order by paid_on desc, receipt_no desc
              offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) y),
        '[]'::jsonb)));
end;
$$;

-- Published results of one child (unpublished and draft exams never appear).
create or replace function public.portal_results(p_token_hash text, p_student uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
  v_student uuid := public.portal_child_of(v, p_student);
begin
  perform public.portal_section_on(v.school_id, 'results');
  return coalesce((select jsonb_agg(jsonb_build_object('publication_id', p.id, 'kind', p.kind,
      'exam_name', e.name, 'year_label', y.label_bs, 'class_name', c.name, 'published_at', p.published_at,
      'result', r.result, 'percentage', r.percentage,
      'grade', r.data ->> 'grade', 'cgpa', r.data ->> 'cgpa')
      order by p.published_at desc, p.id)
    from public.student_results r
    join public.result_publications p on p.id = r.publication_id and p.status = 'published'
    join public.academic_years y on y.id = p.academic_year_id
    join public.classes c on c.id = p.class_id
    left join public.exams e on e.id = p.exam_id
    where r.student_id = v_student and r.school_id = v.school_id), '[]'::jsonb);
end;
$$;

-- Events for students (audience All or Students), confirmed only, in a range, paged.
create or replace function public.portal_events(
  p_token_hash text, p_from date, p_to date, p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
begin
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then
    raise exception 'choose a range of at most 400 days' using errcode = '22023';
  end if;
  return (with f as (
      select e.id, e.title, e.start_date, e.end_date, e.is_holiday,
             public.calendar_event_kind(e.is_holiday, e.event_type) as type, e.all_day, e.start_time, e.end_time
      from public.calendar_events e
      where e.school_id = v.school_id and e.applies_to in ('both', 'students') and not e.is_draft
        and e.archived_at is null and e.deleted_at is null and e.end_date >= p_from and e.start_date <= p_to)
    select jsonb_build_object('total', (select count(*) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.start_date, y.title)
        from (select * from f order by start_date, title
              offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) y),
        '[]'::jsonb)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Marksheet data shared by the staff print and the portal (same stored snapshot).
-- The body of marksheet_print() (T5.1) without its audit row; the caller audits.
-- ---------------------------------------------------------------------------
create or replace function public.marksheet_core(
  p_school uuid,
  p_publication uuid,
  p_section uuid default null,
  p_student uuid default null,
  p_offset integer default 0,
  p_limit integer default 25
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_school uuid := p_school;
  v_pub public.result_publications;
  v_exam public.exams;
  v_year public.academic_years;
  v_cfg jsonb;
  v_from date;
  v_to date;
  v_total integer;
  v_students jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 50);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  if v_school is null then
    return null;
  end if;
  select * into v_pub from public.result_publications where id = p_publication and school_id = v_school;
  if v_pub.id is null or v_pub.status <> 'published' then
    return null;
  end if;
  select * into v_year from public.academic_years where id = v_pub.academic_year_id;
  select * into v_exam from public.exams where id = v_pub.exam_id;
  v_cfg := public.grading_config_for(v_school) -> 'settings';
  -- Attendance period (GRADING §7): year start to the exam end (yearly: the last exam end).
  v_from := v_year.start_date;
  v_to := coalesce(v_exam.end_date, (select max(e.end_date) from public.exams e
            where e.id in (select (x ->> 'exam_id')::uuid from jsonb_array_elements(v_pub.summary -> 'exams') x)));

  select count(*) into v_total from public.student_results r
  where r.publication_id = v_pub.id and (p_section is null or r.section_id = p_section)
    and (p_student is null or r.student_id = p_student);

  with page as (
    select r.*, row_number() over (order by lower(coalesce(r.data ->> 'section_name', '')),
                  r.roll_no nulls last, lower(r.data ->> 'full_name'), r.student_id) as o
    from public.student_results r
    where r.publication_id = v_pub.id and (p_section is null or r.section_id = p_section)
      and (p_student is null or r.student_id = p_student)
    order by o offset v_offset limit v_limit
  ),
  bands as (
    select * from jsonb_to_recordset(v_pub.summary -> 'bands')
      as b(min_percent numeric, max_percent numeric, grade text, remark text)
  ),
  att as (
    select p.student_id,
           case v_cfg ->> 'attendance_box'
             -- T5.1: school holidays are not working days (student_result_days()).
             when 'automatic' then public.student_result_days(v_school, p.student_id, v_from, v_to)
             when 'entered' then (
               select jsonb_build_object('working_days', e.working_days, 'present_days', e.present_days)
               from public.result_attendance_entries e
               where e.student_id = p.student_id and e.academic_year_id = v_pub.academic_year_id
                 and e.exam_id is not distinct from v_pub.exam_id)
           end as days
    from page p
  )
  select coalesce(jsonb_agg(
      (p.data - 'subjects')
      || jsonb_build_object(
           'symbol_no', case when v_pub.exam_id is not null and (v_cfg ->> 'marksheet_show_symbol')::boolean
                             then (select y.symbol_no from public.exam_symbols y
                                   where y.exam_id = v_pub.exam_id and y.student_id = p.student_id) end,
           'rank', case when (v_cfg ->> 'marksheet_show_rank')::boolean then p.rank end,
           'date_of_birth', s.date_of_birth,
           'attendance', case when a.days is null or (a.days ->> 'working_days') is null then null
                              else a.days || jsonb_build_object(
                                'absent_days', (a.days ->> 'working_days')::integer - (a.days ->> 'present_days')::integer,
                                'percentage', round((a.days ->> 'present_days')::numeric
                                  / nullif((a.days ->> 'working_days')::numeric, 0) * 100, 2)) end,
           'subjects', (
             select jsonb_agg(sj || jsonb_build_object('remark', (
                      select b.remark from bands b where b.grade = sj ->> 'grade'
                        and (sj ->> 'percentage')::numeric between b.min_percent and b.max_percent limit 1))
                      order by n)
             from jsonb_array_elements(p.data -> 'subjects') with ordinality as q(sj, n)))
      order by p.o), '[]'::jsonb)
  into v_students
  from page p
  join public.students s on s.id = p.student_id
  left join att a on a.student_id = p.student_id;

  return jsonb_build_object(
    'school', (select jsonb_build_object('name', sc.name, 'address', sc.address, 'phone', sc.phone,
                 'registration_no', sc.registration_no, 'school_code', sc.school_code,
                 'principal_name', sc.principal_name, 'principal_designation', sc.principal_designation)
               from public.schools sc where sc.id = v_school),
    'publication', jsonb_build_object('id', v_pub.id, 'kind', v_pub.kind, 'mode', v_pub.mode,
                     'published_at', v_pub.published_at, 'exams', v_pub.summary -> 'exams'),
    'exam', case when v_exam.id is not null then jsonb_build_object('name', v_exam.name, 'kind', v_exam.kind,
              'terminal_no', v_exam.terminal_no, 'start_date', v_exam.start_date, 'end_date', v_exam.end_date) end,
    'year_label', v_year.label_bs,
    'class_name', (select name from public.classes where id = v_pub.class_id),
    'settings', jsonb_build_object('result_display', v_pub.summary #>> '{settings,result_display}',
                  'attendance_box', v_cfg ->> 'attendance_box',
                  'show_rank', (v_cfg ->> 'marksheet_show_rank')::boolean,
                  'show_symbol', (v_cfg ->> 'marksheet_show_symbol')::boolean),
    'bands', v_pub.summary -> 'bands',
    'issued_on', public.kathmandu_today(),
    'total', v_total,
    'offset', v_offset,
    'limit', v_limit,
    'students', v_students);
end;
$$;
-- Staff print: unchanged answer and audit, now over marksheet_core().
create or replace function public.marksheet_print(
  p_publication uuid,
  p_section uuid default null,
  p_student uuid default null,
  p_offset integer default 0,
  p_limit integer default 25
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_out jsonb;
  v_pub public.result_publications;
begin
  if v_school is null then
    return null;
  end if;
  v_out := public.marksheet_core(v_school, p_publication, p_section, p_student, p_offset, p_limit);
  if v_out is null then
    return null;
  end if;
  select * into v_pub from public.result_publications where id = p_publication;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v_school, auth.uid(), 'print', 'student_results', v_pub.id::text,
          jsonb_build_object('kind', v_pub.kind, 'exam_id', v_pub.exam_id, 'section_id', p_section,
                             'student_id', p_student, 'offset', (v_out ->> 'offset')::integer,
                             'students', (select jsonb_agg(x ->> 'student_id') from jsonb_array_elements(v_out -> 'students') x)));
  return v_out;
end;
$$;

-- Portal marksheet: one child's PUBLISHED result from the stored snapshot; audited as a
-- portal print (no user, no phone).
create or replace function public.portal_marksheet(p_token_hash text, p_student uuid, p_publication uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v public.portal_sessions := public.portal_session_of(p_token_hash);
  v_student uuid := public.portal_child_of(v, p_student);
  v_out jsonb;
begin
  perform public.portal_section_on(v.school_id, 'results');
  v_out := public.marksheet_core(v.school_id, p_publication, null, v_student, 0, 1);
  if v_out is null or jsonb_array_length(coalesce(v_out -> 'students', '[]'::jsonb)) = 0 then
    raise exception 'this result was not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after)
  values (v.school_id, null, 'print', 'student_results', p_publication::text,
          jsonb_build_object('portal', true, 'student_id', v_student));
  return v_out || jsonb_build_object('estd', (select s.established_year from public.schools s where s.id = v.school_id));
end;
$$;

-- ---------------------------------------------------------------------------
-- Owner: portal settings, login counts, revoke every session
-- ---------------------------------------------------------------------------
create or replace function public.portal_settings_public(p_school uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'enabled', coalesce(p.enabled, false), 'school_code', p.school_code,
    'show_attendance', coalesce(p.show_attendance, true), 'show_dues', coalesce(p.show_dues, true),
    'show_results', coalesce(p.show_results, true), 'session_minutes', coalesce(p.session_minutes, 30),
    'sms_enabled', public.sms_enabled_for(p_school),
    'active_sessions', (select count(*) from public.portal_sessions s
                        where s.school_id = p_school and s.revoked_at is null and s.expires_at > now()),
    'logins_today', (select count(*) from public.portal_login_attempts a where a.school_id = p_school
                     and a.kind = 'verify_ok' and a.at >= public.sms_day_start()),
    'failures_today', (select count(*) from public.portal_login_attempts a where a.school_id = p_school
                       and a.kind = 'verify_fail' and a.at >= public.sms_day_start()),
    'logins_7_days', (select count(*) from public.portal_login_attempts a where a.school_id = p_school
                      and a.kind = 'verify_ok' and a.at >= now() - interval '7 days'),
    'failures_7_days', (select count(*) from public.portal_login_attempts a where a.school_id = p_school
                        and a.kind = 'verify_fail' and a.at >= now() - interval '7 days'))
  from (select 1) one left join public.portal_settings p on p.school_id = p_school;
$$;

create or replace function public.portal_settings_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.has_role('owner') then
    raise exception 'only the Owner can open portal settings' using errcode = '42501';
  end if;
  return public.portal_settings_public(v_school);
end;
$$;

create or replace function public.portal_settings_save(p_actor uuid, p_settings jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_before jsonb := public.portal_settings_public(v_school) - 'active_sessions' - 'logins_today'
                    - 'failures_today' - 'logins_7_days' - 'failures_7_days' - 'sms_enabled';
  v_code text := lower(btrim(coalesce(p_settings ->> 'school_code', '')));
  v_after jsonb;
begin
  if v_code !~ '^[a-z0-9][a-z0-9-]{3,30}$' then
    raise exception 'the portal code is 4 to 31 small letters, digits or dashes' using errcode = '22023';
  end if;
  if exists (select 1 from public.portal_settings p where p.school_code = v_code and p.school_id <> v_school) then
    raise exception 'this portal code is used by another school' using errcode = '23505';
  end if;
  if coalesce((p_settings ->> 'session_minutes')::integer, 30) not between 10 and 120 then
    raise exception 'session length is 10 to 120 minutes' using errcode = '22023';
  end if;
  insert into public.portal_settings as p (school_id, enabled, school_code, show_attendance, show_dues,
    show_results, session_minutes, updated_at, updated_by)
  values (v_school, coalesce((p_settings ->> 'enabled')::boolean, false), v_code,
    coalesce((p_settings ->> 'show_attendance')::boolean, true), coalesce((p_settings ->> 'show_dues')::boolean, true),
    coalesce((p_settings ->> 'show_results')::boolean, true), coalesce((p_settings ->> 'session_minutes')::integer, 30),
    now(), p_actor)
  on conflict (school_id) do update set enabled = excluded.enabled, school_code = excluded.school_code,
    show_attendance = excluded.show_attendance, show_dues = excluded.show_dues, show_results = excluded.show_results,
    session_minutes = excluded.session_minutes, updated_at = now(), updated_by = p_actor;
  v_after := public.portal_settings_public(v_school);
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'portal_settings', v_school::text, v_before,
          v_after - 'active_sessions' - 'logins_today' - 'failures_today' - 'logins_7_days' - 'failures_7_days' - 'sms_enabled',
          p_ip);
  return v_after;
end;
$$;

create or replace function public.portal_revoke_all(p_actor uuid, p_ip text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_n integer;
begin
  update public.portal_sessions s set revoked_at = now(), revoked_by = p_actor
  where s.school_id = v_school and s.revoked_at is null and s.expires_at > now();
  get diagnostics v_n = row_count;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'revoke', 'portal_sessions', v_school::text, null,
          jsonb_build_object('sessions', v_n), p_ip);
  return v_n;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first. Portal functions: service role only (the portal route
-- passes the session token hash; no staff JWT can call them). Owner reads: authenticated.
-- ---------------------------------------------------------------------------
revoke execute on function public.sms_otp_mask() from public, anon, authenticated;
revoke execute on function public.outbound_messages_guard() from public, anon, authenticated;
revoke execute on function public.sms_worker_result(uuid, boolean, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.sms_otp_expire() from public, anon, authenticated;
revoke execute on function public.sms_mock_outbox_add(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.sms_mock_outbox_list(integer) from public, anon, authenticated;
revoke execute on function public.portal_children(uuid, text) from public, anon, authenticated;
revoke execute on function public.portal_school_by_code(text) from public, anon, authenticated;
revoke execute on function public.portal_locked(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.portal_otp_request(text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.portal_otp_verify(text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.portal_session_of(text) from public, anon, authenticated;
revoke execute on function public.portal_child_of(public.portal_sessions, uuid) from public, anon, authenticated;
revoke execute on function public.portal_section_on(uuid, text) from public, anon, authenticated;
revoke execute on function public.portal_logout(text) from public, anon, authenticated;
revoke execute on function public.portal_me(text) from public, anon, authenticated;
revoke execute on function public.portal_attendance(text, uuid, smallint, smallint) from public, anon, authenticated;
revoke execute on function public.portal_dues(text, uuid) from public, anon, authenticated;
revoke execute on function public.portal_receipts(text, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.portal_results(text, uuid) from public, anon, authenticated;
revoke execute on function public.portal_events(text, date, date, integer, integer) from public, anon, authenticated;
revoke execute on function public.marksheet_core(uuid, uuid, uuid, uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.portal_marksheet(text, uuid, uuid) from public, anon, authenticated;
revoke execute on function public.portal_settings_public(uuid) from public, anon, authenticated;
revoke execute on function public.portal_settings_get() from public, anon, authenticated;
revoke execute on function public.portal_settings_save(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.portal_revoke_all(uuid, text) from public, anon, authenticated;

grant execute on function public.sms_worker_result(uuid, boolean, text, text, boolean) to service_role;
grant execute on function public.sms_otp_expire() to service_role;
grant execute on function public.sms_mock_outbox_add(uuid, text, text) to service_role;
grant execute on function public.portal_otp_request(text, text, text, text, text) to service_role;
grant execute on function public.portal_otp_verify(text, text, text, text, text) to service_role;
grant execute on function public.portal_logout(text) to service_role;
grant execute on function public.portal_me(text) to service_role;
grant execute on function public.portal_attendance(text, uuid, smallint, smallint) to service_role;
grant execute on function public.portal_dues(text, uuid) to service_role;
grant execute on function public.portal_receipts(text, uuid, integer, integer) to service_role;
grant execute on function public.portal_results(text, uuid) to service_role;
grant execute on function public.portal_events(text, date, date, integer, integer) to service_role;
grant execute on function public.portal_marksheet(text, uuid, uuid) to service_role;
grant execute on function public.portal_settings_save(uuid, jsonb, text) to service_role;
grant execute on function public.portal_revoke_all(uuid, text) to service_role;
grant execute on function public.portal_settings_get() to authenticated;
grant execute on function public.sms_mock_outbox_list(integer) to authenticated;
