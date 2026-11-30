import type { NextRequest } from "next/server";
import { z } from "zod";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, read } from "@/modules/money/server/money";
import { validationError } from "@/lib/errors";
import { fail, ok } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/employees?q= (O, M, A): active employees for salary pick lists (max 20). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const query = z
    .object({ q: z.string().trim().max(100).default("") })
    .safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    return ok({ rows: (await read("salary_employee_lookup", { p_q: query.data.q || null })) ?? [] });
  } catch (cause) {
    return fail(cause);
  }
}
