import type { NextRequest } from "next/server";
import { rangeSchema } from "@/modules/money/schemas";
import { MONEY_READERS } from "@/modules/money/server/money";
import { pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/payments?from&to&q&page (O, M, A): salary payment register, totals over the range. */
export async function GET(request: NextRequest) {
  return pagedRead(request, MONEY_READERS, "list_salary_payments", rangeSchema, (query, limit, offset) => ({
    p_from: query.from,
    p_to: query.to,
    p_q: query.q ?? null,
    p_limit: limit,
    p_offset: offset,
  }));
}
