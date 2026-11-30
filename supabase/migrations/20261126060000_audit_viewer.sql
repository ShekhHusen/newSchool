-- T1.5 Audit trail viewer (SECURITY §7: only the Owner reads the audit log).
-- list_audit_logs(): newest first, keyset on (at, id), filters by Nepal date range,
-- user, action, table and text; total over the whole filter. Owner check inside.
-- audit_filter_options(): the actions and tables that occur, for the filter lists.
-- Reading the log is not itself audited (owner's answer to the T1.5 Field Sheet).

create or replace function public.list_audit_logs(
  p_from date,
  p_to date,
  p_user uuid default null,
  p_action text default null,
  p_table text default null,
  p_q text default null,
  p_limit integer default 50,
  p_after_at timestamptz default null,
  p_after_id bigint default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.auth_school_id();
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_from timestamptz := p_from::timestamp at time zone 'Asia/Kathmandu';
  v_to timestamptz := (p_to + 1)::timestamp at time zone 'Asia/Kathmandu';
begin
  if v_school is null or not public.has_role('owner') then
    return null;
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'give a valid date range' using errcode = '22023';
  end if;
  return (
    with filtered as (
      select a.*
      from public.audit_logs a
      where a.school_id = v_school
        and a.at >= v_from and a.at < v_to
        and (p_user is null or a.user_id = p_user)
        and (p_action is null or a.action = p_action)
        and (p_table is null or a.table_name = p_table)
        and (v_q is null
             or a.record_id ilike '%' || v_q || '%'
             or a.before::text ilike '%' || v_q || '%'
             or a.after::text ilike '%' || v_q || '%')
    ),
    page as (
      select f.*
      from filtered f
      where p_after_at is null or (f.at, f.id) < (p_after_at, p_after_id)
      order by f.at desc, f.id desc
      limit v_limit + 1
    )
    select jsonb_build_object(
      'rows', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', pg.id,
          'at', pg.at,
          'userId', pg.user_id,
          'userName', coalesce(p.full_name || ' (' || p.username || ')', case when pg.user_id is null then 'System' else 'Unknown user' end),
          'action', pg.action,
          'table', pg.table_name,
          'recordId', pg.record_id,
          'before', pg.before,
          'after', pg.after,
          'ip', pg.ip
        ) order by pg.at desc, pg.id desc)
        from (select * from page order by at desc, id desc limit v_limit) pg
        left join public.profiles p on p.user_id = pg.user_id), '[]'::jsonb),
      'hasMore', (select count(*) from page) > v_limit,
      'total', (select count(*) from filtered)
    )
  );
end;
$$;

create or replace function public.audit_filter_options()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.has_role('owner') then jsonb_build_object(
    'actions', coalesce((select jsonb_agg(x.action order by x.action) from (
      select distinct a.action from public.audit_logs a where a.school_id = public.auth_school_id()) x), '[]'::jsonb),
    'tables', coalesce((select jsonb_agg(x.table_name order by x.table_name) from (
      select distinct a.table_name from public.audit_logs a where a.school_id = public.auth_school_id()) x), '[]'::jsonb)
  ) end;
$$;

-- Supports the user filter together with the time order.
create index audit_logs_school_user_at_idx on public.audit_logs (school_id, user_id, at desc, id desc);

revoke execute on function public.list_audit_logs(date, date, uuid, text, text, text, integer, timestamptz, bigint)
  from public, anon;
revoke execute on function public.audit_filter_options() from public, anon;
grant execute on function public.list_audit_logs(date, date, uuid, text, text, text, integer, timestamptz, bigint)
  to authenticated;
grant execute on function public.audit_filter_options() to authenticated;
