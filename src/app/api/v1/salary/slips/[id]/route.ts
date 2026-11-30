import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { notFound, read } from "@/modules/money/server/money";
import { fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/salary/slips/:id (everyone): the payslip. The office reads any slip; an
 * employee only their own slip of a verified run — anything else is 404 (FR-54).
 */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("payslip");
  try {
    const data = await read("salary_slip_detail", { p_slip: id });
    return data ? ok(data) : notFound("payslip");
  } catch (cause) {
    return fail(cause);
  }
}
