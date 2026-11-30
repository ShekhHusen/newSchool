import type { NextRequest } from "next/server";
import { z } from "zod";
import { pagedRead } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** D-161: /api/v1/me/* is on both of the middleware's lists (it matched "/api/v1/me" as a prefix). */
const ME_PATHS = { openWhile: { twoFactor: true, passwordChange: true } };

/** GET /api/v1/me/salary?page (everyone): own payslips, advances and balances only (FR-54). */
export async function GET(request: NextRequest) {
  return pagedRead(request, undefined, "my_salary_account", z.object({}), (_query, limit, offset) => ({
    p_limit: limit,
    p_offset: offset,
  }), ME_PATHS);
}
