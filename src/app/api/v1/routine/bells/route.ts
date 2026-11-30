import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { MANAGERS, headers } from "@/modules/results/server/route-helpers";
import { bellsSchema } from "@/modules/routine/schemas";
import { readBells, saveBells } from "@/modules/routine/server/routine";

export const dynamic = "force-dynamic";

/** GET /api/v1/routine/bells (O, M): the school's bell timings per period. */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  try {
    const bells = await readBells(await createServerSupabase());
    if (!bells) return apiError("FORBIDDEN", "You do not have permission for this.");
    return NextResponse.json({ data: { bells } }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the bell timings.");
  }
}

/** PUT /api/v1/routine/bells `{ bells }` (O, M): replaces the list; slots keep their times. */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = bellsSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const bells = await saveBells(auth.actor, parsed.data.bells);
    return NextResponse.json({ data: { bells } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
