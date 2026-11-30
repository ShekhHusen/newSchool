import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, moneyErrorResponse, notFound } from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { TRANSPORT_EDITORS, stopToDatabase } from "@/modules/transport/schemas";
import { write } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/**
 * PATCH /api/v1/route-stops/:id (O, M): only the sent fields. A new fee is for students
 * assigned from now; students already on the stop keep their fee plan amount (D-123).
 */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("stop");
  const body = await configuredValues(
    "route_stops",
    auth.me.roles,
    await request.json().catch(() => null),
    true,
  );
  if (body.response) return body.response;
  try {
    await write("route_stop_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_route: null,
      p_values: stopToDatabase(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}

/** DELETE /api/v1/route-stops/:id (O, M): only a stop no student used; else 409 IN_USE. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("stop");
  try {
    await write("transport_delete", {
      p_actor: auth.actor.userId,
      p_kind: "stop",
      p_id: id,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { deleted: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
