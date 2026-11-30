import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { generateDuesSchema } from "@/modules/money/schemas";
import { NO_STORE, moneyErrorResponse, post, requirePoster } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/dues/generate `{ bsYear, bsMonth, classIds, dueDate, excludeStudentIds,
 * remarks }` + Idempotency-Key (O, A). Idempotent: dues that exist are not made again.
 */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = generateDuesSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await post("generate_dues", {
      p_actor: auth.actor.userId,
      p_bs_year: body.data.bsYear,
      p_bs_month: body.data.bsMonth,
      p_class_ids: body.data.classIds,
      p_due_date: body.data.dueDate,
      p_exclude: body.data.excludeStudentIds,
      p_remarks: body.data.remarks,
      p_idempotency_key: auth.key,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
