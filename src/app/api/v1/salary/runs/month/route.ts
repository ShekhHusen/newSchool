import type { NextRequest } from "next/server";
import { MONEY_READERS } from "@/modules/money/server/money";
import { monthQuerySchema } from "@/modules/salary/schemas";
import { pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/runs/month?year&month&q&page (O, M, A): the month's run, totals and a page of slips. */
export async function GET(request: NextRequest) {
  return pagedRead(request, MONEY_READERS, "salary_run_detail", monthQuerySchema, (query, limit, offset) => ({
    p_bs_year: query.year,
    p_bs_month: query.month,
    p_q: query.q ?? null,
    p_limit: limit,
    p_offset: offset,
  }));
}
