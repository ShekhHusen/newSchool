-- Perf phase 2 (owner's request 2026-11-29): the same rule, checked once per statement.
-- These 13 read policies were `school_id = auth_school_id()`. Postgres then calls the
-- function for every row it looks at: in list_students (2,000 students) the planner
-- joins classes and sections 2,000 times each and auth_school_id() ran 4,014 times in
-- one call (EXPLAIN ANALYZE, docs/PERF.md §5.3). As `(select public.auth_school_id())`
-- it runs once per statement (an InitPlan) and the result is the same: the function is
-- STABLE and reads only the signed-in user's own profile, which cannot change during one
-- statement. Who may read what is unchanged: same table, command (SELECT), role
-- (authenticated) and condition. Only these exact one-condition policies are touched;
-- every other policy stays as it is.

alter policy academic_years_select on public.academic_years using (school_id = (select public.auth_school_id()));
alter policy class_routines_select on public.class_routines using (school_id = (select public.auth_school_id()));
alter policy class_subject_components_select on public.class_subject_components using (school_id = (select public.auth_school_id()));
alter policy class_subjects_select on public.class_subjects using (school_id = (select public.auth_school_id()));
alter policy class_teachers_select on public.class_teachers using (school_id = (select public.auth_school_id()));
alter policy classes_select on public.classes using (school_id = (select public.auth_school_id()));
alter policy fiscal_years_select on public.fiscal_years using (school_id = (select public.auth_school_id()));
alter policy form_field_settings_select on public.form_field_settings using (school_id = (select public.auth_school_id()));
alter policy grading_bands_select on public.grading_bands using (school_id = (select public.auth_school_id()));
alter policy grading_settings_select on public.grading_settings using (school_id = (select public.auth_school_id()));
alter policy school_settings_select on public.school_settings using (school_id = (select public.auth_school_id()));
alter policy sections_select on public.sections using (school_id = (select public.auth_school_id()));
alter policy subjects_select on public.subjects using (school_id = (select public.auth_school_id()));
