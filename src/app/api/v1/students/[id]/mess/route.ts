import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { MESS_EDITORS, MESS_OFFICE, messAssignSchema } from "@/modules/mess/schemas";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/students/:id/mess (O, M, A): the student's mess plans, latest first. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MESS_OFFICE);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  try {
    const data = await read("student_mess_detail", { p_student: id });
    if (!data) return notFound("student");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/**
 * POST /api/v1/students/:id/mess `{ planId, startBsYear, startBsMonth }` (O, M): assign or
 * change; writes the Mess Fee plan line (a later change starts at the first unbilled month).
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  const body = messAssignSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("mess_assign", {
      p_actor: auth.actor.userId,
      p_student: id,
      p_plan: body.data.planId,
      p_start_bs_year: body.data.startBsYear,
      p_start_bs_month: body.data.startBsMonth,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
