import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { stockOpeningSchema } from "@/modules/inventory/schemas";
import { NO_STORE, moneyErrorResponse, post, requirePoster } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** POST /api/v1/stock/openings + Idempotency-Key (O, A): opening stock of one size (Dr Inventory / Cr Opening Balance Equity). */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = stockOpeningSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await post<string>("post_stock_opening", {
      p_actor: auth.actor.userId,
      p_variant: body.data.variantId,
      p_as_of: body.data.asOf,
      p_qty: body.data.quantity,
      p_rate: body.data.rate_paisa,
      p_idempotency_key: auth.key,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
