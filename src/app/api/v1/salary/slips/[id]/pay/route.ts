import type { NextRequest } from "next/server";
import { notFound, post, requirePoster } from "@/modules/money/server/money";
import { paySchema } from "@/modules/salary/schemas";
import { bodyOf, fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/** POST /api/v1/salary/slips/:id/pay + Idempotency-Key (O, A): full or part payment, Dr Salary Payable / Cr Cash or Bank. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("payslip");
  const body = await bodyOf(request, paySchema);
  if (body.response) return body.response;
  const value = body.value;
  try {
    const data = await post("pay_salary", {
      p_actor: auth.actor.userId,
      p_slip: id,
      p_date: value.date,
      p_amount: value.amount_paisa,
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
