import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { requireRole } from "@/modules/auth/server/require-role";
import { reasonSchema } from "@/modules/money/schemas";
import { NO_STORE, moneyErrorResponse, post } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** POST /api/v1/day-closings/:date/reopen `{ reason }` (Owner only); audited. */
export async function POST(request: NextRequest, context: { params: Promise<{ date: string }> }) {
  const auth = await requireRole(request, ["owner"]);
  if (auth.response) return auth.response;
  const date = z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/)
    .safeParse((await context.params).date);
  if (!date.success) return apiError("NOT_FOUND", "This day was not found.");
  const body = reasonSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    await post("reopen_day", {
      p_actor: auth.actor.userId,
      p_date: date.data,
      p_reason: body.data.reason,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { reopened: true } }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
