import Link from "@/components/ui/app-link";
import { redirect } from "next/navigation";
import { z } from "zod";
import { PrintButton } from "@/components/money/print-button";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { MARKSHEET_ORDER, MarksheetSheet } from "@/components/results/marksheet-sheet";
import { getSchool } from "@/modules/organization/server/school";
import {
  MARKSHEET_CHUNK,
  componentColumns,
  marksheetQuerySchema,
} from "@/modules/results/marksheet";
import { marksheetPrint } from "@/modules/results/server/results";

export const metadata = { title: "Marksheets · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * A4 marksheets (terminal) or report cards (yearly) of one PUBLISHED result, one student
 * per page, 25 per part (GRADING §5, D-114). Every figure comes from the database as
 * stored at publishing; nothing is calculated here. Owner and Manager (module guard and
 * database); each print is audited.
 */
export default async function MarksheetsPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  if (!(await fetchMe(supabase))) redirect("/login");
  const id = z.uuid().safeParse((await params).id);
  const query = marksheetQuerySchema.safeParse(await searchParams);
  if (!id.success || !query.success) return <p>This result was not found.</p>;
  const { sectionId, studentId, chunk } = query.data;
  const [batch, school] = await Promise.all([
    marksheetPrint(supabase, id.data, {
      sectionId,
      studentId,
      offset: chunk * MARKSHEET_CHUNK,
      limit: MARKSHEET_CHUNK,
    }),
    getSchool(supabase),
  ]);
  if (!batch) return <p>Only published results can be printed.</p>;
  const parts = Math.max(1, Math.ceil(batch.total / MARKSHEET_CHUNK));
  const next = new URLSearchParams({ chunk: String(chunk + 1) });
  if (sectionId) next.set("sectionId", sectionId);
  const columns = componentColumns(batch.students, MARKSHEET_ORDER);
  const signature = school?.imageUrls.signature_path ?? null;
  return (
    <div>
      <div className="mb-3 flex items-center justify-between gap-2 print:hidden">
        <p className="text-sm">
          {batch.total} {batch.publication.kind === "year" ? "report cards" : "marksheets"} · part{" "}
          {chunk + 1} of {parts}
          {chunk + 1 < parts && (
            <>
              {" · "}
              <Link className="text-primary underline" href={`?${next.toString()}`}>
                Next part
              </Link>
            </>
          )}
        </p>
        <PrintButton />
      </div>
      {batch.students.map((student) => (
        <MarksheetSheet
          key={student.student_id}
          batch={batch}
          student={student}
          columns={columns}
          signature={signature}
          estd={school?.established_year ?? null}
        />
      ))}
    </div>
  );
}
