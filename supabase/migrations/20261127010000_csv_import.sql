-- T1.9 CSV import for students and employees (PRD FR-7, ARCHITECTURE §10).
-- The app parses the file, maps columns, validates every row and shows a dry-run
-- report. A real import calls one of these functions with the validated rows: all rows
-- go in one transaction (all or nothing), each through the normal save function (same
-- checks and audit), and a row whose number or code already exists is skipped, so
-- re-importing a clean file creates no duplicates. One extra audit row records the run.

create or replace function public.student_import(p_actor uuid, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
  v_created integer := 0;
  v_skipped integer := 0;
begin
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then
    raise exception 'give at most 5000 rows' using errcode = '22023';
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    if exists (select 1 from public.students
               where school_id = v_school and lower(student_no) = lower(btrim(v_row #>> '{values,student_no}'))) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    perform public.student_save(p_actor, null, v_row -> 'values',
      coalesce(v_row -> 'guardians', '[]'::jsonb), p_ip);
    v_created := v_created + 1;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'import', 'students', null, null,
          jsonb_build_object('rows', jsonb_array_length(p_rows), 'created', v_created, 'skipped', v_skipped), p_ip);
  return jsonb_build_object('created', v_created, 'skipped', v_skipped);
end;
$$;

create or replace function public.employee_import(p_actor uuid, p_rows jsonb, p_ip text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_row jsonb;
  v_created integer := 0;
  v_skipped integer := 0;
begin
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then
    raise exception 'give at most 5000 rows' using errcode = '22023';
  end if;
  for v_row in select * from jsonb_array_elements(p_rows) loop
    if exists (select 1 from public.employees
               where school_id = v_school and deleted_at is null
                 and lower(code) = lower(btrim(v_row ->> 'code'))) then
      v_skipped := v_skipped + 1;
      continue;
    end if;
    perform public.employee_save(p_actor, null, v_row, p_ip);
    v_created := v_created + 1;
  end loop;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, 'import', 'employees', null, null,
          jsonb_build_object('rows', jsonb_array_length(p_rows), 'created', v_created, 'skipped', v_skipped), p_ip);
  return jsonb_build_object('created', v_created, 'skipped', v_skipped);
end;
$$;

-- Existing student numbers / employee codes among the given ones (dry-run "would skip").
create or replace function public.import_existing_keys(p_kind text, p_keys text[])
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when not (public.has_role('owner') or public.has_role('manager')) then null
    when p_kind = 'students' then (
      select coalesce(array_agg(lower(s.student_no)), '{}') from public.students s
      where s.school_id = public.auth_school_id()
        and lower(s.student_no) = any (select lower(k) from unnest(p_keys) k))
    when p_kind = 'employees' then (
      select coalesce(array_agg(lower(e.code)), '{}') from public.employees e
      where e.school_id = public.auth_school_id() and e.deleted_at is null
        and lower(e.code) = any (select lower(k) from unnest(p_keys) k))
  end;
$$;

revoke execute on function public.student_import(uuid, jsonb, text) from public, anon, authenticated;
revoke execute on function public.employee_import(uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.student_import(uuid, jsonb, text) to service_role;
grant execute on function public.employee_import(uuid, jsonb, text) to service_role;
revoke execute on function public.import_existing_keys(text, text[]) from public, anon;
grant execute on function public.import_existing_keys(text, text[]) to authenticated;
