-- T3.9 Year-end rollover (ARCHITECTURE §16; D-034, D-039, D-041; D-117).
-- - Readiness checks that BLOCK the close: a day with entries that is not closed in the
--   Day Book, a salary run not verified, yearly (or terminal-wise) results not published,
--   an unbalanced trial balance.
-- - Promotion plan: published yearly PASS -> next class by display order (the last class
--   -> passed out); FAIL, ABSENT or no result -> stays. Owner or Manager can override a
--   student with a reason.
-- - year_end_close(): Owner only, typed confirmation (the fiscal year label) and a reason.
--   Stores a snapshot (readiness + plan) BEFORE it runs, then promotes / holds back /
--   passes out, closes the fiscal and academic year and makes sure the next ones exist.
--   Nothing is deleted; dues stay in the ledger and carry forward as balances.

alter table public.student_status_history drop constraint if exists student_status_history_event_check;
alter table public.student_status_history add constraint student_status_history_event_check
  check (event in ('admitted', 'deactivated', 'readmitted', 'promoted', 'held_back'));

create table public.promotion_overrides (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  academic_year_id uuid not null references public.academic_years (id),
  student_id uuid not null references public.students (id),
  action text not null check (action in ('promote', 'stay', 'passed_out')),
  to_class_id uuid references public.classes (id),
  reason text not null check (length(btrim(reason)) between 3 and 300),
  set_by uuid references auth.users (id),
  set_at timestamptz not null default now(),
  constraint promotion_overrides_key unique (academic_year_id, student_id)
);
create index promotion_overrides_school_idx on public.promotion_overrides (school_id);
create index promotion_overrides_student_idx on public.promotion_overrides (student_id);
create index promotion_overrides_class_idx on public.promotion_overrides (to_class_id);
create index promotion_overrides_set_by_idx on public.promotion_overrides (set_by);

create table public.year_end_runs (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools (id),
  fiscal_year_id uuid not null references public.fiscal_years (id),
  academic_year_id uuid not null references public.academic_years (id),
  readiness jsonb not null,
  plan jsonb not null,
  result jsonb,
  reason text not null,
  run_by uuid references auth.users (id),
  run_at timestamptz not null default now(),
  constraint year_end_runs_once unique (fiscal_year_id)
);
create index year_end_runs_school_idx on public.year_end_runs (school_id);
create index year_end_runs_academic_idx on public.year_end_runs (academic_year_id);
create index year_end_runs_run_by_idx on public.year_end_runs (run_by);

alter table public.promotion_overrides enable row level security;
alter table public.year_end_runs enable row level security;
revoke all on public.promotion_overrides, public.year_end_runs from public, anon, authenticated;
grant select on public.promotion_overrides, public.year_end_runs to authenticated;
grant select, insert, update, delete on public.promotion_overrides to service_role;
grant select, insert, update on public.year_end_runs to service_role;
create policy promotion_overrides_select on public.promotion_overrides for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));
create policy year_end_runs_select on public.year_end_runs for select to authenticated
  using (school_id = public.auth_school_id() and (public.has_role('owner') or public.has_role('manager')));

-- The academic year with the same dates as the fiscal year (D-026).
create or replace function public.year_end_academic(p_fy public.fiscal_years)
returns public.academic_years
language sql
stable
security definer
set search_path = ''
as $$
  select a.* from public.academic_years a
  where a.school_id = p_fy.school_id and a.start_date = p_fy.start_date;
$$;

-- Readiness of a fiscal year: { ready, checks: [{ key, label, ok, count, sample }] }.
create or replace function public.year_end_readiness(p_school uuid, p_fy uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_fy public.fiscal_years;
  v_ay public.academic_years;
  v_mode text := public.grading_config_for(p_school) #>> '{settings,yearly_mode}';
  v_days integer;
  v_day_sample jsonb;
  v_runs integer;
  v_results integer;
  v_result_sample jsonb;
  v_diff bigint;
  v_checks jsonb;
begin
  select * into v_fy from public.fiscal_years where id = p_fy and school_id = p_school;
  if v_fy.id is null then
    raise exception 'fiscal year not found' using errcode = 'P0002';
  end if;
  v_ay := public.year_end_academic(v_fy);

  select count(*), coalesce(jsonb_agg(d order by d) filter (where n <= 5), '[]'::jsonb)
  into v_days, v_day_sample
  from (select d, row_number() over (order by d) as n
        from (select distinct l.entry_date as d from public.journal_lines l
              where l.school_id = p_school and l.entry_date between v_fy.start_date and v_fy.end_date) x
        where not public.is_day_closed(p_school, x.d)) y;

  select count(*) into v_runs from public.salary_runs
  where school_id = p_school and period_end between v_fy.start_date and v_fy.end_date
    and status in ('draft', 'awaiting_approval');

  if v_mode = 'terminal_only' then
    select count(*), coalesce(jsonb_agg(e.name) filter (where true), '[]'::jsonb) into v_results, v_result_sample
    from public.exams e
    where e.school_id = p_school and e.academic_year_id = v_ay.id and e.kind in ('terminal', 'final')
      and e.status <> 'draft' and not public.exam_is_published(e.id);
  else
    select count(*), coalesce(jsonb_agg(c.name order by c.display_order), '[]'::jsonb) into v_results, v_result_sample
    from public.classes c
    where c.school_id = p_school and c.archived_at is null
      and exists (select 1 from public.students s where s.class_id = c.id and s.status = 'active' and s.deleted_at is null)
      and not exists (select 1 from public.result_publications p where p.class_id = c.id
                      and p.academic_year_id = v_ay.id and p.kind = 'year' and p.status = 'published');
  end if;

  select coalesce(sum(debit_paisa), 0) - coalesce(sum(credit_paisa), 0) into v_diff
  from public.journal_lines where school_id = p_school and entry_date <= v_fy.end_date;

  v_checks := jsonb_build_array(
    jsonb_build_object('key', 'day_book', 'label', 'Every day with entries is closed in the Day Book',
      'ok', v_days = 0, 'count', v_days, 'sample', v_day_sample),
    jsonb_build_object('key', 'salary', 'label', 'Every salary run of the year is verified',
      'ok', v_runs = 0, 'count', v_runs, 'sample', '[]'::jsonb),
    jsonb_build_object('key', 'results',
      'label', case when v_mode = 'terminal_only' then 'Every terminal and final result is published'
                    else 'The yearly result of every class with students is published' end,
      'ok', v_results = 0, 'count', v_results, 'sample', v_result_sample),
    jsonb_build_object('key', 'trial_balance', 'label', 'The trial balance is balanced',
      'ok', v_diff = 0, 'count', abs(v_diff), 'sample', '[]'::jsonb));
  return jsonb_build_object('fiscal_year', v_fy.label_bs, 'status', v_fy.status,
    'ready', not exists (select 1 from jsonb_array_elements(v_checks) c where not (c ->> 'ok')::boolean),
    'checks', v_checks);
end;
$$;

-- Promotion plan of the academic year: one row per active student.
create or replace function public.year_end_plan(p_school uuid, p_year uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with st as (
    select s.id, s.full_name, s.student_no, s.class_id, c.name as class_name, c.display_order,
           s.section_id, sec.name as section_name,
           (select r.result from public.student_results r join public.result_publications p on p.id = r.publication_id
            where r.student_id = s.id and p.academic_year_id = p_year and p.kind = 'year' and p.status = 'published'
            limit 1) as result,
           (select n.id from public.classes n where n.school_id = s.school_id and n.archived_at is null
              and n.display_order > c.display_order order by n.display_order, lower(n.name) limit 1) as next_class_id
    from public.students s
    join public.classes c on c.id = s.class_id
    left join public.sections sec on sec.id = s.section_id
    where s.school_id = p_school and s.status = 'active' and s.deleted_at is null
  ),
  planned as (
    select st.*,
           case when st.result = 'PASS' then case when st.next_class_id is null then 'passed_out' else 'promote' end
                else 'stay' end as default_action,
           o.action as override_action, o.to_class_id as override_class_id, o.reason as override_reason
    from st left join public.promotion_overrides o on o.student_id = st.id and o.academic_year_id = p_year
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', p.id, 'full_name', p.full_name, 'student_no', p.student_no,
      'class_id', p.class_id, 'class_name', p.class_name, 'section_name', p.section_name,
      'result', p.result, 'default_action', p.default_action,
      'override_action', p.override_action, 'override_reason', p.override_reason,
      'action', coalesce(p.override_action, p.default_action),
      'to_class_id', case coalesce(p.override_action, p.default_action)
                       when 'promote' then coalesce(p.override_class_id, p.next_class_id) end,
      'to_class_name', (select n.name from public.classes n where n.id = case coalesce(p.override_action, p.default_action)
                          when 'promote' then coalesce(p.override_class_id, p.next_class_id) end))
    order by p.display_order, lower(p.class_name), lower(coalesce(p.section_name, '')), lower(p.full_name), p.id), '[]'::jsonb)
  from planned p;
$$;

-- Preview (O/M): readiness + plan counts + one page of the plan.
create or replace function public.year_end_preview(p_fy uuid, p_offset integer default 0, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.academic_reader_school();
  v_fy public.fiscal_years;
  v_ay public.academic_years;
  v_plan jsonb;
begin
  if v_school is null then
    return null;
  end if;
  select * into v_fy from public.fiscal_years where id = p_fy and school_id = v_school;
  if v_fy.id is null then
    return null;
  end if;
  v_ay := public.year_end_academic(v_fy);
  v_plan := public.year_end_plan(v_school, v_ay.id);
  return jsonb_build_object(
    'fiscal_year_id', v_fy.id, 'academic_year_id', v_ay.id, 'label', v_fy.label_bs, 'status', v_fy.status,
    'end_date', v_fy.end_date,
    'readiness', public.year_end_readiness(v_school, p_fy),
    'run', (select to_jsonb(r) - 'plan' - 'school_id' from public.year_end_runs r where r.fiscal_year_id = v_fy.id),
    'counts', (select jsonb_build_object(
                 'promote', count(*) filter (where x ->> 'action' = 'promote'),
                 'stay', count(*) filter (where x ->> 'action' = 'stay'),
                 'passed_out', count(*) filter (where x ->> 'action' = 'passed_out'),
                 'overridden', count(*) filter (where x ->> 'override_action' is not null))
               from jsonb_array_elements(v_plan) x),
    'total', jsonb_array_length(v_plan),
    'rows', coalesce((select jsonb_agg(x order by o) from jsonb_array_elements(v_plan) with ordinality t(x, o)
                      where o > greatest(coalesce(p_offset, 0), 0)
                        and o <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 50), 1), 100)),
                     '[]'::jsonb));
end;
$$;

-- Override one student's promotion (O/M, reason). p_action null removes the override.
create or replace function public.promotion_override_set(
  p_actor uuid, p_year uuid, p_student uuid, p_action text, p_to_class uuid, p_reason text, p_ip text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner', 'manager']::public.app_role[]);
  v_before jsonb;
begin
  if not exists (select 1 from public.academic_years where id = p_year and school_id = v_school and status <> 'closed') then
    raise exception 'academic year not found or already closed' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.students where id = p_student and school_id = v_school
                 and status = 'active' and deleted_at is null) then
    raise exception 'student not found' using errcode = 'P0002';
  end if;
  if p_action is not null and (p_action not in ('promote', 'stay', 'passed_out')
       or length(btrim(coalesce(p_reason, ''))) < 3) then
    raise exception 'choose promote, stay or passed out and give a reason' using errcode = '22023';
  end if;
  if p_to_class is not null and (p_action is distinct from 'promote'
       or not exists (select 1 from public.classes where id = p_to_class and school_id = v_school and archived_at is null)) then
    raise exception 'a target class only goes with promote, in this school' using errcode = '22023';
  end if;
  select to_jsonb(o) into v_before from public.promotion_overrides o where academic_year_id = p_year and student_id = p_student;
  if p_action is null then
    delete from public.promotion_overrides where academic_year_id = p_year and student_id = p_student;
  else
    insert into public.promotion_overrides as o (school_id, academic_year_id, student_id, action, to_class_id, reason, set_by)
    values (v_school, p_year, p_student, p_action, p_to_class, btrim(p_reason), p_actor)
    on conflict (academic_year_id, student_id) do update
      set action = excluded.action, to_class_id = excluded.to_class_id, reason = excluded.reason,
          set_by = excluded.set_by, set_at = now();
  end if;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, before, after, ip)
  values (v_school, p_actor, case when p_action is null then 'delete' else 'update' end, 'promotion_overrides',
          p_student::text, v_before - 'school_id',
          case when p_action is null then null else jsonb_build_object('action', p_action, 'to_class_id', p_to_class,
            'reason', btrim(p_reason), 'academic_year_id', p_year) end, p_ip);
end;
$$;

-- The close (Owner, typed confirmation = the fiscal year label, reason).
create or replace function public.year_end_close(
  p_actor uuid, p_fy uuid, p_confirm text, p_reason text, p_ip text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_school uuid := public.actor_school(p_actor, array['owner']::public.app_role[]);
  v_fy public.fiscal_years;
  v_ay public.academic_years;
  v_ready jsonb;
  v_plan jsonb;
  v_run uuid;
  v_row jsonb;
  v_promoted integer := 0;
  v_held integer := 0;
  v_out integer := 0;
begin
  select * into v_fy from public.fiscal_years where id = p_fy and school_id = v_school for update;
  if v_fy.id is null then
    raise exception 'fiscal year not found' using errcode = 'P0002';
  end if;
  if v_fy.status = 'closed' then
    raise exception 'this year is already closed' using errcode = '23514';
  end if;
  if public.kathmandu_today() < v_fy.end_date - 15 then
    raise exception 'the year can be closed from 15 days before its end (%)', v_fy.end_date using errcode = '23514';
  end if;
  if coalesce(btrim(p_confirm), '') <> v_fy.label_bs then
    raise exception 'type the year % to confirm', v_fy.label_bs using errcode = '22023';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'give a reason' using errcode = '22023';
  end if;
  v_ay := public.year_end_academic(v_fy);
  v_ready := public.year_end_readiness(v_school, p_fy);
  if not (v_ready ->> 'ready')::boolean then
    raise exception 'the year is not ready to close: %',
      (select string_agg(c ->> 'label', '; ') from jsonb_array_elements(v_ready -> 'checks') c where not (c ->> 'ok')::boolean)
      using errcode = '23514';
  end if;
  v_plan := public.year_end_plan(v_school, v_ay.id);

  -- Snapshot first (the record of what was planned and why).
  insert into public.year_end_runs (school_id, fiscal_year_id, academic_year_id, readiness, plan, reason, run_by)
  values (v_school, p_fy, v_ay.id, v_ready, v_plan, btrim(p_reason), p_actor)
  returning id into v_run;

  for v_row in select * from jsonb_array_elements(v_plan) loop
    if v_row ->> 'action' = 'promote' then
      update public.students s set class_id = (v_row ->> 'to_class_id')::uuid,
        section_id = (select n.id from public.sections n where n.class_id = (v_row ->> 'to_class_id')::uuid
                        and n.archived_at is null and lower(n.name) = lower(coalesce(v_row ->> 'section_name', ''))),
        roll_no = null, updated_by = p_actor
      where s.id = (v_row ->> 'student_id')::uuid;
      insert into public.student_status_history (school_id, student_id, event, status, note, event_date, class_id,
                                                 created_by)
      values (v_school, (v_row ->> 'student_id')::uuid, 'promoted', 'active',
              'From ' || (v_row ->> 'class_name') || ' to ' || (v_row ->> 'to_class_name'), v_fy.end_date,
              (v_row ->> 'to_class_id')::uuid, p_actor);
      v_promoted := v_promoted + 1;
    elsif v_row ->> 'action' = 'passed_out' then
      perform public.student_deactivate(p_actor, (v_row ->> 'student_id')::uuid, 'passed_out', v_fy.end_date,
        'Passed out at the year end', null, p_ip);
      v_out := v_out + 1;
    else
      insert into public.student_status_history (school_id, student_id, event, status, note, event_date, class_id,
                                                 created_by)
      values (v_school, (v_row ->> 'student_id')::uuid, 'held_back', 'active',
              coalesce(v_row ->> 'override_reason', 'Result ' || coalesce(v_row ->> 'result', 'not published')),
              v_fy.end_date, (v_row ->> 'class_id')::uuid, p_actor);
      v_held := v_held + 1;
    end if;
  end loop;

  update public.fiscal_years set status = 'closed' where id = p_fy;
  update public.academic_years set status = 'closed' where id = v_ay.id;
  perform public.fiscal_year_for(v_school, v_fy.end_date + 1);
  perform public.academic_year_for(v_school, v_fy.end_date + 1);

  update public.year_end_runs set result = jsonb_build_object('promoted', v_promoted, 'held_back', v_held,
    'passed_out', v_out) where id = v_run;
  insert into public.audit_logs (school_id, user_id, action, table_name, record_id, after, ip)
  values (v_school, p_actor, 'year_end_close', 'fiscal_years', p_fy::text,
          jsonb_build_object('label', v_fy.label_bs, 'reason', btrim(p_reason), 'run_id', v_run,
                             'promoted', v_promoted, 'held_back', v_held, 'passed_out', v_out), p_ip);
  return v_run;
end;
$$;

revoke execute on function public.year_end_academic(public.fiscal_years) from public, anon, authenticated;
revoke execute on function public.year_end_readiness(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.year_end_plan(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.year_end_preview(uuid, integer, integer) from public, anon, authenticated;
revoke execute on function public.promotion_override_set(uuid, uuid, uuid, text, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.year_end_close(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.year_end_preview(uuid, integer, integer) to authenticated;
grant execute on function public.promotion_override_set(uuid, uuid, uuid, text, uuid, text, text) to service_role;
grant execute on function public.year_end_close(uuid, uuid, text, text, text) to service_role;
