-- Dev-only demo list for T0.8a (D-066): 5,000 generated rows, nothing stored.
-- Proves server paging (offset and keyset on (entry_date, id)) and whole-filter
-- totals. Only the service role may run it; the /api/dev endpoint is 404 in production.
create or replace function public.dev_demo_entries(
  p_from date,
  p_to date,
  p_q text default null,
  p_limit integer default 50,
  p_offset integer default 0,
  p_after_date date default null,
  p_after_id integer default null
)
returns jsonb
language sql
stable
set search_path = ''
as $$
  with demo as (
    select
      i as id,
      (date '2026-04-14' + ((i * 37) % 365))::date as entry_date,
      'Demo party ' || lpad(i::text, 4, '0') as party,
      ((i * 7919) % 500000 + 100)::bigint as amount_paisa
    from generate_series(1, 5000) as i
  ),
  filtered as (
    select *
    from demo
    where entry_date between p_from and p_to
      and (p_q is null or p_q = '' or party ilike '%' || p_q || '%')
  ),
  page as (
    select *
    from filtered
    where p_after_date is null or (entry_date, id) > (p_after_date, p_after_id)
    order by entry_date, id
    offset case when p_after_date is null then greatest(p_offset, 0) else 0 end
    limit least(greatest(p_limit, 1), 100)
  )
  select jsonb_build_object(
    'rows', coalesce(
      (select jsonb_agg(jsonb_build_object(
          'id', id,
          'entry_date', entry_date,
          'party', party,
          'amount_paisa', amount_paisa::text
        ) order by entry_date, id) from page),
      '[]'::jsonb),
    'total', (select count(*) from filtered),
    'total_paisa', (select coalesce(sum(amount_paisa), 0) from filtered)::text
  );
$$;

revoke all on function public.dev_demo_entries(date, date, text, integer, integer, date, integer)
  from public, anon, authenticated;
grant execute on function public.dev_demo_entries(date, date, text, integer, integer, date, integer)
  to service_role;
