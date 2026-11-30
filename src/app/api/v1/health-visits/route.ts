import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { HEALTH_USERS, healthListSchema, visitCreateSchema, visitValues } from "@/modules/health/schemas";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { rangeOf } from "@/modules/reports/server/run";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/health-visits?from&to&outcome&voided&q&page (Owner, Manager, health staff;
 * others 403): opens on Today; every read is logged in the audit trail.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HEALTH_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = healthListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const range = rangeOf(query.data);
  try {
    const data = await read("health_visit_list", {
      p_from: range.from,
      p_to: range.to,
      p_filter: {
        ...(query.data.outcome ? { outcome: query.data.outcome } : {}),
        ...(query.data.voided === "1" ? { voided: true } : {}),
        ...(query.data.q ? { q: query.data.q } : {}),
      },
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data: { ...(data as object), ...range } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/**
 * POST /api/v1/health-visits (Owner, Manager, health staff): a sick-room visit; audited. The
 * same requestId again returns the first visit (D-147); restUntil only with the outcome rest.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, HEALTH_USERS);
  if (auth.response) return auth.response;
  const body = visitCreateSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await write<string>("health_visit_save", {
      p_actor: auth.actor.userId,
      p_id: null,
      p_student: body.data.studentId,
      p_values: visitValues(body.data),
      p_ip: auth.actor.ip,
      p_request_id: body.data.requestId ?? null,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
