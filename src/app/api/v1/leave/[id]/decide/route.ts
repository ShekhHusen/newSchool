import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { LEAVE_DECIDERS, NO_STORE, errorResponse, write } from "@/modules/attendance/server/db";
import { leaveDecideSchema, uuidSchema } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

/** POST /api/v1/leave/:id/decide {approve, note} (O, M): approval marks the days as Leave. */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requireRole(request, LEAVE_DECIDERS);
  if (auth.response) return auth.response;
  const id = uuidSchema.safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This leave application was not found.");
  const body = leaveDecideSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const days = await write<number>("leave_decide", {
      p_actor: auth.actor.userId,
      p_id: id.data,
      p_approve: body.data.approve,
      p_note: body.data.note ?? null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { daysMarked: days } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
