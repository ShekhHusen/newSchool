import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, notFound, post } from "@/modules/money/server/money";
import { reasonOnlySchema } from "@/modules/salary/schemas";
import { bodyOf, fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/adjustments/:id/cancel (O, A): cancels a one-time item while its month is open. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("item");
  const body = await bodyOf(request, reasonOnlySchema);
  if (body.response) return body.response;
  try {
    await post("salary_adjustment_cancel", {
      p_actor: auth.actor.userId,
      p_id: id,
      p_reason: body.value.reason,
      p_ip: auth.actor.ip,
    });
    return ok({ id });
  } catch (cause) {
    return fail(cause);
  }
}
