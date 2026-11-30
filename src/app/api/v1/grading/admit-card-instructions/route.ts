import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { MANAGERS } from "@/modules/academics/server/route-factory";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { instructionsSchema } from "@/modules/exams/numbers";
import { saveInstructions } from "@/modules/exams/server/numbers";

export const dynamic = "force-dynamic";

/** PUT /api/v1/grading/admit-card-instructions `{ text }` (O, M): text printed on admit cards. */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = instructionsSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await saveInstructions(auth.actor, parsed.data.text);
    return NextResponse.json(
      { data: { saved: true } },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
