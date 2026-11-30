import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { HOSTEL_READERS, nightDateQuerySchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/hostel-night/absent?date&page (Owner, Manager all; a warden own): absent / sick, paged. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = nightDateQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("night_absent_list", {
      p_date: query.data.date,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
