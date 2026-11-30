import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_READERS, notFound, read } from "@/modules/money/server/money";
import { fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

export const dynamic = "force-dynamic";

/** GET /api/v1/salary/structures/:employeeId (O, M, A): every structure row, newest first. */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("employee");
  try {
    return ok(await read("salary_structure_history", { p_employee: id }));
  } catch (cause) {
    return fail(cause);
  }
}
