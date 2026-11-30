import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { BOARDING_USERS, laundryAddSchema, laundryListSchema } from "@/modules/mess/schemas";
import { rangeOf } from "@/modules/reports/server/run";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/laundry?from&to&hostelId&status&q&page (Owner, Manager all hostels; a warden own;
 * Accountant / plain Teacher 403): the log by the date given, opens on Today; paged with
 * the counts of the whole filter.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = laundryListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const range = rangeOf(query.data);
  try {
    const data = await read("laundry_list", {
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
 * POST /api/v1/laundry `{ hostelId, studentId, givenOn, items, note?, requestId? }` (O, M, the
 * hostel's warden). The same requestId again returns the first entry (D-147, double click).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const body = laundryAddSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await write<string>("laundry_add", {
      p_actor: auth.actor.userId,
      p_hostel: body.data.hostelId,
      p_student: body.data.studentId,
      p_given_on: body.data.givenOn,
      p_items: body.data.items,
      p_note: body.data.note ?? null,
      p_ip: auth.actor.ip,
      p_request_id: body.data.requestId ?? null,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
