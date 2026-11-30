import type { NextRequest } from "next/server";
import { notFound, post, requirePoster } from "@/modules/money/server/money";
import { payAllSchema } from "@/modules/salary/schemas";
import { bodyOf, fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/runs/:id/pay-all + Idempotency-Key (O, A): pays every unpaid net by cash or one bank. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("salary run");
  const body = await bodyOf(request, payAllSchema);
  if (body.response) return body.response;
  const value = body.value;
  try {
    const data = await post("pay_salary_all", {
      p_actor: auth.actor.userId,
      p_run: id,
      p_date: value.date,
      p_method: value.method,
      p_bank: value.method === "cash" ? null : (value.bankAccountId ?? null),
      p_reference: value.reference,
      p_idempotency_key: auth.key,
      p_reason: value.reason,
      p_ip: auth.actor.ip,
    });
    return ok(data, 201);
  } catch (cause) {
    return fail(cause);
  }
}
