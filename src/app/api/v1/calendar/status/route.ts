import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/calendar/status (any signed-in staff): the BS years that are provisional for
 * this school (no official calendar yet and not confirmed by its Owner), and each provisional
 * year's month lengths and confirmation (D-150).
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, ["owner", "manager", "accountant", "teacher"]);
  if (auth.response) return auth.response;
  try {
    return NextResponse.json({ data: await read("calendar_status") }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
