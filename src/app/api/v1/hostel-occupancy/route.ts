import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { LOOKUP_LIMIT, offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  HOSTEL_READERS,
  bedLabel,
  occupancyQuerySchema,
  type Occupancy,
} from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/hostel-occupancy?hostelId&floor&vacant&q&page (office all hostels, a warden
 * their own, no fee for a warden; Teacher 403): one row per bed, paged, with occupied and
 * vacant counts of the whole filter. `options=1` answers vacant beds for the picker.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const query = occupancyQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!query.success) return validationError(query.error);
  if (!paging.success) return validationError(paging.error);
  const options = query.data.options === "1";
  try {
    const data = await read<Occupancy>("hostel_occupancy", {
      p_hostel: query.data.hostelId ?? null,
      p_floor: query.data.floor ?? null,
      p_vacant_only: options || query.data.vacant === "1",
      p_q: query.data.q ?? null,
      p_limit: options ? LOOKUP_LIMIT : paging.data.pageSize,
      p_offset: options ? 0 : offsetFor(paging.data.page, paging.data.pageSize),
    });
    if (options) {
      const rows = (data?.rows ?? []).map((row) => ({ value: row.bed_id, label: bedLabel(row) }));
      return NextResponse.json({ data: { rows } }, { headers: NO_STORE });
    }
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
