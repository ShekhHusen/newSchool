import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { EVENT_EDITORS, NO_STORE, errorResponse, write } from "@/modules/attendance/server/db";
import { uuidSchema } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/calendar-events/:id/confirm (O, M): a holiday draft copied by the
 * new-year setup becomes a real holiday (it then counts for attendance and salary).
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, EVENT_EDITORS);
  if (auth.response) return auth.response;
  const id = uuidSchema.safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This draft was not found.");
  try {
    await write("new_year_holiday_confirm", {
      p_actor: auth.actor.userId,
      p_event: id.data,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: id.data } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
