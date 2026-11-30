-- T7.7 go-live support (D-145, owner's choice 2026-11-28: in-app "Report a problem").
-- Any signed-in staff member reports a problem from the page they are on (the page path is
-- added); the Owner sees every request of the school, sets the status (open → in progress
-- → fixed / closed) and writes what was done; everyone else sees their own requests. The
-- maintainer reads them with the Owner (or as an Owner-provided login). Numbered per school
-- (SUP-1, SUP-2 …). Writes go through the service role with the actor; every change is
-- audited. Text only: the form asks not to type passwords or personal details.

create table public.support_requests (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  request_no integer not null,
  page text check (page is null or (length(page) <= 200 and page ~ '^/')),
  summary text not null check (length(btrim(summary)) between 5 and 150),
  details text check (details is null or length(details) <= 2000),
  urgency text not null default 'normal' check (urgency in ('blocking', 'normal')),
  status text not null default 'open' check (status in ('open', 'in_progress', 'fixed', 'closed')),
  resolution text check (resolution is null or length(resolution) <= 1000),
  created_by uuid not null references auth.users (id),
  created_at timestamptz not null default now(),
  updated_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint support_requests_no_key unique (school_id, request_no)
);
create index support_requests_school_status_idx on public.support_requests (school_id, status, created_at desc);
create index support_requests_created_by_idx on public.support_requests (created_by);
create index support_requests_updated_by_idx on public.support_requests (updated_by);

alter table public.support_requests enable row level security;
revoke all on public.support_requests from public, anon, authenticated;
grant select, insert, update on public.support_requests to service_role;
-- No direct app access: support_request_list() checks the role inside.

-- ---------------------------------------------------------------------------
-- Writes (service role; actor checked inside)
-- ---------------------------------------------------------------------------
create or replace function public.support_request_create(
  p_actor uuid, p_page text, p_summary text, p_details text, p_urgency text, p_ip text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager', 'accountant', 'teacher']::public.app_role[]);
  v_no integer;
  v_id uuid;
begin
  if length(btrim(coalesce(p_summary, ''))) not between 5 and 150 then
    raise exception 'write what went wrong in 5 to 150 characters' using errcode = '22023';
  end if;
  if length(coalesce(p_details, '')) > 2000 then
    raise exception 'the details are at most 2000 characters' using errcode = '22023';
  end if;
  if coalesce(p_urgency, 'normal') not in ('blocking', 'normal') then
    raise exception 'unknown urgency' using errcode = '22023';
  end if;
  if p_page is not null and (length(p_page) > 200 or p_page !~ '^/') then
    raise exception 'the page is a path of this site' using errcode = '22023';
  end if;
  -- Numbers per school without gaps under concurrency: lock the school's row.
  perform 1 from public.schools where id = v_school for update;
  select coalesce(max(request_no), 0) + 1 into v_no from public.support_requests where school_id = v_school;
  insert into public.support_requests (school_id, request_no, page, summary, details, urgency, created_by, updated_by)
  values (v_school, v_no, p_page, btrim(p_summary), nullif(btrim(coalesce(p_details, '')), ''),
          coalesce(p_urgency, 'normal'), p_actor, p_actor)
  returning id into v_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'create', 'support_requests', v_id::text, null,
          jsonb_build_object('request_no', v_no, 'urgency', coalesce(p_urgency, 'normal'), 'page', p_page), p_ip);
  return jsonb_build_object('id', v_id, 'requestNo', v_no);
end;
$$;

-- The Owner moves a request on and says what was done (needed for fixed / closed).
create or replace function public.support_request_update(
  p_actor uuid, p_id uuid, p_status text, p_resolution text default null, p_ip text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_before public.support_requests;
begin
  if p_status not in ('open', 'in_progress', 'fixed', 'closed') then
    raise exception 'unknown status' using errcode = '22023';
  end if;
  if length(coalesce(p_resolution, '')) > 1000 then
    raise exception 'the note is at most 1000 characters' using errcode = '22023';
  end if;
  if p_status in ('fixed', 'closed') and length(btrim(coalesce(p_resolution, ''))) < 3 then
    raise exception 'write what was done before marking it fixed or closed' using errcode = '22023';
  end if;
  select * into v_before from public.support_requests where id = p_id and school_id = v_school for update;
  if not found then
    raise exception 'support request not found' using errcode = 'P0002';
  end if;
  update public.support_requests
  set status = p_status, resolution = nullif(btrim(coalesce(p_resolution, '')), ''),
      updated_by = p_actor, updated_at = now()
  where id = p_id;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'update', 'support_requests', p_id::text,
          jsonb_build_object('status', v_before.status, 'resolution', v_before.resolution),
          jsonb_build_object('status', p_status, 'resolution', nullif(btrim(coalesce(p_resolution, '')), '')), p_ip);
end;
$$;

revoke execute on function public.support_request_create(uuid, text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.support_request_update(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.support_request_create(uuid, text, text, text, text, text) to service_role;
grant execute on function public.support_request_update(uuid, uuid, text, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- Read (signed-in): the Owner sees the school's requests, anyone else their own.
-- p_status: null = all, 'active' = open + in progress, or one status. Paged, newest
-- first; blocking ones first among the active. Counts over the whole filter.
-- ---------------------------------------------------------------------------
create or replace function public.support_request_list(
  p_status text default 'active', p_limit integer default 25, p_offset integer default 0
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with me as (
    select public.auth_school_id() as school, auth.uid() as uid, public.has_role('owner') as owner
  ),
  f as (
    select s.*, c.full_name as created_by_name, u.full_name as updated_by_name
    from public.support_requests s
    cross join me
    left join public.profiles c on c.user_id = s.created_by
    left join public.profiles u on u.user_id = s.updated_by
    where s.school_id = me.school
      and (me.owner or s.created_by = me.uid)
      and (p_status is null
           or (p_status = 'active' and s.status in ('open', 'in_progress'))
           or s.status = p_status)
  )
  select case when (select school from me) is null then null else jsonb_build_object(
    'owner', (select owner from me),
    'total', (select count(*) from f),
    'blocking', (select count(*) from f where urgency = 'blocking' and status in ('open', 'in_progress')),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'requestNo', x.request_no, 'page', x.page, 'summary', x.summary, 'details', x.details,
        'urgency', x.urgency, 'status', x.status, 'resolution', x.resolution,
        'createdBy', x.created_by_name, 'createdAt', x.created_at,
        'updatedBy', x.updated_by_name, 'updatedAt', x.updated_at)
        order by x.active desc, x.blocking desc, x.created_at desc)
      from (select f.*, f.status in ('open', 'in_progress') as active,
                   f.urgency = 'blocking' and f.status in ('open', 'in_progress') as blocking
            from f
            order by f.status in ('open', 'in_progress') desc,
                     (f.urgency = 'blocking' and f.status in ('open', 'in_progress')) desc, f.created_at desc
            offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 100)) x), '[]'::jsonb)) end;
$$;

revoke execute on function public.support_request_list(text, integer, integer) from public, anon;
grant execute on function public.support_request_list(text, integer, integer) to authenticated;

