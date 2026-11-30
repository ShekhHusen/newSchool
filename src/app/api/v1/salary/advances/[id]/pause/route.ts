import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, notFound, post } from "@/modules/money/server/money";
import { pauseSchema } from "@/modules/salary/schemas";
import { bodyOf, fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/advances/:id/pause (O, A): no recovery in one BS month; reason required, audited. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("advance");
  const body = await bodyOf(request, pauseSchema);
  if (body.response) return body.response;
  try {
    const pauseId = await post<string>("pause_advance_recovery", {
      p_actor: auth.actor.userId,
      p_advance: id,
      p_bs_year: body.value.bsYear,
      p_bs_month: body.value.bsMonth,
      p_reason: body.value.reason,
      p_ip: auth.actor.ip,
    });
    return ok({ id: pauseId }, 201);
  } catch (cause) {
    return fail(cause);
  }
}
