import type { NextRequest } from "next/server";
import { rangeSchema } from "@/modules/money/schemas";
import { pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** D-161: /api/v1/me/* is on both of the middleware's lists (it matched "/api/v1/me" as a prefix). */
const ME_PATHS = { openWhile: { twoFactor: true, passwordChange: true } };

/** GET /api/v1/me/ledger?from&to&page (everyone): own ledger lines only; no person is accepted. */
export async function GET(request: NextRequest) {
  return pagedRead(request, undefined, "my_ledger", rangeSchema, (query, limit, offset) => ({
    p_from: query.from,
    p_to: query.to,
    p_limit: limit,
    p_offset: offset,
  }), ME_PATHS);
}
