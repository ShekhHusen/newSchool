import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { HEALTH_USERS } from "@/modules/health/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/** GET /api/v1/health/students?q (Owner, Manager, health staff): active students for the picker (max 20). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, HEALTH_USERS);
  if (auth.response) return auth.response;
  const query = z.object({ q: z.string().trim().max(100).optional() }).safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    return NextResponse.json({ data: await read("health_student_options", { p_q: query.data.q ?? null }) }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
