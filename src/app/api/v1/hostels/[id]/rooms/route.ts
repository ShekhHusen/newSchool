import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { HOSTEL_READERS, roomToForm } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";
import { saveMaster } from "@/modules/hostel/server/routes";

export const dynamic = "force-dynamic";

type List = { total: number; rows: Record<string, unknown>[] };

/** GET /api/v1/hostels/:id/rooms?page (office, the hostel's warden): rooms by floor, paged. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("hostel");
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read<List>("hostel_rooms_list", {
      p_hostel: id,
      p_include_archived: true,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    if (!data) return notFound("hostel");
    return NextResponse.json(
      { data: { total: data.total, rows: data.rows.map(roomToForm) } },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST /api/v1/hostels/:id/rooms (O, M): new room; it gets one bed per place; audited. */
export async function POST(request: NextRequest, context: Context) {
  const id = await idOf(context);
  if (!id) return notFound("hostel");
  return saveMaster(request, "room", null, id);
}
