import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { BOARDING_USERS, boardingListSchema, outpassRequestSchema } from "@/modules/outpass/schemas";
import { rangeOf } from "@/modules/reports/server/run";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/outpasses?from&to&hostelId&status&q&page (Owner, Manager all; a warden own;
 * Accountant / plain Teacher 403): leaving date in the range (Today by default) plus every
 * open outpass; open ones first; counts of the filter. First, approved outpasses whose
 * return date passed without the student going Out become "expired" (audited, D-147).
 */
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
    await write("outpass_expire_unused", { p_actor: auth.actor.userId });
    const data = await read("outpass_list", {
      p_from: range.from,
      p_to: range.to,
      p_filter: {
        ...(query.data.hostelId ? { hostelId: query.data.hostelId } : {}),
        ...(query.data.status ? { status: query.data.status } : {}),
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
 * POST /api/v1/outpasses (the hostel's warden, Owner, Manager): request; 409 OPEN_OUTPASS; a
 * pick-up person who is not a saved guardian is 409 UNSAVED_PICKUP until sent again with
 * confirmPickup (D-147).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const body = outpassRequestSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await write<string>("outpass_request", {
      p_actor: auth.actor.userId,
      p_hostel: body.data.hostelId,
      p_student: body.data.studentId,
      p_out_date: body.data.outDate,
      p_return_date: body.data.returnDate,
      p_reason: body.data.reason,
      p_pickup_by: body.data.pickupBy || null,
      p_pickup_phone: body.data.pickupPhone || null,
      p_ip: auth.actor.ip,
      p_confirm_pickup: body.data.confirmPickup ?? false,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
