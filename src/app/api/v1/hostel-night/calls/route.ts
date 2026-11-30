import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { HOSTEL_READERS, nightDateQuerySchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/hostel-night/calls?date&missing=1 (Owner, Manager all hostels; a warden own):
 * each hostel with students that night: students, marked, missing and the counts.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HOSTEL_READERS);
  if (auth.response) return auth.response;
  const query = nightDateQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await read("night_roll_calls", {
      p_date: query.data.date,
      p_missing_only: query.data.missing === "1",
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
