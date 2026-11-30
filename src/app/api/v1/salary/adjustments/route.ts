import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, MONEY_READERS, post } from "@/modules/money/server/money";
import { adjustmentSchema, monthQuerySchema } from "@/modules/salary/schemas";
import { bodyOf, fail, ok, pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/adjustments?year&month&page (O, M, A): one-time earnings and deductions of a BS month. */
export async function GET(request: NextRequest) {
  return pagedRead(request, MONEY_READERS, "list_salary_adjustments", monthQuerySchema, (query, limit, offset) => ({
    p_bs_year: query.year,
    p_bs_month: query.month,
    p_limit: limit,
    p_offset: offset,
  }));
}

/** POST /api/v1/salary/adjustments (O, A): bonus, overtime or a one-off deduction for a BS month. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = await bodyOf(request, adjustmentSchema);
  if (body.response) return body.response;
  const value = body.value;
  try {
    const id = await post<string>("salary_adjustment_save", {
      p_actor: auth.actor.userId,
      p_employee: value.employeeId,
      p_bs_year: value.bsYear,
      p_bs_month: value.bsMonth,
      p_kind: value.kind,
      p_amount: value.amount_paisa,
      p_reason: value.reason,
      p_ip: auth.actor.ip,
    });
    return ok({ id }, 201);
  } catch (cause) {
    return fail(cause);
  }
}
