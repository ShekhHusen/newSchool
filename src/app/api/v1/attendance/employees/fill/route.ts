import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, OFFICE, errorResponse, write } from "@/modules/attendance/server/db";
import { isoDate } from "@/modules/attendance/schemas";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/attendance/employees/fill {date} (O, M, A): every unmarked active
 * employee gets Present, or Holiday on a staff holiday or weekly off (auto-fill).
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, OFFICE);
  if (auth.response) return auth.response;
  const body = z.object({ date: isoDate }).safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("employee_attendance_fill", {
      p_actor: auth.actor.userId,
      p_date: body.data.date,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return errorResponse(cause);
  }
}
