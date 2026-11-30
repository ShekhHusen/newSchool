import type { NextRequest } from "next/server";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, notFound, post } from "@/modules/money/server/money";
import { fail, idOf, ok, type Context } from "@/modules/salary/server/routes";

/**
 * POST /api/v1/salary/runs/:id/verify (O, A): posts the salary journal dated the last
 * day of the month; with Owner approval on, an Accountant's verify waits for the Owner
 * (202). Refused: STALE draft, UNMARKED days, NEGATIVE_NET, month not over.
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("salary run");
  try {
    const data = await post<{ status: string }>("verify_salary_run", {
      p_actor: auth.actor.userId,
      p_run: id,
      p_ip: auth.actor.ip,
    });
    return ok(data, data.status === "awaiting_approval" ? 202 : 200);
  } catch (cause) {
    return fail(cause);
  }
}
