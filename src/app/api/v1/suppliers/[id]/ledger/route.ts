import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { rangeSchema } from "@/modules/money/schemas";
import { MONEY_READERS, NO_STORE, notFound, read } from "@/modules/money/server/money";
import { idOf, type Context } from "@/modules/purchasing/server/routes";

export const dynamic = "force-dynamic";

/**
 * GET /api/v1/suppliers/:id/ledger?from&to&page (O, M, A): the supplier's Supplier
 * Payable lines (opening, purchases, payments, TDS, reversals) with running balance.
 * Balance is debit minus credit, so what the school owes shows as a negative number.
 */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return notFound("supplier");
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const range = rangeSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!range.success) return validationError(range.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("ledger_lines", {
      p_party_type: "supplier",
      p_party_id: id,
      p_from: range.data.from,
      p_to: range.data.to,
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the ledger.");
  }
}
