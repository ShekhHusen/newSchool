-- D-158: the SMS worker runs every minute (Vercel Cron) and may overlap with the GitHub
-- fallback. sms_worker_claim() already takes rows with FOR UPDATE SKIP LOCKED and a
-- 2-minute lease, so two runs never claim the same row at the same time. The gap: a run that
-- is still sending after its lease ended lets the next run claim (and send) the same row
-- again. The worker now stops starting sends after 60 seconds and gives the unsent rows
-- back with this function, so a lease never ends while its row may still be sent.

create or replace function public.sms_worker_release(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer;
begin
  update public.outbound_messages m
  set locked_until = null, attempts = greatest(m.attempts - 1, 0)
  where m.id = any(coalesce(p_ids, '{}')) and m.status = 'queued'
    and m.locked_until is not null and m.locked_until > now();
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke execute on function public.sms_worker_release(uuid[]) from public, anon, authenticated;
grant execute on function public.sms_worker_release(uuid[]) to service_role;
