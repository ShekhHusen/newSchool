import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { examStatusSchema } from "@/modules/exams/numbers";
import { setExamStatus } from "@/modules/exams/server/numbers";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/exams/:id/status `{ status }`: draft -> open (O, M) locks the symbol
 * numbers; open -> draft is for the Owner only. Audited.
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This exam was not found.");
  const parsed = examStatusSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await setExamStatus(auth.actor, id.data, parsed.data.status);
    return NextResponse.json(
      { data: { status: parsed.data.status } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
