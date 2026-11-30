import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { validationError } from "@/lib/errors";
import { reasonSchema } from "@/modules/money/schemas";
import {
  MoneyRuleError,
  NO_STORE,
  moneyErrorResponse,
  notFound,
  post,
  requirePoster,
} from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/entries/:id/reverse `{ reason, date? }` + Idempotency-Key (O, A): exact
 * opposite entry; the original keeps its number and shows REVERSED (FR-19). A receipt's
 * dues come back; 409 CLOSED_PERIOD for a closed year. With the Owner-approval setting
 * on, an Accountant's reversal becomes a request instead: 202 `{ pending, requestId }`.
 */
export async function POST(request: NextRequest, context: { params: Promise<{ id: string }> }) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const id = z.uuid().safeParse((await context.params).id);
  if (!id.success) return notFound("entry");
  const body = reasonSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const reversal = await post<string>("reverse_entry", {
      p_actor: auth.actor.userId,
      p_entry: id.data,
      p_reason: body.data.reason,
      p_date: body.data.date ?? null,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { reversalId: reversal } }, { headers: NO_STORE });
  } catch (cause) {
    if (cause instanceof MoneyRuleError && cause.code === "APPROVAL_PENDING") {
      try {
        const requestId = await post<string>("request_correction", {
          p_actor: auth.actor.userId,
          p_kind: "reverse",
          p_entry: id.data,
          p_reason: body.data.reason,
          p_payload: {},
          p_idempotency_key: auth.key,
          p_ip: auth.actor.ip,
        });
        return NextResponse.json(
          { data: { pending: true, requestId } },
          { status: 202, headers: NO_STORE },
        );
      } catch (inner) {
        return moneyErrorResponse(inner);
      }
    }
    return moneyErrorResponse(cause);
  }
}
