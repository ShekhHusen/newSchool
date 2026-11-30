import type { NextRequest } from "next/server";
import { z } from "zod";
import { MONEY_READERS, post, requirePoster } from "@/modules/money/server/money";
import { advanceSchema } from "@/modules/salary/schemas";
import { bodyOf, fail, ok, pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/advances?employee&open&q&page (O, M, A): advances with recovered amount and balance. */
export async function GET(request: NextRequest) {
  return pagedRead(
    request,
    MONEY_READERS,
    "list_advances",
    z.object({
      employee: z.uuid().optional(),
      open: z.enum(["0", "1"]).optional(),
      q: z.string().trim().max(100).optional(),
    }),
    (query, limit, offset) => ({
      p_employee: query.employee ?? null,
      p_open_only: query.open === "1",
      p_q: query.q ?? null,
      p_limit: limit,
      p_offset: offset,
    }),
  );
}

/** POST /api/v1/salary/advances + Idempotency-Key (O, A): Dr Employee Advances / Cr Cash or Bank (FR-52). */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = await bodyOf(request, advanceSchema);
  if (body.response) return body.response;
  const value = body.value;
  try {
    const data = await post("give_advance", {
      p_actor: auth.actor.userId,
      p_employee: value.employeeId,
      p_date: value.date,
      p_amount: value.amount_paisa,
      p_monthly: value.monthly_paisa,
      p_start_year: value.startYear ?? null,
      p_start_month: value.startMonth ?? null,
      p_method: value.method,
      p_bank: value.method === "cash" ? null : (value.bankAccountId ?? null),
      p_reference: value.reference,
      p_note: value.note,
      p_idempotency_key: auth.key,
      p_reason: value.reason,
      p_ip: auth.actor.ip,
    });
    return ok(data, 201);
  } catch (cause) {
    return fail(cause);
  }
}
