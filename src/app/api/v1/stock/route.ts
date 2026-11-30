import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { offsetFor, offsetQuerySchema } from "@/lib/paging";
import { requireRole } from "@/modules/auth/server/require-role";
import { stockListSchema } from "@/modules/inventory/schemas";
import { MONEY_READERS, NO_STORE, read } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/stock?q&low&page (O, M, A): stock as of today per size; value = Inventory account. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const params = Object.fromEntries(request.nextUrl.searchParams);
  const filters = stockListSchema.safeParse(params);
  const paging = offsetQuerySchema.safeParse(params);
  if (!filters.success) return validationError(filters.error);
  if (!paging.success) return validationError(paging.error);
  try {
    const data = await read("list_stock", {
      p_q: filters.data.q ?? null,
      p_low_only: filters.data.low === "1",
      p_limit: paging.data.pageSize,
      p_offset: offsetFor(paging.data.page, paging.data.pageSize),
    });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the stock.");
  }
}
