-- T7.1 backup fingerprint (D-139). Read-only. One JSON line describing the database so a
-- restored copy can be compared with the source:
--   tables      row count of every table in the public and auth schemas
--   schools     per school: ledger debit and credit totals (must be equal = trial balance),
--               the number of journal lines, and an md5 of every account's balance
--   objects     counts of functions, policies and triggers in public, and an md5 of the
--               EXECUTE grants of public functions to anon / authenticated / service_role
--               (D-072: a restore must keep the closed-by-default grants)
-- The backup job runs it in the same snapshot as pg_dump; the drill runs it on the restore.
-- Fake or real data never leaves in clear: the JSON holds counts, totals and hashes only.
select json_build_object(
  'version', 1,
  'tables', (
    select json_object_agg(t.schemaname || '.' || t.tablename,
      (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', t.schemaname, t.tablename),
        false, true, '')))[1]::text::bigint order by t.schemaname, t.tablename)
    from pg_tables t where t.schemaname in ('public', 'auth')),
  'schools', (
    select coalesce(json_agg(json_build_object(
        'school_id', s.id,
        'debit_paisa', coalesce(l.debit, 0),
        'credit_paisa', coalesce(l.credit, 0),
        'balanced', coalesce(l.debit, 0) = coalesce(l.credit, 0),
        'journal_lines', coalesce(l.lines, 0),
        'accounts_md5', coalesce(b.hash, md5('')))
      order by s.id), '[]'::json)
    from public.schools s
    left join lateral (
      select sum(j.debit_paisa)::bigint as debit, sum(j.credit_paisa)::bigint as credit, count(*)::bigint as lines
      from public.journal_lines j where j.school_id = s.id) l on true
    left join lateral (
      select md5(string_agg(x.account_id::text || ':' || x.balance::text, ',' order by x.account_id)) as hash
      from (select j.account_id, sum(j.debit_paisa - j.credit_paisa) as balance
            from public.journal_lines j where j.school_id = s.id group by j.account_id) x) b on true),
  'objects', json_build_object(
    'functions', (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace),
    'policies', (select count(*) from pg_policies where schemaname = 'public'),
    'triggers', (select count(*) from pg_trigger g join pg_class c on c.oid = g.tgrelid
                 where c.relnamespace = 'public'::regnamespace and not g.tgisinternal),
    'grants_md5', (select md5(string_agg(p.oid::regprocedure::text || ':' ||
                     has_function_privilege('anon', p.oid, 'EXECUTE')::text ||
                     has_function_privilege('authenticated', p.oid, 'EXECUTE')::text ||
                     has_function_privilege('service_role', p.oid, 'EXECUTE')::text, ',' order by p.oid::regprocedure::text))
                   from pg_proc p where p.pronamespace = 'public'::regnamespace))
)::text;
