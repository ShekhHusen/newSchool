import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, moneyErrorResponse, notFound } from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { TRANSPORT_EDITORS } from "@/modules/transport/schemas";
import { write } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/transport-routes/:id (O, M): only the sent fields; audited. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("route");
  const body = await configuredValues(
    "transport_routes",
    auth.me.roles,
    await request.json().catch(() => null),
    true,
  );
  if (body.response) return body.response;
  try {
    await write("transport_route_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_values: body.values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}

/** DELETE /api/v1/transport-routes/:id (O, M): only a route no student used; else 409 IN_USE. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("route");
  try {
    await write("transport_delete", {
      p_actor: auth.actor.userId,
      p_kind: "route",
      p_id: id,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { deleted: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
