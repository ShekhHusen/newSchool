import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { rollAutoSchema } from "@/modules/exams/numbers";
import { autoAssignRolls } from "@/modules/exams/server/numbers";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/roll-numbers/auto-assign `{ yearId, classId, sectionId }` (O, M): numbers the
 * section's active students 1..n by name. Idempotent; returns how many rolls changed.
 */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = rollAutoSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const changed = await autoAssignRolls(auth.actor, parsed.data);
    return NextResponse.json({ data: { changed } }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
