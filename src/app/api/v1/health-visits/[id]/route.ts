import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { HEALTH_USERS, visitUpdateSchema, visitValues } from "@/modules/health/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/health-visits/:id (Owner, Manager, health staff): the audit names fields, not text. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HEALTH_USERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("visit");
  const body = visitUpdateSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("health_visit_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_student: null,
      p_values: visitValues(body.data),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
