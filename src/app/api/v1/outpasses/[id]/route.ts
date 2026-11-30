import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, read, write } from "@/modules/hostel/server/db";
import { notFound } from "@/modules/money/server/money";
import { BOARDING_USERS, outpassStepSchema } from "@/modules/outpass/schemas";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/outpasses/:id: one outpass (the gate slip); another hostel's is not found. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("outpass");
  try {
    const data = await read("outpass_get", { p_id: id });
    if (!data) return notFound("outpass");
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/**
 * POST /api/v1/outpasses/:id `{ step, note? }`: approve / reject (Owner, Manager), out /
 * returned (the warden, O, M), cancel before Out. 409 STEP_NOT_ALLOWED out of order.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, BOARDING_USERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("outpass");
  const body = outpassStepSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await write("outpass_step", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_step: body.data.step,
      p_note: body.data.note || null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
