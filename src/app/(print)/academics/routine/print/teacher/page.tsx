import { redirect } from "next/navigation";
import { PrintButton } from "@/components/money/print-button";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { RoutineSheet } from "@/modules/routine/components/routine-sheet";
import { WeekTable } from "@/modules/routine/components/week-table";
import { teacherWeekQuerySchema } from "@/modules/routine/schemas";
import { teacherWeek } from "@/modules/routine/server/routine";

export const metadata = { title: "Teacher routine · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * A4 print of one teacher's week (C2, D-121). A Teacher prints only their own; Owner
 * and Manager any teacher (the database checks it).
 */
export default async function TeacherRoutinePrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const query = teacherWeekQuerySchema.safeParse(await searchParams);
  if (!query.success) return <p>Choose the teacher on the Class Routine page.</p>;
  const [week, year] = await Promise.all([
    teacherWeek(supabase, query.data),
    supabase.from("academic_years").select("label_bs").eq("id", query.data.yearId).maybeSingle(),
  ]);
  if (!week) return <p>You cannot print this routine.</p>;
  return (
    <>
      <PrintButton />
      <RoutineSheet
        school={me.school.name}
        title={`Teacher routine · ${week.teacher.full_name}`}
        subtitle={year.data?.label_bs ? `Academic year ${year.data.label_bs}` : ""}
      >
        {week.slots.length === 0 ? (
          <p>No periods yet.</p>
        ) : (
          <WeekTable
            compact
            cells={week.slots.map((slot) => ({
              ...slot,
              title: slot.subject_name,
              detail: `${slot.class_name}${slot.section_name ? ` ${slot.section_name}` : ""}`,
            }))}
          />
        )}
      </RoutineSheet>
    </>
  );
}
