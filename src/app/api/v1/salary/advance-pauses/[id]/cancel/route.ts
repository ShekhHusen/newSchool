import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, notFound, post } from "@/modules/money/server/money";
import { fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/advance-pauses/:id/cancel (O, A): recovery runs again that month (while not verified). */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("pause");
  try {
    await post("cancel_advance_pause", { p_actor: auth.actor.userId, p_pause: id, p_ip: auth.actor.ip });
    return ok({ id });
  } catch (cause) {
    return fail(cause);
  }
}
