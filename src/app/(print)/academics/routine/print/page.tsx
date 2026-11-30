import { redirect } from "next/navigation";
import { PrintButton } from "@/components/money/print-button";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { RoutineSheet } from "@/modules/routine/components/routine-sheet";
import { WeekTable } from "@/modules/routine/components/week-table";
import { gridQuerySchema } from "@/modules/routine/schemas";
import { routineGrid } from "@/modules/routine/server/routine";

export const metadata = { title: "Class routine · SchoolFlow" };
export const dynamic = "force-dynamic";

/** A4 print of one class section's week (C2, D-121): every user of the school. */
export default async function ClassRoutinePrint({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const query = gridQuerySchema.safeParse(await searchParams);
  if (!query.success) return <p>Choose the class on the Class Routine page.</p>;
  const { yearId, classId, sectionId } = query.data;
  const [grid, cls, section, year] = await Promise.all([
    routineGrid(supabase, query.data),
    supabase.from("classes").select("name").eq("id", classId).maybeSingle(),
    sectionId
      ? supabase.from("sections").select("name").eq("id", sectionId).maybeSingle()
      : Promise.resolve({ data: null }),
    supabase.from("academic_years").select("label_bs").eq("id", yearId).maybeSingle(),
  ]);
  const names = {
    className: cls.data?.name ?? null,
    sectionName: section.data?.name ?? null,
    year: year.data?.label_bs ?? null,
  };
  if (!grid || !names.className) return <p>This class was not found.</p>;
  return (
    <>
      <PrintButton />
      <RoutineSheet
        school={me.school.name}
        title={`Class routine · ${names.className}${names.sectionName ? ` ${names.sectionName}` : ""}`}
        subtitle={names.year ? `Academic year ${names.year}` : ""}
      >
        {grid.slots.length === 0 ? (
          <p>No periods yet.</p>
        ) : (
          <WeekTable
            compact
            cells={grid.slots.map((slot) => ({
              ...slot,
              title: slot.subject_name,
              detail: slot.teacher_name,
            }))}
          />
        )}
      </RoutineSheet>
    </>
  );
}
