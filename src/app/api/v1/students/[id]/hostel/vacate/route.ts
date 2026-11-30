import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";
import { HOSTEL_EDITORS, vacateSchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/students/:id/hostel/vacate `{ endDate }` (O, M): the last night in the hostel.
 * The fee line bills through that month (never less than already billed); audited.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, HOSTEL_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("student");
  const body = vacateSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("hostel_vacate", {
      p_actor: auth.actor.userId,
      p_student: id,
      p_end_date: body.data.endDate,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
