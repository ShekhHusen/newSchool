import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { HOSTEL_READERS, hostelListSchema, hostelToForm } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";
import { saveMaster } from "@/modules/hostel/server/routes";

export const dynamic = "force-dynamic";

type List = { total: number; rows: Record<string, unknown>[] };

/**
 * GET /api/v1/hostels?q&archived&page (office all, a warden their own; Teacher 403): paged,
 * with rooms, beds, capacity, students and (office) wardens and the fee.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = hostelListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read<List>("list_hostels", {
      p_q: filters.data.q ?? null,
      p_include_archived: filters.data.archived === "1",
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json(
      { data: { total: data?.total ?? 0, rows: (data?.rows ?? []).map(hostelToForm) } },
      { headers: NO_STORE },
    );
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** POST /api/v1/hostels (O, M): new hostel from the Configure screen fields; audited. */
export async function POST(request: NextRequest) {
  return saveMaster(request, "hostel", null, null);
}
