import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { HOSTEL_EDITORS } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** DELETE /api/v1/hostel-wardens/:id (O, M): the warden loses access at once; audited. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("warden");
  try {
    await write("hostel_warden_remove", { p_actor: auth.actor.userId, p_id: id, p_ip: auth.actor.ip });
    return NextResponse.json({ data: { removed: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
