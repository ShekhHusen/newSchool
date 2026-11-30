import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { archiveSchema } from "@/modules/hostel/schemas";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { MESS_EDITORS } from "@/modules/mess/schemas";
import { notFound } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** POST /api/v1/mess-plans/:id/archive `{ active }` (O, M): archive or restore; audited. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("plan");
  const body = archiveSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await write("mess_plan_set_active", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_active: body.data.active,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
