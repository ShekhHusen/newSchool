import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  notFound,
} from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { TRANSPORT_ASSIGNERS, assignSchema } from "@/modules/transport/schemas";
import { read } from "@/modules/transport/server/db";
import { assignTransport } from "@/modules/transport/server/assign";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/:id/transport (O, M, A): current route and stop, and history. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  try {
    const data = await read("student_transport_detail", { p_student: id });
    if (!data) return notFound("student");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the transport.");
  }
}

/**
 * POST /api/v1/students/:id/transport `{ stopId, startBsYear, startBsMonth }` (O, M, A):
 * the stop's fee goes into the fee plan from that month (next dues run); the answer says
 * whether the route is over its seats.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, TRANSPORT_ASSIGNERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  const body = assignSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await assignTransport(auth.actor, id, body.data);
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
