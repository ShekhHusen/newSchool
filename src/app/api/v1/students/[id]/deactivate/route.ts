import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { deactivateSchema } from "@/modules/students/schemas";
import { STUDENT_EDITORS } from "@/modules/students/server/roles";
import { deactivateStudent } from "@/modules/students/server/students";

export const dynamic = "force-dynamic";

/** POST /api/v1/students/:id/deactivate `{ reason, date, note?, tcNo? }` (O, M); audited. */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This student was not found.");
  const parsed = deactivateSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await deactivateStudent(auth.actor, id.data, parsed.data);
    return NextResponse.json(
      { data: { status: "inactive" } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
