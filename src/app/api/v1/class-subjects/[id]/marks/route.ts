import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { classSubjectMarksSchema } from "@/modules/grading/components";
import { saveClassSubjectMarks } from "@/modules/grading/server/grading";

export const dynamic = "force-dynamic";

/**
 * PUT /api/v1/class-subjects/:id/marks `{ credit_hours, components }` (O, M): full and
 * pass marks per component and the one credit-hour value of this subject row.
 */
export async function PUT(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This record was not found.");
  const parsed = classSubjectMarksSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await saveClassSubjectMarks(auth.actor, id.data, parsed.data);
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
