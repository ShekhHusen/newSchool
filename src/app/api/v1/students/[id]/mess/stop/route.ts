import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { MESS_EDITORS, messStopSchema } from "@/modules/mess/schemas";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/students/:id/mess/stop `{ endBsYear, endBsMonth }` (O, M): never before the last billed month. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  const body = messStopSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("mess_stop", {
      p_actor: auth.actor.userId,
      p_student: id,
      p_end_bs_year: body.data.endBsYear,
      p_end_bs_month: body.data.endBsMonth,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
