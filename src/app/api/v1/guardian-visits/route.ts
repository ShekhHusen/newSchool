import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { BOARDING_USERS, boardingListSchema, visitAddSchema } from "@/modules/outpass/schemas";
import { rangeOf } from "@/modules/reports/server/run";

export const dynamic = "force-dynamic";

/** GET /api/v1/guardian-visits?from&to&hostelId&q&page (O, M all; a warden own): opens on Today. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = boardingListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const range = rangeOf(query.data);
  try {
    const data = await read("guardian_visit_list", {
      p_from: range.from,
      p_to: range.to,
      p_filter: {
        ...(query.data.hostelId ? { hostelId: query.data.hostelId } : {}),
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
 * POST /api/v1/guardian-visits (the hostel's warden, O, M): a visitor not saved as a guardian
 * of the student is 409 UNREGISTERED_VISITOR until sent again with confirmUnregistered. The
 * same requestId again returns the first visit (D-147, double click).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const body = visitAddSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("guardian_visit_add", {
      p_actor: auth.actor.userId,
      p_hostel: body.data.hostelId,
      p_student: body.data.studentId,
      p_visitor_name: body.data.visitorName,
      p_relation: body.data.relation || null,
      p_phone: body.data.phone || null,
      p_purpose: body.data.purpose || null,
      p_time_in: body.data.timeIn ?? null,
      p_confirm_unregistered: body.data.confirmUnregistered ?? false,
      p_ip: auth.actor.ip,
      p_request_id: body.data.requestId ?? null,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
