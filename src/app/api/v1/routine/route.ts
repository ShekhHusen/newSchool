import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireApiUser } from "@/modules/auth/server/guard";
import { requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { MANAGERS, headers } from "@/modules/results/server/route-helpers";
import { gridQuerySchema, saveSlotSchema } from "@/modules/routine/schemas";
import { routineGrid, saveSlot } from "@/modules/routine/server/routine";

export const dynamic = "force-dynamic";

/** GET /api/v1/routine?yearId&classId&sectionId: the week of one class section (all users). */
export async function GET(request: NextRequest) {
  const guard = await requireApiUser();
  if (guard.response) return guard.response;
  const query = gridQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await routineGrid(await createServerSupabase(), query.data);
    if (!data) return apiError("NOT_FOUND", "This class was not found.");
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    console.error(cause instanceof Error ? cause.message : cause);
    return apiError("INTERNAL", "Could not load the routine.");
  }
}

/** PUT /api/v1/routine `{ id, slot, confirmClash }` (O, M): a clash is saved only when confirmed. */
export async function PUT(request: NextRequest) {
  const auth = await requireEmployeeRole(request, MANAGERS);
  if (auth.response) return auth.response;
  const parsed = saveSlotSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const data = await saveSlot(
      auth.actor,
      parsed.data.id,
      parsed.data.slot,
      parsed.data.confirmClash,
    );
    return NextResponse.json({ data }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
