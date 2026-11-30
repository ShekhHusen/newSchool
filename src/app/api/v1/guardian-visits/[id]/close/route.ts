import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { notFound } from "@/modules/money/server/money";
import { BOARDING_USERS, visitCloseSchema } from "@/modules/outpass/schemas";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/guardian-visits/:id/close `{ timeOut? }` (the hostel's warden, O, M): the visitor left. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("visit");
  const body = visitCloseSchema.safeParse(await request.json().catch(() => ({})));
  if (!body.success) return validationError(body.error);
  try {
    await write("guardian_visit_close", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_time_out: body.data.timeOut ?? null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
