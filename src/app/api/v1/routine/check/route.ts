import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { MANAGERS, headers } from "@/modules/results/server/route-helpers";
import { saveSlotSchema } from "@/modules/routine/schemas";
import { routineCheck } from "@/modules/routine/server/routine";

export const dynamic = "force-dynamic";

/** POST /api/v1/routine/check `{ id, slot }` (O, M): clashes of a slot before saving it. */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = saveSlotSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const clashes = await routineCheck(
      await createServerSupabase(),
      parsed.data.id,
      parsed.data.slot,
    );
    if (!clashes) return apiError("FORBIDDEN", "You do not have permission for this.");
    return NextResponse.json({ data: { clashes } }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not check the routine.");
  }
}
