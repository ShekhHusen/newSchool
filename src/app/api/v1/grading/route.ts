import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { getGradingConfig, saveGrading } from "@/modules/grading/server/grading";
import { saveGradingSchema } from "@/modules/grading/settings";
import { MANAGERS } from "@/modules/academics/server/route-factory";

export const dynamic = "force-dynamic";
const headers = { "Cache-Control": "no-store" };

/** GET /api/v1/grading: Settings > Academics and the band table in force (O, M). */
export async function GET(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json(
      { data: await getGradingConfig(await createServerSupabase()) },
      { headers },
    );
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the grading settings.");
  }
}

/**
 * PUT /api/v1/grading `{ settings?, bands? }` (O, M): settings of GRADING §1 and the
 * whole band table (contiguous, 0 to 100). Results already published keep their numbers.
 */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = saveGradingSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await saveGrading(auth.actor, parsed.data);
    return NextResponse.json(
      { data: await getGradingConfig(await createServerSupabase()) },
      { headers },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
