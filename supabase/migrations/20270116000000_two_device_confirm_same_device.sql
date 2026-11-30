-- D-148 fix: the same values saved again by the same user move client_marked_at forward on
-- ANY device, not only on another one.
-- Case: phone 09:00 Present (synced), PC 09:05 Absent waiting offline, phone 09:10 Present
-- again (the same value, skipped). Before this fix the stored time stayed 09:00 because
-- the phone had written the row, so the PC's 09:05 Absent won later although the teacher's
-- last action was Present at 09:10. Now the 09:10 confirmation is kept and the PC's mark
-- comes back as "Your other device saved a newer mark".
-- An older retry never moves the time back (the stamp must be later). The function keeps
-- its name and arguments (no caller changes, grants stay); the mark itself never changes.

create or replace function public.confirms_on_other_device(
  p_actor uuid, p_device uuid, p_stamp timestamptz,
  p_stored_by uuid, p_stored_device uuid, p_stored_at timestamptz)
returns boolean
language sql
immutable
set search_path = ''
as $$
  -- p_stored_device is kept in the signature (unchanged callers); any device of the same
  -- user confirms a later time.
  select p_device is not null and p_stored_by = p_actor
     and (p_stored_at is null or p_stamp > p_stored_at);
$$;

revoke execute on function public.confirms_on_other_device(uuid, uuid, timestamptz, uuid, uuid, timestamptz)
  from public, anon, authenticated;
