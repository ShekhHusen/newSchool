-- Security hardening S3 (D-154): data reduction for the login tables.
-- - login_attempts older than 90 days are deleted. Never less than 30 days: the known
--   place of D-153 looks back 30 days for a successful sign-in.
-- - login_locks rows that are no longer active (expired, or unlocked) are deleted once
--   they ended more than 24 hours ago. An active lock is never deleted. The 24 hours
--   keep the unlock / lock-end marks that the counts of D-153 start from (window at
--   most 60 minutes, lock at most 120 minutes, settings).
-- Called daily by POST /api/v1/maintenance/daily (service role). p_school limits the
-- run to one school's rows; null cleans every school and the rows of unknown names.

create index login_attempts_at_idx on public.login_attempts (at);

create or replace function public.login_housekeeping(
  p_school uuid default null,
  p_attempt_days integer default 90,
  p_lock_keep_hours integer default 24
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attempts integer;
  v_locks integer;
begin
  if p_attempt_days is null or p_attempt_days < 30 then
    raise exception 'login attempts are kept at least 30 days (known place, D-153)'
      using errcode = '22023';
  end if;
  if p_lock_keep_hours is null or p_lock_keep_hours < 24 then
    raise exception 'ended login locks are kept at least 24 hours' using errcode = '22023';
  end if;

  delete from public.login_attempts a
  where a.at < now() - make_interval(days => p_attempt_days)
    and (p_school is null or a.school_id = p_school);
  get diagnostics v_attempts = row_count;

  delete from public.login_locks l
  where (l.unlocked_at is not null or l.locked_until <= now())
    and least(l.locked_until, coalesce(l.unlocked_at, l.locked_until))
        < now() - make_interval(hours => p_lock_keep_hours)
    and (p_school is null or l.school_id = p_school);
  get diagnostics v_locks = row_count;

  return jsonb_build_object('attemptsDeleted', v_attempts, 'locksDeleted', v_locks,
                            'attemptDays', p_attempt_days, 'lockKeepHours', p_lock_keep_hours);
end;
$$;

revoke execute on function public.login_housekeeping(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.login_housekeeping(uuid, integer, integer) to service_role;
