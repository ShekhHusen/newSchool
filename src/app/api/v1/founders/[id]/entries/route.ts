import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { founderEntrySchema } from "@/modules/founders/schemas";
import { requireFounderWriter } from "@/modules/founders/server/routes";
import { NO_STORE, moneyErrorResponse, notFound, post } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/founders/:id/entries + Idempotency-Key (Owner): capital in (Dr Cash/Bank,
 * Cr Founder Capital) or withdrawal (Dr Founder Drawings, Cr Cash/Bank). 409 OVERDRAWN
 * when a withdrawal is more than the founder's balance or the cash/bank holds (D-122).
 */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireFounderWriter(request, { idempotent: true });
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("founder");
  const body = founderEntrySchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const value = body.data;
  try {
    const data = await post("post_founder_entry", {
      p_actor: auth.actor.userId,
      p_founder: id,
      p_date: value.date,
      p_kind: value.kind,
      p_amount: value.amount_paisa,
      p_method: value.method,
      p_bank: value.method === "cash" ? null : (value.bankAccountId ?? null),
      p_reference: value.reference,
      p_narration: value.narration,
      p_idempotency_key: auth.key,
      p_reason: value.reason,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
