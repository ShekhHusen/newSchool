import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { saleSchema } from "@/modules/inventory/schemas";
import { rangeSchema } from "@/modules/money/schemas";
import {
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  post,
  read,
  requirePoster,
} from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/sales?from&to&q&page (O, M, A): sales register, totals over the range. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = rangeSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_sales", {
      p_from: range.data.from,
      p_to: range.data.to,
      p_q: range.data.q ?? null,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the sales.");
  }
}

/**
 * POST /api/v1/sales + Idempotency-Key (O, A): sale to a student (on account: added to
 * dues) or anyone (cash or bank). Stock reduces; not enough stock → 409 NEGATIVE_STOCK.
 */
export async function POST(request: NextRequest) {
  const auth = await requirePoster(request);
  if (auth.response) return auth.response;
  const body = saleSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  const value = body.data;
  try {
    const data = await post("post_sale", {
      p_actor: auth.actor.userId,
      p_date: value.date,
      p_buyer_kind: value.buyerKind,
      p_student: value.buyerKind === "student" ? (value.studentId ?? null) : null,
      p_buyer_name: value.buyerName,
      p_method: value.method,
      p_bank: ["cash", "on_account"].includes(value.method) ? null : (value.bankAccountId ?? null),
      p_lines: value.lines.map((line) => ({
        variant_id: line.variantId,
        quantity: line.quantity,
        rate_paisa: line.rate_paisa,
      })),
      p_discount: value.discount_paisa,
      p_remarks: value.remarks,
      p_idempotency_key: auth.key,
      p_reason: value.reason,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
