import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, moneyErrorResponse } from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { TRANSPORT_EDITORS, routeListSchema } from "@/modules/transport/schemas";
import { read, write } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/transport-routes?q&archived&page (O, M, A): paged, with stops, students and seats. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = routeListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_transport_routes", {
      p_q: filters.data.q ?? null,
      p_include_archived: filters.data.archived === "1",
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the routes.");
  }
}

/** POST /api/v1/transport-routes (O, M): route from the Configure screen fields; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, TRANSPORT_EDITORS);
  if (auth.response) return auth.response;
  const body = await configuredValues(
    "transport_routes",
    auth.me.roles,
    await request.json().catch(() => null),
    false,
  );
  if (body.response) return body.response;
  try {
    const id = await write<string>("transport_route_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_values: body.values,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
