import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { EVENT_EDITORS, NO_STORE, errorResponse, write } from "@/modules/attendance/server/db";
import { uuidSchema } from "@/modules/attendance/schemas";
import { eventTimesSchema } from "@/modules/events/calendar";
import { configuredValues } from "@/modules/purchasing/server/configured";

export const dynamic = "force-dynamic";

type Context = { params: Promise<{ id: string }> };

/** PATCH /api/v1/calendar-events/:id (O, M): only the sent fields; audited. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, EVENT_EDITORS);
  if (auth.response) return auth.response;
  const id = uuidSchema.safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This event was not found.");
  const body = await configuredValues(
    "calendar_events",
    auth.me.roles,
    await request.json().catch(() => null),
    true,
  );
  if (body.response) return body.response;
  const times = eventTimesSchema.safeParse(body.values);
  if (!times.success) return validationError(times.error);
  try {
    await write("calendar_event_save", {
      p_actor: auth.actor.userId,
      p_id: id.data,
      p_values: body.values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: id.data } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}

/**
 * DELETE /api/v1/calendar-events/:id (O, M): removes an unused event or draft (soft).
 * A holiday used by attendance, a salary run or a next-year copy answers 409 IN_USE:
 * archive it instead.
 */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, EVENT_EDITORS);
  if (auth.response) return auth.response;
  const id = uuidSchema.safeParse((await context.params).id);
  if (!id.success) return apiError("NOT_FOUND", "This event was not found.");
  try {
    await write("calendar_event_delete", {
      p_actor: auth.actor.userId,
      p_id: id.data,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: id.data } }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
