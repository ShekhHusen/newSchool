import { NextResponse, type NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { NO_STORE, hostelErrorResponse, write } from "@/modules/hostel/server/db";
import { MESS_EDITORS, planToDatabase } from "@/modules/mess/schemas";
import { notFound } from "@/modules/money/server/money";
import { configuredValues } from "@/modules/purchasing/server/configured";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/** PATCH /api/v1/mess-plans/:id (O, M): a changed fee is for students given the plan from now. */
export async function PATCH(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("plan");
  const body = await configuredValues("mess_plans", auth.me.roles, await request.json().catch(() => null), true);
  if (body.response) return body.response;
  try {
    await write("mess_plan_save", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_values: planToDatabase(body.values),
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { saved: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}

/** DELETE /api/v1/mess-plans/:id (O, M): only a plan no student ever had; else 409 IN_USE. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MESS_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("plan");
  try {
    await write("mess_plan_delete", { p_actor: auth.actor.userId, p_id: id, p_ip: auth.actor.ip });
    return NextResponse.json({ data: { deleted: true } }, { headers: NO_STORE });
  } catch (cause) {
    return hostelErrorResponse(cause);
  }
}
