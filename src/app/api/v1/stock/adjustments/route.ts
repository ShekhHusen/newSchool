import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { stockAdjustmentSchema } from "@/modules/inventory/schemas";
import { NO_STORE, moneyErrorResponse, post, requirePoster } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** POST /api/v1/stock/adjustments + Idempotency-Key (O, A): stock in or out with a reason (FR-33). */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = stockAdjustmentSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const data = await post("post_stock_adjustment", {
      p_actor: auth.actor.userId,
      p_variant: body.data.variantId,
      p_date: body.data.date,
      p_qty: body.data.quantity,
      p_rate: body.data.rate_paisa ?? null,
      p_reason: body.data.reason,
      p_idempotency_key: auth.key,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
