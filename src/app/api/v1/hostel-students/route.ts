import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";
import { BOARDING_USERS, laundryOptionsSchema } from "@/modules/mess/schemas";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/hostel-students?hostelId&q (O, M any hostel; a warden own): today's students of
 * the hostel (max 20) for the laundry, outpass and guardian visit pickers. Was
 * /api/v1/laundry/students until D-147.
 */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const query = laundryOptionsSchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const data = await read("laundry_student_options", {
      p_hostel: query.data.hostelId,
      p_q: query.data.q ?? null,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
