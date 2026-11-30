import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  post,
  read,
  requirePoster,
} from "@/modules/money/server/money";
import { registerQuerySchema, supplierPaymentSchema } from "@/modules/purchasing/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/supplier-payments?from&to&q&supplierId&page (O, M, A): register, totals. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = registerQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_supplier_payments", {
      p_from: range.data.from,
      p_to: range.data.to,
      p_q: range.data.q ?? null,
      p_supplier: range.data.supplierId ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the payments.");
  }
}

/**
 * POST /api/v1/supplier-payments + Idempotency-Key (O, A): against purchases or on
 * account (D-053); optional TDS. Cash or bank on a closed day → 409 DAY_CLOSED.
 */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = supplierPaymentSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const value = body.data;
  try {
    const data = await post("post_supplier_payment", {
      p_actor: auth.actor.userId,
      p_supplier: value.supplierId,
      p_date: value.date,
      p_amount: value.amount_paisa,
      p_tds: value.tds_paisa,
      p_method: value.method,
      p_bank: value.method === "cash" ? null : (value.bankAccountId ?? null),
      p_reference: value.reference,
      p_narration: value.narration,
      p_allocations: value.allocations.map((item) => ({
        purchase_id: item.purchaseId,
        amount_paisa: item.amount_paisa,
      })),
      p_idempotency_key: auth.key,
      p_reason: value.reason,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
