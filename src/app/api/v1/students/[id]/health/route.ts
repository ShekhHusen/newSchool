import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { HEALTH_USERS } from "@/modules/health/schemas";
import { NO_STORE, hostelErrorResponse, read } from "@/modules/hostel/server/db";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/:id/health (Owner, Manager, health staff): restricted fields and visits; logged. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HEALTH_USERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  try {
    const data = await read("student_health", { p_student: id });
    if (!data) return notFound("student");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
