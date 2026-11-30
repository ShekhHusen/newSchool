import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, NO_STORE, notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { routeStudentsQuerySchema } from "@/modules/transport/schemas";
import { read } from "@/modules/transport/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/transport-routes/:id/students?stopId&page (O, M, A): route list by stop, paged. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("route");
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = routeStudentsQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("route_students", {
      p_route: id,
      p_stop: query.data.stopId ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    if (!data) return notFound("route");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the route list.");
  }
}
