import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  notFound,
} from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { TRANSPORT_EDITORS, stopToDatabase, stopToForm } from "@/modules/transport/schemas";
import { read, write } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/transport-routes/:id/stops (O, M, A): the route's stops in order (at most 200). */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("route");
  try {
    const rows = await read<Record<string, unknown>[]>("route_stops_list", {
      p_route: id,
      p_include_archived: true,
    });
    if (!rows) return notFound("route");
    return NextResponse.json(
      { data: { rows: rows.map(stopToForm), total: rows.length } },
      { headers: NO_STORE },
    );
  } catch {
    return apiError("INTERNAL", "Could not load the stops.");
  }
}

/** POST /api/v1/transport-routes/:id/stops (O, M): new stop with its monthly fee; audited. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("route");
  const body = await configuredValues(
    "route_stops",
    auth.me.roles,
    await request.json().catch(() => null),
    false,
  );
  if (body.response) return body.response;
  try {
    const stopId = await write<string>("route_stop_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_route: id,
      p_values: stopToDatabase(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id: stopId } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
