import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, notFound, post } from "@/modules/money/server/money";
import { remarkSchema } from "@/modules/salary/schemas";
import { bodyOf, fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/runs/:id/remark (O, A): remark per employee on a draft (optional field, Configure). */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("salary run");
  const body = await bodyOf(request, remarkSchema);
  if (body.response) return body.response;
  try {
    await post("salary_run_remark", {
      p_actor: auth.actor.userId,
      p_run: id,
      p_employee: body.value.employeeId,
      p_remark: body.value.remark,
      p_ip: auth.actor.ip,
    });
    return ok({ id });
  } catch (cause) {
    return fail(cause);
  }
}
