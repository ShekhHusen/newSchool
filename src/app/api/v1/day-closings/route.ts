import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { dayCloseSchema } from "@/modules/money/schemas";
import { NO_STORE, moneyErrorResponse, post, requirePoster } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/day-closings `{ date, cashCounted_paisa, banks[], note }` + Idempotency-Key
 * (O, A): records counted against system; a difference needs a note; locks the day.
 */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = dayCloseSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await post<string>("close_day", {
      p_actor: auth.actor.userId,
      p_date: body.data.date,
      p_cash_counted: body.data.cashCounted_paisa,
      p_banks: body.data.banks.map((bank) => ({
        bank_account_id: bank.bankAccountId,
        counted_paisa: bank.counted_paisa,
      })),
      p_note: body.data.note,
      p_idempotency_key: auth.key,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
