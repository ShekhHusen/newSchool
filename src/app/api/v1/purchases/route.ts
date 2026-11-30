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
import { purchaseSchema, registerQuerySchema } from "@/modules/purchasing/schemas";

export const dynamic = "force-dynamic";

/** GET /api/v1/purchases?from&to&q&supplierId&page (O, M, A): purchase register data. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = registerQuerySchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_purchases", {
      p_from: range.data.from,
      p_to: range.data.to,
      p_q: range.data.q ?? null,
      p_supplier: range.data.supplierId ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the purchases.");
  }
}

/**
 * POST /api/v1/purchases + Idempotency-Key (O, A): a supplier bill dated on its bill
 * date. On credit it touches no cash or bank, so a closed day accepts it (D-040).
 */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = purchaseSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const value = body.data;
  try {
    const data = await post("post_purchase", {
      p_actor: auth.actor.userId,
      p_supplier: value.supplierId,
      p_bill_date: value.billDate,
      p_supplier_bill_no: value.supplierBillNo,
      p_lines: value.lines.map((line) => ({
        description: line.description,
        quantity: line.quantity,
        rate_paisa: line.rate_paisa,
        head_id: line.headId ?? null,
        variant_id: line.variantId ?? null,
      })),
      p_discount: value.discount_paisa,
      p_vat: value.vat_paisa,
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
