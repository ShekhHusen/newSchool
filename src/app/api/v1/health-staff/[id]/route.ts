import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { HEALTH_STAFF_ADMINS } from "@/modules/health/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** DELETE /api/v1/health-staff/:id (Owner): the user loses access at once; audited. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HEALTH_STAFF_ADMINS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("health room staff");
  try {
    await write("health_staff_remove", { p_actor: auth.actor.userId, p_id: id, p_ip: auth.actor.ip });
    return NextResponse.json({ data: { removed: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
