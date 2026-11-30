import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound, post } from "@/modules/money/server/money";
import { decideSchema } from "@/modules/salary/schemas";
import { bodyOf, fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/runs/:id/decide (Owner): approve (posts) or reject with a note (back to draft). */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, ["owner"]);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("salary run");
  const body = await bodyOf(request, decideSchema);
  if (body.response) return body.response;
  try {
    const data = await post("decide_salary_run", {
      p_actor: auth.actor.userId,
      p_run: id,
      p_approve: body.value.approve,
      p_note: body.value.note,
      p_ip: auth.actor.ip,
    });
    return ok(data);
  } catch (cause) {
    return fail(cause);
  }
}
