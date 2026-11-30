import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { openingSchema } from "@/modules/money/schemas";
import {
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  post,
  read,
  requirePoster,
} from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/opening-balances?page (O, M, A). */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const paging = offsetQuerySchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_openings", {
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the opening balances.");
  }
}

/** POST /api/v1/opening-balances + Idempotency-Key (O, A): one opening against Opening Balance Equity. */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = openingSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await post<string>("post_opening_balance", {
      p_actor: auth.actor.userId,
      p_party_type: body.data.partyType,
      p_party_id: body.data.partyType === "cash" ? null : (body.data.partyId ?? null),
      p_as_of: body.data.asOf,
      p_amount: body.data.amount_paisa,
      p_old_ledger_name: body.data.oldLedgerName,
      p_old_ledger_no: body.data.oldLedgerNo,
      p_idempotency_key: auth.key,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
