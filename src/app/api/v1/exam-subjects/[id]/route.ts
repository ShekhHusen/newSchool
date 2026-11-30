import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { examSubjectSaveSchema } from "@/modules/exams/schemas";
import { removeExamSubject, saveExamSubject } from "@/modules/exams/server/exams";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };
type Context = { params: Promise<{ id: string }> };

/**
 * PUT /api/v1/exam-subjects/:id `{ credit_hours, paper_date, components }` (O, M):
 * Marks Setup of one subject of an exam; results use these full and pass marks.
 */
export async function PUT(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This subject was not found.");
  const parsed = examSubjectSaveSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await saveExamSubject(auth.actor, id.data, parsed.data);
    return NextResponse.json({ data: { saved: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}

/** DELETE /api/v1/exam-subjects/:id (O, M): take the subject out of this exam. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This subject was not found.");
  try {
    await removeExamSubject(auth.actor, id.data);
    return NextResponse.json({ data: { removed: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
