-- T5.2 Messages and SMS adapter (D-016, D-129).
-- - sms_settings: one row per school (provider none | mock | http, URL, method, templates,
--   sender ID, caps). The API key and the webhook secret arrive here ALREADY ENCRYPTED by the
--   app (AES-256-GCM with an app secret from the environment); the database never sees the
--   plain key and no function returns the encrypted value to a signed-in user.
-- - outbound_messages: the one outbound queue (announcement, reminder, otp, test), status
--   queued -> sent -> delivered | failed, only forward; idempotency key per message.
-- - sms_announcements: one row per announcement (audience, counts).
-- - sms_opt_outs: "do not SMS" numbers; skipped and counted.
-- - collection_reminders gets channel 'sms' and the queued message id.
-- Writes: service_role functions that check the actor's role inside. Reads: authenticated
-- functions that check the role inside. Settings and test-send are Owner only.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.sms_settings (
  school_id uuid primary key references public.schools (id),
  provider text not null default 'none' check (provider in ('none', 'mock', 'http')),
  sender_id text check (sender_id is null or length(sender_id) between 1 and 20),
  api_url text check (api_url is null or (length(api_url) <= 500 and api_url like 'https://%')),
  http_method text not null default 'POST' check (http_method in ('POST', 'GET')),
  content_type text not null default 'json' check (content_type in ('json', 'form')),
  headers_template text check (headers_template is null or length(headers_template) <= 2000),
  body_template text check (body_template is null or length(body_template) <= 2000),
  id_path text check (id_path is null or id_path ~ '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+){0,5}$'),
  api_key_enc text check (api_key_enc is null or length(api_key_enc) <= 2000),
  api_key_last2 text check (api_key_last2 is null or length(api_key_last2) <= 2),
  key_updated_at timestamptz,
  webhook_id uuid not null default gen_random_uuid() unique,
  webhook_secret_enc text check (webhook_secret_enc is null or length(webhook_secret_enc) <= 1000),
  webhook_updated_at timestamptz,
  daily_cap integer not null default 500 check (daily_cap between 1 and 20000),
  minute_cap integer not null default 30 check (minute_cap between 1 and 300),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  check (provider <> 'http' or api_url is not null)
);
create index sms_settings_updated_by_idx on public.sms_settings (updated_by);

create table public.sms_announcements (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  audience jsonb not null,
  audience_label text not null check (length(audience_label) <= 200),
  body text not null check (length(btrim(body)) between 1 and 1000),
  people integer not null check (people >= 0),
  numbers integer not null check (numbers >= 0),
  opted_out integer not null check (opted_out >= 0),
  no_mobile integer not null check (no_mobile >= 0),
  queued integer not null check (queued >= 0),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  created_by uuid not null references auth.users (id),
  created_at timestamptz not null default now(),
  unique (school_id, idempotency_key)
);
create index sms_announcements_school_at_idx on public.sms_announcements (school_id, created_at desc, id);
create index sms_announcements_by_idx on public.sms_announcements (created_by);

create table public.outbound_messages (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  recipient text not null check (recipient ~ '^9[678][0-9]{8}$'),
  body text not null check (length(body) between 1 and 1000),
  purpose text not null check (purpose in ('announcement', 'reminder', 'otp', 'test')),
  status text not null default 'queued' check (status in ('queued', 'sent', 'delivered', 'failed')),
  attempts integer not null default 0 check (attempts >= 0),
  max_attempts integer not null default 5 check (max_attempts between 1 and 10),
  next_attempt_at timestamptz not null default now(),
  locked_until timestamptz,
  last_attempt_at timestamptz,
  provider_message_id text check (provider_message_id is null or length(provider_message_id) <= 200),
  error_text text check (error_text is null or length(error_text) <= 500),
  idempotency_key text not null check (length(idempotency_key) between 8 and 200),
  announcement_id uuid references public.sms_announcements (id),
  created_by uuid references auth.users (id),
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  delivered_at timestamptz,
  failed_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (school_id, idempotency_key)
);
create index outbound_messages_queue_idx on public.outbound_messages (next_attempt_at, created_at)
  where status = 'queued';
create index outbound_messages_school_at_idx on public.outbound_messages (school_id, created_at desc, id);
create index outbound_messages_attempt_idx on public.outbound_messages (school_id, last_attempt_at);
create index outbound_messages_provider_idx on public.outbound_messages (school_id, provider_message_id);
create index outbound_messages_announcement_idx on public.outbound_messages (announcement_id);
create index outbound_messages_by_idx on public.outbound_messages (created_by);

create table public.sms_opt_outs (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  phone text not null check (phone ~ '^9[678][0-9]{8}$'),
  note text check (note is null or length(note) <= 200),
  created_by uuid not null references auth.users (id),
  created_at timestamptz not null default now(),
  removed_at timestamptz,
  removed_by uuid references auth.users (id)
);
create unique index sms_opt_outs_active_uidx on public.sms_opt_outs (school_id, phone) where removed_at is null;
create index sms_opt_outs_school_at_idx on public.sms_opt_outs (school_id, created_at desc, id);
create index sms_opt_outs_by_idx on public.sms_opt_outs (created_by);
create index sms_opt_outs_removed_by_idx on public.sms_opt_outs (removed_by);

-- Collection reminders (T4.3) can now be sent by SMS through the same queue.
alter table public.collection_reminders drop constraint collection_reminders_channel_check;
alter table public.collection_reminders add constraint collection_reminders_channel_check
  check (channel in ('whatsapp', 'copy', 'sms'));
alter table public.collection_reminders add column outbound_message_id uuid references public.outbound_messages (id);
create index collection_reminders_outbound_idx on public.collection_reminders (outbound_message_id);

-- ---------------------------------------------------------------------------
-- Status only moves forward; recipient and text never change; no hard delete.
-- ---------------------------------------------------------------------------
create or replace function public.sms_status_rank(p_status text)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case p_status when 'queued' then 0 when 'sent' then 1 when 'delivered' then 2 when 'failed' then 2 else -1 end;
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
  if new.recipient <> old.recipient or new.body <> old.body or new.purpose <> old.purpose
     or new.school_id <> old.school_id or new.idempotency_key <> old.idempotency_key then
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
create trigger outbound_messages_guard before update or delete on public.outbound_messages
  for each row execute function public.outbound_messages_guard();

-- ---------------------------------------------------------------------------
-- RLS and table grants (D-072). The settings and the queue have no table read for app
-- users at all (encrypted key, OTP text): reads go through the functions below.
-- ---------------------------------------------------------------------------
alter table public.sms_settings enable row level security;
alter table public.outbound_messages enable row level security;
alter table public.sms_announcements enable row level security;
alter table public.sms_opt_outs enable row level security;
revoke all on public.sms_settings, public.outbound_messages, public.sms_announcements, public.sms_opt_outs
  from public, anon, authenticated;
grant select on public.sms_announcements, public.sms_opt_outs to authenticated;
grant select, insert, update on public.sms_settings, public.outbound_messages, public.sms_opt_outs to service_role;
grant select, insert on public.sms_announcements to service_role;
create policy sms_announcements_select on public.sms_announcements for select to authenticated
  using (school_id = (select public.auth_school_id())
         and ((select public.has_role('owner')) or (select public.has_role('manager'))));
create policy sms_opt_outs_select on public.sms_opt_outs for select to authenticated
  using (school_id = (select public.auth_school_id())
         and ((select public.has_role('owner')) or (select public.has_role('manager'))));

-- ---------------------------------------------------------------------------
-- Helpers (internal: no grant to app roles)
-- ---------------------------------------------------------------------------
-- A Nepal mobile number as 98XXXXXXXX, or null (landline, short, empty).
create or replace function public.sms_normalize_phone(p_phone text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
begin
  if v like '00%' then v := substr(v, 3); end if;
  if v like '977%' then v := substr(v, 4); end if;
  return case when v ~ '^9[678][0-9]{8}$' then v else null end;
end;
$$;

create or replace function public.sms_day_start()
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select public.kathmandu_today()::timestamp at time zone 'Asia/Kathmandu';
$$;

create or replace function public.sms_enabled_for(p_school uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.provider <> 'none' from public.sms_settings s where s.school_id = p_school), false);
$$;

create or replace function public.sms_assert_enabled(p_school uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.sms_enabled_for(p_school) then
    raise exception 'SMS_DISABLED: SMS is not set up. The Owner can connect a provider in Administration > SMS Settings'
      using errcode = 'P0001';
  end if;
end;
$$;

-- Refuses when today's messages plus the new ones would pass the school's daily cap.
create or replace function public.sms_assert_capacity(p_school uuid, p_new integer)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_cap integer := coalesce((select s.daily_cap from public.sms_settings s where s.school_id = p_school), 500);
  v_today integer := (select count(*) from public.outbound_messages m
                      where m.school_id = p_school and m.created_at >= public.sms_day_start());
begin
  if v_today + p_new > v_cap then
    raise exception 'SMS_DAILY_CAP: today''s limit is % SMS; % already queued today, % more would pass it',
      v_cap, v_today, p_new using errcode = 'P0001';
  end if;
end;
$$;

create or replace function public.sms_is_opted_out(p_school uuid, p_phone text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.sms_opt_outs o
                 where o.school_id = p_school and o.phone = p_phone and o.removed_at is null);
$$;

-- One queue row; the same key returns the existing row (a double click or retry never
-- queues twice). Returns the message id.
create or replace function public.sms_enqueue_core(
  p_school uuid, p_actor uuid, p_to text, p_body text, p_purpose text, p_key text, p_announcement uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.outbound_messages (school_id, recipient, body, purpose, idempotency_key, announcement_id, created_by)
  values (p_school, p_to, p_body, p_purpose, p_key, p_announcement, p_actor)
  on conflict (school_id, idempotency_key) do nothing
  returning id into v_id;
  if v_id is null then
    select m.id into v_id from public.outbound_messages m where m.school_id = p_school and m.idempotency_key = p_key;
  end if;
  return v_id;
end;
$$;

-- The public part of the settings (never the encrypted key or webhook secret).
create or replace function public.sms_settings_public(p_school uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'provider', coalesce(s.provider, 'none'),
    'enabled', coalesce(s.provider, 'none') <> 'none',
    'sender_id', s.sender_id, 'api_url', s.api_url,
    'http_method', coalesce(s.http_method, 'POST'), 'content_type', coalesce(s.content_type, 'json'),
    'headers_template', s.headers_template, 'body_template', s.body_template, 'id_path', s.id_path,
    'key_saved', s.api_key_enc is not null, 'key_last2', s.api_key_last2, 'key_updated_at', s.key_updated_at,
    'webhook_id', s.webhook_id, 'webhook_secret_saved', s.webhook_secret_enc is not null,
    'webhook_updated_at', s.webhook_updated_at,
    'daily_cap', coalesce(s.daily_cap, 500), 'minute_cap', coalesce(s.minute_cap, 30),
    'updated_at', s.updated_at,
    'queued_today', (select count(*) from public.outbound_messages m
                     where m.school_id = p_school and m.created_at >= public.sms_day_start()))
  from (select 1) one
  left join public.sms_settings s on s.school_id = p_school;
$$;

-- ---------------------------------------------------------------------------
-- Settings (Owner only)
-- ---------------------------------------------------------------------------
create or replace function public.sms_settings_get()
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
    raise exception 'only the Owner can open SMS settings' using errcode = '42501';
  end if;
  return public.sms_settings_public(v_school);
end;
$$;

-- p_key_action: keep (no change) | set (p_api_key_enc + p_api_key_last2) | clear.
-- The audit row lists the changed settings; the key is written only as "key changed".
create or replace function public.sms_settings_save(
  p_actor uuid, p_settings jsonb, p_key_action text, p_api_key_enc text default null,
  p_api_key_last2 text default null, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_old public.sms_settings;
  v_before jsonb;
  v_after jsonb;
  v_fields constant text[] := array['provider', 'sender_id', 'api_url', 'http_method', 'content_type',
                                    'headers_template', 'body_template', 'id_path', 'daily_cap', 'minute_cap'];
  v_f text;
  v_diff_before jsonb := '{}'::jsonb;
  v_diff_after jsonb := '{}'::jsonb;
begin
  if p_key_action is null or p_key_action not in ('keep', 'set', 'clear') then
    raise exception 'unknown key action' using errcode = '22023';
  end if;
  if p_key_action = 'set' and (p_api_key_enc is null or length(p_api_key_enc) < 20) then
    raise exception 'the key could not be stored' using errcode = '22023';
  end if;
  if coalesce(p_settings ->> 'provider', 'none') not in ('none', 'mock', 'http') then
    raise exception 'choose a provider' using errcode = '22023';
  end if;
  if p_settings ->> 'provider' = 'http' and nullif(btrim(p_settings ->> 'api_url'), '') is null then
    raise exception 'enter the API URL (https://...)' using errcode = '22023';
  end if;
  if coalesce((p_settings ->> 'daily_cap')::integer, 500) not between 1 and 20000
     or coalesce((p_settings ->> 'minute_cap')::integer, 30) not between 1 and 300 then
    raise exception 'daily limit 1 to 20000 and per-minute limit 1 to 300' using errcode = '22023';
  end if;
  select * into v_old from public.sms_settings s where s.school_id = v_school for update;
  v_before := case when v_old.school_id is null then '{}'::jsonb
                   else to_jsonb(v_old) - 'api_key_enc' - 'webhook_secret_enc' end;

  insert into public.sms_settings as s (school_id, provider, sender_id, api_url, http_method, content_type,
    headers_template, body_template, id_path, daily_cap, minute_cap, api_key_enc, api_key_last2,
    key_updated_at, updated_at, updated_by)
  values (v_school,
    coalesce(p_settings ->> 'provider', 'none'),
    nullif(btrim(p_settings ->> 'sender_id'), ''),
    nullif(btrim(p_settings ->> 'api_url'), ''),
    coalesce(p_settings ->> 'http_method', 'POST'),
    coalesce(p_settings ->> 'content_type', 'json'),
    nullif(btrim(p_settings ->> 'headers_template'), ''),
    nullif(btrim(p_settings ->> 'body_template'), ''),
    nullif(btrim(p_settings ->> 'id_path'), ''),
    coalesce((p_settings ->> 'daily_cap')::integer, 500),
    coalesce((p_settings ->> 'minute_cap')::integer, 30),
    case p_key_action when 'set' then p_api_key_enc else null end,
    case p_key_action when 'set' then right(coalesce(p_api_key_last2, ''), 2) else null end,
    case when p_key_action = 'set' then now() else null end,
    now(), p_actor)
  on conflict (school_id) do update set
    provider = excluded.provider, sender_id = excluded.sender_id, api_url = excluded.api_url,
    http_method = excluded.http_method, content_type = excluded.content_type,
    headers_template = excluded.headers_template, body_template = excluded.body_template,
    id_path = excluded.id_path, daily_cap = excluded.daily_cap, minute_cap = excluded.minute_cap,
    api_key_enc = case p_key_action when 'keep' then s.api_key_enc else excluded.api_key_enc end,
    api_key_last2 = case p_key_action when 'keep' then s.api_key_last2 else excluded.api_key_last2 end,
    key_updated_at = case p_key_action when 'keep' then s.key_updated_at else now() end,
    updated_at = now(), updated_by = p_actor
  returning to_jsonb(s) - 'api_key_enc' - 'webhook_secret_enc' into v_after;

  foreach v_f in array v_fields loop
    if (v_before -> v_f) is distinct from (v_after -> v_f) then
      v_diff_before := v_diff_before || jsonb_build_object(v_f, v_before -> v_f);
      v_diff_after := v_diff_after || jsonb_build_object(v_f, v_after -> v_f);
    end if;
  end loop;
  if p_key_action = 'set' then
    v_diff_after := v_diff_after || jsonb_build_object('api_key', 'key changed');
  elsif p_key_action = 'clear' then
    v_diff_after := v_diff_after || jsonb_build_object('api_key', 'key removed');
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'sms_settings', v_school::text, v_diff_before, v_diff_after, p_ip);
  return public.sms_settings_public(v_school);
end;
$$;

-- New webhook secret (already encrypted by the app). Audit says only "secret changed".
create or replace function public.sms_webhook_secret_set(p_actor uuid, p_secret_enc text, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
begin
  if p_secret_enc is null or length(p_secret_enc) < 20 then
    raise exception 'the secret could not be stored' using errcode = '22023';
  end if;
  insert into public.sms_settings as s (school_id, webhook_secret_enc, webhook_updated_at, updated_at, updated_by)
  values (v_school, p_secret_enc, now(), now(), p_actor)
  on conflict (school_id) do update set webhook_secret_enc = excluded.webhook_secret_enc,
    webhook_updated_at = now(), updated_at = now(), updated_by = p_actor;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'sms_settings', v_school::text, null,
          jsonb_build_object('webhook_secret', 'secret changed'), p_ip);
  return public.sms_settings_public(v_school);
end;
$$;

-- Is SMS on? (Owner, Manager, Accountant: the buttons follow it.)
create or replace function public.sms_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not public.is_office() then
    raise exception 'not allowed for your role' using errcode = '42501';
  end if;
  return jsonb_build_object('enabled', public.sms_enabled_for(v_school),
    'provider', coalesce((select s.provider from public.sms_settings s where s.school_id = v_school), 'none'));
end;
$$;

-- ---------------------------------------------------------------------------
-- Test-send (Owner only, at most 3 per 10 minutes per school)
-- ---------------------------------------------------------------------------
create or replace function public.sms_test_enqueue(p_actor uuid, p_to text, p_key text, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_to text := public.sms_normalize_phone(p_to);
  v_key text := 'test:' || coalesce(p_key, '');
  v_id uuid;
begin
  perform public.sms_assert_enabled(v_school);
  if v_to is null then
    raise exception 'enter a Nepal mobile number (98XXXXXXXX)' using errcode = '22023';
  end if;
  select m.id into v_id from public.outbound_messages m where m.school_id = v_school and m.idempotency_key = v_key;
  if v_id is null then
    if (select count(*) from public.outbound_messages m where m.school_id = v_school and m.purpose = 'test'
        and m.created_at > now() - interval '10 minutes') >= 3 then
      raise exception 'RATE_LIMITED: at most 3 test messages in 10 minutes' using errcode = 'P0001';
    end if;
    if public.sms_is_opted_out(v_school, v_to) then
      raise exception 'OPTED_OUT: this number is on the do-not-SMS list' using errcode = 'P0001';
    end if;
    perform public.sms_assert_capacity(v_school, 1);
    v_id := public.sms_enqueue_core(v_school, p_actor, v_to,
      'Test message from SchoolFlow for ' || (select s.name from public.schools s where s.id = v_school) || '.',
      'test', v_key, null);
    insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
    values (v_school, p_actor, 'create', 'outbound_messages', v_id::text, null,
            jsonb_build_object('purpose', 'test', 'recipient', v_to), p_ip);
  end if;
  return (select jsonb_build_object('id', m.id, 'status', m.status, 'recipient', m.recipient)
          from public.outbound_messages m where m.id = v_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- Audience (announcements): all guardians, a class, a section, staff
-- ---------------------------------------------------------------------------
-- One row per person: the raw phone and the normalised mobile (null = no mobile).
-- Guardians: the primary contact guardian of each active student (same rule as reminders).
create or replace function public.sms_audience_rows(p_school uuid, p_audience jsonb)
returns table (raw_phone text, phone text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_kind text := p_audience ->> 'kind';
  v_class uuid;
  v_section uuid;
begin
  if v_kind = 'staff' then
    return query
      select e.phone, public.sms_normalize_phone(e.phone)
      from public.employees e
      where e.school_id = p_school and e.status = 'active' and e.deleted_at is null;
    return;
  end if;
  if v_kind not in ('guardians', 'class', 'section') or v_kind is null then
    raise exception 'choose who gets the message' using errcode = '22023';
  end if;
  if v_kind in ('class', 'section') then
    v_class := nullif(p_audience ->> 'classId', '')::uuid;
    if v_class is null or not exists (select 1 from public.classes c where c.id = v_class and c.school_id = p_school) then
      raise exception 'this class was not found' using errcode = 'P0002';
    end if;
  end if;
  if v_kind = 'section' then
    v_section := nullif(p_audience ->> 'sectionId', '')::uuid;
    if v_section is null or not exists (select 1 from public.sections x where x.id = v_section and x.class_id = v_class) then
      raise exception 'this section was not found' using errcode = 'P0002';
    end if;
  end if;
  return query
    select g.phone, public.sms_normalize_phone(g.phone)
    from public.students s
    left join lateral (
      select coalesce(nullif(btrim(sg.phone), ''), nullif(btrim(sg.alt_phone), '')) as phone
      from public.student_guardians sg
      where sg.student_id = s.id and sg.deleted_at is null
      order by sg.is_primary desc,
               (coalesce(nullif(btrim(sg.phone), ''), nullif(btrim(sg.alt_phone), '')) is null),
               sg.created_at
      limit 1) g on true
    where s.school_id = p_school and s.status = 'active' and s.deleted_at is null
      and (v_class is null or s.class_id = v_class)
      and (v_section is null or s.section_id = v_section);
end;
$$;

create or replace function public.sms_audience_label(p_school uuid, p_audience jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case p_audience ->> 'kind'
    when 'guardians' then 'All guardians'
    when 'staff' then 'All staff'
    when 'class' then 'Guardians of ' || (select c.name from public.classes c
                                         where c.id = nullif(p_audience ->> 'classId', '')::uuid and c.school_id = p_school)
    when 'section' then 'Guardians of ' || (select c.name || ' ' || x.name from public.classes c
                                           join public.sections x on x.class_id = c.id
                                           where c.id = nullif(p_audience ->> 'classId', '')::uuid
                                             and x.id = nullif(p_audience ->> 'sectionId', '')::uuid
                                             and c.school_id = p_school)
  end;
$$;

-- Counts: people, numbers once each, opted out, without a mobile, will get it.
create or replace function public.sms_audience_counts(p_school uuid, p_audience jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with r as (select * from public.sms_audience_rows(p_school, p_audience)),
  u as (select distinct phone from r where phone is not null),
  o as (select u.phone from u where public.sms_is_opted_out(p_school, u.phone))
  select jsonb_build_object(
    'label', public.sms_audience_label(p_school, p_audience),
    'people', (select count(*) from r),
    'no_mobile', (select count(*) from r where phone is null),
    'numbers', (select count(*) from u),
    'shared', (select count(*) from r where phone is not null) - (select count(*) from u),
    'opted_out', (select count(*) from o),
    'will_send', (select count(*) from u) - (select count(*) from o));
$$;

create or replace function public.sms_announcement_preview(p_audience jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
begin
  if v_school is null or not (public.has_role('owner') or public.has_role('manager')) then
    raise exception 'only the Owner or Manager can send announcements' using errcode = '42501';
  end if;
  return public.sms_audience_counts(v_school, p_audience)
      || jsonb_build_object('enabled', public.sms_enabled_for(v_school));
end;
$$;

-- Queue an announcement (Owner, Manager). The same key returns the first result.
create or replace function public.sms_announcement_send(
  p_actor uuid, p_audience jsonb, p_body text, p_key text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_body text := btrim(coalesce(p_body, ''));
  v_counts jsonb;
  v_row public.sms_announcements;
  v_phone text;
  v_n integer := 0;
begin
  perform public.sms_assert_enabled(v_school);
  if p_key is null or length(p_key) < 8 or length(p_key) > 100 then
    raise exception 'the Idempotency-Key header is required' using errcode = '22023';
  end if;
  select * into v_row from public.sms_announcements a where a.school_id = v_school and a.idempotency_key = p_key;
  if v_row.id is not null then
    return to_jsonb(v_row) || jsonb_build_object('repeated', true);
  end if;
  if length(v_body) < 1 or length(v_body) > 1000 then
    raise exception 'write the message (at most 1000 characters)' using errcode = '22023';
  end if;
  v_counts := public.sms_audience_counts(v_school, p_audience);
  if (v_counts ->> 'will_send')::integer = 0 then
    raise exception 'NO_RECIPIENTS: nobody in this audience has a mobile number to send to' using errcode = 'P0001';
  end if;
  perform public.sms_assert_capacity(v_school, (v_counts ->> 'will_send')::integer);
  insert into public.sms_announcements (school_id, audience, audience_label, body, people, numbers, opted_out,
                                        no_mobile, queued, idempotency_key, created_by)
  values (v_school, p_audience, coalesce(v_counts ->> 'label', 'Announcement'), v_body,
          (v_counts ->> 'people')::integer, (v_counts ->> 'numbers')::integer, (v_counts ->> 'opted_out')::integer,
          (v_counts ->> 'no_mobile')::integer, (v_counts ->> 'will_send')::integer, p_key, p_actor)
  returning * into v_row;
  for v_phone in
    select distinct r.phone from public.sms_audience_rows(v_school, p_audience) r
    where r.phone is not null and not public.sms_is_opted_out(v_school, r.phone)
    order by r.phone
  loop
    perform public.sms_enqueue_core(v_school, p_actor, v_phone, v_body, 'announcement',
                                    'ann:' || p_key || ':' || v_phone, v_row.id);
    v_n := v_n + 1;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'create', 'sms_announcements', v_row.id::text, null,
          jsonb_build_object('audience', v_row.audience_label, 'queued', v_n, 'opted_out', v_row.opted_out,
                             'no_mobile', v_row.no_mobile, 'length', length(v_body)), p_ip);
  return to_jsonb(v_row) || jsonb_build_object('repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Collection reminder by SMS (Owner, Manager, Accountant). The amount is read here.
-- ---------------------------------------------------------------------------
create or replace function public.reminder_sms_prepare(p_actor uuid, p_student uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_student jsonb;
begin
  perform public.sms_assert_enabled(v_school);
  v_student := public.reminder_student(v_school, p_student);
  if v_student is null then
    raise exception 'this student was not found' using errcode = 'P0002';
  end if;
  return v_student;
end;
$$;

-- p_text is the server-made message for the amount it read; the amount is read again here
-- and must still be the same (AMOUNT_CHANGED), so the log and the text always agree.
create or replace function public.reminder_sms_enqueue(
  p_actor uuid, p_student uuid, p_text text, p_amount_paisa bigint, p_key text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant']::public.app_role[]);
  v_key text := 'rem:' || coalesce(p_key, '');
  v_student jsonb;
  v_amount bigint;
  v_to text;
  v_id uuid;
  v_log public.collection_reminders;
begin
  perform public.sms_assert_enabled(v_school);
  if p_key is null or length(p_key) < 8 or length(p_key) > 100 then
    raise exception 'the Idempotency-Key header is required' using errcode = '22023';
  end if;
  select m.id into v_id from public.outbound_messages m where m.school_id = v_school and m.idempotency_key = v_key;
  if v_id is not null then
    select * into v_log from public.collection_reminders r where r.outbound_message_id = v_id;
    return jsonb_build_object('message_id', v_id, 'reminder_id', v_log.id, 'amount_paisa', v_log.amount_paisa,
                              'reminded_at', v_log.reminded_at, 'repeated', true);
  end if;
  v_student := public.reminder_student(v_school, p_student);
  if v_student is null then
    raise exception 'this student was not found' using errcode = 'P0002';
  end if;
  v_amount := (v_student ->> 'due_paisa')::bigint;
  if v_amount <= 0 then
    raise exception 'NOTHING_DUE: this student has nothing to pay' using errcode = 'P0001';
  end if;
  if p_amount_paisa is distinct from v_amount then
    raise exception 'AMOUNT_CHANGED: the amount due changed just now; open the list again' using errcode = 'P0001';
  end if;
  v_to := public.sms_normalize_phone(v_student ->> 'guardian_phone');
  if v_to is null then
    raise exception 'NO_MOBILE: the guardian has no mobile number' using errcode = 'P0001';
  end if;
  if public.sms_is_opted_out(v_school, v_to) then
    raise exception 'OPTED_OUT: this guardian number is on the do-not-SMS list' using errcode = 'P0001';
  end if;
  if p_text is null or length(btrim(p_text)) < 1 or length(p_text) > 1000 then
    raise exception 'the message is empty or too long' using errcode = '22023';
  end if;
  perform public.sms_assert_capacity(v_school, 1);
  v_id := public.sms_enqueue_core(v_school, p_actor, v_to, p_text, 'reminder', v_key, null);
  insert into public.collection_reminders (school_id, student_id, amount_paisa, channel, reminded_by, outbound_message_id)
  values (v_school, p_student, v_amount, 'sms', p_actor, v_id)
  returning * into v_log;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'create', 'collection_reminders', v_log.id::text, null,
          jsonb_build_object('student_id', p_student, 'amount_paisa', v_amount, 'channel', 'sms',
                             'message_id', v_id), p_ip);
  return jsonb_build_object('message_id', v_id, 'reminder_id', v_log.id, 'amount_paisa', v_amount,
                            'reminded_at', v_log.reminded_at, 'repeated', false);
end;
$$;

-- ---------------------------------------------------------------------------
-- Do-not-SMS list (Owner, Manager)
-- ---------------------------------------------------------------------------
create or replace function public.sms_opt_out_add(p_actor uuid, p_phone text, p_note text default null, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_phone text := public.sms_normalize_phone(p_phone);
  v_row public.sms_opt_outs;
begin
  if v_phone is null then
    raise exception 'enter a Nepal mobile number (98XXXXXXXX)' using errcode = '22023';
  end if;
  if public.sms_is_opted_out(v_school, v_phone) then
    raise exception 'this number is already on the list' using errcode = '23505';
  end if;
  insert into public.sms_opt_outs (school_id, phone, note, created_by)
  values (v_school, v_phone, nullif(btrim(coalesce(p_note, '')), ''), p_actor)
  returning * into v_row;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'create', 'sms_opt_outs', v_row.id::text, null,
          jsonb_build_object('phone', v_phone, 'note', v_row.note), p_ip);
  return to_jsonb(v_row);
end;
$$;

create or replace function public.sms_opt_out_remove(p_actor uuid, p_id uuid, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row public.sms_opt_outs;
begin
  update public.sms_opt_outs o set removed_at = now(), removed_by = p_actor
  where o.id = p_id and o.school_id = v_school and o.removed_at is null
  returning * into v_row;
  if v_row.id is null then
    raise exception 'this number was not found' using errcode = 'P0002';
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'archive', 'sms_opt_outs', v_row.id::text,
          jsonb_build_object('phone', v_row.phone), jsonb_build_object('removed', true), p_ip);
  return to_jsonb(v_row);
end;
$$;

create or replace function public.sms_opt_out_list(p_q text default null, p_limit integer default 50, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_q text := nullif(regexp_replace(coalesce(p_q, ''), '[^0-9]', '', 'g'), '');
begin
  if v_school is null or not (public.has_role('owner') or public.has_role('manager')) then
    raise exception 'only the Owner or Manager can see this list' using errcode = '42501';
  end if;
  return (with f as (
      select o.id, o.phone, o.note, o.created_at, p.full_name as by_name
      from public.sms_opt_outs o
      left join public.profiles p on p.user_id = o.created_by
      where o.school_id = v_school and o.removed_at is null and (v_q is null or o.phone like '%' || v_q || '%'))
    select jsonb_build_object('total', (select count(*) from f),
      'rows', coalesce((select jsonb_agg(to_jsonb(y) order by y.created_at desc, y.id)
        from (select * from f order by created_at desc, id
              offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100)) y),
        '[]'::jsonb)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Message history (Owner, Manager): server-paged; OTP text is never shown.
-- ---------------------------------------------------------------------------
create or replace function public.sms_message_list(
  p_from date, p_to date, p_status text default null, p_purpose text default null, p_q text default null,
  p_limit integer default 50, p_offset integer default 0
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_from timestamptz := coalesce(p_from, public.kathmandu_today())::timestamp at time zone 'Asia/Kathmandu';
  v_to timestamptz := (coalesce(p_to, public.kathmandu_today()) + 1)::timestamp at time zone 'Asia/Kathmandu';
  v_q text := nullif(regexp_replace(coalesce(p_q, ''), '[^0-9]', '', 'g'), '');
begin
  if v_school is null or not (public.has_role('owner') or public.has_role('manager')) then
    raise exception 'only the Owner or Manager can see message history' using errcode = '42501';
  end if;
  return (with base as (
      select m.* from public.outbound_messages m
      where m.school_id = v_school and m.created_at >= v_from and m.created_at < v_to
        and (p_purpose is null or m.purpose = p_purpose)
        and (v_q is null or m.recipient like '%' || v_q || '%')),
    f as (select * from base where p_status is null or base.status = p_status),
    page as (select * from f order by created_at desc, id
             offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 100))
    select jsonb_build_object(
      'total', (select count(*) from f),
      'counts', jsonb_build_object(
        'queued', (select count(*) from base where status = 'queued'),
        'sent', (select count(*) from base where status = 'sent'),
        'delivered', (select count(*) from base where status = 'delivered'),
        'failed', (select count(*) from base where status = 'failed')),
      'rows', coalesce((select jsonb_agg(jsonb_build_object(
          'id', p.id, 'created_at', p.created_at, 'recipient', p.recipient, 'purpose', p.purpose,
          'status', p.status, 'attempts', p.attempts, 'error_text', p.error_text,
          'sent_at', p.sent_at, 'delivered_at', p.delivered_at, 'failed_at', p.failed_at,
          'body', case when p.purpose = 'otp' then null else p.body end,
          'body_hidden', p.purpose = 'otp',
          'by_name', pr.full_name)
          order by p.created_at desc, p.id)
        from page p left join public.profiles pr on pr.user_id = p.created_by), '[]'::jsonb)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Worker (service role only: the cron route and the Owner's "Process now")
-- ---------------------------------------------------------------------------
-- Claims queued messages that are due, within each school's per-minute and daily caps.
-- A claimed row gets a 2-minute lease, so two workers never send the same row.
create or replace function public.sms_worker_claim(p_school uuid default null, p_limit integer default 50)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg public.sms_settings;
  v_left integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_allow integer;
  v_messages jsonb := '[]'::jsonb;
  v_providers jsonb := '{}'::jsonb;
  v_batch jsonb;
begin
  for v_cfg in
    select s.* from public.sms_settings s
    where s.provider <> 'none' and (p_school is null or s.school_id = p_school)
      and exists (select 1 from public.outbound_messages m where m.school_id = s.school_id and m.status = 'queued'
                  and m.next_attempt_at <= now() and (m.locked_until is null or m.locked_until < now()))
    order by s.school_id
  loop
    exit when v_left <= 0;
    v_allow := least(
      v_cfg.minute_cap - (select count(*) from public.outbound_messages m
                          where m.school_id = v_cfg.school_id and m.last_attempt_at > now() - interval '1 minute'),
      v_cfg.daily_cap - (select count(*) from public.outbound_messages m
                         where m.school_id = v_cfg.school_id and m.last_attempt_at >= public.sms_day_start()),
      v_left);
    continue when v_allow <= 0;
    with picked as (
      select m.id from public.outbound_messages m
      where m.school_id = v_cfg.school_id and m.status = 'queued' and m.next_attempt_at <= now()
        and (m.locked_until is null or m.locked_until < now())
      order by m.next_attempt_at, m.created_at, m.id
      limit v_allow
      for update skip locked),
    claimed as (
      update public.outbound_messages m set attempts = m.attempts + 1, last_attempt_at = now(),
        locked_until = now() + interval '2 minutes'
      from picked where m.id = picked.id
      returning m.id, m.school_id, m.recipient, m.body, m.attempts)
    select coalesce(jsonb_agg(to_jsonb(c)), '[]'::jsonb) into v_batch from claimed c;
    v_left := v_left - jsonb_array_length(v_batch);
    if jsonb_array_length(v_batch) > 0 then
      v_messages := v_messages || v_batch;
      v_providers := v_providers || jsonb_build_object(v_cfg.school_id::text, jsonb_build_object(
        'provider', v_cfg.provider, 'sender_id', v_cfg.sender_id, 'api_url', v_cfg.api_url,
        'http_method', v_cfg.http_method, 'content_type', v_cfg.content_type,
        'headers_template', v_cfg.headers_template, 'body_template', v_cfg.body_template,
        'id_path', v_cfg.id_path, 'api_key_enc', v_cfg.api_key_enc));
    end if;
  end loop;
  return jsonb_build_object('messages', v_messages, 'providers', v_providers);
end;
$$;

-- The provider's answer for one claimed message. Retry with backoff (30 s, 1, 2, 4 ... at
-- most 30 minutes) until max_attempts, then failed. Only a queued row changes.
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
      provider_message_id = left(p_provider_id, 200)
    where m.id = p_id;
    return 'sent';
  end if;
  if p_retry and v_row.attempts < v_row.max_attempts then
    update public.outbound_messages m set locked_until = null, error_text = left(p_error, 500),
      next_attempt_at = now() + least(interval '30 seconds' * power(2, greatest(v_row.attempts - 1, 0)), interval '30 minutes')
    where m.id = p_id;
    return 'retry';
  end if;
  update public.outbound_messages m set status = 'failed', failed_at = now(), locked_until = null,
    error_text = left(coalesce(p_error, 'failed'), 500)
  where m.id = p_id;
  return 'failed';
end;
$$;

-- Sent messages whose provider can be asked for the delivery status (mock).
create or replace function public.sms_worker_poll_list(p_school uuid default null, p_limit integer default 50)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb)
  from (select m.id, m.school_id, m.provider_message_id, s.provider
        from public.outbound_messages m
        join public.sms_settings s on s.school_id = m.school_id and s.provider = 'mock'
        where m.status = 'sent' and m.provider_message_id is not null
          and (p_school is null or m.school_id = p_school)
        order by m.sent_at limit least(greatest(coalesce(p_limit, 50), 1), 200)) x;
$$;

-- A delivery report (webhook or poll): by the provider message id (or our id) inside one
-- school; the status only moves forward, so a late or replayed report never downgrades.
create or replace function public.sms_status_report(p_school uuid, p_ref text, p_status text, p_error text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.outbound_messages;
begin
  if p_status is null or p_status not in ('sent', 'delivered', 'failed') then
    raise exception 'unknown status' using errcode = '22023';
  end if;
  select * into v_row from public.outbound_messages m
  where m.school_id = p_school and (m.provider_message_id = p_ref or m.id::text = p_ref)
  order by m.created_at desc limit 1 for update;
  if v_row.id is null then
    return 'not_found';
  end if;
  if public.sms_status_rank(p_status) <= public.sms_status_rank(v_row.status) then
    return 'ignored';
  end if;
  update public.outbound_messages m set status = p_status, locked_until = null,
    sent_at = case when p_status = 'sent' then now() else m.sent_at end,
    delivered_at = case when p_status = 'delivered' then now() else m.delivered_at end,
    failed_at = case when p_status = 'failed' then now() else m.failed_at end,
    error_text = case when p_status = 'failed' then left(coalesce(p_error, 'failed by the provider'), 500)
                      else m.error_text end
  where m.id = v_row.id;
  return 'updated';
end;
$$;

-- Webhook: the school and its (encrypted) secret for a webhook id.
create or replace function public.sms_webhook_lookup(p_hook uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('school_id', s.school_id, 'secret_enc', s.webhook_secret_enc)
  from public.sms_settings s where s.webhook_id = p_hook and s.webhook_secret_enc is not null;
$$;

-- ---------------------------------------------------------------------------
-- Grants (D-072): revoke first, then grant only who may call.
-- ---------------------------------------------------------------------------
revoke execute on function public.sms_status_rank(text) from public, anon, authenticated;
revoke execute on function public.outbound_messages_guard() from public, anon, authenticated;
revoke execute on function public.sms_normalize_phone(text) from public, anon, authenticated;
revoke execute on function public.sms_day_start() from public, anon, authenticated;
revoke execute on function public.sms_enabled_for(uuid) from public, anon, authenticated;
revoke execute on function public.sms_assert_enabled(uuid) from public, anon, authenticated;
revoke execute on function public.sms_assert_capacity(uuid, integer) from public, anon, authenticated;
revoke execute on function public.sms_is_opted_out(uuid, text) from public, anon, authenticated;
revoke execute on function public.sms_enqueue_core(uuid, uuid, text, text, text, text, uuid) from public, anon, authenticated;
revoke execute on function public.sms_settings_public(uuid) from public, anon, authenticated;
revoke execute on function public.sms_audience_rows(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.sms_audience_label(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.sms_audience_counts(uuid, jsonb) from public, anon, authenticated;

revoke execute on function public.sms_settings_save(uuid, jsonb, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.sms_webhook_secret_set(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.sms_test_enqueue(uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.sms_announcement_send(uuid, jsonb, text, text, text) from public, anon, authenticated;
revoke execute on function public.reminder_sms_prepare(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text) from public, anon, authenticated;
revoke execute on function public.sms_opt_out_add(uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.sms_opt_out_remove(uuid, uuid, text) from public, anon, authenticated;
revoke execute on function public.sms_worker_claim(uuid, integer) from public, anon, authenticated;
revoke execute on function public.sms_worker_result(uuid, boolean, text, text, boolean) from public, anon, authenticated;
revoke execute on function public.sms_worker_poll_list(uuid, integer) from public, anon, authenticated;
revoke execute on function public.sms_status_report(uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.sms_webhook_lookup(uuid) from public, anon, authenticated;
grant execute on function public.sms_settings_save(uuid, jsonb, text, text, text, text) to service_role;
grant execute on function public.sms_webhook_secret_set(uuid, text, text) to service_role;
grant execute on function public.sms_test_enqueue(uuid, text, text, text) to service_role;
grant execute on function public.sms_announcement_send(uuid, jsonb, text, text, text) to service_role;
grant execute on function public.reminder_sms_prepare(uuid, uuid) to service_role;
grant execute on function public.reminder_sms_enqueue(uuid, uuid, text, bigint, text, text) to service_role;
grant execute on function public.sms_opt_out_add(uuid, text, text, text) to service_role;
grant execute on function public.sms_opt_out_remove(uuid, uuid, text) to service_role;
grant execute on function public.sms_worker_claim(uuid, integer) to service_role;
grant execute on function public.sms_worker_result(uuid, boolean, text, text, boolean) to service_role;
grant execute on function public.sms_worker_poll_list(uuid, integer) to service_role;
grant execute on function public.sms_status_report(uuid, text, text, text) to service_role;
grant execute on function public.sms_webhook_lookup(uuid) to service_role;

revoke execute on function public.sms_settings_get() from public, anon, authenticated;
revoke execute on function public.sms_status() from public, anon, authenticated;
revoke execute on function public.sms_announcement_preview(jsonb) from public, anon, authenticated;
revoke execute on function public.sms_opt_out_list(text, integer, integer) from public, anon, authenticated;
revoke execute on function public.sms_message_list(date, date, text, text, text, integer, integer) from public, anon, authenticated;
grant execute on function public.sms_settings_get() to authenticated;
grant execute on function public.sms_status() to authenticated;
grant execute on function public.sms_announcement_preview(jsonb) to authenticated;
grant execute on function public.sms_opt_out_list(text, integer, integer) to authenticated;
grant execute on function public.sms_message_list(date, date, text, text, text, integer, integer) to authenticated;
